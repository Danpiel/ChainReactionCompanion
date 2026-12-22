-- Pictures for dungeon maps: WoW Forever has no map of its new dungeons, but its minimap draws them. An addon cannot
-- read the minimap's pixels, so while the player walks through a dungeon the game takes screenshots, and this file
-- notes for each where on the screen the minimap was, how many yards it showed and how far the player had gone since
-- the last one. dLootTable's tools/stitch_minimap.py cuts the minimap out of them and joins the pieces into a map
-- (docs/gamedata.md). The game tells no position inside dungeons, so the pieces are joined by what they show.
-- Off until the player switches it on (/cr mapshots): a screenshot has the whole screen in it, chat and names too.
-- The screenshots stay in the game's folder and the notes (ChainReactionCompanionMapShots) in the saved file; CR
-- Sidekick sends neither.
local _, addon = ...
local GD, L = addon.GameData, addon.L
local MS = {}
addon.MapShots = MS

MS.MOST = 3000 -- shots noted at most
MS.TICK = 0.5 -- seconds between looks at how far the player went
MS.STEP = 0.4 -- a shot once the player went this part of the minimap's radius: pieces that overlap well
MS.YARDS = 20 -- the same in yards where the game does not tell the radius
MS.APART = 2 -- seconds between shots at least

local safe, num, int, str, bool = GD.Safe, GD.Num, GD.Int, GD.Str, GD.Bool
local moved, last, walk = 0, 0, 0 -- yards since the last shot, when it was (GetTime), which walk (a loading screen starts another)
local fresh = false -- the walk's first shot is still to take: at once
local ticker, told

local function say(msg)
	if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage(L.MS_PREFIX .. msg) end
end

local function db()
	if type(ChainReactionCompanionMapShots) ~= "table" then ChainReactionCompanionMapShots = {} end
	local d = ChainReactionCompanionMapShots
	if type(d.shots) ~= "table" then d.shots = {} end
	return d
end

-- Rect is where the minimap is on the screen, in parts of it from the top left: { left, top, right, bottom }.
function MS.Rect()
	local m = Minimap
	if type(m) ~= "table" or not bool(safe(m.IsVisible, m)) then return nil end
	local left, bottom, w, h = safe(m.GetRect, m)
	local scale, ui = num(safe(m.GetEffectiveScale, m)), num(safe(UIParent.GetEffectiveScale, UIParent))
	local sw, sh = num(safe(GetScreenWidth)), num(safe(GetScreenHeight))
	left, bottom, w, h = num(left), num(bottom), num(w), num(h)
	if not (left and bottom and w and h and scale and ui and sw and sh) or w <= 0 or h <= 0 or sw <= 0 or sh <= 0 then
		return nil
	end
	local function part(v, whole) return math.floor(v * scale / (whole * ui) * 100000 + 0.5) / 100000 end
	return { part(left, sw), 1 - part(bottom + h, sh), part(left + w, sw), 1 - part(bottom, sh) }
end

local function radius()
	return type(C_Minimap) == "table" and num(safe(C_Minimap.GetViewRadius)) or nil
end

local function rotates()
	local v = safe(GetCVar, "rotateMinimap")
	return str(v) == "1"
end

-- Shoot takes one screenshot and notes it.
function MS.Shoot(at)
	local d, rect = db(), MS.Rect()
	if not rect or type(Screenshot) ~= "function" then return false end
	local name, _, _, _, _, _, _, instance = safe(GetInstanceInfo)
	local M = type(C_Map) == "table" and C_Map or nil
	-- (the file's name has the computer's time in it: WoWScrnShot_<at>.jpg)
	local shot = { at = date("%m%d%y_%H%M%S"), walk = walk, rect = rect, instance = int(instance), name = str(name),
		zone = str(safe(GetMinimapZoneText)), uiMap = M and int(safe(M.GetBestMapForUnit, "player")) or nil,
		radius = radius(), zoom = int(safe(Minimap.GetZoom, Minimap)), moved = not fresh and math.floor(moved * 10 + 0.5) / 10 or nil }
	if not pcall(Screenshot) then return false end
	d.shots[#d.shots + 1] = shot
	moved, last, fresh = 0, at, false
	return true
end

local function stop()
	if ticker then ticker:Cancel() end
	ticker = nil
end

local function tick()
	local d = db()
	if not d.on then return stop() end
	local at = num(safe(GetTime)) or 0
	moved = moved + (num(safe(GetUnitSpeed, "player")) or 0) * MS.TICK
	if bool(safe(InCombatLockdown)) ~= false then return end
	if at - last < MS.APART or not fresh and moved < (radius() or MS.YARDS / MS.STEP) * MS.STEP then return end
	if rotates() then
		if told ~= "rotates" then
			told = "rotates"
			say(L.MS_ROTATES)
		end
		return
	end
	if #d.shots >= MS.MOST then
		d.on = false
		say(string.format(L.MS_FULL, #d.shots))
		return stop()
	end
	MS.Shoot(at)
end

-- Follow starts the watch inside a dungeon or raid and stops it elsewhere.
function MS.Follow()
	local inside, kind = safe(IsInInstance)
	if db().on and bool(inside) and (kind == "party" or kind == "raid") and type(C_Timer) == "table" and type(C_Timer.NewTicker) == "function" then
		moved, fresh, walk = 0, true, int(safe(time)) or walk + 1
		if not ticker then ticker = C_Timer.NewTicker(MS.TICK, function() GD.Run(tick) end) end
	else
		stop()
	end
end

-- Command: /cr mapshots switches it on and off, /cr mapshots clear forgets the shots.
function MS.Command(rest)
	local d = db()
	if rest == "clear" then
		d.shots = {}
		say(L.MS_CLEARED)
		return
	end
	d.on, told = not d.on, nil
	say(d.on and L.MS_ON or string.format(L.MS_OFF, #d.shots))
	MS.Follow()
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_ENTERING_WORLD")
frame:SetScript("OnEvent", function() GD.Run(MS.Follow) end)
