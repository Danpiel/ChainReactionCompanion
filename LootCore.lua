-- Chain Reaction loot: the guild's rules and the award log, without the game. The guild gives raid loot by
-- SR > MS+1 > OS: soft reserves first (several reservers roll among themselves), then main-spec rolls where every
-- main-spec win of an epic (or better) item adds +1 for the rest of the raid and the fewest +1 win (equal +1: the
-- higher roll), then off-spec rolls. Below epic an MS win adds no +1, and its MS roll is the higher roll alone.
-- LootGame.lua drives it from the game's events and LootPanel.lua shows it. The reserves come from cr.danpiel.net
-- through CR Sidekick (LootSync.lua); the awards go back the same way (docs/loot.md). Texts come from
-- Locale.lua in the client's language.
local _, addon = ...
local Core = {}
addon.LootCore = Core
local L = addon.L

Core.VERSION = 1
Core.KEEP = 60 * 86400 -- awards older than this are dropped from the log
Core.WAIT_KEEP = 2 * 86400 -- and an item never handed over is forgotten after this
Core.MS_RANGE, Core.OS_RANGE = 100, 99 -- /roll is main spec, /roll 99 off spec
Core.EPIC = 4 -- item quality: an MS win of an epic or better adds +1, of anything less none

-- CountsPlus says an MS win of an item of this quality adds +1: epic and better, and an item whose quality is not
-- known (nil or 0), as before the rule.
function Core.CountsPlus(quality)
	return type(quality) ~= "number" or quality <= 0 or quality >= Core.EPIC
end

-- Names --------------------------------------------------------------------------------------------------------

-- UTF-8 Cyrillic capitals to small letters: string.lower only knows ASCII.
local function lowerCyrillic(s)
	return (s:gsub("\208([\128-\175])", function(c)
		local b = c:byte()
		if b < 0x90 then return "\209" .. string.char(b + 0x10) end -- Ѐ-Џ
		if b < 0xA0 then return "\208" .. string.char(b + 0x20) end -- А-П
		return "\209" .. string.char(b - 0x20) -- Р-Я
	end))
end

-- Lower is s in small letters, Cyrillic too.
function Core.Lower(s)
	return lowerCyrillic(s:lower())
end

-- Fold is a character's name for comparing: the first name only (no "-Realm", no surname), in small letters.
function Core.Fold(name)
	if type(name) ~= "string" then return "" end
	name = name:match("^%s*([^%s%-]+)") or ""
	return lowerCyrillic(name:lower())
end

-- The site's data (ChainReactionLootSync, LootSync.lua) -----------------------------------------------------------------

-- Sync is the site's data when it is usable; nil otherwise.
function Core.Sync(data)
	if type(data) ~= "table" or data.version ~= 1 or type(data.raids) ~= "table" then return nil end
	return data
end

function Core.RaidByID(sync, id)
	if not sync or not id then return nil end
	for _, r in ipairs(sync.raids) do
		if r.id == id then return r end
	end
end

-- PickRaid is the raid the loot is for: the one chosen by hand, else the one of the instance the player is in
-- nearest in time (within a day), else the nearest starting within 12 hours of now.
function Core.PickRaid(sync, chosen, instance, now)
	if not sync then return nil end
	local r = Core.RaidByID(sync, chosen)
	if r then return r end
	local best, bestD
	for pass = 1, 2 do
		for _, raid in ipairs(sync.raids) do
			local d = math.abs((raid.starts or 0) - now)
			local fits = pass == 1 and instance and instance ~= 0 and raid.instance == instance and d <= 24 * 3600
				or pass == 2 and d <= 12 * 3600
			if fits and (not best or d < bestD) then best, bestD = raid, d end
		end
		if best then return best end
	end
end

-- GuildRaid is the site's raid the group is in now, for the loot window that opens by itself: in an instance (its
-- map id), the raid chosen by hand or else the nearest in time whose instance is this one and that starts within a
-- day of now; a raid whose instance the site does not know (0) counts if it starts within 12 hours. nil outside an
-- instance, or when the site has no such raid.
function Core.GuildRaid(sync, chosen, instance, now)
	if not sync or type(instance) ~= "number" or instance == 0 then return nil end
	local function distance(raid)
		local d = math.abs((raid.starts or 0) - now)
		if type(raid.instance) == "number" and raid.instance > 0 then
			if raid.instance == instance and d <= 24 * 3600 then return d end
		elseif d <= 12 * 3600 then
			return d
		end
	end
	local r = Core.RaidByID(sync, chosen)
	if r and distance(r) then return r end
	local best, bestD
	for _, raid in ipairs(sync.raids) do
		local d = distance(raid)
		if d and (not best or d < bestD) then best, bestD = raid, d end
	end
	return best
end

-- Reserves are the characters that soft-reserved an item in a raid: { {name =, slug =}, ... }, one per name.
function Core.Reserves(raid, item)
	local out, seen = {}, {}
	if not raid or type(raid.reserves) ~= "table" then return out end
	for _, r in ipairs(raid.reserves) do
		local key = Core.Fold(r.name)
		if r.item == item and key ~= "" and not seen[key] then
			seen[key] = true
			out[#out + 1] = { name = r.name, slug = r.slug or "" }
		end
	end
	return out
end

-- Hard is the note of an item officers took out of the rolls ("" without one); nil if it is not hard-reserved.
function Core.Hard(raid, item)
	if not raid or type(raid.hard) ~= "table" then return nil end
	for _, h in ipairs(raid.hard) do
		if h.item == item then return h.note or "" end
	end
end

function Core.ItemName(raid, item)
	local it = raid and type(raid.items) == "table" and raid.items[item]
	return type(it) == "table" and it.name or nil
end

-- ItemQuality is an item's quality as the site's data has it (3 rare, 4 epic); nil when it does not know.
function Core.ItemQuality(raid, item)
	local it = raid and type(raid.items) == "table" and raid.items[item]
	local q = type(it) == "table" and it.quality
	return type(q) == "number" and q > 0 and q or nil
end

-- SlugOf is a character's slug on the site, as the raid's data knows it; "" if it does not.
function Core.SlugOf(raid, name)
	local key = Core.Fold(name)
	for _, list in ipairs({ raid and raid.reserves or {}, raid and raid.awards or {} }) do
		for _, r in ipairs(list) do
			if Core.Fold(r.name) == key and r.slug and r.slug ~= "" then return r.slug end
		end
	end
	return ""
end

-- The award log (ChainReactionCompanionDB.loot) --------------------------------------------------------------

-- DB is the addon's loot data in the account's SavedVariables, made if missing. It lives outside `collections`:
-- Sidekick takes and clears that apart, while the awards go to cr.danpiel.net.
function Core.DB(saved)
	if type(saved.loot) ~= "table" then saved.loot = {} end
	local db = saved.loot
	db.Version = Core.VERSION
	if type(db.Awards) ~= "table" then db.Awards = {} end
	if type(db.Settings) ~= "table" then db.Settings = {} end
	if type(db.Counter) ~= "number" then db.Counter = 0 end
	if type(db.RaidEdits) ~= "table" then db.RaidEdits = {} end
	if type(db.Waiting) ~= "table" then db.Waiting = {} end
	return db
end

-- The rules an item is given by; de: given to be disenchanted.
local KINDS = { sr = true, ms = true, os = true, de = true }
Core.KINDS = KINDS

-- Record adds an award to the log: a = {Raid, Zone, Item, ItemName, Quality, Name, Slug, Kind, Roll, At, By}; prefix
-- makes the uid unique to the player (their GUID). Quality (the item's, nil when not known) decides the +1 of an MS
-- win; Sidekick does not upload it, the site knows the item's quality itself. Returns the record.
function Core.Record(db, a, prefix, now)
	assert(KINDS[a.Kind], "award kind")
	db.Counter = db.Counter + 1
	local rec = {
		Uid = string.format("%s-%d-%d", prefix or "?", now, db.Counter),
		Raid = a.Raid or 0, Zone = a.Zone or 0, Item = a.Item, ItemName = a.ItemName or "",
		Quality = type(a.Quality) == "number" and a.Quality > 0 and a.Quality or nil, Name = a.Name, Slug = a.Slug or "", Kind = a.Kind, Roll = a.Roll or 0,
		At = a.At or now, By = a.By or "", Changed = now,
	}
	db.Awards[#db.Awards + 1] = rec
	return rec
end

local function find(db, uid)
	for _, a in ipairs(db.Awards) do
		if a.Uid == uid then return a end
	end
end
Core.Find = find

-- Undo takes an award back: a recorded one is marked Deleted (Sidekick then removes it from the site too); one
-- from the site (site, its entry in the sync) gets a tombstone of its own. False if there is nothing to undo.
function Core.Undo(db, uid, site, raid, now)
	local a = find(db, uid)
	if a then
		if a.Deleted then return false end
		a.Deleted, a.Changed = true, now
		return true
	end
	if not site then return false end
	db.Awards[#db.Awards + 1] = {
		Uid = uid, Raid = raid and raid.id or 0, Zone = raid and raid.zone or 0, Item = site.item, ItemName = "",
		Name = site.name, Slug = site.slug or "", Kind = site.kind, Roll = 0, At = site.at or now, By = "",
		Changed = now, Deleted = true,
	}
	return true
end

-- Prune drops awards (and tombstones) last changed more than KEEP ago, and what waits to be handed over (Waiting,
-- LootGame.lua) since more than WAIT_KEEP.
function Core.Prune(db, now)
	local kept = {}
	for _, a in ipairs(db.Awards) do
		if type(a) == "table" and (a.Changed or a.At or 0) >= now - Core.KEEP then kept[#kept + 1] = a end
	end
	db.Awards = kept
	local waiting = {}
	for _, w in ipairs(db.Waiting or {}) do
		if type(w) == "table" and (w.At or 0) >= now - Core.WAIT_KEEP then waiting[#waiting + 1] = w end
	end
	db.Waiting = waiting
end

-- Raid edits made in the game (ChainReactionCompanionDB.loot.RaidEdits) ---------------------------------------
-- An officer changes a site raid in the window: closes or opens its reserves, finishes it, renames it, moves its
-- start, sets its SR count. The game cannot reach the site, so the change is a record in the SavedVariables, one per
-- raid: { Uid, Raid, Changed, By, and the fields changed: Status, Title, Starts, SR }. CR Sidekick uploads it after
-- the next /reload or logout and says so in LootSync.lua (uploaded.raids, the time of its last such upload). Until
-- then the addon shows the raid with the record over the site's data, so the window shows what was asked.

Core.EDIT_FIELDS = { "Status", "Title", "Starts", "SR" }
local EDIT_KEYS = { Status = "status", Title = "title", Starts = "starts", SR = "sr" }
Core.EDIT_KEEP = 7 * 86400 -- a record Sidekick never took is dropped after this long

-- Uploaded is when Sidekick last uploaded the raid edits (0: never, or a Sidekick that does not).
function Core.Uploaded(sync)
	local up = sync and type(sync.uploaded) == "table" and sync.uploaded.raids
	return type(up) == "number" and up or 0
end

-- Pending says the record has not reached the site yet.
function Core.Pending(rec, sync)
	return type(rec) == "table" and (rec.Changed or 0) > Core.Uploaded(sync)
end

-- EditOf is the raid's record that has not reached the site yet; nil without one.
function Core.EditOf(db, sync, raidID)
	for _, rec in ipairs(db.RaidEdits) do
		if rec.Raid == raidID and Core.Pending(rec, sync) then return rec end
	end
end

-- EditRaid records a change of a site raid: fields (Status, Title, Starts, SR) go into its record that has not
-- reached the site yet, or into a new one (uid prefix: the player's GUID); a field set back to the site's value
-- leaves the record. Returns the record, or nil when nothing is left to change.
function Core.EditRaid(db, sync, raid, fields, prefix, by, now)
	local rec = Core.EditOf(db, sync, raid.id)
	for i = #db.RaidEdits, 1, -1 do -- the raid's records that have reached the site are done with
		local r = db.RaidEdits[i]
		if r.Raid == raid.id and r ~= rec then table.remove(db.RaidEdits, i) end
	end
	if not rec then
		db.Counter = db.Counter + 1
		rec = { Uid = string.format("%s-%d-%d", prefix or "?", now, db.Counter), Raid = raid.id }
		db.RaidEdits[#db.RaidEdits + 1] = rec
	end
	for _, k in ipairs(Core.EDIT_FIELDS) do
		local v = fields[k]
		if v ~= nil then rec[k] = v ~= raid[EDIT_KEYS[k]] and v or nil end
	end
	rec.Changed, rec.By = now, by or ""
	for _, k in ipairs(Core.EDIT_FIELDS) do
		if rec[k] ~= nil then return rec end
	end
	for i, r in ipairs(db.RaidEdits) do
		if r == rec then table.remove(db.RaidEdits, i) break end
	end
	return nil
end

-- PruneEdits drops the records that have reached the site and those Sidekick never took within EDIT_KEEP.
function Core.PruneEdits(db, sync, now)
	local kept = {}
	for _, rec in ipairs(db.RaidEdits) do
		if type(rec) == "table" and Core.Pending(rec, sync) and (rec.Changed or 0) >= now - Core.EDIT_KEEP then
			kept[#kept + 1] = rec
		end
	end
	db.RaidEdits = kept
end

-- WithEdits is the site's data with the records not yet on the site laid over their raids (each such raid a copy,
-- with .edit set to its record); the data itself when there are none.
function Core.WithEdits(sync, db)
	if not sync or #db.RaidEdits == 0 then return sync end
	local raids, changed = {}, false
	for i, raid in ipairs(sync.raids) do
		local rec = Core.EditOf(db, sync, raid.id)
		if rec then
			local copy = {}
			for k, v in pairs(raid) do copy[k] = v end
			for _, k in ipairs(Core.EDIT_FIELDS) do
				if rec[k] ~= nil then copy[EDIT_KEYS[k]] = rec[k] end
			end
			copy.edit = rec
			raids[i], changed = copy, true
		else
			raids[i] = raid
		end
	end
	if not changed then return sync end
	local out = {}
	for k, v in pairs(sync) do out[k] = v end
	out.raids = raids
	return out
end

-- PendingCount is how many raids have changes that have not reached the site yet.
function Core.PendingCount(db, sync)
	local n = 0
	for _, rec in ipairs(db.RaidEdits) do
		if Core.Pending(rec, sync) then n = n + 1 end
	end
	return n
end

-- ParseWhen reads a start time typed in the window: "DD.MM HH:MM", "DD.MM.YYYY HH:MM" or "HH:MM" (the day of base),
-- in this computer's time, as date and time read it (os.date and os.time, or the game's date and time). A date
-- without a year that would be more than half a year past is next year's. nil when it makes no sense.
function Core.ParseWhen(s, base, dateFn, timeFn)
	if type(s) ~= "string" then return nil end
	s = s:gsub("^%s+", ""):gsub("%s+$", "")
	local d, m, y, hh, mm = s:match("^(%d%d?)%.(%d%d?)%.(%d%d%d%d)%s+(%d%d?)[:%.](%d%d)$")
	if not d then
		d, m, hh, mm = s:match("^(%d%d?)%.(%d%d?)%.?%s+(%d%d?)[:%.](%d%d)$")
	end
	local now = dateFn("*t", base)
	if not d then
		hh, mm = s:match("^(%d%d?):(%d%d)$") -- not "12.12": that is a day
		if not hh then return nil end
		d, m, y = now.day, now.month, now.year
	end
	d, m, hh, mm = tonumber(d), tonumber(m), tonumber(hh), tonumber(mm)
	if d < 1 or d > 31 or m < 1 or m > 12 or hh > 23 or mm > 59 then return nil end
	local t = timeFn({ year = tonumber(y) or now.year, month = m, day = d, hour = hh, min = mm, sec = 0 })
	if not t then return nil end
	local check = dateFn("*t", t)
	if check.day ~= d or check.month ~= m then return nil end -- 31.02
	if not y and t < base - 183 * 86400 then
		t = timeFn({ year = now.year + 1, month = m, day = d, hour = hh, min = mm, sec = 0 })
	end
	return t
end

-- SortedRaids is the site's raids by start time, soonest first.
function Core.SortedRaids(sync)
	local out = {}
	if not sync then return out end
	for i, r in ipairs(sync.raids) do out[i] = r end
	table.sort(out, function(a, b)
		if (a.starts or 0) ~= (b.starts or 0) then return (a.starts or 0) < (b.starts or 0) end
		return (a.id or 0) < (b.id or 0)
	end)
	return out
end

-- RaidAwards is the loot given out in a raid, oldest first: the log's (not undone) and the site's that the log
-- does not have. Without a raid: the log's awards of no raid from the last 12 hours. An award logged without a
-- raid that the site put in this one comes as the site has it. Each has the item's quality when the log or the
-- site's data knows it (quality, nil otherwise).
function Core.RaidAwards(db, raid, now)
	local out, local_ = {}, {}
	for _, a in ipairs(db.Awards) do
		if a.Deleted or a.Raid ~= 0 then local_[a.Uid] = true end
		local mine = raid and a.Raid == raid.id or not raid and a.Raid == 0 and (a.At or 0) >= now - 12 * 3600
		if mine and not a.Deleted then
			out[#out + 1] = { uid = a.Uid, item = a.Item, itemName = a.ItemName, name = a.Name, slug = a.Slug,
				kind = a.Kind, roll = a.Roll, at = a.At, mine = true, quality = a.Quality or Core.ItemQuality(raid, a.Item) }
		end
	end
	if raid and type(raid.awards) == "table" then
		for _, s in ipairs(raid.awards) do
			if not local_[s.uid] then
				out[#out + 1] = { uid = s.uid, item = s.item, itemName = Core.ItemName(raid, s.item), name = s.name,
					slug = s.slug, kind = s.kind, roll = 0, at = s.at, site = s, quality = Core.ItemQuality(raid, s.item) }
			end
		end
	end
	table.sort(out, function(x, y)
		if (x.at or 0) ~= (y.at or 0) then return (x.at or 0) < (y.at or 0) end
		return tostring(x.uid) < tostring(y.uid)
	end)
	return out
end

-- AddsPlus says an award adds +1: a main-spec win of an epic (CountsPlus). qualityOf(item) is asked for the item's
-- quality when the award does not carry it (the game's item cache); nil leaves it unknown.
function Core.AddsPlus(a, qualityOf)
	if a.kind ~= "ms" then return false end
	local q = a.quality
	if q == nil and qualityOf then q = qualityOf(a.item) end
	return Core.CountsPlus(q)
end

-- Plus counts each character's +1 in the awards (AddsPlus): folded name → count.
function Core.Plus(awards, qualityOf)
	local plus = {}
	for _, a in ipairs(awards) do
		if Core.AddsPlus(a, qualityOf) then
			local key = Core.Fold(a.name)
			plus[key] = (plus[key] or 0) + 1
		end
	end
	return plus
end

-- Rolls ------------------------------------------------------------------------------------------------------------

-- RollParser reads the game's roll lines by its RANDOM_ROLL_RESULT ("%s rolls %d (%d-%d)", positional "%1$s"
-- forms too): parse(line) → name, roll, low, high, or nil.
function Core.RollParser(format)
	local pattern, args, n, i = { "^" }, {}, 0, 1
	while i <= #format do
		local c = format:sub(i, i)
		if c == "%" then
			local pos, conv, stop = format:match("^%%(%d*)%$?([sd])()", i)
			if conv then
				n = n + 1
				args[n] = tonumber(pos) or n
				pattern[#pattern + 1] = conv == "s" and "(.+)" or "(%-?%d+)"
				i = stop
			else
				pattern[#pattern + 1] = "%%"
				i = i + (format:sub(i + 1, i + 1) == "%" and 2 or 1)
			end
		else
			pattern[#pattern + 1] = c:find("[%^%$%(%)%.%[%]%*%+%-%?]") and "%" .. c or c
			i = i + 1
		end
	end
	pattern[#pattern + 1] = "$"
	pattern = table.concat(pattern)
	return function(line)
		if type(line) ~= "string" then return nil end
		local caps = { line:match(pattern) }
		if #caps ~= n or n < 4 then return nil end
		local v = {}
		for k = 1, n do v[args[k]] = caps[k] end
		return v[1], tonumber(v[2]), tonumber(v[3]), tonumber(v[4])
	end
end

-- Plan is what to do with an item: present maps the folded names of those in the group to their names.
--   {mode = "hr", note}                  officers took it out of the rolls
--   {mode = "sr", winner}                one reserver in the group: theirs without a roll
--   {mode = "sr", eligible, absent}      several reservers roll among themselves
--   {mode = "open", absent}              main spec and off spec roll; absent: reservers not in the group
function Core.Plan(raid, item, present)
	local note = Core.Hard(raid, item)
	if note then return { mode = "hr", note = note } end
	local here, absent = {}, {}
	for _, r in ipairs(Core.Reserves(raid, item)) do
		local name = present[Core.Fold(r.name)]
		if name then here[#here + 1] = name else absent[#absent + 1] = r.name end
	end
	table.sort(here)
	if #here == 1 then return { mode = "sr", winner = here[1], absent = absent } end
	if #here > 1 then return { mode = "sr", eligible = here, absent = absent } end
	return { mode = "open", absent = absent }
end

local Session = {}
Session.__index = Session

-- NewSession starts the rolls for an item. o: item ({id, link, name}), mode ("sr", "open" or "reroll"), kind (for a
-- reroll: the tied rolls' kind), eligible (names who may roll; nil: anyone), plus (folded name → +1), ends (time the
-- rolls stop), free (the item is below epic: its MS win adds no +1 and the +1 do not count in the roll).
function Core.NewSession(o)
	local s = setmetatable({ item = o.item, mode = o.mode, kind = o.kind, plus = o.free and {} or o.plus or {},
		ends = o.ends, free = o.free and true or nil, rolls = {}, by = {}, ignored = {} }, Session)
	if o.eligible then
		s.eligible = {}
		for _, name in ipairs(o.eligible) do s.eligible[Core.Fold(name)] = name end
	end
	return s
end

-- Add takes a roll line's numbers: true and its kind, or false and why ("closed", "eligible", "again", "range").
function Session:Add(name, roll, low, high)
	if self.closed then return false, "closed" end
	local key = Core.Fold(name)
	if key == "" then return false, "eligible" end
	if self.eligible and not self.eligible[key] then
		self.ignored[#self.ignored + 1] = { name = name, roll = roll, why = "eligible" }
		return false, "eligible"
	end
	if self.by[key] then
		self.ignored[#self.ignored + 1] = { name = name, roll = roll, why = "again" }
		return false, "again"
	end
	local kind
	if low == 1 and high == Core.MS_RANGE then
		kind = self.mode == "sr" and "sr" or self.mode == "open" and "ms" or (self.kind ~= "os" and self.kind) or nil
	elseif low == 1 and high == Core.OS_RANGE then
		kind = (self.mode == "open" or self.mode == "reroll" and self.kind == "os") and "os" or nil
	end
	if not kind then
		self.ignored[#self.ignored + 1] = { name = name, roll = roll, why = "range" }
		return false, "range"
	end
	local r = { name = name, key = key, roll = roll, kind = kind, plus = self.plus[key] or 0 }
	self.by[key] = r
	self.rolls[#self.rolls + 1] = r
	return true, kind
end

-- Sorted is the rolls best first: main spec before off spec, fewer +1 before more (main spec), higher rolls first.
function Session:Sorted()
	local rank = { sr = 1, ms = 2, os = 3 }
	local list = {}
	for i, r in ipairs(self.rolls) do list[i] = r end
	table.sort(list, function(a, b)
		if rank[a.kind] ~= rank[b.kind] then return rank[a.kind] < rank[b.kind] end
		if a.kind == "ms" and a.plus ~= b.plus then return a.plus < b.plus end
		if a.roll ~= b.roll then return a.roll > b.roll end
		return a.name < b.name
	end)
	return list
end

-- Result is who wins: {kind, winners = {names}, roll, plus, tie, free}; winners is empty when nobody rolled.
function Session:Result()
	local list = self:Sorted()
	local top = list[1]
	if not top then return { winners = {}, tie = false, free = self.free } end
	local winners = {}
	for _, r in ipairs(list) do
		if r.kind == top.kind and r.roll == top.roll and (r.kind ~= "ms" or r.plus == top.plus) then
			winners[#winners + 1] = r.name
		end
	end
	return { kind = top.kind, winners = winners, roll = top.roll, plus = top.plus, tie = #winners > 1, free = self.free }
end

-- Reroll is the rolls again among those tied, of the tied kind.
function Session:Reroll(ends)
	local res = self:Result()
	return Core.NewSession({ item = self.item, mode = "reroll", kind = res.kind, eligible = res.winners,
		plus = self.plus, ends = ends, free = self.free })
end

-- Texts for the raid chat ------------------------------------------------------------------------------------------

local KIND_NAMES = { sr = "SR", ms = "MS", os = "OS", de = "DE" }
Core.KIND_NAMES = KIND_NAMES

local function list(names, max)
	max = max or 8
	local shown = {}
	for i = 1, math.min(#names, max) do shown[i] = names[i] end
	local s = table.concat(shown, ", ")
	if #names > max then s = s .. string.format(L.AND_MORE, #names - max) end
	return s
end
Core.List = list

-- PlusLine lists the +1 of those in the group who have any: "Тошка +1, Вася +2".
function Core.PlusLine(plus, present)
	local out = {}
	for key, name in pairs(present) do
		if (plus[key] or 0) > 0 then out[#out + 1] = { name = name, n = plus[key] } end
	end
	table.sort(out, function(a, b) if a.n ~= b.n then return a.n < b.n end return a.name < b.name end)
	for i, p in ipairs(out) do out[i] = p.name .. " +" .. p.n end
	return list(out, 10)
end

-- StartText announces an item's plan; seconds is how long the rolls last, free says the item is below epic (no +1).
function Core.StartText(link, plan, seconds, plusLine, free)
	local absent = #(plan.absent or {}) > 0 and string.format(L.SR_ABSENT, list(plan.absent)) or ""
	if plan.mode == "hr" then
		return string.format(L.START_HR, link, plan.note ~= "" and " (" .. plan.note .. ")" or "")
	elseif plan.mode == "sr" and plan.winner then
		return string.format(L.START_SR_WINNER, link, plan.winner)
	elseif plan.mode == "sr" then
		return string.format(L.START_SR_ROLL, link, list(plan.eligible), seconds)
	elseif plan.mode == "reroll" then
		return string.format(L.START_REROLL, link, KIND_NAMES[plan.kind], plan.roll, list(plan.eligible),
			plan.kind == "os" and "/roll 99" or "/roll", seconds)
	end
	local s = string.format(L.START_OPEN, link, seconds)
	if free then
		s = s .. " " .. L.START_FREE
	elseif plusLine and plusLine ~= "" then
		s = s .. " +1: " .. plusLine .. "."
	end
	return s .. absent
end

-- ResultText announces how the rolls ended; a tie is announced by the reroll it opens (StartText).
function Core.ResultText(link, res)
	if #res.winners == 0 then return string.format(L.RESULT_NONE, link) end
	local plus = res.kind == "ms" and not res.free and string.format(", +%d", res.plus) or ""
	return string.format(L.RESULT_WIN, link, res.winners[1], KIND_NAMES[res.kind], res.roll, plus)
end

-- AwardText announces an award: the MS one with the winner's +1 after it, or, for an item below epic (free), that
-- it adds none. No arrow: the chat's font for a Russian client has no "→", "·" or "…" (Style.Glyphs), they come out
-- as boxes.
function Core.AwardText(link, name, kind, plusAfter, free)
	if kind == "ms" and free then return string.format(L.AWARD_MS_FREE, link, name) end
	if kind == "ms" then return string.format(L.AWARD_MS, link, name, plusAfter) end
	return string.format("%s — %s (%s).", link, name, KIND_NAMES[kind] or kind)
end

-- The random of the whole group ------------------------------------------------------------------------------------
-- The master looter may give an item to someone of the group by chance, without anyone rolling: the group is
-- numbered in the raid chat and the master looter's own /roll 1-N (the server's) picks the number. It goes as OS:
-- nobody won it by main spec, so it adds no +1.

-- RandomText numbers the group for an item's random: "1:Вася, 2:Коля" after the item, every name (Loot.Split cuts a
-- long one at the spaces, between the numbers).
function Core.RandomText(link, names)
	local list = {}
	for i, name in ipairs(names) do list[i] = i .. ":" .. name end
	return string.format(L.RANDOM_START, link, #names, table.concat(list, ", "))
end

-- RandomWinner is the name a random's roll picks: the roll line's numbers must be a /roll 1-N over the N numbered
-- names; nil otherwise.
function Core.RandomWinner(names, roll, low, high)
	if type(names) ~= "table" or #names == 0 or low ~= 1 or high ~= #names or type(roll) ~= "number" then return nil end
	return names[roll]
end

-- A member's choice in a roll (their addon's buttons, RollGame.lua): ms, os, sr and reroll come with a /roll line,
-- which decides; pass comes alone. Choose keeps the first choice of each name; Passed lists those who passed and did
-- not roll.
function Session:Choose(name, choice)
	local key = Core.Fold(name)
	if key == "" or self.closed then return false end
	self.choices = self.choices or {}
	if self.choices[key] then return false end
	self.choices[key] = { name = name, choice = choice }
	return true
end

function Session:Passed()
	local out = {}
	for key, c in pairs(self.choices or {}) do
		if c.choice == "pass" and not self.by[key] then out[#out + 1] = c.name end
	end
	table.sort(out)
	return out
end

-- SortedNames are the names of a folded name → name map, sorted.
function Core.SortedNames(map)
	local out = {}
	for _, name in pairs(map or {}) do out[#out + 1] = name end
	table.sort(out)
	return out
end

-- The site's data from another officer ------------------------------------------------------------------------------
-- An officer's addon may take the site's raids from another officer's (SignupGame.lua, U): newer than its own
-- LootSync.lua, or without one. peer = { generated, raids, from, at }.

-- Merge is the site's data with peer's raids over own's: own when it is as new or newer; else own's other parts (its
-- uploads, features, events: they are this computer's Sidekick's) with peer's raids in place of own's of the same id
-- and own's others after them, .generated peer's and .peer telling where they came from.
function Core.Merge(own, peer)
	if type(peer) ~= "table" or type(peer.raids) ~= "table" then return own end
	if own and (own.generated or 0) >= (peer.generated or 0) then return own end
	local out = {}
	for k, v in pairs(own or {}) do out[k] = v end
	out.version = 1
	if type(out.uploaded) ~= "table" then out.uploaded = {} end
	if type(out.features) ~= "table" then out.features = { loot = true } end
	out.guild = out.guild or peer.guild
	out.generated = peer.generated or 0
	out.peer = { from = peer.from, at = peer.at, generated = peer.generated }
	local raids, ids = {}, {}
	for _, r in ipairs(peer.raids) do
		if type(r) == "table" and type(r.id) == "number" and not ids[r.id] then
			ids[r.id] = true
			raids[#raids + 1] = r
		end
	end
	for _, r in ipairs(own and own.raids or {}) do
		if not ids[r.id] then raids[#raids + 1] = r end
	end
	out.raids = raids
	return out
end

-- PeerRaids are the raids an officer's addon gives another's: those not done, and the done ones of the last two days
-- (their awards count the +1 of a raid still going on).
function Core.PeerRaids(sync, now)
	local out = {}
	for _, r in ipairs(sync and sync.raids or {}) do
		if r.status ~= "done" or (r.starts or 0) >= now - 2 * 86400 then out[#out + 1] = r end
	end
	return out
end
