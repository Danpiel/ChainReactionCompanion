-- Chain Reaction game data in the game: what the player sees in WoW Forever, for the LibForever* libraries
-- (docs/gamedata.md). This file holds the gate (a WoW Forever client, Sidekick's Game data switch), the bucket, the
-- player's position, and what happens around the player: creatures seen as units, their deaths (the combat log is
-- closed to addons on WoW Forever), loot windows, boss encounters, reputation and quest turn-ins. GameDataWindows.lua
-- reads the windows the player opens at NPCs (gossip, quests, vendors, trainers) and the profession window. The rules
-- and the saved shapes are GameDataCore.lua's; CR Sidekick sends ChainReactionCompanionGameData to cr.danpiel.net.
-- Every game call may be missing or fail on this client and every value it gives may be secret: each is called
-- under pcall and checked with issecretvalue before use, and what the game will not say stays nil.
local ADDON_NAME, addon = ...
local Core, L = addon.GameDataCore, addon.L
local GD = { errors = 0 }
addon.GameData = GD

local SPELL_WINDOW = 2 -- seconds after the player's cast in which a loot window opening is put down to it
local LOOT_CHECK = 1 -- seconds after a death before CanLootUnit is asked whether the corpse has loot
local PLACE_WAIT = 300 -- seconds a corpse with loot waits to be looted before the death's position stands for it
local RECENT = 10 -- seconds kills and turn-ins are kept for the reputation they pay
local SESSION = 4000 -- GUIDs each of the session's sets holds at most
local PICK_POCKET = { [921] = true } -- an instant cast that opens loot (the others have a cast bar)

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
local function num(v)
	if type(v) == "number" and not secret(v) and v == v then return v end
end
local function int(v)
	v = num(v)
	if v and v == math.floor(v) then return v end
end
local function str(v)
	if type(v) == "string" and not secret(v) and v ~= "" then return v end
end
local function bool(v)
	if not secret(v) and (v == true or v == false) then return v end
end
GD.Safe, GD.Secret, GD.Num, GD.Int, GD.Str, GD.Bool = safe, secret, num, int, str, bool

local function now()
	return int(safe(time)) or 0
end
local function uptime()
	return num(safe(GetTime)) or 0
end
GD.Now, GD.Uptime = now, uptime

-- Run calls fn and keeps an error to itself (/cr gamedata tells the last one): the data must never break the game.
function GD.Run(fn, ...)
	local ok, err = pcall(fn, ...)
	if not ok then
		GD.errors = GD.errors + 1
		GD.lastError = tostring(err)
	end
end

-- after runs fn sec seconds later; false without a timer.
local function after(sec, fn)
	if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
		return (pcall(C_Timer.After, sec, function() GD.Run(fn) end))
	end
	return false
end
GD.After = after

local function say(msg)
	if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage(L.GD_PREFIX .. msg) end
end

-- Side is a unit's side, "Alliance" or "Horde"; nil when the game says neither.
function GD.Side(unit)
	local s = str(safe(UnitFactionGroup, unit))
	if s == "Alliance" or s == "Horde" then return s end
end

local function race()
	return str((select(2, safe(UnitRace, "player"))))
end

local function inGroup()
	return bool(safe(IsInGroup)) == true
end

function GD.ItemId(link)
	link = str(link)
	local id = link and tonumber(link:match("item:(%d+)") or "")
	return id and id > 0 and id or nil
end

function GD.CurrencyId(link)
	link = str(link)
	local id = link and tonumber(link:match("currency:(%d+)") or "")
	return id and id > 0 and id or nil
end

-- The gate and the bucket ------------------------------------------------------------------------------------------

local loaded = false -- the SavedVariables are in (ADDON_LOADED)
local client -- the client's facts (Client), once read in full
local current -- the bucket recorded into

-- Client is what the client says of itself: ok when it is WoW Forever's (GameDataCore.Forever), then the bucket's
-- facts: build "<version>.<build>", interface, locale, realm, region, portal, project.
function GD.Client()
	if client then return client end
	local version, build, _, interface = safe(GetBuildInfo)
	version, interface = str(version), int(interface)
	build = int(build) and string.format("%d", build) or str(build)
	local c = { version = version, interface = interface, ok = Core.Forever(version, build, interface) }
	if c.ok then
		c.build = version .. "." .. build
		c.locale = str(safe(GetLocale))
		c.realm = str(safe(GetRealmName)) or str(safe(GetNormalizedRealmName))
		if not c.realm then
			local _, realm = safe(UnitFullName, "player")
			c.realm = str(realm)
		end
		-- A client that names no realm (Core.NO_REALM): the data goes under Forever's, once the game knows the language.
		if not c.realm and c.locale then c.realm = Core.NO_REALM end
		c.region = int(safe(GetCurrentRegion))
		local portal = str(safe(GetCVar, "portal"))
		if not portal and type(C_CVar) == "table" then portal = str(safe(C_CVar.GetCVar, "portal")) end
		c.portal = portal and portal:lower() or nil
		c.project = int(WOW_PROJECT_ID)
	end
	if not c.ok or (c.locale and c.realm) then client = c end
	return c
end

-- sidekickHere says a connected CR Sidekick wrote LootSync.lua on this computer (ChainReactionLootSync, version 1): only
-- then does anything carry the game data to the site. The release's LootSync.lua is empty, so a member's game without
-- Sidekick records nothing that would only fill its saved file.
local function sidekickHere()
	local G = addon.GuildCore
	if G and type(G.Site) == "function" then return G.Site(ChainReactionLootSync) ~= nil end
	return type(ChainReactionLootSync) == "table" and ChainReactionLootSync.version == 1
end

-- featureOn is Sidekick's Game data switch: ChainReactionLootSync.features.gamedata ~= false (GuildCore.Feature).
local function featureOn()
	local G = addon.GuildCore
	if G and type(G.Feature) == "function" then return G.Feature(ChainReactionLootSync, "gamedata") end
	local f = type(ChainReactionLootSync) == "table" and ChainReactionLootSync.features
	return type(f) ~= "table" or f.gamedata ~= false
end

-- Why says why nothing is recorded now: "loading" (before the SavedVariables), "client" (not WoW Forever), "realm"
-- (the game has not named the client's language yet; a realm it does not name is Core.NO_REALM), "sidekick" (no connected Sidekick wrote LootSync.lua here), "off"
-- (Sidekick's switch); nil while recording.
function GD.Why()
	if not loaded then return "loading" end
	local c = GD.Client()
	if not c.ok then return "client" end
	if not c.locale or not c.realm then return "realm" end
	if not sidekickHere() then return "sidekick" end
	if not featureOn() then return "off" end
	return nil
end

-- Bucket is the bucket to record into, made at the first record; nil while nothing may be recorded.
function GD.Bucket()
	if GD.Why() then return nil end
	if not current then
		ChainReactionCompanionGameData = Core.Root(ChainReactionCompanionGameData)
		current = Core.Bucket(ChainReactionCompanionGameData, client, now())
	end
	return current
end

-- Position is where the player stands: { instance, uiMap, mapX, mapY, worldX, worldY }, each part only when the game
-- gives it (UnitPosition gives the way north first, then west: worldX and worldY as EG Link has them; inside instances the map often has none).
function GD.Position()
	local p = {}
	local x, y, _, instance = safe(UnitPosition, "player")
	x, y = num(x), num(y)
	if x and y then p.worldX, p.worldY = x, y end
	p.instance = int(instance) or int((select(8, safe(GetInstanceInfo))))
	local M = type(C_Map) == "table" and C_Map or nil
	local map = M and int(safe(M.GetBestMapForUnit, "player"))
	if map then
		p.uiMap = map
		local v = safe(M.GetPlayerMapPosition, map, "player")
		local mx, my
		if type(v) == "table" then
			if type(v.GetXY) == "function" then
				mx, my = safe(v.GetXY, v)
			else
				mx, my = v.x, v.y
			end
		end
		mx, my = num(mx), num(my)
		if mx and my and not (mx == 0 and my == 0) then p.mapX, p.mapY = mx, my end
	end
	return Core.Position(p)
end

-- Items ------------------------------------------------------------------------------------------------------------

local function itemInfo(id)
	local get = type(C_Item) == "table" and C_Item.GetItemInfo or GetItemInfo
	local name, _, quality, itemLevel, minLevel, _, _, _, equipLoc, _, sellPrice, classId, subclassId = safe(get, id)
	name = str(name)
	if not name then return nil end
	return { name = name, quality = int(quality), itemLevel = int(itemLevel), minLevel = int(minLevel),
		equipLoc = str(equipLoc), sellPrice = int(sellPrice), classId = int(classId), subclassId = int(subclassId) }
end

-- Item counts an item met and gives its record the game's facts while it has none (once the item is cached).
function GD.Item(b, id, t)
	local rec = Core.Item(b, id, t)
	if rec and rec.name == nil then
		local info = itemInfo(id)
		if info then Core.ItemFacts(rec, info) end
	end
end

-- Creatures and their deaths -------------------------------------------------------------------------------------

local spawns = Core.Set(SESSION) -- creature GUIDs whose spawn was counted
local alive = Core.Set(SESSION) -- GUIDs seen alive: only their deaths count
local dead = Core.Set(SESSION) -- GUIDs whose death was seen
local questOf = Core.Set(SESSION) -- GUIDs tied to one of the character's quests while alive
local looted = Core.Set(SESSION) -- GUIDs whose loot window opened (a corpse with loot)
local counted = Core.Set(SESSION) -- "<GUID>|<key>": loot sources counted (a corpse opened again counts once)
local placed = Core.Set(SESSION) -- corpses whose position was recorded
local pending = {} -- corpse GUID → { npc, position, at }: a death's position, waiting for the corpse to be looted
local tracked = {} -- unit → GUID: target, focus and nameplates, whose UNIT_HEALTH tells a death
local deaths, turnIns = {}, {} -- recent kills { npc, at } and turn-ins (GetTime), for the reputation they pay

local function prune(list, at)
	local keep = {}
	for _, x in ipairs(list) do
		if at - (type(x) == "table" and x.at or x) <= RECENT then keep[#keep + 1] = x end
	end
	return keep
end

-- creatureOf is a creature unit's GUID and creature ID; nil for players, their pets and summons, objects, or a GUID
-- the game keeps secret.
local function creatureOf(unit)
	local guid = str(safe(UnitGUID, unit))
	local kind, id = Core.ParseGUID(guid)
	if (kind ~= "Creature" and kind ~= "Vehicle") or not id then return nil end
	local controlled = safe(UnitPlayerControlled, unit)
	if secret(controlled) or controlled == true then return nil end
	return guid, id
end

-- A creature's look: the game tells the CreatureDisplayInfo ID of a model it shows, so an unseen model of one pixel is
-- set to the unit. A model the client has yet to fetch says 0 at first: OnModelLoaded asks again. A few spawns of each
-- creature a session are enough (LOOKS), its looks counted by value.
local LOOKS = 3
local looks = {} -- creature ID, or "e<encounter>:<boss frame>" → how many looks were counted this session
local lookOf = Core.Set(SESSION) -- "<GUID>" or a boss frame's pull: looks counted
local model -- the unseen model; model.wants is the look it waits for: { count, key, mark }

local function readLook()
	local want = model and model.wants
	if not want then return end
	local display = int(safe(model.GetDisplayInfo, model))
	if not display or display <= 0 then return end
	model.wants = nil
	local b = GD.Bucket()
	if not b or lookOf:Has(want.mark) then return end
	lookOf:Add(want.mark)
	looks[want.key] = (looks[want.key] or 0) + 1
	want.count(b, display)
end

local function look(unit, key, mark, count)
	if (looks[key] or 0) >= LOOKS or lookOf:Has(mark) then return end
	if model == nil then
		local ok, m = pcall(CreateFrame, "PlayerModel", nil, UIParent)
		model = ok and type(m) == "table" and type(m.SetUnit) == "function" and type(m.GetDisplayInfo) == "function" and m
			or false
		if not model then return end
		safe(m.SetSize, m, 1, 1)
		safe(m.SetPoint, m, "BOTTOMLEFT")
		safe(m.SetAlpha, m, 0)
		safe(m.EnableMouse, m, false)
		safe(m.SetScript, m, "OnModelLoaded", function() GD.Run(readLook) end)
	end
	if not model then return end
	-- (the last unit's model may still be the one shown: cleared, so it is never taken for this one's)
	model.wants = nil
	safe(model.ClearModel, model)
	model.wants = { key = key, mark = mark, count = count }
	if not pcall(model.SetUnit, model, unit) then
		model.wants = nil
		return
	end
	readLook()
end

-- place records where the player stood for a corpse, once a GUID: when it was looted, else when it died.
local function place(guid, npc, position, b)
	pending[guid] = nil
	if placed:Has(guid) or not npc then return end
	placed:Add(guid)
	Core.CreaturePosition(b, npc, position, now())
end

-- flush gives the corpses that waited PLACE_WAIT (all at a logout) their death's position.
local function flush(all)
	local b = GD.Bucket()
	if not b then return end
	local at = uptime()
	for guid, p in pairs(pending) do
		if all or at - p.at >= PLACE_WAIT then place(guid, p.npc, p.position, b) end
	end
end

-- lootCheck asks a second after a death whether the corpse has loot: no adds to empty, no answer to unknown. A corpse
-- looted meanwhile had some.
local function lootCheck(guid, key)
	local b = GD.Bucket()
	if not b or looted:Has(guid) then return end
	local has = bool(safe(CanLootUnit, guid))
	if has == true then return end
	Core.KillLoot(b, key, has == false and "empty" or "unknown", now())
	local p = pending[guid]
	if p then place(guid, p.npc, p.position, b) end
end

-- died counts a death the player saw: a creature seen alive before, now dead and not tapped by others, once a GUID.
local function died(unit, guid, id, b)
	if dead:Has(guid) or not alive:Has(guid) then return end
	dead:Add(guid)
	local tapped = safe(UnitIsTapDenied, unit)
	if secret(tapped) or tapped == true then return end
	local t, at = now(), uptime()
	local key = Core.SourceKey("npc", id, { quest = questOf:Has(guid), group = inGroup() })
	Core.Kill(b, key, int(safe(UnitLevel, unit)), t)
	Core.CreatureDeath(b, id, t)
	deaths = prune(deaths, at)
	deaths[#deaths + 1] = { npc = id, at = at }
	flush(false)
	pending[guid] = { npc = id, position = GD.Position(), at = at }
	after(LOOT_CHECK, function() lootCheck(guid, key) end)
end

-- Look reads a unit the player can see (target, mouseover, focus, a nameplate): a creature's spawn once a session
-- (name, level, classification, reaction to the player's side), its tie to the character's quests and its death.
-- Returns its GUID when it is a creature's.
function GD.Look(unit)
	local b = GD.Bucket()
	if not b then return nil end
	local guid, id = creatureOf(unit)
	if not guid then return nil end
	if not spawns:Has(guid) then
		spawns:Add(guid)
		Core.Creature(b, id, { name = str(safe(UnitName, unit)), level = int(safe(UnitLevel, unit)),
			classification = str(safe(UnitClassification, unit)), side = GD.Side("player"),
			reaction = int(safe(UnitReaction, unit, "player")) }, now())
	end
	local isDead = bool(safe(UnitIsDead, unit))
	if isDead then
		died(unit, guid, id, b)
	elseif isDead == false then
		alive:Add(guid)
		look(unit, id, guid, function(to, display) Core.Look(to, id, display, now()) end)
		if type(C_QuestLog) == "table" and bool(safe(C_QuestLog.UnitIsRelatedToActiveQuest, unit)) then
			questOf:Add(guid)
		end
	end
	return guid
end

local function track(unit)
	unit = str(unit)
	if unit then tracked[unit] = GD.Look(unit) end
end

-- health follows a tracked unit's health: its death.
local function health(unit)
	unit = str(unit)
	local guid = unit and tracked[unit]
	if not guid or not bool(safe(UnitIsDead, unit)) then return end
	if str(safe(UnitGUID, unit)) == guid then GD.Look(unit) else tracked[unit] = nil end
end

-- Loot windows ---------------------------------------------------------------------------------------------------------

local bar -- the player's cast with a cast bar now: { guid, spell }
local sent -- the player's last cast sent: { guid, target }
local spell -- the player's last cast that may open loot: { id, at, aimed (cast at someone else) }
local used -- the container item last used from the bags: { id, at }
local window -- a loot window is open and was read
local watch -- the money of a solo window with one source: { key, money, before }

local function onSent(unit, target, guid)
	if unit == "player" then sent = { guid = str(guid), target = str(target) } end
end

local function onStart(unit, guid, spellId)
	if unit == "player" then bar = { guid = str(guid), spell = int(spellId) } end
end

local function onStop(unit)
	if unit == "player" then bar = nil end
end

-- onCast keeps the player's cast that may open loot: one with a cast bar (gathering, skinning, opening) or pick
-- pocket, and not a harmful spell. Cast at someone or something other than the player, it may open a corpse.
local function onCast(unit, guid, spellId)
	if unit ~= "player" then return end
	local id = int(spellId)
	guid = str(guid)
	local hadBar = bar ~= nil and id ~= nil and ((guid ~= nil and bar.guid == guid) or bar.spell == id)
	bar = nil
	if not id or not (hadBar or PICK_POCKET[id]) then return end
	if not PICK_POCKET[id] and type(C_Spell) == "table" and bool(safe(C_Spell.IsSpellHarmful, id)) then return end
	local target = sent and (guid == nil or sent.guid == guid) and sent.target or nil
	spell = { id = id, at = uptime(), aimed = target ~= nil and target ~= str(safe(UnitName, "player")) }
end

local function onUse(bag, slot)
	local id = type(C_Container) == "table" and int(safe(C_Container.GetContainerItemID, bag, slot))
	if id then used = { id = id, at = uptime() } end
end

-- keyOf is the loot source key of a GUID in the window (GameDataCore.SourceKey) and, for a creature, its ID.
local function keyOf(guid, ctx)
	local kind, id = Core.ParseGUID(guid)
	if ctx.fishing then
		return ctx.map and Core.SourceKey("fishing", ctx.map, { group = ctx.group }) or nil
	end
	local cast = ctx.spell
	if (kind == "Creature" or kind == "Vehicle") and id then
		return Core.SourceKey("npc", id, { spell = cast and cast.aimed and cast.id or nil, quest = questOf:Has(guid),
			group = ctx.group }), id
	end
	if kind == "GameObject" and id then
		return Core.SourceKey("object", id, { spell = cast and cast.id or nil, group = ctx.group })
	end
	if kind == "Item" then
		local item = type(C_Item) == "table" and int(safe(C_Item.GetItemIDByGUID, guid)) or nil
		if not item and used and uptime() - used.at <= SPELL_WINDOW then item = used.id end
		return item and Core.SourceKey("item", item, { group = ctx.group }) or nil
	end
end

local function pack(...)
	return { n = select("#", ...), ... }
end

-- lootOpened reads the loot window once: each slot's item, currency or money for the sources GetLootSourceInfo names
-- (a GUID the game keeps secret counts nothing; a source already counted this session, a corpse opened again, neither;
-- skinning the corpse is another source of the same GUID).
local function lootOpened()
	if window then return end
	window = true
	local b = GD.Bucket()
	if not b then return end
	local t, at = now(), uptime()
	local cast = spell and at - spell.at <= SPELL_WINDOW and spell or nil
	spell = nil
	local pos = GD.Position()
	local ctx = { fishing = bool(safe(IsFishingLoot)) == true, map = pos and pos.uiMap, spell = cast, group = inGroup() }
	local bySource, order, items = {}, {}, {}
	local function source(id, key, npc, guid)
		local s = bySource[id]
		if not s then
			s = { key = key, npc = npc, guid = guid, items = {}, currencies = {} }
			bySource[id] = s
			order[#order + 1] = id
		end
		return s
	end
	local function put(s, coin, itemId, currencyId, quantity)
		if coin then
			s.coins = true
			return
		end
		local into = itemId and s.items or currencyId and s.currencies
		local id = itemId or currencyId
		if not into then return end
		local x = into[id] or { drops = 0, quantity = 0 }
		into[id] = x
		x.drops, x.quantity = x.drops + 1, x.quantity + (quantity or 0)
	end
	for slot = 1, int(safe(GetNumLootItems)) or 0 do
		local slotType = int(safe(GetLootSlotType, slot))
		local _, _, quantity, currencyId, _, _, _, _, _, isCoin = safe(GetLootSlotInfo, slot)
		local link = safe(GetLootSlotLink, slot)
		local coin = slotType == 2 or bool(isCoin) == true
		local itemId = not coin and GD.ItemId(link) or nil
		currencyId = not coin and not itemId and (int(currencyId) or GD.CurrencyId(link)) or nil
		quantity = int(quantity)
		local list, named, took = pack(safe(GetLootSourceInfo, slot)), 0, false
		for i = 1, list.n, 2 do
			if list[i] ~= nil then
				named = named + 1
				local guid = str(list[i])
				local key, npc
				if guid then key, npc = keyOf(guid, ctx) end
				if key and not counted:Has(guid .. "|" .. key) then
					put(source(guid .. "|" .. key, key, npc, guid), coin, itemId, currencyId, int(list[i + 1]) or quantity)
					took = true
				end
			end
		end
		-- A slot the game names no source for: a fish, or an item of the container just opened from the bags.
		if named == 0 then
			local key
			if ctx.fishing and ctx.map then
				key = Core.SourceKey("fishing", ctx.map, { group = ctx.group })
			elseif used and at - used.at <= SPELL_WINDOW then
				key = Core.SourceKey("item", used.id, { group = ctx.group })
			end
			if key then
				put(source(key, key), coin, itemId, currencyId, quantity)
				took = true
			end
		end
		if took and itemId then items[#items + 1] = itemId end
	end
	local sources, money = {}, false
	for _, id in ipairs(order) do
		local s = bySource[id]
		sources[#sources + 1] = s
		money = money or s.coins == true
		if s.guid then
			counted:Add(id)
			looted:Add(s.guid)
			if s.npc then place(s.guid, s.npc, pos, b) end
		end
	end
	Core.Loot(b, { sources = sources, position = pos }, t)
	for _, id in ipairs(items) do GD.Item(b, id, t) end
	if money and #sources == 1 and not ctx.group then
		watch = { key = sources[1].key, money = int(safe(GetMoney)), before = at + 3 }
	end
end

-- moneyChanged gives the solo window's source the money it paid.
local function moneyChanged()
	local w = watch
	watch = nil
	if not w or not w.money or uptime() > w.before then return end
	local b, m = GD.Bucket(), int(safe(GetMoney))
	if b and m and m > w.money then Core.Copper(b, w.key, m - w.money, now()) end
end

-- Encounters -------------------------------------------------------------------------------------------------------

local fight -- the encounter fought now
local pulls = 0 -- pulls this session: a boss frame's look counts once a pull
local ended = {} -- encounter ID → when it last ended (GetTime): the same end again soon after is the event twice
local ENDED_AGAIN = 30

local function bosses(b)
	if not fight then return end
	local ids, enc = {}, fight
	for i = 1, 5 do
		local unit = "boss" .. i
		local guid = str(safe(UnitGUID, unit))
		local kind, id = Core.ParseGUID(guid)
		if (kind == "Creature" or kind == "Vehicle") and id then
			ids[#ids + 1] = id
			look(unit, id, guid, function(to, display) Core.Look(to, id, display, now()) end)
		elseif bool(safe(UnitExists, unit)) then
			look(unit, "e" .. enc .. ":" .. i, "e" .. enc .. ":" .. i .. ":" .. pulls, function(to, display)
				Core.BossLook(to, enc, display, now())
			end)
		end
	end
	if #ids > 0 then Core.Bosses(b, fight, ids, now()) end
end

local function encounterStart(id, name, difficulty)
	local b = GD.Bucket()
	id = int(id)
	if not b or not id then return end
	Core.Pull(b, id, { name = str(name), map = int((select(8, safe(GetInstanceInfo)))), difficulty = int(difficulty),
		position = GD.Position() }, now())
	fight, pulls = id, pulls + 1
	bosses(b)
end

local function encounterEnd(id, name, _, _, success)
	local b = GD.Bucket()
	id = int(id)
	fight = nil
	if not b or not id then return end
	local at = uptime()
	if ended[id] and at - ended[id] < ENDED_AGAIN then return end
	ended[id] = at
	Core.EncounterEnd(b, id, str(name), bool(success) == true or int(success) == 1, now())
end

-- Reputation and turn-ins ----------------------------------------------------------------------------------------------

local snapshot -- the factions as last read: factionID → standing
local known = {} -- faction IDs read before: read by ID while their header is collapsed
local questWindow -- the quest window's: { id, before, level }
local turnIn -- the turn-in waiting for its reputation: { id, xp, money, level, before }
local waiting = {} -- reputation changes waiting to be put down to a kill: { changes, at }

-- Factions reads every faction's standing the game shows (C_Reputation; GetFactionInfo on an older client).
function GD.Factions()
	local out, any = {}, false
	local function put(id, standing, header, headerRep)
		id, standing = int(id), num(standing)
		if id and standing and (not header or headerRep) then
			out[id], known[id], any = standing, true, true
		end
	end
	local R = type(C_Reputation) == "table" and C_Reputation or nil
	local n = R and int(safe(R.GetNumFactions))
	if n then
		for i = 1, n do
			local d = safe(R.GetFactionDataByIndex, i)
			if type(d) == "table" then put(d.factionID, d.currentStanding, bool(d.isHeader), bool(d.isHeaderWithRep)) end
		end
		for id in pairs(known) do
			if out[id] == nil then
				local d = safe(R.GetFactionDataByID, id)
				if type(d) == "table" then put(id, d.currentStanding, bool(d.isHeader), bool(d.isHeaderWithRep)) end
			end
		end
	else
		for i = 1, int(safe(GetNumFactions)) or 0 do
			local _, _, _, _, _, value, _, _, header, _, hasRep, _, _, id = safe(GetFactionInfo, i)
			put(id, value, bool(header), bool(hasRep))
		end
	end
	return any and out or nil
end

-- finishTurnIn records a turn-in with what the factions gained since its quest window.
local function finishTurnIn(x, cur)
	if x.done then return end
	x.done = true
	if turnIn == x then turnIn = nil end
	local b = GD.Bucket()
	if not b then return end
	local rep
	if x.before then
		cur = cur or GD.Factions()
		if cur then rep = Core.RepDiff(x.before, cur) end
	end
	Core.TurnIn(b, x.id, { level = x.level, race = race(), faction = GD.Side("player"), xp = x.xp, money = x.money,
		rep = rep }, now())
end

-- settle puts the reputation changes that waited PAY_WINDOW down to the one kill that paid them, if one did alone.
local function settle()
	local b, at = GD.Bucket(), uptime()
	local keep = {}
	for _, e in ipairs(waiting) do
		if at - e.at >= Core.PAY_WINDOW then
			local npc = b and Core.Payer(deaths, turnIns, e.at)
			if npc then Core.CreatureRep(b, npc, race(), e.changes, now()) end
		else
			keep[#keep + 1] = e
		end
	end
	waiting = keep
end

local function factionsChanged()
	if not GD.Bucket() then return end
	local cur = GD.Factions()
	if not cur then return end
	if turnIn then finishTurnIn(turnIn, cur) end
	local before = snapshot
	snapshot = cur
	local changes = Core.RepDiff(before, cur)
	if #changes == 0 then return end
	waiting[#waiting + 1] = { changes = changes, at = uptime() }
	after(Core.PAY_WINDOW, settle)
end

local function questComplete()
	if not GD.Bucket() then return end
	questWindow = { id = int(safe(GetQuestID)), before = GD.Factions(), level = int(safe(UnitLevel, "player")) }
end

local function questTurnedIn(questId, xp, money)
	local id = int(questId)
	if not GD.Bucket() or not id then return end
	if turnIn then finishTurnIn(turnIn) end
	local w = questWindow
	if w and w.id and w.id ~= id then w = nil end
	questWindow = nil
	local x = { id = id, xp = int(xp) or 0, money = int(money) or 0,
		level = w and w.level or int(safe(UnitLevel, "player")), before = w and w.before or snapshot }
	turnIn = x
	local at = uptime()
	turnIns = prune(turnIns, at)
	turnIns[#turnIns + 1] = at
	if not after(Core.PAY_WINDOW, function() finishTurnIn(x) end) then finishTurnIn(x) end
end

-- /cr gamedata -----------------------------------------------------------------------------------------------------------

-- Status tells the chat whether the addon records (and why not), the bucket and its records per dataset.
function GD.Status()
	local why, c = GD.Why(), GD.Client()
	if why == "client" then
		say(string.format(L.GD_OFF_CLIENT, c.version or "?", tostring(c.interface or "?")))
		return
	elseif why == "loading" then
		say(L.GD_OFF_WAIT)
		return
	elseif why == "realm" then
		say(L.GD_OFF_LOCALE)
		return
	end
	local b
	if why == "off" or why == "sidekick" then
		say(why == "off" and L.GD_OFF_FEATURE or L.GD_OFF_SIDEKICK)
		b = Core.FindBucket(ChainReactionCompanionGameData, c)
	else
		say(L.GD_ON)
		b = GD.Bucket()
	end
	if not b then
		say(L.GD_NO_BUCKET)
		return
	end
	local counts, total = Core.Counts(b)
	say(string.format(L.GD_BUCKET, b.build, b.locale, b.realm, total, Core.RECORDS))
	local parts = {}
	for _, ds in ipairs(Core.DATASETS) do
		parts[#parts + 1] = string.format(L.GD_DATASET, L.GD_DATASETS[ds], counts[ds])
	end
	say(table.concat(parts, ", "))
	if GD.errors > 0 then say(string.format(L.GD_ERRORS, GD.errors, GD.lastError or "?")) end
end

-- Events -----------------------------------------------------------------------------------------------------------------

if type(hooksecurefunc) == "function" and type(C_Container) == "table"
	and type(C_Container.UseContainerItem) == "function" then
	pcall(hooksecurefunc, C_Container, "UseContainerItem", function(...) GD.Run(onUse, ...) end)
end

local frame = CreateFrame("Frame")
local handlers = {
	ADDON_LOADED = function(name)
		if name == ADDON_NAME then loaded = true end
	end,
	PLAYER_ENTERING_WORLD = function()
		if GD.Bucket() then snapshot = GD.Factions() or snapshot end
	end,
	PLAYER_LOGOUT = function()
		flush(true)
		if turnIn then finishTurnIn(turnIn) end
	end,
	PLAYER_TARGET_CHANGED = function() track("target") end,
	PLAYER_FOCUS_CHANGED = function() track("focus") end,
	UPDATE_MOUSEOVER_UNIT = function() GD.Look("mouseover") end,
	NAME_PLATE_UNIT_ADDED = track,
	NAME_PLATE_UNIT_REMOVED = function(unit)
		unit = str(unit)
		if unit and tracked[unit] then
			health(unit)
			tracked[unit] = nil
		end
	end,
	UNIT_HEALTH = health,
	UNIT_SPELLCAST_SENT = onSent,
	UNIT_SPELLCAST_START = onStart,
	UNIT_SPELLCAST_CHANNEL_START = onStart,
	UNIT_SPELLCAST_FAILED = onStop,
	UNIT_SPELLCAST_INTERRUPTED = onStop,
	UNIT_SPELLCAST_SUCCEEDED = onCast,
	LOOT_READY = lootOpened,
	LOOT_OPENED = lootOpened,
	LOOT_CLOSED = function() window = nil end,
	PLAYER_MONEY = moneyChanged,
	ENCOUNTER_START = encounterStart,
	ENCOUNTER_END = encounterEnd,
	INSTANCE_ENCOUNTER_ENGAGE_UNIT = function()
		local b = GD.Bucket()
		if b then bosses(b) end
	end,
	UPDATE_FACTION = factionsChanged,
	QUEST_COMPLETE = questComplete,
	QUEST_TURNED_IN = questTurnedIn,
}
-- The player's own casts only, where the client lets a frame ask for one unit's events.
local PLAYER_ONLY = { UNIT_SPELLCAST_SENT = true, UNIT_SPELLCAST_START = true, UNIT_SPELLCAST_CHANNEL_START = true,
	UNIT_SPELLCAST_FAILED = true, UNIT_SPELLCAST_INTERRUPTED = true, UNIT_SPELLCAST_SUCCEEDED = true }
for event in pairs(handlers) do
	if PLAYER_ONLY[event] and type(frame.RegisterUnitEvent) == "function" then
		pcall(frame.RegisterUnitEvent, frame, event, "player")
	else
		pcall(frame.RegisterEvent, frame, event)
	end
end
frame:SetScript("OnEvent", function(_, event, ...) GD.Run(handlers[event], ...) end)
