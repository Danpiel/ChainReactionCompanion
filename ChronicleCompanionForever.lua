local _, addon = ...

local ADVANCED_COMBAT_LOGGING_CVAR = "advancedCombatLogging"
local RETRY_DELAYS = { 3, 6, 10, 15, 20, 30 }

local frame = CreateFrame("Frame")
local transitionToken = 0

local function settings()
	if addon.Options and type(ChronicleCompanionForeverDB) == "table" then
		return addon.Options.DB(ChronicleCompanionForeverDB)
	end
	-- Before the saved variables, or without Options.lua: upstream's rule, every instance but battlegrounds.
	return { AutoLog = true, LogRaid = true, LogDungeon = true, LogOther = true }
end

local function shouldLogCombat()
	local inInstance, instanceType = IsInInstance()
	if addon.Options then return addon.Options.ShouldLog(settings(), inInstance, instanceType) end

	-- Battlegrounds report "pvp". Other instanced content, including arenas,
	-- dungeons, raids, and scenarios, should be logged.
	return inInstance and instanceType ~= "pvp"
end

local function enableAdvancedCombatLogging()
	if GetCVar(ADVANCED_COMBAT_LOGGING_CVAR) ~= "1" then
		pcall(SetCVar, ADVANCED_COMBAT_LOGGING_CVAR, 1)
	end
end

local function setCombatLogging(enabled)
	pcall(LoggingCombat, enabled)
end

local function isLogging()
	local ok, on = pcall(LoggingCombat)
	return ok and on == true
end

-- The addon switches logging off only where it switched it on itself (the saved flag LoggingByAddon), so logging
-- started by hand in the open world, or in an instance kind the settings leave alone, stays on.
local function byAddon(value)
	if type(ChronicleCompanionForeverDB) ~= "table" then return nil end
	if value ~= nil then ChronicleCompanionForeverDB.LoggingByAddon = value or nil end
	return ChronicleCompanionForeverDB.LoggingByAddon
end

local function applyCurrentState(token)
	if token ~= transitionToken then
		return
	end

	if shouldLogCombat() then
		enableAdvancedCombatLogging()
		if not isLogging() then byAddon(true) end
		setCombatLogging(true)
	elseif byAddon() then
		setCombatLogging(false)
		-- WoW Forever can ignore the change after a loading screen: the flag stays until logging is off, so the
		-- retries switch it off again.
		if not isLogging() then byAddon(false) end
	end
end

local function reconcileCombatLogging()
	transitionToken = transitionToken + 1
	local token = transitionToken

	applyCurrentState(token)

	-- WoW Forever can ignore logging changes briefly after a loading screen.
	-- Repeating the explicit desired state is safe and never toggles it backward.
	for _, delay in ipairs(RETRY_DELAYS) do
		C_Timer.After(delay, function()
			applyCurrentState(token)
		end)
	end
end

frame:RegisterEvent("PLAYER_ENTERING_WORLD")
frame:RegisterEvent("ZONE_CHANGED_NEW_AREA")
frame:SetScript("OnEvent", reconcileCombatLogging)

addon.ShouldLogCombat = shouldLogCombat
-- ReconcileLogging applies changed settings at once (the Settings tab calls it).
addon.ReconcileLogging = reconcileCombatLogging
