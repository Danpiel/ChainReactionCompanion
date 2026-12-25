local ADDON_NAME, addon = ...
local L = addon.L

local ADVANCED_COMBAT_LOGGING_CVAR = "advancedCombatLogging"
local RETRY_DELAYS = { 3, 6, 10, 15, 20, 30 }
-- While logging belongs on and the game does not say it runs, the watcher tries again this often (seconds), for as
-- long as it takes.
local WATCH_SECONDS = 5
-- After this many seconds of failed tries in an instance, the prompt (CombatLogPrompt.lua) offers the button.
local PROMPT_AFTER = 10
-- Lighter looks: logging not known to run where it belongs on is tried again at once, without retries.
local LIGHT_EVENTS = { "ZONE_CHANGED", "ZONE_CHANGED_INDOORS", "PLAYER_REGEN_DISABLED", "ENCOUNTER_START" }

local frame = CreateFrame("Frame")
local transitionToken = 0
local stopping -- the transition that switches the addon's logging off, for its retries
local selfCall = false -- true around the addon's own LoggingCombat calls, so the hook tells them from the player's
local visit -- the instance the player is in (currentVisit)
local watcher -- the ticker that keeps trying while logging belongs on and is off
local listeners = {}
local apply -- defined below; the watcher calls it

-- Logging is the combat log switch for the rest of the addon: the window's button, the prompt, /clog, the minimap.
local Log = {}
addon.Logging = Log

local function settings()
	if addon.Options and type(ChainReactionCompanionDB) == "table" then
		return addon.Options.DB(ChainReactionCompanionDB)
	end
	-- Before the saved variables, or without Options.lua: the defaults, raids only.
	return { AutoLog = true, LogRaid = true }
end

local function shouldLogCombat()
	local inInstance, instanceType = IsInInstance()
	if addon.Options then return addon.Options.ShouldLog(settings(), inInstance, instanceType) end

	-- Without Options.lua: raids only, as by default.
	return inInstance and instanceType == "raid"
end

local function enableAdvancedCombatLogging()
	if GetCVar(ADVANCED_COMBAT_LOGGING_CVAR) ~= "1" then
		pcall(SetCVar, ADVANCED_COMBAT_LOGGING_CVAR, 1)
	end
end

-- known is whether logging runs as far as the switches tell: WoW Forever (1.60.1, checked 2026-12-06) answers
-- LoggingCombat() with nothing at all, logging or not, so the game's own /combatlog always switches it on and an
-- answer of nothing says nothing. Every switch with an argument sets known: the addon's own, and through the hook
-- anyone's (/combatlog, a macro, another addon). It is saved (LoggingOn) for a /reload, which keeps logging running;
-- a new login starts with logging off. Where the game does answer, the answer wins.
local known

local function remember(on)
	known = on and true or false
	if type(ChainReactionCompanionDB) == "table" then ChainReactionCompanionDB.LoggingOn = known or nil end
end

-- answer is what the game says about logging: true, false, or nil when it says nothing (or nothing the addon may
-- read, such as a secret value).
local function answer()
	local ok, on = pcall(LoggingCombat)
	if not ok or (issecretvalue and issecretvalue(on)) then return nil end
	if on == true or on == 1 then return true end
	if on == false then return false end
	return nil
end

local function setCombatLogging(enabled)
	selfCall = true
	pcall(LoggingCombat, enabled)
	selfCall = false
	remember(enabled)
end

local function isLogging()
	local on = answer()
	if on ~= nil then
		if on ~= known then remember(on) end
		return on
	end
	return known == true
end

-- The addon switches logging off only where it switched it on itself (the saved flag LoggingByAddon), so logging
-- started by hand in the open world, or in an instance kind the settings leave alone, stays on.
local function byAddon(value)
	if type(ChainReactionCompanionDB) ~= "table" then return nil end
	if value ~= nil then ChainReactionCompanionDB.LoggingByAddon = value or nil end
	return ChainReactionCompanionDB.LoggingByAddon
end

-- stoppedIn is the saved key of the instance where the player stopped logging by hand (LoggingStoppedIn), so that a
-- /reload there keeps it off; a key sets it, false clears it.
local function stoppedIn(value)
	if type(ChainReactionCompanionDB) ~= "table" then return nil end
	if value ~= nil then ChainReactionCompanionDB.LoggingStoppedIn = value or nil end
	return ChainReactionCompanionDB.LoggingStoppedIn
end

local function now()
	return GetTime and GetTime() or 0
end

local function say(text)
	if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage(text) end
end

-- instanceInfo is the key (the instance id, else the name) and the name of the instance the player is in.
local function instanceInfo()
	if not GetInstanceInfo then return "?", nil end
	local ok, name, _, _, _, _, _, _, id = pcall(GetInstanceInfo)
	if not ok then return "?", nil end
	if type(name) ~= "string" or name == "" then name = nil end
	local key = type(id) == "number" and id > 0 and ("#" .. id) or name or "?"
	return key, name
end

-- currentVisit follows the player in and out of instances. A visit lasts from entering an instance to leaving it and
-- holds what goes by visit: a stop by hand (stopped), the addon's tries (tried, failingSince), the one chat line
-- (announced) and the closed prompt (dismissed). Outside instances there is none.
local function currentVisit()
	if not IsInInstance() then
		visit = nil
		if stoppedIn() then stoppedIn(false) end
		return nil
	end
	local key, name = instanceInfo()
	if not visit or visit.key ~= key then
		local saved = stoppedIn()
		visit = { key = key, stopped = saved == key }
		if saved and saved ~= key then stoppedIn(false) end
	end
	visit.name = name or visit.name
	return visit
end

-- behind says logging belongs on here, is off, and the player did not stop it by hand in this instance.
local function behind()
	if not shouldLogCombat() or isLogging() then return false end
	return not (visit and visit.stopped)
end

-- unsure says logging belongs on here, the player did not stop it by hand, and the game does not tell whether it
-- runs. known is then only what the addon asked for: WoW Forever can drop every switch-on of a transition and its
-- retries (a raid's first two bosses went unlogged on 2026-12-23), so the switch-on is sent again for the whole
-- visit. Sent while logging runs it changes nothing.
local function unsure()
	if not shouldLogCombat() or answer() ~= nil then return false end
	return not (visit and visit.stopped)
end

-- watch keeps a ticker trying every WATCH_SECONDS while logging is behind or unsure and stops it once it is neither:
-- the game says logging runs, the player left, or stopped it by hand. The retries of a transition end after 30 s;
-- the watcher does not.
local function watch()
	if behind() or unsure() then
		if not watcher and C_Timer and C_Timer.NewTicker then
			watcher = C_Timer.NewTicker(WATCH_SECONDS, function() apply(false) end)
		end
	elseif watcher then
		watcher:Cancel()
		watcher = nil
	end
end

local function changed()
	for _, fn in ipairs(listeners) do fn() end
end

-- settle follows up every look and switch: the chat line, once a visit, when the addon's switch-on took; the
-- watcher; whatever follows the state (the minimap icon, the window's button, the prompt).
local function settle(v)
	if v and isLogging() then
		v.failingSince = nil
		if v.tried and not v.announced then
			v.announced = true
			say(string.format(L.LOG_AUTO_STARTED, v.name or "?"))
		end
	end
	watch()
	changed()
end

-- apply puts combat logging where it belongs now. again (a transition and its retries) sends the switch-on even
-- while logging runs, as the addon always did; the watcher and the lighter events act only on a difference, or where
-- the game does not say whether logging runs.
function apply(again)
	local v = currentVisit()
	if shouldLogCombat() then
		-- A stop by hand holds until the player leaves the instance.
		if not (v and v.stopped) then
			enableAdvancedCombatLogging()
			local on = isLogging()
			if not on then
				byAddon(true)
				if v then
					v.tried = true
					v.failingSince = v.failingSince or now()
				end
			end
			if again or not on or unsure() then setCombatLogging(true) end
		end
	elseif again and (byAddon() or stopping == transitionToken) then
		-- Only a transition and its retries switch the addon's logging off, each of them again: WoW Forever can ignore
		-- the change after a loading screen and does not tell whether it took, so the retries send it even after the
		-- flag went. The lighter events never switch logging off.
		stopping = transitionToken
		setCombatLogging(false)
		if not isLogging() then byAddon(false) end
	end
	settle(v)
end

local function applyCurrentState(token)
	if token ~= transitionToken then
		return
	end
	apply(true)
end

local function reconcileCombatLogging()
	transitionToken = transitionToken + 1
	local token = transitionToken

	applyCurrentState(token)

	-- WoW Forever can ignore logging changes briefly after a loading screen.
	-- Repeating the explicit desired state is safe and never toggles it backward.
	-- If the game does not say logging runs after the last one, the watcher goes on trying.
	for _, delay in ipairs(RETRY_DELAYS) do
		C_Timer.After(delay, function()
			applyCurrentState(token)
		end)
	end
end

-- The player's own switch: /combatlog (or a macro, or another addon) calls the game's LoggingCombat, and the hook
-- sees each call after it ran; the addon's own calls are told apart by selfCall, and LoggingCombat() without an
-- argument only asks. A stop inside an instance holds until the player leaves it. A start is the player's, so
-- leaving does not stop it.
local function onLoggingCombat(enabled)
	if selfCall or enabled == nil then return end
	remember(enabled)
	local v = currentVisit()
	byAddon(false)
	if v then
		v.stopped = not enabled
		if enabled then v.announced = true end
	end
	stoppedIn(v and not enabled and v.key or false)
	settle(v)
end
if type(hooksecurefunc) == "function" and type(LoggingCombat) == "function" then
	hooksecurefunc("LoggingCombat", onLoggingCombat)
end

Log.IsLogging = isLogging

-- Set switches logging on or off for the player: the window's button, the prompt, /clog start and stop, shift-click
-- on the minimap icon. It runs inside their click or command, so the game takes it even where it refused the
-- addon's own call. A start where logging belongs on counts as the addon's (leaving the instance stops it), anywhere
-- else as the player's; a stop holds in this instance, as one by hand does.
function Log.Set(on)
	local v = currentVisit()
	local was = isLogging()
	if on then
		enableAdvancedCombatLogging()
		setCombatLogging(true)
		local done = isLogging()
		if done and not was then byAddon(shouldLogCombat() == true) end
		if v then v.stopped, v.announced = false, true end
		stoppedIn(false)
		say(done and L.LOG_STARTED or L.LOG_REFUSED)
	else
		setCombatLogging(false)
		local done = not isLogging()
		if done then byAddon(false) end
		if v then v.stopped = true end
		stoppedIn(v and v.key or false)
		if not done then
			say(L.LOG_REFUSED)
		elseif v and shouldLogCombat() then
			say(string.format(L.LOG_HELD, v.name or "?"))
		else
			say(L.LOG_STOPPED)
		end
	end
	settle(v)
end

function Log.Toggle()
	Log.Set(not isLogging())
end

-- Stuck names the instance when the prompt is due: logging belongs on here, the addon has tried for PROMPT_AFTER
-- seconds and it is still off, and the player neither stopped it by hand nor closed the prompt in this visit.
function Log.Stuck()
	local v = currentVisit()
	if not v or v.dismissed or not v.failingSince or not behind() then return nil end
	if now() - v.failingSince < PROMPT_AFTER then return nil end
	return v.name or "?"
end

-- Dismiss closes the prompt for the rest of the visit.
function Log.Dismiss()
	if visit then visit.dismissed = true end
	changed()
end

-- StoppedHere names the instance when logging belongs on there but the player stopped it by hand: the addon leaves
-- it off until they leave.
function Log.StoppedHere()
	local v = currentVisit()
	if v and v.stopped and shouldLogCombat() then return v.name or "?" end
	return nil
end

-- OnChange calls fn after every look and switch.
function Log.OnChange(fn)
	listeners[#listeners + 1] = fn
end

-- Refresh looks again (the prompt's ticker, every second): the watcher starts if logging dropped by itself, and
-- whatever follows the state catches up with changes the addon did not make.
function Log.Refresh()
	currentVisit()
	watch()
	changed()
end

-- A loading screen or a new zone reconciles, with retries; moving between subzones, entering combat and a boss pull
-- look again cheaply, in case logging is off, or not known to run, where it belongs on.
local light = {}
for _, event in ipairs(LIGHT_EVENTS) do
	light[event] = true
	pcall(frame.RegisterEvent, frame, event)
end
frame:RegisterEvent("PLAYER_ENTERING_WORLD")
frame:RegisterEvent("ZONE_CHANGED_NEW_AREA")
frame:SetScript("OnEvent", function(_, event, isInitialLogin, isReloadingUi)
	-- The first PLAYER_ENTERING_WORLD of a login starts with logging off; one after a /reload with what was saved.
	if event == "PLAYER_ENTERING_WORLD" and type(ChainReactionCompanionDB) == "table" then
		if isInitialLogin then
			remember(false)
		elseif isReloadingUi then
			remember(ChainReactionCompanionDB.LoggingOn == true)
		end
	end
	if light[event] then apply(false) else reconcileCombatLogging() end
end)

addon.ShouldLogCombat = shouldLogCombat

-- The old folder -------------------------------------------------------------------------------------------------------

-- The addon was ChronicleCompanionForever before 1.9.0. Unpacked beside the new folder, the old one would run the addon
-- twice. The copy under the new name switches the old one off for the next
-- login and says in the chat to delete it and /reload. CR Sidekick moves the old folder away by itself.
local OLD_FOLDER = "ChronicleCompanionForever"

local function installed(name)
	local get = C_AddOns and C_AddOns.GetAddOnInfo or GetAddOnInfo
	if type(get) ~= "function" then return false end
	local ok, found, _, _, _, reason = pcall(get, name)
	return ok and found ~= nil and reason ~= "MISSING"
end

-- OldFolder switches the old folder off when it is installed beside this one; true when it is.
function addon.OldFolder()
	if ADDON_NAME == OLD_FOLDER or not installed(OLD_FOLDER) then return false end
	local disable = C_AddOns and C_AddOns.DisableAddOn or DisableAddOn
	if type(disable) == "function" then pcall(disable, OLD_FOLDER) end
	say(L.OLD_FOLDER)
	return true
end

local login = CreateFrame("Frame")
login:RegisterEvent("PLAYER_LOGIN")
login:SetScript("OnEvent", function()
	-- A few seconds after login, so the line is not lost among the other addons' greetings.
	if C_Timer then C_Timer.After(8, addon.OldFolder) else addon.OldFolder() end
end)
-- ReconcileLogging applies changed settings at once (the settings window calls it).
addon.ReconcileLogging = reconcileCombatLogging
