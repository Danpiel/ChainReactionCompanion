-- The addon's own messages between guild members' addons, without the game: how a message is written and read, cut
-- into frames the chat takes and put together again, and paced so the client neither throttles nor disconnects.
-- SignupGame.lua sends and receives them; what they carry (the raids, the signups) is SignupCore.lua's, the craft
-- orders CraftCore.lua's. The protocol is described in docs/raid.md («Протокол») and docs/crafts.md.
--
-- A message is records separated by ";", each of fields separated by ","; a field that is a list has its elements
-- separated by ":". Every value is escaped: "%", "|", ";", ",", ":", "=", "+" and control bytes become %XX, a space
-- becomes "+", so a frame never holds a space, a pipe (the chat's escape) or a byte the chat could take apart. UTF-8
-- passes as it is.
local _, addon = ...
local C = {}
addon.Comm = C

C.PREFIX = "CRCompanion" -- the addon messages' prefix (at most 16 bytes)
C.VERSION = "1" -- the first byte of every frame: an addon of another version ignores the frame
C.FRAME_MAX = 250 -- bytes in a frame; the game takes 255
C.MAX_FRAMES = 300 -- frames in a message at most
C.BURST, C.RATE = 8, 1 -- frames sent at once, then frames a second: the client throttles a prefix past 10, then 1 a second

-- Values -------------------------------------------------------------------------------------------------------------

local function hex(c)
	return string.format("%%%02X", c:byte())
end

-- Escape is a value as a field holds it ("" for nil).
function C.Escape(v)
	if v == nil then return "" end
	local s = tostring(v):gsub("[%%|;,:=+%c]", hex)
	return (s:gsub(" ", "+"))
end

-- Unescape is a field's value back.
function C.Unescape(s)
	s = s:gsub("%+", " ")
	return (s:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end))
end

-- field writes one field: a table is a list (its elements escaped, joined by ":"), anything else a value.
local function field(v)
	if type(v) ~= "table" then return C.Escape(v) end
	local out = {}
	for i, x in ipairs(v) do out[i] = C.Escape(x) end
	return table.concat(out, ":")
end

-- Encode writes records (lists of fields; a field may be a list) as a message.
function C.Encode(records)
	local out = {}
	for i, rec in ipairs(records) do
		local fields = {}
		for j = 1, #rec do fields[j] = field(rec[j]) end
		out[i] = table.concat(fields, ",")
	end
	return table.concat(out, ";")
end

-- Decode reads a message into records of raw fields; Text, Number, List and Numbers read a field.
function C.Decode(payload)
	local out = {}
	for rec in (payload .. ";"):gmatch("([^;]*);") do
		local fields = {}
		for f in (rec .. ","):gmatch("([^,]*),") do fields[#fields + 1] = f end
		out[#out + 1] = fields
	end
	return out
end

function C.Text(f)
	return type(f) == "string" and C.Unescape(f) or nil
end

-- Number is a field's whole number; nil when it is not one.
function C.Number(f)
	local n = type(f) == "string" and f:match("^%-?%d+$") and tonumber(f)
	return n or nil
end

function C.List(f)
	local out = {}
	if type(f) ~= "string" or f == "" then return out end
	for x in (f .. ":"):gmatch("([^:]*):") do out[#out + 1] = C.Unescape(x) end
	return out
end

-- Numbers is a list field of whole numbers; nil when any element is not one.
function C.Numbers(f)
	local out = {}
	for i, x in ipairs(C.List(f)) do
		out[i] = C.Number(x)
		if not out[i] then return nil end
	end
	return out
end

-- Hash is a short fingerprint of a text (8 hex digits): a raid's part of a reply, so a member's addon can say which
-- raids it already has and the officer's addon leaves them out.
function C.Hash(s)
	local h = 0
	for i = 1, #s do h = (h * 31 + s:byte(i)) % 4294967291 end
	return string.format("%08x", h)
end

local DIGITS = "0123456789abcdefghijklmnopqrstuvwxyz"
function C.Base36(n)
	n = math.floor(math.abs(n))
	local s = ""
	repeat
		local d = n % 36
		s = DIGITS:sub(d + 1, d + 1) .. s
		n = math.floor(n / 36)
	until n == 0
	return s
end

-- Frames ---------------------------------------------------------------------------------------------------------------

local function continuation(b)
	return b and b >= 0x80 and b < 0xC0
end

-- Frames cuts a message into frames of at most FRAME_MAX bytes: "<version><id>.<i>.<n>:<part>", id a short word
-- unique to the sender. A cut never falls inside a UTF-8 character. nil when the message needs more than MAX_FRAMES.
function C.Frames(id, payload)
	local head = #C.VERSION + #id + 2 * #tostring(C.MAX_FRAMES) + 3
	local room = C.FRAME_MAX - head
	local parts, pos = {}, 1
	while pos <= #payload do
		local stop = math.min(#payload, pos + room - 1)
		while stop > pos and continuation(payload:byte(stop + 1)) do stop = stop - 1 end
		parts[#parts + 1] = payload:sub(pos, stop)
		pos = stop + 1
	end
	if #parts == 0 then parts[1] = "" end
	if #parts > C.MAX_FRAMES then return nil end
	local frames = {}
	for i, part in ipairs(parts) do
		frames[i] = string.format("%s%s.%d.%d:%s", C.VERSION, id, i, #parts, part)
	end
	return frames
end

local Inbox = {}
Inbox.__index = Inbox

-- NewInbox puts frames together again; a message whose next frame does not come within keep seconds is dropped.
function C.NewInbox(keep)
	return setmetatable({ parts = {}, keep = keep or 120 }, Inbox)
end

-- Add takes a frame from sender: the whole message once its last frame has come, else nil and why ("version",
-- "frame" or "wait").
function Inbox:Add(sender, frame, now)
	if type(frame) ~= "string" or type(sender) ~= "string" then return nil, "frame" end
	local v, id, i, n, part = frame:match("^(%d)(%w+)%.(%d+)%.(%d+):(.*)$")
	if not v then return nil, "frame" end
	if v ~= C.VERSION then return nil, "version" end
	i, n = tonumber(i), tonumber(n)
	if i < 1 or n < 1 or i > n or n > C.MAX_FRAMES then return nil, "frame" end
	if n == 1 then return part end
	local key = sender .. "\001" .. id
	local m = self.parts[key]
	if not m or m.n ~= n then
		-- A sender has a few messages under way at most; the oldest goes first.
		local mine, oldest = 0, nil
		for k, x in pairs(self.parts) do
			if x.sender == sender then
				mine = mine + 1
				if not oldest or x.at < self.parts[oldest].at then oldest = k end
			end
		end
		if mine >= 4 then self.parts[oldest] = nil end
		m = { n = n, got = 0, list = {}, sender = sender }
		self.parts[key] = m
	end
	m.at = now
	if not m.list[i] then
		m.list[i] = part
		m.got = m.got + 1
	end
	if m.got < m.n then return nil, "wait" end
	self.parts[key] = nil
	return table.concat(m.list)
end

-- Purge drops the messages whose frames stopped coming.
function Inbox:Purge(now)
	for k, m in pairs(self.parts) do
		if now - m.at > self.keep then self.parts[k] = nil end
	end
end

-- Pacing -------------------------------------------------------------------------------------------------------------

local Outbox = {}
Outbox.__index = Outbox

-- NewOutbox paces the frames sent: burst at once, then rate a second (a token bucket). Messages of one frame (a
-- hello, a signup, an acknowledgement) go before the frames of longer ones, so they are not kept behind a long reply.
function C.NewOutbox(burst, rate)
	return setmetatable({ urgent = {}, bulk = {}, tokens = burst, burst = burst, rate = rate, n = 0 }, Outbox)
end

-- Push queues a message's frames for a channel ("GUILD", "WHISPER") and target (the whisper's).
function Outbox:Push(frames, channel, target)
	self.n = self.n + 1
	local q = #frames == 1 and self.urgent or self.bulk
	for _, frame in ipairs(frames) do
		q[#q + 1] = { frame = frame, channel = channel, target = target, msg = self.n }
	end
end

-- Queued says how many frames wait, those for target only when it is given.
function Outbox:Queued(target)
	local n = 0
	for _, q in ipairs({ self.urgent, self.bulk }) do
		for _, item in ipairs(q) do
			if target == nil or item.target == target then n = n + 1 end
		end
	end
	return n
end

-- Drop takes out the frames whose target test(target) picks: a member gone offline gets nothing more.
function Outbox:Drop(test)
	for _, q in ipairs({ self.urgent, self.bulk }) do
		for i = #q, 1, -1 do
			if q[i].target ~= nil and test(q[i].target) then table.remove(q, i) end
		end
	end
end

local THROTTLED_TRIES = 10

-- Pump sends what the pace allows now: send(frame, channel, target) answers "ok", "throttled" (the client wants a
-- pause: the frame waits) or "failed" (the frame and the rest of its message are dropped). Returns the seconds until
-- it should run again, or nil when nothing waits.
function Outbox:Pump(now, send)
	if self.at then self.tokens = math.min(self.burst, self.tokens + (now - self.at) * self.rate) end
	self.at = now
	while true do
		local q = #self.urgent > 0 and self.urgent or #self.bulk > 0 and self.bulk or nil
		if not q then return nil end
		if self.tokens < 1 then return (1 - self.tokens) / self.rate end
		local item = q[1]
		local res = send(item.frame, item.channel, item.target)
		if res == "throttled" then
			item.tries = (item.tries or 0) + 1
			self.tokens = -1
			if item.tries < THROTTLED_TRIES then return 2 / self.rate end
			res = "failed"
		end
		table.remove(q, 1)
		self.tokens = self.tokens - 1
		if res == "failed" then
			while q[1] and q[1].msg == item.msg do table.remove(q, 1) end
		end
	end
end

-- Result reads what the client's SendAddonMessage said under pcall (ok, res): "ok", "throttled" or "failed". Older
-- clients answer true, false or nothing; newer ones an Enum.SendAddonMessageResult (enum), 0 being success.
function C.Result(ok, res, enum)
	if not ok then return "failed" end
	if res == nil or res == true then return "ok" end
	if res == false then return "throttled" end
	if type(res) ~= "number" then return "ok" end
	if res == 0 then return "ok" end
	enum = type(enum) == "table" and enum or {}
	for _, k in ipairs({ "AddonMessageThrottle", "ChannelThrottle", "AddOnMessageLockdown", "AddonMessageLockdown" }) do
		if enum[k] ~= nil and res == enum[k] then return "throttled" end
	end
	if enum.AddonMessageThrottle == nil and (res == 3 or res == 8) then return "throttled" end
	return "failed"
end

-- Pattern makes a Lua pattern of a game string with one %s ("No player named '%s' is currently playing."), its
-- capture the name.
function C.Pattern(format)
	if type(format) ~= "string" then return nil end
	local out, i = { "^" }, 1
	while i <= #format do
		local c = format:sub(i, i)
		if c == "%" then
			local conv, stop = format:match("^%%%d*%$?([sd])()", i)
			if conv then
				out[#out + 1] = conv == "s" and "(.+)" or "%d+"
				i = stop
			else
				out[#out + 1] = "%%"
				i = i + (format:sub(i + 1, i + 1) == "%" and 2 or 1)
			end
		else
			out[#out + 1] = c:find("[%^%$%(%)%.%[%]%*%+%-%?]") and "%" .. c or c
			i = i + 1
		end
	end
	out[#out + 1] = "$"
	return table.concat(out)
end

-- Messages -------------------------------------------------------------------------------------------------------------
-- H hello      officer → GUILD at login, or → WHISPER answering an ask: H,<site data time>,<raids>
-- A ask        member or officer → GUILD: which officers online have the site's raids? A,<the asker's data time>
-- Q request    member → WHISPER to one officer (or member, h): Q,<id=hash:id=hash…> (the raids it already has)
-- R reply      officer → WHISPER: the coming raids and the member's own answer in them (Reply below)
-- S signup     member → WHISPER: S,<raid>,<yes|maybe|no>,<spec|->,<item:item…|->,<at> ("-": left as it is)
-- K ack        officer → WHISPER: K,<raid>,<at>,<changed>: kept, to reach the site after the officer's upload
-- N refusal    officer → WHISPER: N,<raid>,<at>,<why>
-- h relay      member → WHISPER answering an ask, when no officer may be online: h,<data time>,<officer>,<when got>
-- W relayed    member → WHISPER answering Q: the raids as an officer sent them to it (Relayed below)
-- O full ask   officer → WHISPER to an officer with Sidekick: O,<id=static.people:…> (the parts it has)
-- U full data  officer → WHISPER: the site's raids whole, signups and reserves too (PeerReply below)
-- L drop       master looter → RAID: what the boss dropped and how each item goes (LootList below)
-- V roll       master looter → RAID: V,<roll>,<item>,<sr|open|reroll>,<kind|>,<seconds>,<name:…>,<name=+1:…>
-- E rolled     master looter → RAID: E,<roll>,<item>,<win|tie|none|cancel|hr>,<kind|>,<roll|0>,<name:…>
-- G given      master looter → RAID: G,<item>,<name>,<sr|ms|os>
-- C choice     member → WHISPER to the master looter: C,<roll>,<ms|os|sr|reroll|pass>
-- The craft orders' (f y o m k n j z) are at the end of the file.

function C.Hello(generated, count)
	return C.Encode({ { "H", generated or 0, count or 0 } })
end

-- Ask asks who has the site's raids; generated is the time of the asker's own data (0 without any), so a member
-- whose data is no newer stays quiet.
function C.Ask(generated)
	return C.Encode({ { "A", generated or 0 } })
end

-- MemberHello is a member's answer to an ask: it has raids an officer sent it (officer, at: when they came).
function C.MemberHello(generated, officer, at)
	return C.Encode({ { "h", generated or 0, officer or "", at or 0 } })
end

-- PeerRequest asks an officer for the site's raids whole, naming the parts the asker has (id → { s = hash of the
-- static part, p = hash of the people part }): those come back only as their hashes.
function C.PeerRequest(have)
	local list = {}
	for id, h in pairs(have or {}) do
		if type(id) == "number" and type(h) == "table" and type(h.s) == "string" and type(h.p) == "string"
			and h.s:match("^%x+$") and h.p:match("^%x+$") then
			list[#list + 1] = id .. "=" .. h.s .. "." .. h.p
		end
	end
	table.sort(list)
	return "O," .. table.concat(list, ":")
end

-- Choice is a member's answer to a roll: ms, os, sr, reroll (rolled with /roll) or pass.
function C.Choice(roll, choice)
	return C.Encode({ { "C", roll, choice } })
end

-- RollStart opens the rolls for an item: r = { id, item, mode, kind, seconds, eligible (names), plus (name → +1) }.
function C.RollStart(r)
	local plus = {}
	for name, n in pairs(r.plus or {}) do
		if type(n) == "number" and n > 0 then plus[#plus + 1] = name .. "=" .. n end
	end
	table.sort(plus)
	return C.Encode({ { "V", r.id, r.item, r.mode, r.kind or "", r.seconds or 0, r.eligible or {}, plus } })
end

-- RollEnd says how the rolls for an item ended: outcome win, tie, none (nobody rolled), cancel or hr (not rolled).
function C.RollEnd(roll, item, outcome, kind, value, winners)
	return C.Encode({ { "E", roll or 0, item, outcome, kind or "", value or 0, winners or {} } })
end

function C.Given(item, name, kind)
	return C.Encode({ { "G", item, name, kind } })
end

-- LootList says what the boss dropped: items = { { id, mode = "hr"|"sr"|"open", names = { reservers here } } }.
function C.LootList(id, title, items)
	local recs = { { "L", id, title or "" } }
	for _, it in ipairs(items) do recs[#recs + 1] = { "i", it.id, it.mode, it.names or {} } end
	return C.Encode(recs)
end

-- ParseLootList reads a drop list (records from Decode): { id, title, items }, or nil.
function C.ParseLootList(records)
	local head = records[1] or {}
	local id = C.Number(head[2])
	if head[1] ~= "L" or not id then return nil end
	local out = { kind = "L", id = id, title = C.Text(head[3]) or "", items = {} }
	for i = 2, #records do
		local r = records[i]
		local item = C.Number(r[2])
		if r[1] == "i" and item and #out.items < 16 then
			local mode = r[3]
			out.items[#out.items + 1] = { id = item, mode = (mode == "hr" or mode == "sr") and mode or "open",
				names = C.List(r[4]) }
		end
	end
	return out
end

-- Request says which raids the member's addon has (id → hash): the officer's addon sends only the others whole.
-- people (id → hash of the line-up it has; nil: do not send line-ups) asks for each raid's line-up and reserves too; an
-- officer's addon from before 2.0 does not read it and sends none.
local function hashes(have)
	local list = {}
	for id, hash in pairs(have or {}) do
		if type(id) == "number" and type(hash) == "string" and hash:match("^%x+$") then
			list[#list + 1] = id .. "=" .. hash
		end
	end
	table.sort(list)
	return table.concat(list, ":")
end

function C.Request(have, people)
	local q = "Q," .. hashes(have)
	if not people then return q end
	local p = hashes(people)
	return q .. "," .. (p == "" and "-" or p)
end

-- Signup writes a member's signup ({Raid, Status, Spec, Reserves, At}; Spec and Reserves nil when left as they are).
function C.Signup(su)
	return C.Encode({ { "S", su.Raid, su.Status, su.Spec or "-", su.Reserves or "-", su.At } })
end

function C.Ack(raid, at, changed)
	return C.Encode({ { "K", raid, at, changed } })
end

function C.Refuse(raid, at, why)
	return C.Encode({ { "N", raid, at, why } })
end

local function text(f)
	local s = C.Text(f)
	return s ~= "" and s or nil
end

-- Parse reads a message other than a reply or a drop list (records from Decode): { kind = "H"|"A"|"Q"|"S"|"K"|"N"|
-- "h"|"O"|"V"|"E"|"G"|"C", … }, or nil when it is malformed.
function C.Parse(records)
	local r = records[1] or {}
	local kind = r[1]
	if kind == "H" then
		return { kind = kind, generated = C.Number(r[2]) or 0, count = C.Number(r[3]) or 0 }
	elseif kind == "A" then
		return { kind = kind, generated = C.Number(r[2]) or 0 }
	elseif kind == "h" then
		local m = { kind = kind, generated = C.Number(r[2]) or 0, officer = text(r[3]), at = C.Number(r[4]) or 0 }
		if m.generated <= 0 or not m.officer then return nil end
		return m
	elseif kind == "O" then
		local have = {}
		for pair in (r[2] or ""):gmatch("[^:]+") do
			local id, s, p = pair:match("^(%d+)=(%x+)%.(%x+)$")
			if id then have[tonumber(id)] = { s = s, p = p } end
		end
		return { kind = kind, have = have }
	elseif kind == "V" then
		local m = { kind = kind, id = C.Number(r[2]), item = C.Number(r[3]), mode = r[4], rollKind = text(r[5]),
			seconds = C.Number(r[6]) or 0, eligible = C.List(r[7]), plus = {} }
		if not m.id or not m.item or not (m.mode == "sr" or m.mode == "open" or m.mode == "reroll") then return nil end
		for _, pair in ipairs(C.List(r[8])) do
			local name, n = pair:match("^(.+)=(%d+)$")
			if name then m.plus[name] = tonumber(n) end
		end
		m.seconds = math.max(1, math.min(120, m.seconds))
		return m
	elseif kind == "E" then
		local m = { kind = kind, id = C.Number(r[2]) or 0, item = C.Number(r[3]), outcome = r[4], rollKind = text(r[5]),
			value = C.Number(r[6]) or 0, winners = C.List(r[7]) }
		if not m.item or not m.outcome or m.outcome == "" then return nil end
		return m
	elseif kind == "G" then
		local m = { kind = kind, item = C.Number(r[2]), name = text(r[3]), rollKind = text(r[4]) }
		if not m.item or not m.name then return nil end
		return m
	elseif kind == "C" then
		local m = { kind = kind, id = C.Number(r[2]), choice = r[3] }
		local ok = { ms = true, os = true, sr = true, reroll = true, pass = true }
		if not m.id or not ok[m.choice] then return nil end
		return m
	elseif kind == "Q" then
		local function read(s)
			local have = {}
			for pair in (s or ""):gmatch("[^:]+") do
				local id, hash = pair:match("^(%d+)=(%x+)$")
				if id then have[tonumber(id)] = hash end
			end
			return have
		end
		return { kind = kind, have = read(r[2]), people = r[3] ~= nil and read(r[3]) or nil }
	elseif kind == "S" then
		local m = { kind = kind, raid = C.Number(r[2]), status = text(r[3]), at = C.Number(r[6]) }
		if r[4] ~= "-" then m.spec = text(r[4]) end
		if r[5] ~= "-" then
			m.reserves = C.Numbers(r[5])
			if not m.reserves then return nil end
		end
		if not m.raid or not m.status or not m.at then return nil end
		return m
	elseif kind == "K" then
		local m = { kind = kind, raid = C.Number(r[2]), at = C.Number(r[3]), changed = C.Number(r[4]) }
		if not m.raid or not m.at or not m.changed then return nil end
		return m
	elseif kind == "N" then
		local m = { kind = kind, raid = C.Number(r[2]), at = C.Number(r[3]), why = text(r[4]) or "bad" }
		if not m.raid or not m.at then return nil end
		return m
	end
	return nil
end

-- Replies ----------------------------------------------------------------------------------------------------------------
-- A reply is a head record R,<site data time>,<the officer's last signup upload>, then per coming raid, soonest first:
--   F,<id>,<hash>           the raid whole, its part being the records up to the next F or D:
--     T,<title>,<zone>,<starts>,<status>,<sr>,<locks>     X,<item>,<note> per hard reserve
--     B,<boss>,<item:item…> per boss, in the raid's order  I,<item>,<quality>,<name> per item named
--   D,<id>,<hash>           the raid as the member's addon has it (the same hash)
--   M,<id>,<status>,<spec>,<item:item…>   the member's answer, spec and reserves as the site has them
--   P,<id>,<status>,<spec|->,<items|->,<at>,<changed>   the member's signup this officer keeps, not on the site yet

-- RaidPart is a raid's part of a reply, the same for every member (its hash tells whether a member has it).
function C.RaidPart(raid)
	local recs = { { "T", raid.title or "", raid.zoneName or "", raid.starts or 0, raid.status or "", raid.sr or 0,
		raid.locks or 0 } }
	local named, order = {}, {}
	local function name(id)
		if type(id) == "number" and not named[id] then
			named[id] = true
			order[#order + 1] = id
		end
	end
	for _, h in ipairs(type(raid.hard) == "table" and raid.hard or {}) do
		if type(h) == "table" and type(h.item) == "number" then recs[#recs + 1] = { "X", h.item, h.note or "" } end
	end
	for _, b in ipairs(type(raid.loot) == "table" and raid.loot or {}) do
		local items = {}
		for _, id in ipairs(type(b) == "table" and type(b.items) == "table" and b.items or {}) do
			if type(id) == "number" then
				items[#items + 1] = id
				name(id)
			end
		end
		recs[#recs + 1] = { "B", type(b) == "table" and b.boss or "", items }
	end
	for _, h in ipairs(type(raid.hard) == "table" and raid.hard or {}) do name(type(h) == "table" and h.item) end
	local items = type(raid.items) == "table" and raid.items or {}
	for _, id in ipairs(order) do
		local it = items[id]
		if type(it) == "table" and type(it.name) == "string" then
			recs[#recs + 1] = { "I", id, type(it.quality) == "number" and it.quality or "", it.name }
		end
	end
	return C.Encode(recs)
end

-- TeamPart is who goes to a raid and what they reserved (SignupCore.View's team and picks), the same for every member:
--   pp,<name>,<spec>,<role>,<status>,<group>,<1: a random>   a character signed up
--   pr,<item>,<numbers of the pp records that reserved it>
-- It changes with every signup, so it has a hash of its own beside the RaidPart's.
function C.TeamPart(raid)
	local recs, at = {}, {}
	for _, p in ipairs(type(raid.team) == "table" and raid.team or {}) do
		recs[#recs + 1] = { "pp", p.name or "", p.spec or "", p.role or "", p.status or "", p.group or 0, p.guest and 1 or 0 }
		at[p.name or ""] = #recs
	end
	local items, order = {}, {}
	for _, r in ipairs(type(raid.picks) == "table" and raid.picks or {}) do
		if at[r.name] and type(r.item) == "number" then
			if not items[r.item] then
				items[r.item] = {}
				order[#order + 1] = r.item
			end
			table.insert(items[r.item], at[r.name])
		end
	end
	for _, item in ipairs(order) do recs[#recs + 1] = { "pr", item, items[item] } end
	return C.Encode(recs)
end

-- team adds a raid's line-up to the parts of a reply: pl,<id>,<hash>,<f: the records follow | d: the asker has them>.
-- people is the request's; nil: the asker's addon does not read line-ups.
local function team(parts, raid, people)
	if not people or not raid.team then return end
	local part = C.TeamPart(raid)
	local hash = C.Hash(part)
	local has = people[raid.id] == hash
	parts[#parts + 1] = C.Encode({ { "pl", raid.id, hash, has and "d" or "f" } })
	if not has and part ~= "" then parts[#parts + 1] = part end
end

-- Reply writes the coming raids for one member (SignupCore.View: the raids with mine and held) as the officer's
-- reply; have (id → hash, from the request) names the raids the member's addon already has, people their line-ups.
function C.Reply(raids, have, generated, uploaded, people)
	local parts = { C.Encode({ { "R", generated or 0, uploaded or 0 } }) }
	for _, raid in ipairs(raids) do
		local part = C.RaidPart(raid)
		local hash = C.Hash(part)
		if have and have[raid.id] == hash then
			parts[#parts + 1] = C.Encode({ { "D", raid.id, hash } })
		else
			parts[#parts + 1] = C.Encode({ { "F", raid.id, hash } })
			parts[#parts + 1] = part
		end
		local m = raid.mine or {}
		parts[#parts + 1] = C.Encode({ { "M", raid.id, m.status or "", m.spec or "", m.reserves or {}, m.srChanged or 0 } })
		local p = raid.held
		if p then
			parts[#parts + 1] = C.Encode({ { "P", raid.id, p.Status, p.Spec or "-", p.Reserves or "-", p.At or 0,
				p.Changed or 0, p.SRAt or 0 } })
		end
		team(parts, raid, people)
	end
	return table.concat(parts, ";")
end

local SHARED = { "id", "hash", "title", "zoneName", "starts", "status", "sr", "locks", "hard", "loot", "items" }

-- Relayed writes the raids a member's addon got from an officer (officer, at: when they came) for another member:
-- the raids' parts as in Reply, without anyone's answer (the member relaying knows only its own).
function C.Relayed(raids, have, generated, officer, at, people)
	local parts = { C.Encode({ { "W", generated or 0, officer or "", at or 0 } }) }
	for _, raid in ipairs(raids) do
		local part = C.RaidPart(raid)
		local hash = C.Hash(part)
		if have and have[raid.id] == hash then
			parts[#parts + 1] = C.Encode({ { "D", raid.id, hash } })
		else
			parts[#parts + 1] = C.Encode({ { "F", raid.id, hash } })
			parts[#parts + 1] = part
		end
		team(parts, raid, people)
	end
	return table.concat(parts, ";")
end

-- ParseReply reads a reply (records from Decode): { kind = "R", generated, uploaded, raids, missing }, or a relayed
-- one { kind = "W", generated, officer, at, raids, missing }. cache (id → raid, what the member's addon kept, with
-- .hash) gives the raids the reply only names; missing says one of them was not there (the addon then asks again
-- with nothing kept).
function C.ParseReply(records, cache)
	local head = records[1] or {}
	if head[1] ~= "R" and head[1] ~= "W" then return nil end
	local out = { kind = head[1], generated = C.Number(head[2]) or 0, uploaded = 0, raids = {}, missing = false }
	if head[1] == "R" then
		out.uploaded = C.Number(head[3]) or 0
	else
		out.officer, out.at = text(head[3]), C.Number(head[4]) or 0
		if not out.officer then return nil end
	end
	local byID, cur, lineup = {}, nil, nil
	local function add(raid)
		if byID[raid.id] then return nil end
		byID[raid.id] = raid
		out.raids[#out.raids + 1] = raid
		return raid
	end
	for i = 2, #records do
		local r = records[i]
		local k = r[1]
		if k == "F" then
			local id = C.Number(r[2])
			cur = id and add({ id = id, hash = r[3] or "", hard = {}, loot = {}, items = {} }) or nil
		elseif k == "D" then
			local id = C.Number(r[2])
			local kept = id and cache and cache[id]
			cur = nil
			if kept and kept.hash == r[3] then
				local raid = {}
				for _, key in ipairs(SHARED) do raid[key] = kept[key] end
				add(raid)
			else
				out.missing = true
			end
		elseif k == "T" and cur then
			cur.title, cur.zoneName = C.Text(r[2]) or "", C.Text(r[3]) or ""
			cur.starts, cur.status = C.Number(r[4]) or 0, text(r[5]) or "open"
			cur.sr, cur.locks = C.Number(r[6]) or 0, C.Number(r[7]) or 0
		elseif k == "X" and cur then
			local item = C.Number(r[2])
			if item then cur.hard[#cur.hard + 1] = { item = item, note = C.Text(r[3]) or "" } end
		elseif k == "B" and cur then
			cur.loot[#cur.loot + 1] = { boss = C.Text(r[2]) or "", items = C.Numbers(r[3]) or {} }
		elseif k == "I" and cur then
			local item = C.Number(r[2])
			if item then cur.items[item] = { name = C.Text(r[4]) or "", quality = C.Number(r[3]) } end
		elseif k == "M" then
			local raid = byID[C.Number(r[2]) or false]
			if raid then
				raid.mine = { status = text(r[3]), spec = text(r[4]), reserves = C.Numbers(r[5]) or {},
					srChanged = C.Number(r[6]) or 0 }
			end
		elseif k == "P" then
			local raid = byID[C.Number(r[2]) or false]
			if raid then
				raid.held = { Status = text(r[3]), Spec = r[4] ~= "-" and text(r[4]) or nil,
					Reserves = r[5] ~= "-" and C.Numbers(r[5]) or nil, At = C.Number(r[6]) or 0,
					Changed = C.Number(r[7]) or 0, SRAt = C.Number(r[8]) }
			end
		elseif k == "pl" then
			-- A line-up the asker was said to have and has not: none, so the next request asks for it.
			local id = C.Number(r[2])
			local kept = id and cache and cache[id]
			lineup = byID[id or false]
			if lineup and r[4] == "f" then
				lineup.team, lineup.picks, lineup.teamHash = {}, {}, r[3]
			elseif lineup then
				if kept and kept.teamHash == r[3] then
					lineup.team, lineup.picks, lineup.teamHash = kept.team, kept.picks, r[3]
				end
				lineup = nil
			end
		elseif k == "pp" and lineup then
			lineup.team[#lineup.team + 1] = { name = C.Text(r[2]) or "", spec = text(r[3]), role = text(r[4]),
				status = text(r[5]), group = C.Number(r[6]) or 0, guest = r[7] == "1" or nil }
		elseif k == "pr" and lineup then
			local item = C.Number(r[2])
			for _, i in ipairs(item and C.Numbers(r[3]) or {}) do
				local p = lineup.team[i]
				if p then lineup.picks[#lineup.picks + 1] = { item = item, name = p.name } end
			end
		end
	end
	for _, raid in ipairs(out.raids) do
		raid.mine = raid.mine or { reserves = {} }
	end
	return out
end

-- The site's raids whole, between officers ------------------------------------------------------------------------------
-- An officer's addon gives another officer's the site's raids as its Sidekick wrote them (LootSync.lua), signups,
-- reserves and awards too: the master looter then rolls by reserves that came after their own last /reload, or without
-- a Sidekick of their own. Each raid is two parts, each with a hash: the static part (the member's RaidPart and
-- Y,<zone>,<instance>), which rarely changes, and the people part:
--   sg,<name>,<slug>,<status>,<group>,<role>,<spec>   a signup     dc,<name>,<slug>   a declined one
--   rv,<item>,<name>,<slug>                            a reserve    aw,<uid>,<item>,<name>,<slug>,<kind>,<at>  an award
-- A reply is U,<site data time>, then per raid F,<id>,<static hash>,<people hash>,<s|p|sp|> and the parts the mask
-- names; a part not sent is the one the asker has (the same hash).

local function list(t)
	return type(t) == "table" and t or {}
end

C.STATIC_FIELDS = { "title", "zone", "instance", "zoneName", "starts", "status", "sr", "locks", "hard", "loot", "items" }
C.PEOPLE_FIELDS = { "signups", "declined", "reserves", "awards" }

function C.StaticPart(raid)
	return C.RaidPart(raid) .. ";" .. C.Encode({ { "Y", raid.zone or 0, raid.instance or 0 } })
end

function C.PeoplePart(raid)
	local recs = {}
	for _, s in ipairs(list(raid.signups)) do
		recs[#recs + 1] = { "sg", s.name or "", s.slug or "", s.status or "", s.group or 0, s.role or "", s.spec or "",
			s.srChanged or 0 }
	end
	for _, d in ipairs(list(raid.declined)) do recs[#recs + 1] = { "dc", d.name or "", d.slug or "" } end
	for _, r in ipairs(list(raid.reserves)) do recs[#recs + 1] = { "rv", r.item or 0, r.name or "", r.slug or "" } end
	for _, a in ipairs(list(raid.awards)) do
		recs[#recs + 1] = { "aw", a.uid or "", a.item or 0, a.name or "", a.slug or "", a.kind or "", a.at or 0 }
	end
	return C.Encode(recs)
end

-- PeerHashes are a raid's two hashes: { s = static, p = people }.
function C.PeerHashes(raid)
	return { s = C.Hash(C.StaticPart(raid)), p = C.Hash(C.PeoplePart(raid)) }
end

-- PeerReply writes raids (the site's, whole) for an officer whose addon has the parts have names (PeerRequest's).
function C.PeerReply(raids, have, generated)
	local parts = { C.Encode({ { "U", generated or 0 } }) }
	for _, raid in ipairs(raids) do
		local st, pe = C.StaticPart(raid), C.PeoplePart(raid)
		local sh, ph = C.Hash(st), C.Hash(pe)
		local h = have and have[raid.id]
		local sendS, sendP = not (h and h.s == sh), not (h and h.p == ph)
		parts[#parts + 1] = C.Encode({ { "F", raid.id, sh, ph, (sendS and "s" or "") .. (sendP and "p" or "") } })
		if sendS then parts[#parts + 1] = st end
		if sendP and pe ~= "" then parts[#parts + 1] = pe end
	end
	return table.concat(parts, ";")
end

-- ParsePeer reads a reply of the site's raids whole (records from Decode): { kind = "U", generated, raids, missing }.
-- kept (id → { raid, s, p }: the asker's raids and their hashes) gives the parts not sent; missing says one of them
-- was not there.
function C.ParsePeer(records, kept)
	local head = records[1] or {}
	if head[1] ~= "U" then return nil end
	local out = { kind = "U", generated = C.Number(head[2]) or 0, raids = {}, missing = false }
	local cur, seen = nil, {}
	local function take(raid, fields, from)
		for _, k in ipairs(fields) do raid[k] = from[k] end
	end
	for i = 2, #records do
		local r = records[i]
		local k = r[1]
		if k == "F" then
			local id, sh, ph, mask = C.Number(r[2]), r[3] or "", r[4] or "", r[5] or ""
			cur = nil
			if id and not seen[id] then
				seen[id] = true
				cur = { id = id }
				out.raids[#out.raids + 1] = cur
				local had = kept and kept[id]
				if mask:find("s", 1, true) then
					cur.hard, cur.loot, cur.items, cur.title, cur.zoneName = {}, {}, {}, "", ""
				elseif had and had.s == sh then
					take(cur, C.STATIC_FIELDS, had.raid)
				else
					out.missing = true
				end
				if mask:find("p", 1, true) then
					cur.signups, cur.declined, cur.reserves, cur.awards = {}, {}, {}, {}
				elseif had and had.p == ph then
					take(cur, C.PEOPLE_FIELDS, had.raid)
				else
					out.missing = true
				end
			end
		elseif cur and k == "T" and cur.hard then
			cur.title, cur.zoneName = C.Text(r[2]) or "", C.Text(r[3]) or ""
			cur.starts, cur.status = C.Number(r[4]) or 0, text(r[5]) or "open"
			cur.sr, cur.locks = C.Number(r[6]) or 0, C.Number(r[7]) or 0
		elseif cur and k == "Y" then
			cur.zone, cur.instance = C.Number(r[2]) or 0, C.Number(r[3]) or 0
		elseif cur and k == "X" and cur.hard then
			local item = C.Number(r[2])
			if item then cur.hard[#cur.hard + 1] = { item = item, note = C.Text(r[3]) or "" } end
		elseif cur and k == "B" and cur.loot then
			cur.loot[#cur.loot + 1] = { boss = C.Text(r[2]) or "", items = C.Numbers(r[3]) or {} }
		elseif cur and k == "I" and cur.items then
			local item = C.Number(r[2])
			if item then cur.items[item] = { name = C.Text(r[4]) or "", quality = C.Number(r[3]) } end
		elseif cur and k == "sg" and cur.signups then
			cur.signups[#cur.signups + 1] = { name = C.Text(r[2]) or "", slug = C.Text(r[3]) or "", status = text(r[4]),
				group = C.Number(r[5]) or 0, role = text(r[6]), spec = C.Text(r[7]) or "", srChanged = C.Number(r[8]) or 0 }
		elseif cur and k == "dc" and cur.declined then
			cur.declined[#cur.declined + 1] = { name = C.Text(r[2]) or "", slug = C.Text(r[3]) or "" }
		elseif cur and k == "rv" and cur.reserves then
			local item = C.Number(r[2])
			if item then cur.reserves[#cur.reserves + 1] = { item = item, name = C.Text(r[3]) or "", slug = C.Text(r[4]) or "" } end
		elseif cur and k == "aw" and cur.awards then
			local item = C.Number(r[3])
			if item then
				cur.awards[#cur.awards + 1] = { uid = C.Text(r[2]) or "", item = item, name = C.Text(r[4]) or "",
					slug = C.Text(r[5]) or "", kind = text(r[6]), at = C.Number(r[7]) or 0 }
			end
		end
	end
	return out
end

-- Craft orders (CraftGame.lua, docs/crafts.md) --------------------------------------------------------------------------
-- A member's addon asks an officer's addon with CR Sidekick to search the guild's crafts catalog, hands it orders and
-- answers to keep for Sidekick, and asks for the orders its character asked for or is asked to make:
--   f search     member → WHISPER: f,<text>,<item> (item 0: by text)
--   y found      officer → WHISPER: y,<text>,<item>,<total>, then per recipe (CRAFT_RESULTS at most)
--                cr,<recipe>,<profession>,<item>,<name>,<nameEn> and after it cc,<slug>,<name>,<skill> per crafter
--                (best first, CRAFT_CRAFTERS at most), then cp,<profession>,<name> per profession named
--   o order      member → WHISPER: o,<recipe>,<crafter slug>,<at>,<note>
--   m move       member → WHISPER: m,<order>,<accepted|done|declined|cancelled>,<at>
--   k kept       officer → WHISPER: k,<o|m>,<recipe|order>,<at>,<changed>
--   n refused    officer → WHISPER: n,<o|m>,<recipe|order>,<at>,<why>
--   j my orders  member → WHISPER: j
--   z orders     officer → WHISPER: z,<uploaded.orders>,<site data time>, then per order (CRAFT_ORDERS at most)
--                co,<order|0>,<recipe>,<profession>,<status>,<crafter slug>,<crafter name>,<for name>,<at>,<updated>,
--                <name>,<note> and after it ch,<name>,<status|new>,<at>,<changed> per record of the officer's about it
--                not on the site yet; then cp,<profession>,<name>

C.CRAFT_RESULTS = 15 -- recipes a search sends at most
C.CRAFT_CRAFTERS = 8 -- crafters of a recipe a search sends at most
C.CRAFT_ORDERS = 30 -- orders a reply sends at most

function C.CraftSearch(query, item)
	return C.Encode({ { "f", query or "", item or 0 } })
end

-- CraftOrder writes a member's order ({ Recipe, Crafter, At, Note }); the note goes last, being the longest.
function C.CraftOrder(o)
	return C.Encode({ { "o", o.Recipe, o.Crafter, o.At, o.Note or "" } })
end

-- CraftMove writes a member's answer to an order ({ Order, Status, At }).
function C.CraftMove(mv)
	return C.Encode({ { "m", mv.Order, mv.Status, mv.At } })
end

-- CraftAck and CraftRefuse answer an order (what "o", ref its recipe) or an answer (what "m", ref the order).
function C.CraftAck(what, ref, at, changed)
	return C.Encode({ { "k", what, ref, at, changed } })
end

function C.CraftRefuse(what, ref, at, why)
	return C.Encode({ { "n", what, ref, at, why } })
end

function C.CraftAsk()
	return "j"
end

local CRAFT_MOVES = { accepted = true, done = true, declined = true, cancelled = true }

-- ParseCraft reads a craft message of one record (f, o, m, k, n, j): { kind, … }, or nil when it is malformed.
function C.ParseCraft(records)
	local r = records[1] or {}
	local kind = r[1]
	if kind == "f" then
		local m = { kind = kind, text = C.Text(r[2]) or "", item = C.Number(r[3]) or 0 }
		if m.text == "" and m.item <= 0 then return nil end
		return m
	elseif kind == "o" then
		local m = { kind = kind, recipe = C.Number(r[2]), crafter = text(r[3]), at = C.Number(r[4]),
			note = C.Text(r[5]) or "" }
		if not m.recipe or not m.crafter or not m.at then return nil end
		return m
	elseif kind == "m" then
		local m = { kind = kind, order = C.Number(r[2]), status = r[3], at = C.Number(r[4]) }
		if not m.order or not CRAFT_MOVES[m.status] or not m.at then return nil end
		return m
	elseif kind == "k" or kind == "n" then
		local m = { kind = kind, what = r[2], ref = C.Number(r[3]), at = C.Number(r[4]) }
		if (m.what ~= "o" and m.what ~= "m") or not m.ref or not m.at then return nil end
		if kind == "k" then
			m.changed = C.Number(r[5])
			if not m.changed then return nil end
		else
			m.why = text(r[5]) or "bad"
		end
		return m
	elseif kind == "j" then
		return { kind = kind }
	end
	return nil
end

-- professionRecords are the cp records naming the professions of items (in their order), as professions (id → name)
-- has them.
local function professionRecords(items, professions)
	local recs, seen = {}, {}
	for _, it in ipairs(items) do
		local id = it.profession
		if type(id) == "number" and not seen[id] and professions and type(professions[id]) == "string" then
			seen[id] = true
			recs[#recs + 1] = { "cp", id, professions[id] }
		end
	end
	return recs
end

-- CraftFound writes a search's results for a member: query and item as asked, total how many recipes matched,
-- results the first of them ({ id, profession, item, name, nameEn, crafters = { { slug, name, skill } } }),
-- professions id → name.
function C.CraftFound(query, item, total, results, professions)
	local recs, sent = { { "y", query or "", item or 0, total or #results } }, {}
	for i, r in ipairs(results) do
		if i > C.CRAFT_RESULTS then break end
		sent[i] = r
		recs[#recs + 1] = { "cr", r.id, r.profession or 0, r.item or 0, r.name or "", r.nameEn or "" }
		for j, c in ipairs(list(r.crafters)) do
			if j > C.CRAFT_CRAFTERS then break end
			recs[#recs + 1] = { "cc", c.slug or "", c.name or "", c.skill or 0 }
		end
	end
	for _, rec in ipairs(professionRecords(sent, professions)) do recs[#recs + 1] = rec end
	return C.Encode(recs)
end

-- ParseCraftFound reads a search's results (records from Decode): { kind = "y", text, item, total, results,
-- professions }, or nil.
function C.ParseCraftFound(records)
	local head = records[1] or {}
	if head[1] ~= "y" then return nil end
	local out = { kind = "y", text = C.Text(head[2]) or "", item = C.Number(head[3]) or 0, total = C.Number(head[4]) or 0,
		results = {}, professions = {} }
	local cur
	for i = 2, #records do
		local r = records[i]
		if r[1] == "cr" then
			local id = C.Number(r[2])
			cur = nil
			if id and #out.results < C.CRAFT_RESULTS then
				cur = { id = id, profession = C.Number(r[3]) or 0, item = C.Number(r[4]) or 0, name = C.Text(r[5]) or "",
					nameEn = C.Text(r[6]) or "", crafters = {} }
				out.results[#out.results + 1] = cur
			end
		elseif r[1] == "cc" and cur then
			local slug = text(r[2])
			if slug and #cur.crafters < C.CRAFT_CRAFTERS then
				cur.crafters[#cur.crafters + 1] = { slug = slug, name = C.Text(r[3]) or "", skill = C.Number(r[4]) or 0 }
			end
		elseif r[1] == "cp" then
			local id = C.Number(r[2])
			if id then out.professions[id] = C.Text(r[3]) or "" end
		end
	end
	out.total = math.max(out.total, #out.results)
	return out
end

-- CraftOrders writes a member's orders (CraftCore.For's: { id (0: not on the site yet), recipe, name, profession,
-- crafter, crafterName, forName, note, status (the site's), at, updated, held = { { Name, Status ("new": the order
-- itself), At, Changed } } }), newest first, for the officer's last orders upload and site data of the given times.
function C.CraftOrders(orders, uploaded, generated, professions)
	local recs, sent = { { "z", uploaded or 0, generated or 0 } }, {}
	for i, o in ipairs(orders) do
		if i > C.CRAFT_ORDERS then break end
		sent[i] = o
		recs[#recs + 1] = { "co", o.id or 0, o.recipe or 0, o.profession or 0, o.status or "", o.crafter or "",
			o.crafterName or "", o.forName or "", o.at or 0, o.updated or 0, o.name or "", o.note or "" }
		for _, h in ipairs(list(o.held)) do
			recs[#recs + 1] = { "ch", h.Name or "", h.Status or "", h.At or 0, h.Changed or 0 }
		end
	end
	for _, rec in ipairs(professionRecords(sent, professions)) do recs[#recs + 1] = rec end
	return C.Encode(recs)
end

-- ParseCraftOrders reads a reply of orders (records from Decode): { kind = "z", uploaded, generated, orders,
-- professions }, or nil.
function C.ParseCraftOrders(records)
	local head = records[1] or {}
	if head[1] ~= "z" then return nil end
	local out = { kind = "z", uploaded = C.Number(head[2]) or 0, generated = C.Number(head[3]) or 0, orders = {},
		professions = {} }
	local cur
	for i = 2, #records do
		local r = records[i]
		if r[1] == "co" then
			local id, recipe = C.Number(r[2]), C.Number(r[3])
			cur = nil
			if id and id >= 0 and recipe and #out.orders < C.CRAFT_ORDERS then
				cur = { id = id, recipe = recipe, profession = C.Number(r[4]) or 0, status = text(r[5]) or "open",
					crafter = C.Text(r[6]) or "", crafterName = C.Text(r[7]) or "", forName = C.Text(r[8]) or "",
					at = C.Number(r[9]) or 0, updated = C.Number(r[10]) or 0, name = C.Text(r[11]) or "",
					note = C.Text(r[12]) or "", held = {} }
				out.orders[#out.orders + 1] = cur
			end
		elseif r[1] == "ch" and cur then
			local status = text(r[3])
			if status then
				cur.held[#cur.held + 1] = { Name = C.Text(r[2]) or "", Status = status, At = C.Number(r[4]) or 0,
					Changed = C.Number(r[5]) or 0 }
			end
		elseif r[1] == "cp" then
			local id = C.Number(r[2])
			if id then out.professions[id] = C.Text(r[3]) or "" end
		end
	end
	return out
end
