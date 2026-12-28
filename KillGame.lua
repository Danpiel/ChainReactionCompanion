-- Chain Reaction boss kills in the game: the addon of the guild master or an officer records each boss killed in a
-- guild raid (ENCOUNTER_END) into ChainReactionCompanionDB.loot.Kills, then asks the server for the saved instances
-- (RequestRaidInfo), whose answer (UPDATE_INSTANCE_INFO) tells the lockout the kill belongs to. The rules are
-- KillCore.lua's; CR Sidekick uploads the records, and a line in the chat says one was made. For every player it also
-- tells which bosses their character killed already in the lockout a raid falls in (Kill.Dead), for the reserves'
-- page. The game calls below are each checked for existence and called under pcall, and what a missing one would tell
-- stays nil.
local _, addon = ...
local Core, LootCore, L = addon.KillCore, addon.LootCore, addon.L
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

local function me()
	return str(safe(UnitName, "player"))
end

-- lockoutID is a lockout's number as text, from the two halves the game tells; nil for none.
local function lockoutID(low, high)
	low, high = num(low), num(high)
	if not low or low == 0 then return nil end
	return high and high ~= 0 and string.format("%.0f:%.0f", high, low) or string.format("%.0f", low)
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
		local name, id, reset, _, locked, _, high, isRaid, _, _, count, _, _, instance = safe(GetSavedInstanceInfo, i)
		instance = num(instance)
		local s = { Name = str(name), ID = lockoutID(id, high), Reset = num(reset), Locked = locked, Raid = isRaid, Count = num(count),
			Instance = instance and instance > 0 and instance or nil, Bosses = {}, Killed = {} }
		for j = 1, s.Count or 0 do
			local boss, _, killed = safe(GetSavedInstanceEncounterInfo, i, j)
			s.Bosses[j] = str(boss)
			s.Killed[j] = not secret(killed) and (killed == true or killed == 1) or nil
		end
		out[#out + 1] = s
	end
	return out
end

-- Dead tells which bosses of a site raid the player's character killed already in the lockout the raid falls in:
-- { [place in raid.loot] = true }, how many, and when it resets; nil without any (KillCore.Dead).
function Kill.Dead(raid)
	local Art = addon.Art
	return Core.Dead(raid, { Saved = Kill.Saved(), Records = Core.Records(Kill.DB()), Me = me(),
		Map = Art.Map(raid), MapOf = function(name) return Art.Map({ zoneName = name }) end, Same = Art.Same }, now())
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
	local _, new = Core.Record(Kill.DB(), { Raid = raid.id, Instance = num(instance), Zone = str(zone) or "", Encounter = encounter,
		Name = name, At = t, By = me() or "", Group = Core.Group(Kill.Here()) }, t)
	if new and DEFAULT_CHAT_FRAME then
		DEFAULT_CHAT_FRAME:AddMessage(L.LOOT_PREFIX .. string.format(L.KILL_RECORDED, name, raid.title or ""))
	end
	Kill.Ask()
	if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
		safe(C_Timer.After, ASK_AGAIN, function()
			if Core.Waiting(Kill.DB(), me(), now()) then Kill.Ask() end
		end)
	end
end

-- OnInstanceInfo gives the records still waiting what the saved instances just told (KillCore.Fill), and drops the
-- old ones. The instances are read only while a record waits or the window is open, which then shows the bosses that
-- have died since: the event comes often.
local shown
function Kill.OnInstanceInfo()
	local db, t = Kill.DB(), now()
	if Core.Waiting(db, me(), t) then
		Core.Fill(db, Kill.Saved(), t, me())
	else
		Core.Prune(db, t)
	end
	local Main = addon.Main
	if not (Main and Main.IsShown()) then return end
	local text = {}
	for _, s in ipairs(Kill.Saved()) do
		text[#text + 1] = (s.Name or "?") .. (s.Locked == false and "-" or "+")
		for j = 1, s.Count or 0 do text[#text + 1] = s.Killed[j] and "x" or "." end
	end
	text = table.concat(text)
	if text ~= shown then
		shown = text
		Main.Refresh()
	end
end

local frame = CreateFrame("Frame")
local handlers = {
	ENCOUNTER_END = Kill.OnEncounterEnd,
	UPDATE_INSTANCE_INFO = Kill.OnInstanceInfo,
	-- After a login or a /reload, kills whose lockout the server had not told yet (a logout or a crash right after the
	-- kill) are asked about once.
	PLAYER_LOGIN = function()
		if Core.Waiting(Kill.DB(), me(), now()) then Kill.Ask() end
	end,
}
for event in pairs(handlers) do pcall(frame.RegisterEvent, frame, event) end
frame:SetScript("OnEvent", function(_, event, ...) handlers[event](...) end)
