-- Chain Reaction boss kills in the game: the addon of the guild master or an officer records each boss killed in a
-- guild raid (ENCOUNTER_END) into ChainReactionCompanionDB.loot.Kills, then asks the server for the saved instances
-- (RequestRaidInfo), whose answer (UPDATE_INSTANCE_INFO) tells the lockout the kill belongs to. The rules are
-- KillCore.lua's; CR Sidekick uploads the records. There is no window: the site shows what they say. None of the
-- game calls below is verified on the WoW Forever client: each one is checked for existence and called under pcall,
-- and what a missing one would tell stays nil.
local _, addon = ...
local Core, LootCore = addon.KillCore, addon.LootCore
local Kill = {}
addon.Kill = Kill

-- The server may save the group to the raid only after it has answered the request made at the kill (the first boss
-- of a lockout, or a raid of one boss): it is asked again this many seconds later while a record still waits.
local ASK_AGAIN = 10

-- Game calls -------------------------------------------------------------------------------------------------------

local function pass(ok, ...)
	if ok then return ... end
end
-- safe calls a game function that may be missing or fail on this client: its results, or nil.
local function safe(fn, ...)
	if type(fn) == "function" then return pass(pcall(fn, ...)) end
end

local function secret(v)
	return type(issecretvalue) == "function" and issecretvalue(v) == true
end

local function now()
	return safe(time) or 0
end

local function str(v)
	return type(v) == "string" and not secret(v) and v ~= "" and v or nil
end

local function num(v)
	return type(v) == "number" and not secret(v) and v or nil
end

-- Data ---------------------------------------------------------------------------------------------------------------

-- DB is the loot data the kills live in, beside the awards (LootGame.lua's Loot.DB).
function Kill.DB()
	return addon.Loot.DB()
end

-- Ask asks the server for the saved instances; UPDATE_INSTANCE_INFO answers.
function Kill.Ask()
	safe(RequestRaidInfo)
end

-- Saved reads the saved instances the server last told (GetNumSavedInstances, GetSavedInstanceInfo,
-- GetSavedInstanceEncounterInfo) into KillCore's plain tables; empty when the client has none of them.
-- GetSavedInstanceInfo gives name, lockout id, seconds until the reset, difficulty, locked, extended, the id's high
-- part, isRaid, max players, difficulty name, bosses, bosses killed, extend disabled and the instance's map id; the
-- last is missing on some clients, and a map id of 0 is none.
function Kill.Saved()
	local out = {}
	for i = 1, num(safe(GetNumSavedInstances)) or 0 do
		local name, _, reset, _, locked, _, _, isRaid, _, _, count, _, _, instance = safe(GetSavedInstanceInfo, i)
		instance = num(instance)
		local s = { Name = str(name), Reset = num(reset), Locked = locked, Raid = isRaid, Count = num(count),
			Instance = instance and instance > 0 and instance or nil, Bosses = {} }
		for j = 1, s.Count or 0 do
			s.Bosses[j] = str((safe(GetSavedInstanceEncounterInfo, i, j)))
		end
		out[#out + 1] = s
	end
	return out
end

-- unitName is a unit's name with its surname: on Forever the second value of UnitFullName is the surname, not a realm.
local function unitName(unit)
	local name, surname = safe(UnitFullName, unit)
	name, surname = str(name), str(surname)
	if not name then name = str((safe(UnitName, unit))) end
	return name and (surname and name .. " " .. surname or name)
end

-- Here lists those of the group who are at the kill (KillCore.Group's members): the player, and each member online who
-- is near or in the player's zone by the raid's list. One in the group but offline, or still in a city, was not
-- there; where the client does not tell a member's zone, being online is enough.
function Kill.Here()
	local out = {}
	local function add(unit)
		local _, class = safe(UnitClass, unit)
		out[#out + 1] = { Name = unitName(unit), Class = str(class) }
	end
	local n = num(safe(GetNumGroupMembers)) or 0
	if safe(IsInRaid) ~= true then
		add("player")
		for i = 1, n - 1 do
			local unit = "party" .. i
			if safe(UnitIsConnected, unit) and safe(UnitIsVisible, unit) ~= false then add(unit) end
		end
		return out
	end
	local zones, mine = {}, nil
	for i = 1, n do
		local _, _, _, _, _, _, zone = safe(GetRaidRosterInfo, i)
		zones[i] = str(zone)
		if safe(UnitIsUnit, "raid" .. i, "player") then mine = zones[i] end
	end
	for i = 1, n do
		local unit = "raid" .. i
		if safe(UnitIsUnit, unit, "player") then
			add(unit)
		elseif safe(UnitIsConnected, unit)
			and (safe(UnitIsVisible, unit) or not mine or not zones[i] or zones[i] == mine) then
			add(unit)
		end
	end
	return out
end

-- Events -------------------------------------------------------------------------------------------------------------

-- OnEncounterEnd records a boss killed (success 1) in a raid instance, by the guild master's or an officer's addon
-- (Loot.IsOfficer, the gate of the loot window), for the site's raid the group is in now: the one LootCore.GuildRaid
-- finds for the loot window that opens by itself, with the raid picked by hand in the loot panel. A kill outside the
-- guild's raids, or seen by a lower rank's addon, is not recorded.
function Kill.OnEncounterEnd(encounter, name, _, _, success)
	if success ~= 1 and success ~= true then return end
	encounter, name = num(encounter), str(name)
	local Loot = addon.Loot
	if not encounter or not name or not Loot.IsOfficer() then return end
	local inInstance, kind = safe(IsInInstance)
	if not inInstance or kind ~= "raid" then return end
	local zone, _, _, _, _, _, _, instance = safe(GetInstanceInfo)
	local t = now()
	local raid = LootCore.GuildRaid(Loot.Sync(), Loot.DB().ActiveRaid, num(instance), t)
	if not raid then return end
	Core.Record(Kill.DB(), { Raid = raid.id, Instance = num(instance), Zone = str(zone) or "", Encounter = encounter,
		Name = name, At = t, By = str(safe(UnitName, "player")) or "", Group = Core.Group(Kill.Here()) }, t)
	Kill.Ask()
	if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
		safe(C_Timer.After, ASK_AGAIN, function()
			if Core.Waiting(Kill.DB()) then Kill.Ask() end
		end)
	end
end

-- OnInstanceInfo gives the records still waiting what the saved instances just told (KillCore.Fill), and drops the
-- old ones. The instances are read only while a record waits: the event comes often.
function Kill.OnInstanceInfo()
	local db, t = Kill.DB(), now()
	if Core.Waiting(db) then
		Core.Fill(db, Kill.Saved(), t)
	else
		Core.Prune(db, t)
	end
end

local frame = CreateFrame("Frame")
local handlers = {
	ENCOUNTER_END = Kill.OnEncounterEnd,
	UPDATE_INSTANCE_INFO = Kill.OnInstanceInfo,
	-- After a login or a /reload, kills whose lockout the server had not told yet (a logout or a crash right after the
	-- kill) are asked about once.
	PLAYER_LOGIN = function()
		if Core.Waiting(Kill.DB()) then Kill.Ask() end
	end,
}
for event in pairs(handlers) do pcall(frame.RegisterEvent, frame, event) end
frame:SetScript("OnEvent", function(_, event, ...) handlers[event](...) end)
