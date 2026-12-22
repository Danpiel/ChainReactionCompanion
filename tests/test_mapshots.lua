-- MapShots.lua: screenshots for dungeon maps. Nothing until /cr mapshots switches it on; then, inside a dungeon only
-- and out of combat, one at once and one more each time the player went far enough; each noted with where the minimap
-- is on the screen; none while the minimap turns; the list has an end.
function GetLocale() return 'enUS' end
local printed, taken, events, ticker = {}, 0, {}, nil
local at, inside, kind, combat, speed, turning = 100, true, 'party', false, 7, '0'
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) printed[#printed + 1] = m end }
function CreateFrame()
	local f = {}
	function f:RegisterEvent(e) events[e] = self end
	function f:RegisterUnitEvent() end
	function f:SetScript(_, fn) self.fn = fn end
	return f
end
C_Timer = { After = function() end, NewTicker = function(_, fn)
	ticker = { fn = fn }
	function ticker:Cancel() ticker = nil end
	return ticker
end }
function GetTime() return at end
function time() return 1797400000 end
function date(f) return os.date(f, 1797400000 + at) end
function IsInInstance() return inside, kind end
function GetInstanceInfo() return 'Alcaz Prison', kind, 1, 'Normal', 5, 0, false, 2994 end
function InCombatLockdown() return combat end
function GetUnitSpeed() return speed end
function GetCVar(k) return k == 'rotateMinimap' and turning or nil end
function GetMinimapZoneText() return 'Cell Block' end
function Screenshot() taken = taken + 1 end
function GetScreenWidth() return 1600 end
function GetScreenHeight() return 900 end
C_Minimap = { GetViewRadius = function() return 50 end }
UIParent = { GetEffectiveScale = function() return 0.8 end }
Minimap = { IsVisible = function() return true end, GetRect = function() return 1400, 700, 160, 160 end,
	GetEffectiveScale = function() return 0.8 end, GetZoom = function() return 2 end }

local addon = {}
for _, file in ipairs({ 'Locale.lua', 'GameDataCore.lua', 'GameDataGame.lua', 'MapShots.lua' }) do
	assert(loadfile(file))('ChainReactionCompanion', addon)
end
local MS, L = addon.MapShots, addon.L
local function enter() events.PLAYER_ENTERING_WORLD.fn() end
local function walk(sec)
	for _ = 1, sec * 2 do
		at = at + 0.5
		if ticker then ticker.fn() end
	end
end
enter()
walk(30)
assert(ticker == nil and taken == 0, 'off until switched on')

MS.Command('')
assert(printed[#printed] == L.MS_PREFIX .. L.MS_ON and ticker)
walk(0.5)
local shots = ChainReactionCompanionMapShots.shots
assert(taken == 1 and #shots == 1, 'one at once')
local s = shots[1]
assert(s.instance == 2994 and s.zone == 'Cell Block' and s.radius == 50 and s.zoom == 2 and s.moved == nil
	and s.at:match('^%d%d%d%d%d%d_%d%d%d%d%d%d$'))
assert(math.abs(s.rect[1] - 0.875) < 1e-6 and math.abs(s.rect[2] - 40 / 900) < 1e-4
	and math.abs(s.rect[3] - 0.975) < 1e-6 and math.abs(s.rect[4] - 200 / 900) < 1e-4, table.concat(s.rect, ' '))
walk(3) -- 21 yards: the step is 20
assert(taken == 2 and shots[2].moved >= 20 and shots[2].walk == shots[1].walk, 'after a step: ' .. taken)
speed = 0
walk(20)
assert(taken == 2, 'none while standing')
speed, combat = 7, true
walk(20)
assert(taken == 2, 'none in combat')
combat, turning = false, '1'
walk(10)
assert(taken == 2 and printed[#printed] == L.MS_PREFIX .. L.MS_ROTATES, 'none while the minimap turns, told once')
turning = '0'
MS.MOST = 3
walk(20)
assert(taken == 3 and ticker == nil and not ChainReactionCompanionMapShots.on, 'the list has an end')
assert(printed[#printed] == L.MS_PREFIX .. string.format(L.MS_FULL, 3))

MS.Command('')
inside, kind = false, 'none'
enter()
walk(20)
assert(ticker == nil and taken == 3, 'not outside')
MS.Command('')
assert(printed[#printed] == L.MS_PREFIX .. string.format(L.MS_OFF, 3))
MS.Command('clear')
assert(#ChainReactionCompanionMapShots.shots == 0 and addon.GameData.errors == 0, addon.GameData.lastError)
print('map shots tests passed')
