-- Chain Reaction game data, without the game: what players see in WoW Forever, kept as running totals for the
-- LibForever* libraries (LibForeverLoot, LibForeverFactions, LibForeverProfessions). GameDataGame.lua and
-- GameDataWindows.lua read the game; this file keeps the records in ChainReactionCompanionGameData by the rules of the
-- contract (CR Sidekick's docs/cr-gamedata.md): one bucket per build and locale (its realm is always REALM); the same
-- observation raises a counter instead of making a second record; values that can disagree are counted per value;
-- positions closer than 5 yards are one. CR Sidekick sends the buckets to cr.danpiel.net, whose export the libraries' data build reads
-- (docs/gamedata.md).
local _, addon = ...
local Core = {}
addon.GameDataCore = Core

Core.FORMAT = 1
-- AXES marks a bucket whose worldX is north and worldY west, as EG Link has them. Up to 1.21.0 the addon kept the two
-- the other way round and buckets had no mark: Root turns those once.
Core.AXES = 1
-- REALM is every bucket's realm: WoW Forever is one world. What its client gives in a realm's place is no realm: up to
-- 1.21.1 UnitFullName's second value, the character's surname, was taken for one, and each surname had its own bucket.
Core.REALM = "Forever"
Core.BUCKETS = 6 -- buckets kept; a seventh drops the one recorded into longest ago
Core.RECORDS = 20000 -- records a bucket holds at most, its datasets together; counters of existing ones still rise
Core.POSITIONS = 20 -- positions a record keeps; a further one adds to the nearest's count
Core.NEAR_YARDS = 5 -- positions closer than this are one
Core.NEAR_MAP = 0.005 -- the same on a map's 0–1 coordinates, where the game gives no yards
Core.OBSERVATIONS = 20 -- distinct observations of a quest's turn-ins; a further one drops the least seen
Core.PAY_WINDOW = 2 -- seconds within which a reputation change belongs to one kill or one turn-in

-- The datasets and the collections each holds, as EG Link's files have them (loot.json has sources and kills, and so
-- on); a collection maps a key to a record.
Core.DATASETS = { "loot", "creatures", "encounters", "npcs", "vendors", "trainers", "turn_ins", "recipes", "items" }
Core.COLLECTIONS = {
	loot = { "sources", "kills" }, creatures = { "creatures" }, encounters = { "encounters" },
	npcs = { "npcs", "objects", "hidden" }, vendors = { "vendors" }, trainers = { "trainers" }, turn_ins = { "quests" },
	recipes = { "recipes" }, items = { "items" },
}
Core.COLOURS = { optimal = true, medium = true, easy = true, trivial = true }

-- Helpers --------------------------------------------------------------------------------------------------------------

local function whole(v)
	return type(v) == "number" and v == math.floor(v) and v or nil
end
Core.Whole = whole

local function add(t, k, by)
	t[k] = (t[k] or 0) + (by or 1)
end
Core.Add = add

-- sub is t[k] as a table, made when missing.
local function sub(t, k)
	local s = t[k]
	if type(s) ~= "table" then
		s = {}
		t[k] = s
	end
	return s
end
Core.Sub = sub

local function round(v, places)
	local m = 10 ^ places
	return math.floor(v * m + 0.5) / m
end

-- Set is a set of keys (GUIDs) for one session, at most max of them: when full it starts again, so a long session
-- cannot grow it without bound (a GUID seen before the restart may then count again).
function Core.Set(max)
	local items, n = {}, 0
	local s = {}
	function s.Has(_, k)
		return k ~= nil and items[k] ~= nil
	end
	function s.Get(_, k)
		return k ~= nil and items[k] or nil
	end
	function s.Add(_, k, v)
		if k == nil then return end
		if items[k] == nil then
			if n >= max then
				items, n = {}, 0
			end
			n = n + 1
		end
		items[k] = v == nil and true or v
	end
	function s.Count()
		return n
	end
	return s
end

-- The client -----------------------------------------------------------------------------------------------------------

-- Forever says a client is WoW Forever's: its interface 16000–16999 (select(4, GetBuildInfo())) and its version
-- 1.<minor>.<patch> with a build number. Any other client records nothing (the contract's first gate).
function Core.Forever(version, build, interface)
	if not whole(interface) or interface < 16000 or interface > 16999 then return false end
	if type(version) ~= "string" or not version:match("^1%.%d+%.%d+$") then return false end
	if type(build) == "number" then build = whole(build) and string.format("%d", build) end
	return type(build) == "string" and build:match("^%d+$") ~= nil
end

-- Buckets ----------------------------------------------------------------------------------------------------------------

-- turn swaps worldX and worldY of every position kept under t.
local function turn(t)
	if t.worldX and t.worldY then t.worldX, t.worldY = t.worldY, t.worldX end
	for _, v in pairs(t) do
		if type(v) == "table" then turn(v) end
	end
end

-- Root is the SavedVariables global as the contract has it ({ format = 1, buckets = { ... } }), made or mended.
function Core.Root(saved)
	if type(saved) ~= "table" or saved.format ~= Core.FORMAT then saved = { format = Core.FORMAT } end
	local kept = {}
	for _, b in ipairs(type(saved.buckets) == "table" and saved.buckets or {}) do
		if type(b) == "table" and type(b.build) == "string" then
			if b.axes == nil then
				turn(b)
				b.axes = Core.AXES
			end
			kept[#kept + 1] = b
		end
	end
	saved.buckets = kept
	return saved
end

local function same(b, info)
	return b.build == info.build and b.locale == info.locale and b.realm == info.realm
end

-- FindBucket is the bucket of a client (info: build "<version>.<build>", locale, realm), nil when there is none.
function Core.FindBucket(root, info)
	for _, b in ipairs(type(root) == "table" and type(root.buckets) == "table" and root.buckets or {}) do
		if same(b, info) then return b end
	end
end

-- Bucket is the bucket of a client, info = { build, interface, locale, realm, region, portal, project }: a new build,
-- locale or realm starts a new one, so data never mixes across them. At most BUCKETS are kept: a new one drops the
-- one with the oldest last first.
function Core.Bucket(root, info, now)
	local b = Core.FindBucket(root, info)
	if not b then
		while #root.buckets >= Core.BUCKETS do
			local oldest = 1
			for i, x in ipairs(root.buckets) do
				if (x.last or 0) < (root.buckets[oldest].last or 0) then oldest = i end
			end
			table.remove(root.buckets, oldest)
		end
		b = { build = info.build, locale = info.locale, realm = info.realm, first = now, axes = Core.AXES }
		root.buckets[#root.buckets + 1] = b
	end
	b.interface, b.region, b.portal, b.project = info.interface, info.region, info.portal, info.project
	b.last = math.max(b.last or 0, now)
	return b
end

-- counts caches each bucket's record count (Count), worked out once and kept up as records are added.
local counts = setmetatable({}, { __mode = "k" })

-- Counts is how many records each dataset of a bucket holds (the keys of its collections), and their total.
function Core.Counts(bucket)
	local out, total = {}, 0
	for _, ds in ipairs(Core.DATASETS) do
		local n, d = 0, bucket[ds]
		if type(d) == "table" then
			for _, c in ipairs(Core.COLLECTIONS[ds]) do
				if type(d[c]) == "table" then
					for _ in pairs(d[c]) do n = n + 1 end
				end
			end
		end
		out[ds], total = n, total + n
	end
	return out, total
end

-- Count is how many records a bucket holds in all.
function Core.Count(bucket)
	local n = counts[bucket]
	if not n then
		n = select(2, Core.Counts(bucket))
		counts[bucket] = n
	end
	return n
end

-- Record is the record of key in a bucket's dataset and collection, made when missing unless the bucket is full (nil
-- then). A record is dated: first and last (unix seconds), as is the bucket's last. A list record (a quest's turn-ins)
-- has no dates of its own: its entries do.
function Core.Record(bucket, dataset, collection, key, now, list)
	if key == nil then return nil end
	local c = sub(sub(bucket, dataset), collection)
	local rec = c[key]
	if type(rec) ~= "table" then
		local n = Core.Count(bucket)
		if n >= Core.RECORDS then return nil end
		rec = {}
		c[key] = rec
		counts[bucket] = n + 1
	end
	if not list then
		rec.first = rec.first or now
		rec.last = math.max(rec.last or 0, now)
	end
	bucket.last = math.max(bucket.last or 0, now)
	return rec
end

-- Positions ------------------------------------------------------------------------------------------------------------
-- { instance, uiMap, mapX, mapY, worldX, worldY, n } as EG Link has them: mapX and mapY 0–1 on uiMap (4 decimals),
-- worldX (north) and worldY (west) yards on instance (1 decimal), each part left out when the game would not give it.

-- Position is p made fit to keep: rounded, parts out of range left out; nil when nothing is left.
function Core.Position(p)
	if type(p) ~= "table" then return nil end
	local out, any = {}, false
	if whole(p.instance) and p.instance >= 0 then out.instance, any = p.instance, true end
	if whole(p.uiMap) and p.uiMap > 0 then
		out.uiMap, any = p.uiMap, true
		local x, y = p.mapX, p.mapY
		if type(x) == "number" and type(y) == "number" and x >= 0 and x <= 1 and y >= 0 and y <= 1 then
			out.mapX, out.mapY = round(x, 4), round(y, 4)
		end
	end
	local x, y = p.worldX, p.worldY
	if out.instance and type(x) == "number" and type(y) == "number" and math.abs(x) < 1e6 and math.abs(y) < 1e6 then
		out.worldX, out.worldY = round(x, 1), round(y, 1)
	end
	return any and out or nil
end

-- gap is how far apart two positions are as a share of the distance that makes them two (under 1: one), nil when
-- they cannot be told apart by the same coordinates: yards on the same instance, else the same map's coordinates.
local function gap(a, b)
	if a.worldX and b.worldX and a.instance == b.instance then
		return math.sqrt((a.worldX - b.worldX) ^ 2 + (a.worldY - b.worldY) ^ 2) / Core.NEAR_YARDS
	end
	if a.mapX and b.mapX and a.uiMap == b.uiMap then
		return math.sqrt((a.mapX - b.mapX) ^ 2 + (a.mapY - b.mapY) ^ 2) / Core.NEAR_MAP
	end
	-- Neither has coordinates (an instance where the game gives none): the same place when the same instance and map.
	if not (a.worldX or b.worldX or a.mapX or b.mapX) and a.instance == b.instance and a.uiMap == b.uiMap then
		return 0
	end
end

-- fill gives a kept position the parts it lacks from a new one of the same place.
local function fill(q, p)
	if q.uiMap == nil and p.uiMap then q.uiMap, q.mapX, q.mapY = p.uiMap, p.mapX, p.mapY end
	if q.mapX == nil and p.mapX and q.uiMap == p.uiMap then q.mapX, q.mapY = p.mapX, p.mapY end
	if q.instance == nil and p.instance then q.instance, q.worldX, q.worldY = p.instance, p.worldX, p.worldY end
	if q.worldX == nil and p.worldX and q.instance == p.instance then q.worldX, q.worldY = p.worldX, p.worldY end
end

-- AddPosition adds a position to rec.positions: to the count n of the nearest closer than 5 yards (0.005 of the map), else
-- as a new one; with POSITIONS kept, to the nearest one's count whatever the distance (the most seen one's when none
-- can be compared).
function Core.AddPosition(rec, p)
	p = Core.Position(p)
	if not p then return end
	local list = sub(rec, "positions")
	local best, bestGap
	for _, q in ipairs(list) do
		local g = gap(q, p)
		if g and (not bestGap or g < bestGap) then best, bestGap = q, g end
	end
	if best and bestGap < 1 then
		best.n = (best.n or 1) + 1
		fill(best, p)
		return best
	end
	if #list < Core.POSITIONS then
		p.n = 1
		list[#list + 1] = p
		return p
	end
	if not best then
		for _, q in ipairs(list) do
			if not best or (q.n or 1) > (best.n or 1) then best = q end
		end
	end
	best.n = (best.n or 1) + 1
	return best
end

-- Keys -----------------------------------------------------------------------------------------------------------------

-- ParseGUID is a GUID's kind ("Creature", "Vehicle", "GameObject", "Item", "Player", ...) and, for a creature, vehicle
-- or game object, its ID (Creature-0-<server>-<instance>-<zone>-<id>-<spawn>).
function Core.ParseGUID(guid)
	if type(guid) ~= "string" then return nil end
	local kind = guid:match("^(%a+)%-")
	if kind == "Creature" or kind == "Vehicle" or kind == "GameObject" then
		local id = tonumber(guid:match("^%a+%-%d+%-%d+%-%d+%-%d+%-(%d+)%-%x+$") or "")
		if id and id > 0 then return kind, id end
		return nil
	end
	return kind
end

-- SourceKey is a loot source's or a corpse's key as EG Link keys them: "npc:<id>", "object:<id>", "fishing:<uiMap>" or
-- "item:<id>", then "|spell:<id>" (the spell that opened it), "|quest" (a creature tied to one of the character's
-- quests) and "|group" (in a group).
function Core.SourceKey(kind, id, opts)
	opts = opts or {}
	local key = kind .. ":" .. id
	if opts.spell then key = key .. "|spell:" .. opts.spell end
	if opts.quest then key = key .. "|quest" end
	if opts.group then key = key .. "|group" end
	return key
end

-- loot ---------------------------------------------------------------------------------------------------------------

-- Loot counts a loot window: w = { sources = { { key, items = { [itemId] = { drops, quantity } }, currencies = (the
-- same), coins = true when it had money } }, position }, one source per corpse, node or container in it. Each source
-- counts the window once (two corpses of one creature: twice), its items and currencies and the player's position.
function Core.Loot(bucket, w, now)
	for _, s in ipairs(w.sources or {}) do
		local rec = Core.Record(bucket, "loot", "sources", s.key, now)
		if rec then
			add(rec, "windows")
			for _, kind in ipairs({ "items", "currencies" }) do
				for id, it in pairs(s[kind] or {}) do
					local r = sub(sub(rec, kind), id)
					add(r, "drops", it.drops or 1)
					add(r, "quantity", it.quantity or 0)
				end
			end
			if s.coins then add(rec, "coins") end
			Core.AddPosition(rec, w.position)
		end
	end
end

-- Copper adds the money of a solo window with one source.
function Core.Copper(bucket, key, copper, now)
	local rec = whole(copper) and copper > 0 and Core.Record(bucket, "loot", "sources", key, now)
	if rec then add(rec, "copper", copper) end
end

-- Kill counts a death seen (kills[key].deaths, levels[level]); KillLoot what a second later told of its loot: "empty"
-- or "unknown".
function Core.Kill(bucket, key, level, now)
	local rec = Core.Record(bucket, "loot", "kills", key, now)
	if not rec then return end
	add(rec, "deaths")
	if whole(level) and level > 0 then add(sub(rec, "levels"), level) end
	return rec
end

function Core.KillLoot(bucket, key, what, now)
	local rec = (what == "empty" or what == "unknown") and Core.Record(bucket, "loot", "kills", key, now)
	if rec then add(rec, what) end
end

-- creatures ----------------------------------------------------------------------------------------------------------

-- Creature counts a creature's spawn seen (once a session a GUID): c = { name, level, classification, side, reaction }.
function Core.Creature(bucket, id, c, now)
	local rec = Core.Record(bucket, "creatures", "creatures", id, now)
	if not rec then return end
	if c.name then rec.name = c.name end
	add(rec, "seen")
	if whole(c.level) and c.level > 0 then add(sub(rec, "levels"), c.level) end
	if c.classification then add(sub(rec, "classifications"), c.classification) end
	if c.side and whole(c.reaction) then add(sub(sub(rec, "reactions"), c.side), c.reaction) end
	return rec
end

-- Look counts one of a creature's looks: the CreatureDisplayInfo ID of the model the game showed for it, which draws
-- its portrait (the bosses' icons on dLootTable's maps).
function Core.Look(bucket, id, display, now)
	if not whole(display) or display <= 0 then return end
	local rec = Core.Record(bucket, "creatures", "creatures", id, now)
	if rec then add(sub(rec, "displays"), display) end
	return rec
end

-- BossLook counts a look seen on an encounter's boss frames: it stands where the game keeps secret which creature the
-- boss is.
function Core.BossLook(bucket, id, display, now)
	if not whole(display) or display <= 0 then return end
	local rec = Core.Record(bucket, "encounters", "encounters", id, now)
	if rec then add(sub(rec, "displays"), display) end
	return rec
end

function Core.CreatureDeath(bucket, id, now)
	local rec = Core.Record(bucket, "creatures", "creatures", id, now)
	if rec then add(rec, "deaths") end
end

-- CreaturePosition adds where the player stood when the creature was looted, else when it died.
function Core.CreaturePosition(bucket, id, p, now)
	local rec = Core.Position(p) and Core.Record(bucket, "creatures", "creatures", id, now)
	if rec then Core.AddPosition(rec, p) end
end

-- CreatureRep counts a kill that paid reputation: rep[race][factionId][change] for each { factionId, change }.
function Core.CreatureRep(bucket, id, race, changes, now)
	if not race or type(changes) ~= "table" or #changes == 0 then return end
	local rec = Core.Record(bucket, "creatures", "creatures", id, now)
	if not rec then return end
	local byRace = sub(sub(rec, "rep"), race)
	for _, c in ipairs(changes) do add(sub(byRace, c.factionId), c.change) end
end

-- encounters ---------------------------------------------------------------------------------------------------------

-- Pull counts an encounter's pull (ENCOUNTER_START): e = { name, map, difficulty, position }.
function Core.Pull(bucket, id, e, now)
	local rec = Core.Record(bucket, "encounters", "encounters", id, now)
	if not rec then return end
	if e.name then rec.name = e.name end
	if whole(e.map) then rec.map = e.map end
	add(rec, "pulls")
	if whole(e.difficulty) then add(sub(rec, "difficulties"), e.difficulty) end
	Core.AddPosition(rec, e.position)
	return rec
end

-- Bosses adds the creature IDs of the fight's boss units to the encounter's list, without repeats.
function Core.Bosses(bucket, id, npcs, now)
	local rec = Core.Record(bucket, "encounters", "encounters", id, now)
	if not rec then return end
	local list = sub(rec, "bosses")
	for _, npc in ipairs(npcs) do
		local known = false
		for _, x in ipairs(list) do
			if x == npc then known = true end
		end
		if not known then list[#list + 1] = npc end
	end
end

-- EncounterEnd counts a kill (ENCOUNTER_END with success).
function Core.EncounterEnd(bucket, id, name, won, now)
	if not won then return end
	local rec = Core.Record(bucket, "encounters", "encounters", id, now)
	if not rec then return end
	if name then rec.name = rec.name or name end
	add(rec, "kills")
end

-- npcs -----------------------------------------------------------------------------------------------------------------

-- Npc is the record of an NPC (collection "npcs") or object ("objects") the player opened a window at, with its facts
-- n = { name, side } set; the counts come from NpcVisit, Interaction and NpcQuest, once a visit each.
function Core.Npc(bucket, collection, id, n, now)
	local rec = Core.Record(bucket, "npcs", collection, id, now)
	if not rec then return end
	if n.name then rec.name = n.name end
	if n.side == "Alliance" or n.side == "Horde" then rec.side = n.side end
	return rec
end

-- NpcVisit counts a visit: windows, the level seen, where the player stood.
function Core.NpcVisit(rec, level, position)
	add(rec, "windows")
	if whole(level) and level > 0 then add(sub(rec, "levels"), level) end
	Core.AddPosition(rec, position)
end

function Core.Interaction(rec, kind)
	add(sub(rec, "interactions"), kind)
end

-- NpcQuest counts a quest it offers (list "offers") or takes ("takes"): { title, level, seen }.
function Core.NpcQuest(rec, list, questId, title, level)
	local q = sub(sub(rec, list), questId)
	if title then q.title = title end
	if whole(level) and level > 0 then q.level = level end
	add(q, "seen")
end

-- Hidden counts a quest offered or taken inside an instance where the game hides who: hidden[questId][list][instance].
function Core.Hidden(bucket, questId, list, instance, now)
	local rec = whole(instance) and Core.Record(bucket, "npcs", "hidden", questId, now)
	if rec then add(sub(rec, list), instance) end
end

-- vendors --------------------------------------------------------------------------------------------------------------

-- Vendor counts a vendor's visit: v = { name, repairs, standing, position, entries = { { key, itemId or currencyId,
-- name, stack, limited, stock, costItems, price, usable } } }. The prices are counted per standing, usable per answer
-- ("true", "false"), each entry's seen once a visit; the rest are facts, the newest kept.
function Core.Vendor(bucket, id, v, now)
	local rec = Core.Record(bucket, "vendors", "vendors", id, now)
	if not rec then return end
	if v.name then rec.name = v.name end
	if v.repairs ~= nil then rec.repairs = v.repairs end
	add(rec, "visits")
	Core.AddPosition(rec, v.position)
	for _, e in ipairs(v.entries or {}) do
		local x = sub(sub(rec, "entries"), e.key)
		x.itemId, x.currencyId = e.itemId or x.itemId, e.currencyId or x.currencyId
		if e.name then x.name = e.name end
		if whole(e.stack) and e.stack > 0 then x.stack = e.stack end
		if e.limited == true then
			x.limited = true
			if whole(e.stock) then x.stockMax = math.max(x.stockMax or 0, e.stock) end
		elseif e.limited == false then
			x.limited, x.stockMax = nil, nil
		end
		if e.costItems then x.costItems = #e.costItems > 0 and e.costItems or nil end
		if whole(v.standing) and whole(e.price) and e.price >= 0 then add(sub(sub(x, "prices"), v.standing), e.price) end
		if e.usable ~= nil then add(sub(x, "usable"), tostring(e.usable)) end
		add(x, "seen")
	end
	return rec
end

-- trainers -------------------------------------------------------------------------------------------------------------

-- Trainer counts a trainer's list opened: t = { name, standing, position, services = { { spellId, name, rankText, icon,
-- level, skillName, skillRank, itemId, price } } }. A trainer shows level 0 for a spell the character knows, so a
-- level is kept only when not 0 (or while none is known).
function Core.Trainer(bucket, id, t, now)
	local rec = Core.Record(bucket, "trainers", "trainers", id, now)
	if not rec then return end
	if t.name then rec.name = t.name end
	add(rec, "seen")
	Core.AddPosition(rec, t.position)
	for _, s in ipairs(t.services or {}) do
		local x = sub(sub(rec, "services"), s.spellId)
		x.spellId = s.spellId
		for _, k in ipairs({ "name", "rankText", "icon", "skillName", "skillRank", "itemId" }) do
			if s[k] ~= nil then x[k] = s[k] end
		end
		if whole(s.level) and (s.level > 0 or x.level == nil) then x.level = s.level end
		if whole(t.standing) and whole(s.price) and s.price >= 0 then add(sub(sub(x, "prices"), t.standing), s.price) end
		add(x, "seen")
	end
	return rec
end

-- turn_ins ---------------------------------------------------------------------------------------------------------------

local function sameRep(a, b)
	if a == nil or b == nil then return a == b end
	if #a ~= #b then return false end
	for i = 1, #a do
		if a[i].factionId ~= b[i].factionId or a[i].change ~= b[i].change then return false end
	end
	return true
end

-- TurnIn counts a quest turned in: o = { level, race, faction, xp, money, rep = { { factionId, change } } }, rep nil
-- when the factions could not be read (then no repFrom either; read and unchanged, an observation has repFrom alone).
-- The same observation in every field raises its seen; another is added, at most OBSERVATIONS a quest (the least seen
-- goes).
function Core.TurnIn(bucket, questId, o, now)
	local list = Core.Record(bucket, "turn_ins", "quests", questId, now, true)
	if not list then return end
	local rep, from = o.rep, o.rep ~= nil and "comparison" or nil
	if type(rep) == "table" then
		table.sort(rep, function(a, b) return a.factionId < b.factionId end)
		if #rep == 0 then rep = nil end
	end
	for _, x in ipairs(list) do
		if x.level == o.level and x.race == o.race and x.faction == o.faction and x.xp == o.xp and x.money == o.money
			and x.repFrom == from and sameRep(x.rep, rep) then
			add(x, "seen")
			x.last = math.max(x.last or 0, now)
			return x
		end
	end
	while #list >= Core.OBSERVATIONS do
		local least = 1
		for i, x in ipairs(list) do
			local l = list[least]
			if (x.seen or 0) < (l.seen or 0) or ((x.seen or 0) == (l.seen or 0) and (x.last or 0) < (l.last or 0)) then
				least = i
			end
		end
		table.remove(list, least)
	end
	local x = { level = o.level, race = o.race, faction = o.faction, xp = o.xp, money = o.money, rep = rep,
		repFrom = from, seen = 1, first = now, last = now }
	list[#list + 1] = x
	return x
end

-- RepDiff is what the factions gained between two readings ({ [factionId] = standing }): { { factionId, change } } in
-- the order of the faction IDs. A faction missing from either reading tells nothing.
function Core.RepDiff(before, after)
	local out = {}
	if type(before) ~= "table" or type(after) ~= "table" then return out end
	for id, value in pairs(after) do
		local was = before[id]
		if type(was) == "number" and type(value) == "number" and value ~= was then
			out[#out + 1] = { factionId = id, change = value - was }
		end
	end
	table.sort(out, function(a, b) return a.factionId < b.factionId end)
	return out
end

-- Payer is the creature a reputation change at `at` (GetTime seconds) came from: the one kill (deaths = { { npc, at } })
-- within PAY_WINDOW seconds of it, when no other kill and no turn-in (turnIns = { at, ... }) paid in that time.
function Core.Payer(deaths, turnIns, at)
	for _, t in ipairs(turnIns or {}) do
		if math.abs(t - at) <= Core.PAY_WINDOW then return nil end
	end
	local found
	for _, d in ipairs(deaths or {}) do
		if math.abs(d.at - at) <= Core.PAY_WINDOW then
			if found then return nil end
			found = d.npc
		end
	end
	return found
end

-- recipes --------------------------------------------------------------------------------------------------------------

-- Signature is a recipe's reagents ({ { itemId, count } }) as "<itemId>x<count>,..." by item ID; nil without any.
function Core.Signature(reagents)
	local list = {}
	for _, r in ipairs(reagents or {}) do
		if whole(r.itemId) and whole(r.count) and r.count > 0 then list[#list + 1] = r end
	end
	if #list == 0 then return nil end
	table.sort(list, function(a, b) return a.itemId < b.itemId end)
	local parts = {}
	for i, r in ipairs(list) do parts[i] = r.itemId .. "x" .. r.count end
	return table.concat(parts, ",")
end

-- Recipe counts a recipe read in the profession window: r = { name, skillLine, item, made = { min, max }, reagents,
-- rank (the profession's skill then), colour, learned }. The reagents are counted per signature, the colour per rank
-- and colour, learned per answer; the rest are facts.
function Core.Recipe(bucket, id, r, now)
	local rec = Core.Record(bucket, "recipes", "recipes", id, now)
	if not rec then return end
	if r.name then rec.name = r.name end
	if whole(r.skillLine) then rec.skillLine = r.skillLine end
	if whole(r.item) and r.item > 0 then rec.item = r.item end
	if r.made and (whole(r.made.min) or whole(r.made.max)) then rec.made = { min = r.made.min, max = r.made.max } end
	local sig = Core.Signature(r.reagents)
	if sig then add(sub(rec, "reagentVariants"), sig) end
	if whole(r.rank) and r.rank > 0 and Core.COLOURS[r.colour] then add(sub(sub(rec, "difficulty"), r.rank), r.colour) end
	if r.learned ~= nil then add(sub(rec, "learned"), tostring(r.learned)) end
	add(rec, "seen")
	return rec
end

-- items ------------------------------------------------------------------------------------------------------------------

-- Item counts an item met (a loot window, a vendor, a trainer, a recipe); ItemFacts gives it what C_Item.GetItemInfo
-- says once the game has it cached.
function Core.Item(bucket, id, now)
	local rec = whole(id) and id > 0 and Core.Record(bucket, "items", "items", id, now)
	if rec then add(rec, "seen") end
	return rec or nil
end

local ITEM_FACTS = { "name", "quality", "itemLevel", "minLevel", "classId", "subclassId", "equipLoc", "sellPrice" }
function Core.ItemFacts(rec, info)
	for _, k in ipairs(ITEM_FACTS) do
		local v = info[k]
		if v ~= nil and v ~= "" then rec[k] = v end
	end
end
