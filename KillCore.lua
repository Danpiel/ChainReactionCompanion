-- Chain Reaction boss kills, without the game: the records an officer's addon keeps of the bosses killed in the
-- guild's raids, and the weekly lockout each kill belongs to. cr.danpiel.net learns from them which bosses of the
-- current lockout are dead already, so a later raid of the same week does not offer their loot for soft reserves.
-- KillGame.lua drives it from the game's events; CR Sidekick uploads the records (docs/loot.md; the contract is
-- Sidekick's docs/cr-loot-sync.md).
local _, addon = ...
local Core = {}
addon.KillCore = Core

Core.KEEP = 14 * 86400 -- a kill older than this is dropped: its lockout has reset long since
Core.LOCKOUT = 7 * 86400 -- the longest raid lockout: one that resets later than this after a kill is a later week's
Core.SLACK = 3600 -- seconds the reset may lie past LOCKOUT: the two clocks it is read from round apart

-- The records (ChainReactionCompanionDB.loot.Kills) ---------------------------------------------------------------
-- One record per boss and site raid: { Uid = "k:<raid>:<encounter>", Raid, Instance, Zone, Encounter, Name, At, By }.
-- Raid is the site's raid id, Instance the instance's map id (GetInstanceInfo's 8th value) and Zone its name,
-- Encounter and Name the boss as ENCOUNTER_END gives them, At when it died and By the officer whose addon saw it. Once
-- the game has told the lockout, the record also has Index and Count (the boss's place among the lockout's bosses and
-- how many there are), Resets (when the lockout resets, by this computer's clock) and Lockout (its number as the game's
-- raid info has it, a text: the raids of one week that share it are one lockout). Group is who was there when the
-- boss died (Core.Group), absent when the game told nobody: the site shows it beside the raid's sign-ups. CR Sidekick uploads the records
-- after a /reload or logout; a record that changes goes again, so the details are set once and never moved.

function Core.Records(db)
	if type(db.Kills) ~= "table" then db.Kills = {} end
	return db.Kills
end

function Core.Uid(raid, encounter)
	return "k:" .. raid .. ":" .. encounter
end

-- Find is the record of a Uid (and its place); nil without one.
function Core.Find(db, uid)
	for i, rec in ipairs(Core.Records(db)) do
		if type(rec) == "table" and rec.Uid == uid then return rec, i end
	end
end

-- Prune drops the kills older than KEEP and broken records.
function Core.Prune(db, now)
	local kept = {}
	for _, rec in ipairs(Core.Records(db)) do
		if type(rec) == "table" and type(rec.Uid) == "string" and type(rec.At) == "number"
			and rec.At >= now - Core.KEEP then
			kept[#kept + 1] = rec
		end
	end
	db.Kills = kept
end

-- Group is the text of those at a kill, one string so that the record stays flat: "Name Surname:CLASS;Name:CLASS", in
-- order. members = { { Name, Class } }, Name as the game shows it (with the surname when it tells one), Class the
-- game's class token or nil. nil for nobody.
function Core.Group(members)
	local out, seen = {}, {}
	for _, m in ipairs(members or {}) do
		local name = type(m.Name) == "string" and m.Name:gsub("[:;]", ""):match("^%s*(.-)%s*$") or ""
		if name ~= "" and not seen[name] then
			seen[name] = true
			out[#out + 1] = name .. ":" .. (type(m.Class) == "string" and m.Class:match("^%u+$") or "")
		end
	end
	table.sort(out)
	return out[1] and table.concat(out, ";") or nil
end

-- Record keeps a boss kill k = { Raid, Instance, Zone, Encounter, Name, At, By, Group }, old records dropped first. A boss
-- dies once in a raid, so a kill already kept (the same Uid: the event came again) stays as it was, its At and its
-- lockout's details too. Returns the record and whether it is new; nil without a raid or an encounter.
function Core.Record(db, k, now)
	Core.Prune(db, now)
	if type(k.Raid) ~= "number" or type(k.Encounter) ~= "number" then return nil end
	local uid = Core.Uid(k.Raid, k.Encounter)
	local old = Core.Find(db, uid)
	if old then return old, false end
	local rec = { Uid = uid, Raid = k.Raid, Instance = k.Instance, Zone = k.Zone or "", Encounter = k.Encounter,
		Name = k.Name or "", At = k.At or now, By = k.By or "", Group = k.Group }
	local recs = Core.Records(db)
	recs[#recs + 1] = rec
	return rec, true
end

-- Missing says the record still waits for its lockout: where the boss stands in it (Index), when it resets (Resets) or
-- its number (Lockout). me is the player's character: only the one that saw the kill (By) can tell the number, and
-- only until the lockout resets; without me it is not waited for.
function Core.Missing(rec, me, now)
	if type(rec) ~= "table" then return false end
	return rec.Index == nil or rec.Resets == nil
		or rec.Lockout == nil and me ~= nil and rec.By == me and now < rec.Resets
end

-- Waiting says some record still waits for its lockout.
function Core.Waiting(db, me, now)
	for _, rec in ipairs(Core.Records(db)) do
		if Core.Missing(rec, me, now) then return true end
	end
	return false
end

-- The lockouts ---------------------------------------------------------------------------------------------------------
-- The server tells the player's saved instances after RequestRaidInfo (UPDATE_INSTANCE_INFO). KillGame.lua reads them
-- into plain tables, any field of which may be nil on this client: { Name, ID (its number), Reset (seconds until it resets), Locked,
-- Raid (isRaid), Count (how many bosses), Instance (the map id), Bosses = { [j] = the j-th boss's name },
-- Killed = { [j] = true for a dead one } }.

-- lockoutOf is the saved raid instance a record's kill belongs to: by the map id when the client gives one, else by
-- the instance's name. An expired lockout (Locked false) or a dungeon (Raid false) is none.
local function lockoutOf(rec, saved)
	for _, s in ipairs(saved) do
		if type(s) == "table" and s.Locked ~= false and s.Raid ~= false then
			local same
			if type(s.Instance) == "number" then
				same = s.Instance == rec.Instance
			else
				same = s.Name ~= nil and s.Name == rec.Zone
			end
			if same then return s end
		end
	end
end

-- Fill gives the records still missing their lockout's details what the saved instances tell, old records dropped
-- first: Index and Count when the boss is among the lockout's bosses by name, and Resets (now plus the seconds left)
-- only while it is unset, so a later answer cannot move it by a second and send the record to the site again. A lockout
-- that resets more than LOCKOUT after the kill is a later week's (the details waited past a reset): it tells nothing.
-- Lockout is the number of me's own lockout, so only for a kill me saw, and only of the lockout that resets with the
-- kill's. Returns how many records changed.
function Core.Fill(db, saved, now, me)
	Core.Prune(db, now)
	local changed = 0
	if type(saved) ~= "table" then return changed end
	for _, rec in ipairs(Core.Records(db)) do
		local s = Core.Missing(rec, me, now) and lockoutOf(rec, saved)
		local resets = s and type(s.Reset) == "number" and s.Reset > 0 and now + s.Reset or nil
		if s and not (resets and resets > rec.At + Core.LOCKOUT + Core.SLACK) then
			local index, set, number = rec.Index, rec.Resets, rec.Lockout
			if rec.Index == nil and type(s.Count) == "number" and type(s.Bosses) == "table" then
				for j = 1, s.Count do
					if s.Bosses[j] ~= nil and s.Bosses[j] == rec.Name then
						rec.Index, rec.Count = j, s.Count
						break
					end
				end
			end
			if rec.Resets == nil and resets then rec.Resets = resets end
			if number == nil and me ~= nil and rec.By == me and resets and math.abs(resets - rec.Resets) <= Core.SLACK then
				rec.Lockout = s.ID
			end
			if rec.Index ~= index or rec.Resets ~= set or rec.Lockout ~= number then changed = changed + 1 end
		end
	end
	return changed
end

-- Dead tells which bosses of a site raid's loot list the player has killed already in the lockout that holds when the
-- raid starts, so that they loot nothing from them there: { [place in raid.loot] = true }, how many, and when that
-- lockout resets; nil when there is none. The game's lockouts tell (o.Saved, read at now), and beside them the kills
-- this player's addon recorded (o.Records by o.Me), for a client that does not say who is dead. o.Map is the raid's
-- instance map id (nil when unknown: the instance is then found by its name), o.MapOf(name) a saved instance's by its
-- name, o.Same(a, b) says two names are of one boss.
function Core.Dead(raid, o, now)
	local starts = type(raid.starts) == "number" and raid.starts or 0
	-- The week a lockout spans: from LOCKOUT before its reset to the reset.
	local function holds(resets)
		return type(resets) == "number" and resets > starts and resets - Core.LOCKOUT - Core.SLACK <= starts
	end
	local names, till = {}, nil
	for _, s in ipairs(o.Saved or {}) do
		local map = s.Instance or o.MapOf(s.Name)
		local here = s.Name ~= nil and s.Name == raid.zoneName or map ~= nil and map == o.Map
		local resets = type(s.Reset) == "number" and s.Reset > 0 and now + s.Reset or nil
		if here and s.Locked ~= false and s.Raid ~= false and holds(resets) then
			for j = 1, s.Count or 0 do
				if s.Killed and s.Killed[j] and s.Bosses[j] then
					names[#names + 1], till = s.Bosses[j], resets
				end
			end
		end
	end
	for _, rec in ipairs(o.Records or {}) do
		if type(rec) == "table" and rec.By == o.Me and o.Map ~= nil and rec.Instance == o.Map and holds(rec.Resets) then
			names[#names + 1], till = rec.Name, till or rec.Resets
		end
	end
	local dead, n = {}, 0
	for i, group in ipairs(type(raid.loot) == "table" and raid.loot or {}) do
		for _, name in ipairs(names) do
			if not dead[i] and o.Same(group.boss, name) then dead[i], n = true, n + 1 end
		end
	end
	if n > 0 then return dead, n, till end
end
