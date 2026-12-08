-- The addon's own messages between guild members' addons, without the game: how a message is written and read, cut
-- into frames the chat takes and put together again, and paced so the client neither throttles nor disconnects.
-- SignupGame.lua sends and receives them; what they carry (the raids, the signups) is SignupCore.lua's. The protocol
-- is described in docs/raid.md («Протокол»).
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
-- A ask        member → GUILD: which officers online have the site's raids?
-- Q request    member → WHISPER to one officer: Q,<id=hash:id=hash…> (the raids it already has)
-- R reply      officer → WHISPER: the coming raids and the member's own answer in them (Reply below)
-- S signup     member → WHISPER: S,<raid>,<yes|maybe|no>,<spec|->,<item:item…|->,<at> ("-": left as it is)
-- K ack        officer → WHISPER: K,<raid>,<at>,<changed>: kept, to reach the site after the officer's upload
-- N refusal    officer → WHISPER: N,<raid>,<at>,<why>

function C.Hello(generated, count)
	return C.Encode({ { "H", generated or 0, count or 0 } })
end

function C.Ask()
	return "A"
end

-- Request says which raids the member's addon has (id → hash): the officer's addon sends only the others whole.
function C.Request(have)
	local list = {}
	for id, hash in pairs(have or {}) do
		if type(id) == "number" and type(hash) == "string" and hash:match("^%x+$") then
			list[#list + 1] = id .. "=" .. hash
		end
	end
	table.sort(list)
	return "Q," .. table.concat(list, ":")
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

-- Parse reads a message other than a reply (records from Decode): { kind = "H"|"A"|"Q"|"S"|"K"|"N", … }, or nil when
-- it is malformed.
function C.Parse(records)
	local r = records[1] or {}
	local kind = r[1]
	if kind == "H" then
		return { kind = kind, generated = C.Number(r[2]) or 0, count = C.Number(r[3]) or 0 }
	elseif kind == "A" then
		return { kind = kind }
	elseif kind == "Q" then
		local have = {}
		for pair in (r[2] or ""):gmatch("[^:]+") do
			local id, hash = pair:match("^(%d+)=(%x+)$")
			if id then have[tonumber(id)] = hash end
		end
		return { kind = kind, have = have }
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

-- Reply writes the coming raids for one member (SignupCore.View: the raids with mine and held) as the officer's
-- reply; have (id → hash, from the request) names the raids the member's addon already has.
function C.Reply(raids, have, generated, uploaded)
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
		parts[#parts + 1] = C.Encode({ { "M", raid.id, m.status or "", m.spec or "", m.reserves or {} } })
		local p = raid.held
		if p then
			parts[#parts + 1] = C.Encode({ { "P", raid.id, p.Status, p.Spec or "-", p.Reserves or "-", p.At or 0,
				p.Changed or 0 } })
		end
	end
	return table.concat(parts, ";")
end

local SHARED = { "id", "hash", "title", "zoneName", "starts", "status", "sr", "locks", "hard", "loot", "items" }

-- ParseReply reads a reply (records from Decode): { kind = "R", generated, uploaded, raids, missing }. cache (id →
-- raid, what the member's addon kept, with .hash) gives the raids the reply only names; missing says one of them was
-- not there (the addon then asks again with nothing kept).
function C.ParseReply(records, cache)
	local head = records[1] or {}
	if head[1] ~= "R" then return nil end
	local out = { kind = "R", generated = C.Number(head[2]) or 0, uploaded = C.Number(head[3]) or 0, raids = {},
		missing = false }
	local byID, cur = {}, nil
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
			if raid then raid.mine = { status = text(r[3]), spec = text(r[4]), reserves = C.Numbers(r[5]) or {} } end
		elseif k == "P" then
			local raid = byID[C.Number(r[2]) or false]
			if raid then
				raid.held = { Status = text(r[3]), Spec = r[4] ~= "-" and text(r[4]) or nil,
					Reserves = r[5] ~= "-" and C.Numbers(r[5]) or nil, At = C.Number(r[6]) or 0,
					Changed = C.Number(r[7]) or 0 }
			end
		end
	end
	for _, raid in ipairs(out.raids) do
		raid.mine = raid.mine or { reserves = {} }
	end
	return out
end
