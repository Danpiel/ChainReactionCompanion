-- ChainReactionCompanion.lua against a mocked client: combat logging switches on in the instance kinds the
-- settings name (Options.lua) and off on leaving, but only where the addon switched it on itself. Where the switch
-- does not take, the watcher keeps trying and the prompt comes due; a stop by hand holds until the player leaves.
local state = {
	inInstance = false,
	instanceType = "none",
	instanceName = "Upper Blackrock Spire",
	instanceID = 229,
	logging = false,
	stuck = false, -- the client ignores logging changes (as after a loading screen)
	advanced = "0",
	clock = 0,
	loggingCalls = {},
	cvarCalls = {},
	timers = {},
	tickers = {},
	messages = {},
}

local frames = {}
function CreateFrame()
	local frame = { events = {} }
	function frame:RegisterEvent(event) self.events[event] = true end
	function frame:SetScript(script, callback) self[script] = callback end
	frames[#frames + 1] = frame
	return frame
end

function IsInInstance()
	return state.inInstance, state.instanceType
end

function GetCVar()
	return state.advanced
end

function SetCVar(name, value)
	state.advanced = tostring(value)
	table.insert(state.cvarCalls, { name, value })
end

-- LoggingCombat() asks; LoggingCombat(on) switches.
function LoggingCombat(...)
	if select("#", ...) == 0 then return state.logging end
	local enabled = ...
	table.insert(state.loggingCalls, enabled)
	if not state.stuck then state.logging = enabled end
	return state.logging
end

local rawLoggingCombat = LoggingCombat

-- The client runs a hook after the function, with the same arguments.
function hooksecurefunc(name, hook)
	local original = _G[name]
	_G[name] = function(...)
		local result = original(...)
		hook(...)
		return result
	end
end

function GetInstanceInfo()
	return state.instanceName, state.instanceType, 0, "", 10, 0, false, state.instanceID
end

function GetTime()
	return state.clock
end

DEFAULT_CHAT_FRAME = { AddMessage = function(_, message) table.insert(state.messages, message) end }

C_Timer = {}
function C_Timer.After(delay, callback)
	table.insert(state.timers, { delay = delay, callback = callback })
end
function C_Timer.NewTicker(seconds, callback)
	local ticker = { seconds = seconds, callback = callback }
	function ticker:Cancel() self.cancelled = true end
	table.insert(state.tickers, ticker)
	return ticker
end

local function load(withOptions)
	frames = {}
	LoggingCombat = rawLoggingCombat -- one addon's hook at a time
	local addon = {}
	assert(loadfile("Locale.lua"))("ChainReactionCompanion", addon)
	if withOptions then assert(loadfile("Options.lua"))("ChainReactionCompanion", addon) end
	assert(loadfile("ChainReactionCompanion.lua"))("ChainReactionCompanion", addon)
	-- The logging's frame; the file has another one, for the old folder at login.
	for _, f in ipairs(frames) do
		if f.events.PLAYER_ENTERING_WORLD then return addon, f end
	end
end

local function resetCalls()
	state.loggingCalls = {}
	state.cvarCalls = {}
	state.timers = {}
end

ChainReactionCompanionDB = {}
local addon, frame = load(true)
local function enter(inInstance, kind)
	resetCalls()
	state.inInstance, state.instanceType = inInstance, kind
	frame.OnEvent(frame, "PLAYER_ENTERING_WORLD")
end

assert(frame.events.PLAYER_ENTERING_WORLD)
assert(frame.events.ZONE_CHANGED_NEW_AREA)
assert(type(addon.ReconcileLogging) == "function")

-- A dungeon logs only once switched on in the settings: raids alone by default.
enter(true, "party")
assert(state.logging == false and #state.loggingCalls == 0, "dungeons are off by default")
enter(false, "none")
addon.Options.Get().LogDungeon = true

-- A dungeon: on, advanced logging on, six retries; the addon remembers it switched logging on.
enter(true, "party")
assert(state.logging == true)
assert(state.advanced == "1")
assert(#state.loggingCalls == 1 and state.loggingCalls[1] == true)
assert(#state.timers == 6, "each transition should schedule six retries")
assert(ChainReactionCompanionDB.LoggingByAddon == true)

-- A battleground after it: the addon's logging goes off.
enter(true, "pvp")
assert(state.logging == false, "battlegrounds should not be logged")
assert(state.advanced == "1", "advanced logging may remain enabled")
assert(#state.loggingCalls == 1 and state.loggingCalls[1] == false)
assert(ChainReactionCompanionDB.LoggingByAddon == nil)

-- Arenas and scenarios count as "other" instances: off by default, logged once switched on.
enter(true, "arena")
assert(state.logging == false, "other instances are off by default")
addon.Options.Get().LogOther = true
enter(true, "arena")
assert(state.logging == true, "arenas are non-battleground instances")
enter(true, "scenario")
assert(state.logging == true)

enter(false, "none")
assert(state.logging == false, "leaving an instance should stop the addon's logging")

-- Logging started by hand in the open world stays on: the addon did not switch it on.
state.logging = true
enter(false, "none")
assert(state.logging == true and #state.loggingCalls == 0, "manual logging must be left alone")
enter(true, "pvp")
assert(state.logging == true and #state.loggingCalls == 0)
-- Entering a dungeon with it on: the addon keeps it on but does not claim it, so leaving does not stop it.
enter(true, "party")
assert(state.logging == true and ChainReactionCompanionDB.LoggingByAddon == nil)
enter(false, "none")
assert(state.logging == true)
state.logging = false

-- The settings: dungeons off, raids on; automatic logging off altogether.
local s = addon.Options.Get()
s.LogDungeon = false
enter(true, "party")
assert(state.logging == false and #state.loggingCalls == 0, "dungeons switched off in the settings")
enter(true, "raid")
assert(state.logging == true)
s.AutoLog = false
enter(true, "raid")
assert(state.logging == false, "the addon's own logging goes off when automatic logging is switched off")
enter(true, "raid")
assert(state.logging == false and #state.loggingCalls == 0)
assert(addon.ShouldLogCombat() == false)
s.AutoLog, s.LogDungeon = true, true

-- The client ignores the switch-off: the flag stays, and a retry switches it off.
enter(true, "raid")
state.stuck = true
enter(false, "none")
assert(state.logging == true and ChainReactionCompanionDB.LoggingByAddon == true)
state.stuck = false
state.timers[1].callback()
assert(state.logging == false and ChainReactionCompanionDB.LoggingByAddon == nil)

state.inInstance = true
state.instanceType = "raid"
assert(addon.ShouldLogCombat() == true)
state.instanceType = "pvp"
assert(addon.ShouldLogCombat() == false)

-- Retries of a zone left behind do nothing.
enter(true, "party")
local staleRetry = state.timers[1].callback
enter(false, "none")
local callsAfterLeaving = #state.loggingCalls
staleRetry()
assert(#state.loggingCalls == callsAfterLeaving, "retries from an old zone must be ignored")
state.timers[1].callback()
assert(state.logging == false, "current retries should preserve the stopped state")

local L, Log = addon.L, addon.Logging
local function fire(event) frame.OnEvent(frame, event) end
-- watcher is the ticker that keeps trying, if one runs.
local function watcher()
	local live
	for _, t in ipairs(state.tickers) do
		if not t.cancelled then
			assert(live == nil, "one watcher at a time")
			live = t
		end
	end
	return live
end
local LIGHT = { "ZONE_CHANGED", "ZONE_CHANGED_INDOORS", "PLAYER_REGEN_DISABLED", "ENCOUNTER_START" }
for _, event in ipairs(LIGHT) do assert(frame.events[event], event) end
assert(watcher() == nil)

-- Upper Blackrock Spire: the client ignores the switch-on for longer than the retries last. The watcher keeps trying
-- every five seconds while logging belongs on and is off; after ten seconds the prompt is due.
state.stuck = true
state.clock = 100
state.messages = {}
enter(true, "raid")
assert(state.logging == false and #state.loggingCalls == 1)
local w = watcher()
assert(w and w.seconds == 5, "a switch-on that did not take starts the watcher")
for _, t in ipairs(state.timers) do t.callback() end
assert(state.logging == false and #state.loggingCalls == 7 and watcher() == w, "the watcher outlives the retries")
assert(Log.Stuck() == nil, "no prompt at once")
state.clock = 109
assert(Log.Stuck() == nil)
state.clock = 110
assert(Log.Stuck() == "Upper Blackrock Spire", "the prompt is due after ten seconds of tries")
-- Entering combat, a boss pull or another subzone try again at once.
for i, event in ipairs(LIGHT) do
	fire(event)
	assert(#state.loggingCalls == 7 + i and state.loggingCalls[7 + i] == true, event)
end
w.callback()
assert(#state.loggingCalls == 12 and state.logging == false and watcher() == w)
-- The client takes it: the next tick switches logging on, the watcher stops, one chat line names the instance.
state.stuck = false
w.callback()
assert(state.logging == true and w.cancelled and watcher() == nil)
assert(ChainReactionCompanionDB.LoggingByAddon == true and Log.Stuck() == nil)
assert(#state.messages == 1 and state.messages[1] == string.format(L.LOG_AUTO_STARTED, "Upper Blackrock Spire"))
-- Running logging is left alone by the lighter events and the watcher stays off.
local calls = #state.loggingCalls
for _, event in ipairs(LIGHT) do fire(event) end
Log.Refresh()
assert(#state.loggingCalls == calls and watcher() == nil)
-- A drop the addon did not make is caught by the next look; still one line in this visit.
state.logging = false
Log.Refresh()
w = watcher()
assert(w)
w.callback()
assert(state.logging == true and w.cancelled and #state.messages == 1, "one chat line per visit")

-- /combatlog inside the instance: the hook sees the game's LoggingCombat(false), and the addon leaves logging off
-- here (the events, the retries, the watcher, the prompt) until the player leaves the instance.
LoggingCombat()
assert(state.logging == true and ChainReactionCompanionDB.LoggingByAddon == true, "asking switches nothing")
LoggingCombat(false)
assert(state.logging == false and ChainReactionCompanionDB.LoggingByAddon == nil)
assert(ChainReactionCompanionDB.LoggingStoppedIn == "#229" and Log.StoppedHere() == "Upper Blackrock Spire")
calls = #state.loggingCalls
for _, event in ipairs(LIGHT) do fire(event) end
fire("PLAYER_ENTERING_WORLD")
fire("ZONE_CHANGED_NEW_AREA")
for _, t in ipairs(state.timers) do t.callback() end
state.clock = 500
Log.Refresh()
assert(#state.loggingCalls == calls and state.logging == false, "a stop by hand holds in the instance")
assert(watcher() == nil and Log.Stuck() == nil)
-- A /reload there keeps it.
addon, frame = load(true)
Log = addon.Logging
enter(true, "raid")
assert(state.logging == false and #state.loggingCalls == 0 and Log.StoppedHere() == "Upper Blackrock Spire")
-- /combatlog again: on by hand is the player's, so leaving the instance does not stop it.
LoggingCombat(true)
assert(state.logging == true and ChainReactionCompanionDB.LoggingByAddon == nil)
assert(ChainReactionCompanionDB.LoggingStoppedIn == nil and Log.StoppedHere() == nil)
enter(false, "none")
assert(state.logging == true and #state.loggingCalls == 0, "logging started by hand stays on")
state.logging = false
-- Leaving ends the visit: back in, logging starts again.
enter(true, "raid")
LoggingCombat(false)
enter(false, "none")
assert(ChainReactionCompanionDB.LoggingStoppedIn == nil)
enter(true, "raid")
assert(state.logging == true and Log.StoppedHere() == nil, "a new visit logs again")
-- A stop in one instance does not carry into the next one.
LoggingCombat(false)
state.instanceName, state.instanceID = "Stratholme", 329
enter(true, "party")
assert(state.logging == true and Log.StoppedHere() == nil and ChainReactionCompanionDB.LoggingStoppedIn == nil)

-- The window's button, the prompt and /clog (Log.Set, in the player's click): a stop holds like one by hand; a start
-- where logging belongs on is the addon's, so leaving stops it, and in the open world the player's.
state.messages = {}
Log.Set(false)
assert(state.logging == false and Log.StoppedHere() == "Stratholme")
assert(state.messages[1] == string.format(L.LOG_HELD, "Stratholme"))
fire("PLAYER_REGEN_DISABLED")
assert(state.logging == false and watcher() == nil)
Log.Toggle()
assert(state.logging == true and ChainReactionCompanionDB.LoggingByAddon == true and Log.StoppedHere() == nil)
assert(state.messages[2] == L.LOG_STARTED and #state.messages == 2)
enter(false, "none")
assert(state.logging == false, "a start by the button in an instance ends with it")
Log.Set(true)
assert(state.logging == true and ChainReactionCompanionDB.LoggingByAddon == nil)
enter(false, "none")
assert(state.logging == true, "a start in the open world is the player's")
Log.Set(false)
assert(state.logging == false and state.messages[#state.messages] == L.LOG_STOPPED)
-- The game refuses: the player is told.
state.stuck = true
Log.Set(true)
assert(state.logging == false and state.messages[#state.messages] == L.LOG_REFUSED)

-- The prompt, once closed, stays away for the rest of the visit; the next visit brings it back. Leaving stops the
-- watcher.
state.clock = 1000
enter(true, "party")
state.clock = 1010
assert(Log.Stuck() == "Stratholme")
Log.Dismiss()
assert(Log.Stuck() == nil and watcher() ~= nil, "closing the prompt does not stop the tries")
enter(false, "none")
assert(watcher() == nil and Log.Stuck() == nil)
state.clock = 2000
enter(true, "party")
state.clock = 2010
assert(Log.Stuck() == "Stratholme")
-- A stop by hand takes it away too, even one the client ignores.
LoggingCombat(false)
assert(Log.Stuck() == nil and watcher() == nil)
state.stuck = false
enter(false, "none")
assert(state.logging == false)

-- WoW Forever answers LoggingCombat() with nothing, logging or not (1.60.1, 2026-12-06): the addon goes by the
-- switches it saw. Its own switch-on counts as running for the window, so no prompt and no "refused", but the game
-- may have dropped it, so the watcher sends it again for the whole visit; leaving switches it off on the transition
-- and on every retry (the client may ignore the first after a loading screen); entering combat in the open world
-- switches nothing; /combatlog (which always switches on there) is seen through the hook.
local answering = rawLoggingCombat
rawLoggingCombat = function(...)
	if select("#", ...) == 0 then return end
	return answering(...)
end
addon, frame = load(true)
Log = addon.Logging
state.tickers, state.messages = {}, {}
state.instanceName, state.instanceID = "Dire Maul", 429
frame.OnEvent(frame, "PLAYER_ENTERING_WORLD", true, false)
assert(ChainReactionCompanionDB.LoggingOn == nil and not Log.IsLogging(), "a login starts with logging off")
enter(true, "party")
assert(state.logging == true and Log.IsLogging() and ChainReactionCompanionDB.LoggingOn == true)
assert(ChainReactionCompanionDB.LoggingByAddon == true and watcher() and Log.Stuck() == nil)
for _, t in ipairs(state.timers) do t.callback() end
state.clock = 5000
Log.Refresh()
assert(watcher() and Log.Stuck() == nil, "no prompt where the game does not deny it")
-- Each tick, entering combat and a boss pull send the switch-on again, and nothing else; one chat line a visit.
calls = #state.loggingCalls
watcher().callback()
for _, event in ipairs(LIGHT) do fire(event) end
assert(#state.loggingCalls == calls + 1 + #LIGHT)
for _, on in ipairs(state.loggingCalls) do assert(on == true) end
assert(#state.messages == 1)
-- A stop by hand ends it, for the visit; a start by hand brings it back.
Log.Set(false)
assert(state.logging == false and watcher() == nil)
calls = #state.loggingCalls
for _, event in ipairs(LIGHT) do fire(event) end
Log.Refresh()
assert(#state.loggingCalls == calls and watcher() == nil and state.logging == false, "a stop by hand holds")
Log.Set(true)
assert(state.logging == true and watcher() and ChainReactionCompanionDB.LoggingByAddon == true)
state.stuck = true
enter(false, "none")
assert(watcher() == nil, "outside nothing is sent again")
assert(state.logging == true and #state.loggingCalls == 1 and state.loggingCalls[1] == false)
assert(not Log.IsLogging() and ChainReactionCompanionDB.LoggingByAddon == nil)
state.stuck = false
state.timers[1].callback()
assert(state.logging == false and #state.loggingCalls == 2, "a retry sends the switch-off again")
calls = #state.loggingCalls
for _, event in ipairs(LIGHT) do fire(event) end
assert(#state.loggingCalls == calls)
-- The game drops the switch-on of the transition and all its retries (Hyjal, 2026-12-23: the first two bosses were
-- not in the log): the watcher gets it through as soon as the game listens, and so does a boss pull.
for _, late in ipairs({ "watcher", "ENCOUNTER_START" }) do
	state.stuck = true
	enter(true, "party")
	for _, t in ipairs(state.timers) do t.callback() end
	watcher().callback()
	assert(state.logging == false and Log.IsLogging(), "the addon cannot see that the game dropped it")
	state.stuck = false
	if late == "watcher" then watcher().callback() else fire(late) end
	assert(state.logging == true, late .. " starts the log after the retries ran out")
	enter(false, "none")
	assert(state.logging == false and watcher() == nil)
end
calls = #state.loggingCalls
-- /combatlog in the open world: the game sees nothing and switches on; the hook tells the addon.
LoggingCombat(true)
assert(state.logging == true and Log.IsLogging() and ChainReactionCompanionDB.LoggingByAddon == nil)
for _, event in ipairs(LIGHT) do fire(event) end
frame.OnEvent(frame, "ZONE_CHANGED_NEW_AREA")
for _, t in ipairs(state.timers) do t.callback() end
assert(state.logging == true and #state.loggingCalls == calls + 1, "the player's logging is left alone")
-- The window's button stops it and says so; a /reload remembers it is off, a /reload with it on that it is on.
Log.Toggle()
assert(state.logging == false and not Log.IsLogging() and state.messages[#state.messages] == L.LOG_STOPPED)
Log.Set(true)
assert(state.logging == true and state.messages[#state.messages] == L.LOG_STARTED)
addon, frame = load(true)
Log = addon.Logging
assert(not Log.IsLogging(), "nothing known before the world is entered")
frame.OnEvent(frame, "PLAYER_ENTERING_WORLD", false, true)
assert(Log.IsLogging(), "a /reload keeps logging running")
frame.OnEvent(frame, "PLAYER_ENTERING_WORLD", true, false)
assert(not Log.IsLogging(), "a new login does not")
rawLoggingCombat = answering

-- Without Options.lua: the defaults, raids only.
ChainReactionCompanionDB = {}
addon, frame = load(false)
state.inInstance, state.instanceType = true, "raid"
assert(addon.ShouldLogCombat() == true)
for _, kind in ipairs({ "party", "pvp", "arena" }) do
	state.instanceType = kind
	assert(addon.ShouldLogCombat() == false, kind)
end

print("addon behavior tests passed")
