-- ChronicleCompanionForever.lua against a mocked client: combat logging switches on in the instance kinds the
-- settings name (Options.lua) and off on leaving, but only where the addon switched it on itself.
local state = {
	inInstance = false,
	instanceType = "none",
	logging = false,
	stuck = false, -- the client ignores logging changes (as after a loading screen)
	advanced = "0",
	loggingCalls = {},
	cvarCalls = {},
	timers = {},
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

C_Timer = {}
function C_Timer.After(delay, callback)
	table.insert(state.timers, { delay = delay, callback = callback })
end

local function load(withOptions)
	frames = {}
	local addon = {}
	if withOptions then assert(loadfile("Options.lua"))("ChronicleCompanionForever", addon) end
	assert(loadfile("ChronicleCompanionForever.lua"))("ChronicleCompanionForever", addon)
	return addon, frames[#frames]
end

local function resetCalls()
	state.loggingCalls = {}
	state.cvarCalls = {}
	state.timers = {}
end

ChronicleCompanionForeverDB = {}
local addon, frame = load(true)
local function enter(inInstance, kind)
	resetCalls()
	state.inInstance, state.instanceType = inInstance, kind
	frame.OnEvent(frame, "PLAYER_ENTERING_WORLD")
end

assert(frame.events.PLAYER_ENTERING_WORLD)
assert(frame.events.ZONE_CHANGED_NEW_AREA)
assert(type(addon.ReconcileLogging) == "function")

-- A dungeon: on, advanced logging on, six retries; the addon remembers it switched logging on.
enter(true, "party")
assert(state.logging == true)
assert(state.advanced == "1")
assert(#state.loggingCalls == 1 and state.loggingCalls[1] == true)
assert(#state.timers == 6, "each transition should schedule six retries")
assert(ChronicleCompanionForeverDB.LoggingByAddon == true)

-- A battleground after it: the addon's logging goes off.
enter(true, "pvp")
assert(state.logging == false, "battlegrounds should not be logged")
assert(state.advanced == "1", "advanced logging may remain enabled")
assert(#state.loggingCalls == 1 and state.loggingCalls[1] == false)
assert(ChronicleCompanionForeverDB.LoggingByAddon == nil)

-- Arenas and scenarios count as "other" instances, on by default.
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
assert(state.logging == true and ChronicleCompanionForeverDB.LoggingByAddon == nil)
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
assert(state.logging == true and ChronicleCompanionForeverDB.LoggingByAddon == true)
state.stuck = false
state.timers[1].callback()
assert(state.logging == false and ChronicleCompanionForeverDB.LoggingByAddon == nil)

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

-- Without Options.lua: upstream's rule, every instance but battlegrounds.
ChronicleCompanionForeverDB = {}
addon, frame = load(false)
state.inInstance, state.instanceType = true, "party"
assert(addon.ShouldLogCombat() == true)
state.instanceType = "pvp"
assert(addon.ShouldLogCombat() == false)

print("addon behavior tests passed")
