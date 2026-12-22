-- GameDataGame.lua and GameDataWindows.lua against a mocked WoW Forever client: creatures seen as units and their
-- deaths (a nameplate's, then CanLootUnit a second later), loot windows (a corpse's, the same again, skinning, a node
-- opened with a gathering spell, fishing, a container), bosses, NPC windows (gossip, quests, hidden quests), a vendor
-- with prices per standing, a trainer, a turn-in whose reputation comes from comparing C_Reputation before and after,
-- a kill that paid reputation, a profession's recipes once a minute; secret values ignored; nothing recorded with
-- Sidekick's switch off or on another client; and nothing in the saved data names the player or holds a GUID.
function GetLocale() return 'enUS' end
local clock, uptime = 1797400000, 1000
local frames, timers, printed = {}, {}, {}

function time() return clock end
function GetTime() return uptime end
function CreateFrame()
	local f = { events = {}, scripts = {} }
	function f:RegisterEvent(e) self.events[e] = true end
	function f:RegisterUnitEvent(e, unit)
		assert(unit == 'player')
		self.events[e] = true
	end
	function f:SetScript(k, v) self.scripts[k] = v end
	frames[#frames + 1] = f
	return f
end
C_Timer = { After = function(sec, fn) timers[#timers + 1] = { at = uptime + sec, fn = fn } end }
-- advance moves both clocks on and runs the timers that came due.
local function advance(sec)
	uptime, clock = uptime + sec, clock + sec
	local ran = true
	while ran do
		ran = false
		for i, t in ipairs(timers) do
			if t.at <= uptime then
				table.remove(timers, i)
				t.fn()
				ran = true
				break
			end
		end
	end
end
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) printed[#printed + 1] = m end }
local function fire(event, ...)
	for _, f in ipairs(frames) do
		if f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
	end
end

-- Secret values: anything in this set is one (a GUID string, a stand-in for a secret boolean or number).
local secrets = {}
function issecretvalue(v) return v ~= nil and secrets[v] == true end
local SECRET = {}
secrets[SECRET] = true

-- The client: WoW Forever 1.60.1 on an EU realm.
local build = { '1.60.1', '71542', 'Dec 1 2026', 16001 }
function GetBuildInfo() return build[1], build[2], build[3], build[4] end
function GetRealmName() return 'Thunderstrike' end
function GetCurrentRegion() return 3 end
function GetCVar(k) if k == 'portal' then return 'EU' end end
WOW_PROJECT_ID = 14

-- Units.
local PLAYER = { name = 'Данпиэль', level = 10, faction = 'Alliance', guid = 'Player-5250-0ABCDEF0' }
local units = {}
local function u(unit)
	if unit == 'player' then return PLAYER end
	return units[unit]
end
function UnitGUID(unit) local x = u(unit) return x and x.guid end
function UnitName(unit) local x = u(unit) return x and x.name end
function UnitLevel(unit) local x = u(unit) return x and x.level end
function UnitIsDead(unit) local x = u(unit) if x then return x.dead or false end end
function UnitIsTapDenied(unit) local x = u(unit) return x and x.tapped or false end
function UnitClassification(unit) local x = u(unit) return x and (x.classification or 'normal') end
function UnitReaction(unit) local x = u(unit) return x and x.reaction end
function UnitPlayerControlled(unit) local x = u(unit) return x and x.controlled or false end
function UnitFactionGroup(unit) local x = u(unit) return x and x.faction end
function UnitRace() return 'Human', 'Human', 1 end
local group, inInstance, instanceMap = false, false, 0
function IsInGroup() return group end
function IsInInstance() return inInstance, inInstance and 'party' or 'none' end
function GetInstanceInfo()
	return inInstance and 'Deadmines' or 'Eastern Kingdoms', inInstance and 'party' or 'none', 1, 'Normal', 5, 0, false,
		instanceMap
end
local here = { x = -9460.34, y = 62.51, map = 1429, mapX = 0.41712, mapY = 0.65394 }
function UnitPosition(unit) if unit == 'player' and here.x then return here.y, here.x, 0, instanceMap end end
C_Map = {
	GetBestMapForUnit = function() return here.map end,
	GetPlayerMapPosition = function()
		if here.mapX then return { GetXY = function() return here.mapX, here.mapY end } end
	end,
}
local questLevels = { [33] = 7 }
C_QuestLog = {
	UnitIsRelatedToActiveQuest = function(unit) local x = u(unit) return x and x.quest or false end,
	GetQuestDifficultyLevel = function(id) return questLevels[id] end,
}

-- The loot window.
local loot = { slots = {}, fishing = false }
function GetNumLootItems() return #loot.slots end
function GetLootSlotType(s) return loot.slots[s].kind end
function GetLootSlotInfo(s)
	local x = loot.slots[s]
	return 134400, x.name, x.quantity or 0, x.currency, 1, false, false, nil, true, x.kind == 2
end
function GetLootSlotLink(s)
	local x = loot.slots[s]
	if x.item then return '|cffffffff|Hitem:' .. x.item .. '::::::::10:::::|h[' .. x.name .. ']|h|r' end
end
function GetLootSourceInfo(s) return unpack(loot.slots[s].sources or {}) end
function IsFishingLoot() return loot.fishing end
local money = 10000
function GetMoney() return money end
local canLoot = {}
function CanLootUnit(guid) return canLoot[guid] end
local function openLoot(slots, fishing)
	loot.slots, loot.fishing = slots, fishing or false
	fire('LOOT_READY', false)
	fire('LOOT_OPENED', false)
end
local function closeLoot()
	loot.slots = {}
	fire('LOOT_CLOSED')
end

-- Items the game has cached: name, quality, item level, required level, equip slot, sell price, class, subclass.
local itemDB = {
	[2589] = { 'Linen Cloth', 1, 5, 0, '', 13, 7, 5 },
	[750] = { 'Tough Wolf Meat', 1, 8, 0, '', 6, 7, 8 },
	[2770] = { 'Copper Ore', 1, 10, 0, '', 5, 7, 7 },
	[159] = { 'Refreshing Spring Water', 1, 5, 1, '', 1, 0, 5 },
}
local itemGUIDs = {}
C_Item = {
	GetItemInfo = function(id)
		local i = itemDB[id]
		if i then return i[1], 'link', i[2], i[3], i[4], 'Type', 'Sub', 20, i[5], 132889, i[6], i[7], i[8] end
	end,
	GetItemIDByGUID = function(guid) return itemGUIDs[guid] end,
}
C_Spell = { IsSpellHarmful = function(id) return id == 133 end }
local casts = 0
local function cast(spell, target, castTime)
	casts = casts + 1
	local guid = 'Cast-3-5250-0-12-' .. spell .. '-0000ABC' .. string.format('%03d', casts)
	fire('UNIT_SPELLCAST_SENT', 'player', target, guid, spell)
	if castTime then fire('UNIT_SPELLCAST_START', 'player', guid, spell) end
	advance(castTime or 0)
	fire('UNIT_SPELLCAST_SUCCEEDED', 'player', guid, spell)
end

-- Reputation.
local factions = {
	{ factionID = 1118, name = 'Classic', isHeader = true },
	{ factionID = 72, name = 'Stormwind', currentStanding = 1000 },
	{ factionID = 47, name = 'Ironforge', currentStanding = 500 },
}
C_Reputation = {
	GetNumFactions = function() return #factions end,
	GetFactionDataByIndex = function(i) return factions[i] end,
	GetFactionDataByID = function(id)
		for _, f in ipairs(factions) do if f.factionID == id then return f end end
	end,
}
local function gain(id, by)
	for _, f in ipairs(factions) do
		if f.factionID == id then f.currentStanding = f.currentStanding + by end
	end
end

-- Quest windows and gossip.
local quest = {}
function GetQuestID() return quest.id end
function GetTitleText() return quest.title end
local gossip = { available = {}, active = {} }
C_GossipInfo = {
	GetAvailableQuests = function() return gossip.available end,
	GetActiveQuests = function() return gossip.active end,
}

-- A vendor.
local merchant = { repairs = false, items = {} }
function GetMerchantNumItems() return #merchant.items end
C_MerchantFrame = { GetItemInfo = function(i)
	local x = merchant.items[i]
	if x then
		return { name = x.name, price = x.price, stackCount = x.stack or 1, numAvailable = x.stock or -1,
			isUsable = x.usable ~= false, hasExtendedCost = x.costs ~= nil, currencyID = x.currency }
	end
end }
function GetMerchantItemID(i) local x = merchant.items[i] return x and x.item end
function GetMerchantItemLink(i)
	local x = merchant.items[i]
	if x and x.item then return '|cffffffff|Hitem:' .. x.item .. '::|h[' .. x.name .. ']|h|r' end
	if x and x.currency then return '|cffffffff|Hcurrency:' .. x.currency .. ':0|h[' .. x.name .. ']|h|r' end
end
function GetMerchantItemCostInfo(i) local x = merchant.items[i] return x and x.costs and #x.costs or 0 end
function GetMerchantItemCostItem(i, j)
	local c = merchant.items[i].costs[j]
	return 'icon', c.amount, c.link, c.name
end
function CanMerchantRepair() return merchant.repairs end

-- A trainer.
local trainer = {}
function GetNumTrainerServices() return #trainer end
function GetTrainerServiceInfo(i) local s = trainer[i] return s.name, s.rank, s.category, true end
C_TooltipInfo = { GetTrainerService = function(i)
	local s = trainer[i]
	if s and s.spell then return { type = 1, id = s.spell, lines = {} } end
end }
function GetTrainerServiceIcon(i) return trainer[i].icon end
function GetTrainerServiceLevelReq(i) return trainer[i].level end
function GetTrainerServiceSkillReq(i)
	local s = trainer[i]
	if s.skill then return s.skill, s.skillRank, true end
end
function GetTrainerServiceItemLink(i)
	local s = trainer[i]
	if s.item then return '|cffffffff|Hitem:' .. s.item .. '::|h[x]|h|r' end
end
function GetTrainerServiceCost(i) return trainer[i].cost, false end

-- The profession window.
local trade = {
	prof = { professionID = 164, professionName = 'Blacksmithing', skillLevel = 15, maxSkillLevel = 75 },
	recipes = {
		[2660] = {
			info = { recipeID = 2660, name = 'Rough Sharpening Stone', learned = true, relativeDifficulty = 0 },
			schematic = { recipeID = 2660, outputItemID = 2862, quantityMin = 1, quantityMax = 1, reagentSlotSchematics = {
				{ reagentType = 1, quantityRequired = 1, reagents = { { itemID = 2835 } } },
				{ reagentType = 0, quantityRequired = 1, reagents = { { itemID = 99999 } } },
			} },
		},
		[2737] = {
			info = { recipeID = 2737, name = 'Copper Mace', learned = false, relativeDifficulty = 2 },
			schematic = { recipeID = 2737, outputItemID = 2844, quantityMin = 1, quantityMax = 1, reagentSlotSchematics = {
				{ reagentType = 1, quantityRequired = 6, reagents = { { itemID = 2840 } } },
				{ reagentType = 1, quantityRequired = 1, reagents = { { itemID = 2880 } } },
			} },
		},
	},
}
C_TradeSkillUI = {
	IsTradeSkillLinked = function() return trade.linked or false end,
	IsTradeSkillGuild = function() return false end,
	IsNPCCrafting = function() return false end,
	IsTradeSkillReady = function() return true end,
	IsDataSourceChanging = function() return false end,
	GetBaseProfessionInfo = function() return trade.prof end,
	GetAllRecipeIDs = function()
		local ids = {}
		for id in pairs(trade.recipes) do ids[#ids + 1] = id end
		table.sort(ids)
		return ids
	end,
	GetRecipeInfo = function(id) return trade.recipes[id] and trade.recipes[id].info end,
	GetRecipeSchematic = function(id) return trade.recipes[id] and trade.recipes[id].schematic end,
	GetTradeSkillLineForRecipe = function() return 164, 'Blacksmithing', 164 end,
}

-- The addon -----------------------------------------------------------------------------------------------------------

local addon
local function boot()
	frames, timers = {}, {}
	addon = {}
	for _, file in ipairs({ 'Locale.lua', 'LootCore.lua', 'GuildCore.lua', 'GameDataCore.lua', 'GameDataGame.lua',
		'GameDataWindows.lua' }) do
		assert(loadfile(file))('ChainReactionCompanion', addon)
	end
	fire('ADDON_LOADED', 'ChainReactionCompanion')
	fire('PLAYER_ENTERING_WORLD', true, false)
	return addon
end

-- Nothing before the SavedVariables are in.
ChainReactionLootSync = { version = 1, features = { loot = true } }
frames = {}
addon = {}
for _, file in ipairs({ 'Locale.lua', 'LootCore.lua', 'GuildCore.lua', 'GameDataCore.lua', 'GameDataGame.lua',
	'GameDataWindows.lua' }) do
	assert(loadfile(file))('ChainReactionCompanion', addon)
end
local GD = addon.GameData
assert(GD.Why() == 'loading' and GD.Bucket() == nil)
fire('PLAYER_TARGET_CHANGED')
assert(ChainReactionCompanionGameData == nil)

boot()
GD = addon.GameData
local L = addon.L
assert(GD.Why() == nil)
local function bucket() return ChainReactionCompanionGameData and ChainReactionCompanionGameData.buckets[1] end
local function ds(name, collection)
	local b = bucket()
	return b and b[name] and b[name][collection] or {}
end

local WOLF1 = 'Creature-0-5250-0-12-299-0000123401'
local WOLF2 = 'Creature-0-5250-0-12-299-0000123402'
local WOLF3 = 'Creature-0-5250-0-12-299-0000123403'
local KOBOLD = 'Creature-0-5250-0-12-6-0000123404'
local VEIN = 'GameObject-0-5250-0-12-1731-0000ABCD01'
local CHEST = 'GameObject-0-5250-0-12-2843-0000ABCD02'

-- A creature targeted: its spawn once a session, its level, classification and reaction by the player's side.
units.target = { guid = WOLF1, name = 'Diseased Young Wolf', level = 2, reaction = 2 }
fire('PLAYER_TARGET_CHANGED')
fire('PLAYER_TARGET_CHANGED')
local b = bucket()
assert(b and b.build == '1.60.1.71542' and b.interface == 16001 and b.locale == 'enUS' and b.realm == 'Thunderstrike'
	and b.region == 3 and b.portal == 'eu' and b.project == 14 and b.first == clock)
local wolf = ds('creatures', 'creatures')[299]
assert(wolf.name == 'Diseased Young Wolf' and wolf.seen == 1 and wolf.levels[2] == 1 and wolf.classifications.normal == 1
	and wolf.reactions.Alliance[2] == 1)
-- A player's pet, a player and a summon are not creatures.
units.target = { guid = 'Creature-0-5250-0-12-416-0000123499', name = 'Imp', level = 10, controlled = true }
fire('PLAYER_TARGET_CHANGED')
units.target = { guid = 'Pet-0-5250-0-12-1860-0100AAAAAA', name = 'Voidwalker', level = 10 }
fire('PLAYER_TARGET_CHANGED')
units.target = { guid = 'Player-5250-0BBBBBB', name = 'Тошка', level = 10 }
fire('PLAYER_TARGET_CHANGED')
assert(ds('creatures', 'creatures')[416] == nil and ds('creatures', 'creatures')[1860] == nil)

-- The wolf dies as the target: one death, a second later the corpse has loot (no empty, no unknown).
units.target = { guid = WOLF1, name = 'Diseased Young Wolf', level = 2, reaction = 2, dead = true }
fire('UNIT_HEALTH', 'target')
fire('PLAYER_TARGET_CHANGED')
local kills = ds('loot', 'kills')
assert(kills['npc:299'].deaths == 1 and kills['npc:299'].levels[2] == 1 and wolf.deaths == 1, 'once a GUID')
canLoot[WOLF1] = true
advance(1)
assert(kills['npc:299'].empty == nil and kills['npc:299'].unknown == nil)

-- Its loot window: two items and money, from the one source GetLootSourceInfo names.
openLoot({
	{ kind = 1, item = 2589, name = 'Linen Cloth', quantity = 2, sources = { WOLF1, 2 } },
	{ kind = 1, item = 750, name = 'Tough Wolf Meat', quantity = 1, sources = { WOLF1, 1 } },
	{ kind = 2, name = '12 Copper', sources = { WOLF1, 0 } },
})
money = money + 12
fire('PLAYER_MONEY')
closeLoot()
local sources = ds('loot', 'sources')
local src = sources['npc:299']
assert(src.windows == 1 and src.items[2589].drops == 1 and src.items[2589].quantity == 2
	and src.items[750].drops == 1 and src.items[750].quantity == 1 and src.coins == 1 and src.copper == 12)
assert(#src.positions == 1 and src.positions[1].instance == 0 and src.positions[1].uiMap == 1429
	and src.positions[1].mapX == 0.4171 and src.positions[1].mapY == 0.6539 and src.positions[1].worldX == -9460.3
	and src.positions[1].worldY == 62.5 and src.positions[1].n == 1)
assert(#wolf.positions == 1 and wolf.positions[1].n == 1, 'where it was looted')
local items = ds('items', 'items')
assert(items[2589].name == 'Linen Cloth' and items[2589].quality == 1 and items[2589].itemLevel == 5
	and items[2589].sellPrice == 13 and items[2589].classId == 7 and items[2589].subclassId == 5
	and items[2589].equipLoc == nil and items[2589].seen == 1)
-- The same corpse opened again counts nothing.
openLoot({ { kind = 1, item = 750, name = 'Tough Wolf Meat', quantity = 1, sources = { WOLF1, 1 } } })
closeLoot()
assert(src.windows == 1 and src.items[750].drops == 1)
-- The same again, another wolf's corpse: the counters rise, no second record.
units.target = { guid = WOLF2, name = 'Diseased Young Wolf', level = 2, reaction = 2 }
fire('PLAYER_TARGET_CHANGED')
units.target.dead = true
fire('UNIT_HEALTH', 'target')
openLoot({
	{ kind = 1, item = 2589, name = 'Linen Cloth', quantity = 2, sources = { WOLF2, 2 } },
	{ kind = 1, item = 750, name = 'Tough Wolf Meat', quantity = 1, sources = { WOLF2, 1 } },
})
closeLoot()
advance(1)
assert(src.windows == 2 and src.items[2589].drops == 2 and src.items[2589].quantity == 4 and src.items[750].drops == 2
	and src.coins == 1 and src.copper == 12)
assert(kills['npc:299'].deaths == 2 and kills['npc:299'].empty == nil, 'looted before the check: it had loot')
assert(#src.positions == 1 and src.positions[1].n == 2 and items[2589].seen == 2 and wolf.seen == 2)
local function count(t)
	local n = 0
	for _ in pairs(t) do n = n + 1 end
	return n
end
assert(count(sources) == 1)

-- Skinning the corpse: the same GUID, a spell with a cast bar aimed at it.
cast(8613, 'Diseased Young Wolf', 2)
openLoot({ { kind = 1, item = 2318, name = 'Light Leather', quantity = 1, sources = { WOLF2, 1 } } })
closeLoot()
assert(sources['npc:299|spell:8613'].windows == 1 and sources['npc:299|spell:8613'].items[2318].quantity == 1)
-- A harmful spell cast just before looting a corpse is no loot spell.
units.target = { guid = KOBOLD, name = 'Kobold Vermin', level = 2, reaction = 2 }
fire('PLAYER_TARGET_CHANGED')
cast(133, 'Kobold Vermin', 2)
units.target.dead = true
fire('UNIT_HEALTH', 'target')
openLoot({ { kind = 1, item = 2589, name = 'Linen Cloth', quantity = 1, sources = { KOBOLD, 1 } } })
closeLoot()
assert(sources['npc:6'].windows == 1 and sources['npc:6|spell:133'] == nil)

-- A node opened with a gathering spell: object:<id>|spell:<id>; a chest opened with no spell: object:<id>.
cast(2575, 'Copper Vein', 3)
openLoot({ { kind = 1, item = 2770, name = 'Copper Ore', quantity = 2, sources = { VEIN, 2 } } })
closeLoot()
assert(sources['object:1731|spell:2575'].windows == 1 and sources['object:1731|spell:2575'].items[2770].quantity == 2)
advance(5)
openLoot({ { kind = 1, item = 2589, name = 'Linen Cloth', quantity = 3, sources = { CHEST, 3 } } })
closeLoot()
assert(sources['object:2843'].windows == 1 and sources['object:2843'].items[2589].quantity == 3)
-- Fishing: by the map. A container opened from the bags: by its item.
openLoot({ { kind = 1, item = 6291, name = 'Raw Brilliant Smallfish', quantity = 1,
	sources = { 'GameObject-0-5250-0-12-35591-0000ABCD03', 1 } } }, true)
closeLoot()
assert(sources['fishing:1429'].windows == 1 and sources['fishing:1429'].items[6291].drops == 1)
itemGUIDs['Item-5250-0-400000000ABCDEF0'] = 5523
openLoot({ { kind = 1, item = 2589, name = 'Linen Cloth', quantity = 1, sources = { 'Item-5250-0-400000000ABCDEF0', 1 } } })
closeLoot()
assert(sources['item:5523'].windows == 1)

-- A death seen on a nameplate, then CanLootUnit false: empty; no answer: unknown. In a group, |group.
units.nameplate1 = { guid = WOLF3, name = 'Diseased Young Wolf', level = 3, reaction = 2 }
fire('NAME_PLATE_UNIT_ADDED', 'nameplate1')
units.nameplate1.dead = true
canLoot[WOLF3] = false
fire('UNIT_HEALTH', 'nameplate1')
fire('UNIT_HEALTH', 'nameplate1')
assert(kills['npc:299'].deaths == 3 and kills['npc:299'].levels[3] == 1)
advance(1)
assert(kills['npc:299'].empty == 1 and #wolf.positions == 1 and wolf.positions[1].n == 3, 'placed where it died')
fire('NAME_PLATE_UNIT_REMOVED', 'nameplate1')
group = true
units.nameplate2 = { guid = 'Creature-0-5250-0-12-299-0000123405', name = 'Diseased Young Wolf', level = 2, reaction = 2,
	quest = true }
fire('NAME_PLATE_UNIT_ADDED', 'nameplate2')
units.nameplate2.dead = true
fire('UNIT_HEALTH', 'nameplate2')
advance(1)
assert(kills['npc:299|quest|group'].deaths == 1 and kills['npc:299|quest|group'].unknown == 1)
group = false
-- Not counted: a creature tapped by others, a corpse never seen alive, a unit not tracked.
units.nameplate3 = { guid = 'Creature-0-5250-0-12-299-0000123406', name = 'Diseased Young Wolf', level = 2 }
fire('NAME_PLATE_UNIT_ADDED', 'nameplate3')
units.nameplate3.dead, units.nameplate3.tapped = true, true
fire('UNIT_HEALTH', 'nameplate3')
units.nameplate4 = { guid = 'Creature-0-5250-0-12-299-0000123407', name = 'Diseased Young Wolf', level = 2, dead = true }
fire('NAME_PLATE_UNIT_ADDED', 'nameplate4')
units.raid1 = { guid = 'Creature-0-5250-0-12-299-0000123408', name = 'Diseased Young Wolf', level = 2, dead = true }
fire('UNIT_HEALTH', 'raid1')
advance(1)
assert(kills['npc:299'].deaths == 3 and wolf.deaths == 4 and wolf.seen == 6)

-- A kill that paid reputation: nothing else paid within two seconds.
advance(5)
units.target = { guid = 'Creature-0-5250-0-12-299-0000123409', name = 'Diseased Young Wolf', level = 2 }
fire('PLAYER_TARGET_CHANGED')
units.target.dead = true
fire('UNIT_HEALTH', 'target')
gain(72, 5)
fire('UPDATE_FACTION')
advance(2)
assert(wolf.rep.Human[72][5] == 1)
-- Two kills at once: no one paid alone.
for i = 10, 11 do
	units.target = { guid = 'Creature-0-5250-0-12-299-00001234' .. i, name = 'Diseased Young Wolf', level = 2 }
	fire('PLAYER_TARGET_CHANGED')
	units.target.dead = true
	fire('UNIT_HEALTH', 'target')
end
gain(72, 5)
fire('UPDATE_FACTION')
advance(2)
assert(wolf.rep.Human[72][5] == 1)

-- A boss encounter: the pull, its boss unit, the kill.
inInstance, instanceMap, here.map = true, 36, nil
units.boss1 = { guid = 'Creature-0-5250-36-12-644-0000BBBB01', name = "Rhahk'Zor", level = 19 }
fire('ENCOUNTER_START', 2741, "Rhahk'Zor", 1, 5)
fire('INSTANCE_ENCOUNTER_ENGAGE_UNIT')
fire('ENCOUNTER_END', 2741, "Rhahk'Zor", 1, 5, 1)
local enc = ds('encounters', 'encounters')[2741]
assert(enc.name == "Rhahk'Zor" and enc.map == 36 and enc.pulls == 1 and enc.kills == 1 and enc.difficulties[1] == 1
	and #enc.bosses == 1 and enc.bosses[1] == 644 and enc.positions[1].instance == 36 and enc.positions[1].uiMap == nil)
fire('ENCOUNTER_END', 2741, "Rhahk'Zor", 1, 5, 1)
assert(enc.kills == 1, 'the event twice')
advance(30)
fire('ENCOUNTER_START', 2741, "Rhahk'Zor", 1, 5)
fire('ENCOUNTER_END', 2741, "Rhahk'Zor", 1, 5, 0)
assert(enc.pulls == 2 and enc.kills == 1 and #enc.bosses == 1, 'a wipe')
-- A quest inside the instance where the game hides who offers it: by instance.
units.npc = nil
quest = { id = 214, title = 'Red Silk Bandanas' }
fire('QUEST_DETAIL')
fire('QUEST_DETAIL')
local hidden = ds('npcs', 'hidden')
assert(hidden[214].offers[36] == 1, 'once a visit')
inInstance, instanceMap, here.map = false, 0, 1429

-- A quest giver's gossip, then the quest window and the turn-in. The reputation is what the factions gained from the
-- quest window to the first UPDATE_FACTION after the turn-in.
local MARSHAL = 'Creature-0-5250-0-12-197-0000CCCC01'
units.npc = { guid = MARSHAL, name = 'Marshal McBride', level = 20, faction = 'Alliance', reaction = 5 }
gossip.available = { { title = 'Report to Goldshire', questLevel = 5, questID = 54 } }
gossip.active = { { title = 'Wolves Across the Border', questLevel = 7, questID = 33 } }
fire('GOSSIP_SHOW')
quest = { id = 33, title = 'Wolves Across the Border' }
fire('QUEST_COMPLETE')
local npc = ds('npcs', 'npcs')[197]
assert(npc.name == 'Marshal McBride' and npc.side == 'Alliance' and npc.windows == 1 and npc.levels[20] == 1
	and npc.interactions.Gossip == 1 and npc.interactions.QuestGiver == 1 and #npc.positions == 1)
assert(npc.offers[54].title == 'Report to Goldshire' and npc.offers[54].level == 5 and npc.offers[54].seen == 1)
assert(npc.takes[33].title == 'Wolves Across the Border' and npc.takes[33].level == 7 and npc.takes[33].seen == 1,
	'gossip and the quest window: once a visit')
fire('QUEST_TURNED_IN', 33, 450, 50)
gain(72, 250)
fire('UPDATE_FACTION')
local turned = ds('turn_ins', 'quests')[33]
assert(#turned == 1 and turned[1].level == 10 and turned[1].race == 'Human' and turned[1].faction == 'Alliance'
	and turned[1].xp == 450 and turned[1].money == 50 and turned[1].repFrom == 'comparison' and turned[1].seen == 1)
assert(#turned[1].rep == 1 and turned[1].rep[1].factionId == 72 and turned[1].rep[1].change == 250)
advance(2)
assert(wolf.rep.Human[72][250] == nil, 'the turn-in paid it, not a kill')
-- The same turn-in again (a repeatable quest): seen rises. One without the quest window's reading (no factions then)
-- compares with the last reading.
advance(60)
fire('QUEST_COMPLETE')
fire('QUEST_TURNED_IN', 33, 450, 50)
gain(72, 250)
fire('UPDATE_FACTION')
assert(#turned == 1 and turned[1].seen == 2)
fire('QUEST_TURNED_IN', 33, 450, 50)
advance(2)
assert(#turned == 2 and turned[2].rep == nil and turned[2].repFrom == 'comparison', 'nothing paid within two seconds')
-- A visit later: the NPC's counters rise.
fire('GOSSIP_SHOW')
assert(npc.windows == 2 and npc.interactions.Gossip == 2 and npc.offers[54].seen == 2 and npc.levels[20] == 2)

-- A vendor: prices per standing, once a visit.
local VENDOR = 'Creature-0-5250-0-12-1250-0000DDDD01'
units.npc = { guid = VENDOR, name = 'Drake Lindgren', level = 30, faction = 'Alliance', reaction = 4 }
merchant.repairs = true
merchant.items = {
	{ item = 159, name = 'Refreshing Spring Water', price = 25 },
	{ item = 4540, name = 'Tough Hunk of Bread', price = 25, stock = 5, usable = false },
	{ item = 159, name = 'Refreshing Spring Water', price = 120, stack = 5 },
	{ currency = 1900, name = 'Mark of Honor', price = 0, costs = { { amount = 3, name = 'Honor',
		link = '|cffffffff|Hcurrency:1901:0|h[Honor]|h|r' } } },
	{ item = 2589, name = 'Linen Cloth', price = 0, costs = { { amount = 2,
		link = '|cffffffff|Hitem:2592::|h[Wool Cloth]|h|r' } } },
}
fire('MERCHANT_SHOW')
fire('MERCHANT_SHOW')
local vendor = ds('vendors', 'vendors')[1250]
assert(vendor.name == 'Drake Lindgren' and vendor.repairs == true and vendor.visits == 1 and #vendor.positions == 1)
local water = vendor.entries['item:159']
assert(water.itemId == 159 and water.name == 'Refreshing Spring Water' and water.stack == 1 and water.prices[4][25] == 1
	and water.usable['true'] == 1 and water.seen == 1 and water.limited == nil)
assert(vendor.entries['item:159#2'].stack == 5 and vendor.entries['item:159#2'].prices[4][120] == 1)
assert(vendor.entries['item:4540'].limited == true and vendor.entries['item:4540'].stockMax == 5
	and vendor.entries['item:4540'].usable['false'] == 1)
local mark = vendor.entries['currency:1900']
assert(mark.currencyId == 1900 and mark.itemId == nil and mark.costItems[1].currencyId == 1901
	and mark.costItems[1].amount == 3 and mark.costItems[1].name == 'Honor')
local linen = vendor.entries['item:2589']
assert(linen.costItems[1].itemId == 2592 and linen.costItems[1].name == 'Wool Cloth' and linen.prices[4][0] == 1)
assert(ds('npcs', 'npcs')[1250].interactions.Merchant == 1 and items[159].name == 'Refreshing Spring Water'
	and items[2592] and items[4540])
advance(61)
units.npc.reaction = 5
merchant.items[1].price = 24
fire('MERCHANT_SHOW')
assert(vendor.visits == 2 and water.prices[4][25] == 1 and water.prices[5][24] == 1 and water.seen == 2)

-- A trainer: the services whose spell its tooltip names, their prices at the standing.
local TRAINER = 'Creature-0-5250-0-12-514-0000EEEE01'
units.npc = { guid = TRAINER, name = 'Smith Argus', level = 30, faction = 'Alliance', reaction = 5 }
trainer = {
	{ name = 'Apprentice', category = 'header' },
	{ name = 'Blacksmithing', rank = 'Apprentice', category = 'available', spell = 2018, icon = 136241, level = 5,
		cost = 10 },
	{ name = 'Rough Sharpening Stone', category = 'available', spell = 2660, icon = 135248, level = 0, skill = 'Blacksmithing',
		skillRank = 1, item = 2862, cost = 9 },
	{ name = 'Something odd', category = 'unavailable', icon = 1, level = 10, cost = 100 },
}
fire('TRAINER_SHOW')
local train = ds('trainers', 'trainers')[514]
assert(train.name == 'Smith Argus' and train.seen == 1 and #train.positions == 1)
local bs = train.services[2018]
assert(bs.spellId == 2018 and bs.name == 'Blacksmithing' and bs.rankText == 'Apprentice' and bs.icon == 136241
	and bs.level == 5 and bs.skillName == nil and bs.prices[5][10] == 1 and bs.seen == 1)
local stone = train.services[2660]
assert(stone.skillName == 'Blacksmithing' and stone.skillRank == 1 and stone.itemId == 2862 and stone.level == 0
	and stone.prices[5][9] == 1)
assert(count(train.services) == 2, 'a service whose spell cannot be told is left out')
assert(ds('npcs', 'npcs')[514].interactions.Trainer == 1 and items[2862] ~= nil)

-- The profession window: the recipes, at most once a minute a profession.
fire('TRADE_SKILL_SHOW')
local recipes = ds('recipes', 'recipes')
local rss = recipes[2660]
assert(rss.name == 'Rough Sharpening Stone' and rss.skillLine == 164 and rss.item == 2862 and rss.made.min == 1
	and rss.made.max == 1 and rss.reagentVariants['2835x1'] == 1 and rss.difficulty[15].optimal == 1
	and rss.learned['true'] == 1 and rss.seen == 1)
assert(recipes[2737].reagentVariants['2840x6,2880x1'] == 1 and recipes[2737].difficulty[15].easy == 1
	and recipes[2737].learned['false'] == 1)
assert(items[2835] and items[2840] and items[2880] and items[99999] == nil, 'the basic reagents only')
fire('TRADE_SKILL_LIST_UPDATE')
advance(30)
fire('TRADE_SKILL_LIST_UPDATE')
assert(rss.seen == 1)
advance(31)
trade.prof.skillLevel = 20
fire('TRADE_SKILL_LIST_UPDATE')
assert(rss.seen == 2 and rss.difficulty[20].optimal == 1)
-- Another player's profession window is not read.
advance(61)
trade.linked = true
fire('TRADE_SKILL_SHOW')
assert(rss.seen == 2)
trade.linked = false

-- Secret values are ignored: a secret source GUID counts nothing, a secret unit GUID is no creature, a secret death
-- no death, a secret price no price.
local SECRET_GUID = 'Creature-0-5250-0-12-3-0000FFFF01'
secrets[SECRET_GUID] = true
openLoot({ { kind = 1, item = 2589, name = 'Linen Cloth', quantity = 1, sources = { SECRET_GUID, 1 } } })
closeLoot()
assert(sources['npc:3'] == nil)
units.target = { guid = SECRET_GUID, name = 'Flesh Eater', level = 5 }
fire('PLAYER_TARGET_CHANGED')
assert(ds('creatures', 'creatures')[3] == nil)
local WOLF_S = 'Creature-0-5250-0-12-299-0000FFFF02'
units.target = { guid = WOLF_S, name = 'Diseased Young Wolf', level = 2 }
fire('PLAYER_TARGET_CHANGED')
units.target.dead = SECRET
fire('UNIT_HEALTH', 'target')
fire('PLAYER_TARGET_CHANGED')
assert(kills['npc:299'].deaths == 6, 'not this one')
units.npc = { guid = VENDOR, name = 'Drake Lindgren', level = 30, faction = 'Alliance', reaction = 5 }
local SECRET_PRICE = 777777
secrets[SECRET_PRICE] = true
merchant.items = { { item = 159, name = 'Refreshing Spring Water', price = SECRET_PRICE } }
advance(61)
fire('MERCHANT_SHOW')
assert(vendor.visits == 3 and water.seen == 3 and water.prices[5][24] == 1 and count(water.prices[5]) == 1)

-- /cr gamedata: recording, the bucket and the counts.
printed = {}
GD.Status()
assert(printed[1] == L.GD_PREFIX .. L.GD_ON)
local counts, total = addon.GameDataCore.Counts(bucket())
assert(printed[2] == L.GD_PREFIX .. string.format(L.GD_BUCKET, '1.60.1.71542', 'enUS', 'Thunderstrike', total, 20000))
assert(printed[3]:find(string.format(L.GD_DATASET, L.GD_DATASETS.vendors, counts.vendors), 1, true))
assert(#printed == 3, 'no errors')

-- Nothing in the saved data names the player or holds a GUID.
local function scan(t, path)
	for k, v in pairs(t) do
		for _, x in ipairs({ k, v }) do
			if type(x) == 'string' then
				assert(not x:find('Данпиэль', 1, true), path .. ': the player')
				assert(not x:find('%a+%-%d+%-'), path .. ': a GUID ' .. x)
			end
		end
		if type(v) == 'table' then scan(v, path .. '.' .. tostring(k)) end
	end
end
scan(ChainReactionCompanionGameData, 'ChainReactionCompanionGameData')

-- A logout gives a corpse with loot that was never looted its death's position.
units.target = { guid = 'Creature-0-5250-0-12-6-0000123420', name = 'Kobold Vermin', level = 2 }
fire('PLAYER_TARGET_CHANGED')
here.x, here.y = 100, 100
units.target.dead = true
canLoot[units.target.guid] = true
fire('UNIT_HEALTH', 'target')
advance(1)
local kobold = ds('creatures', 'creatures')[6]
local before = #kobold.positions
fire('PLAYER_LOGOUT')
assert(#kobold.positions == before + 1 and kobold.positions[#kobold.positions].worldX == 100)
here.x, here.y = -9460.34, 62.51
assert(GD.errors == 0, GD.lastError)

-- Sidekick's switch off: nothing is recorded, and /cr gamedata says so.
local snapshot = {}
local function deep(t)
	if type(t) ~= 'table' then return t end
	local c = {}
	for k, v in pairs(t) do c[k] = deep(v) end
	return c
end
local function same(a, b)
	if type(a) ~= type(b) then return false end
	if type(a) ~= 'table' then return a == b end
	for k, v in pairs(a) do if not same(v, b[k]) then return false end end
	for k in pairs(b) do if a[k] == nil then return false end end
	return true
end
ChainReactionLootSync = { version = 1, features = { loot = true, gamedata = false } }
snapshot = deep(ChainReactionCompanionGameData)
local function everything(guid)
	units.target = { guid = guid, name = 'Diseased Young Wolf', level = 2 }
	fire('PLAYER_TARGET_CHANGED')
	units.target.dead = true
	fire('UNIT_HEALTH', 'target')
	advance(1)
	openLoot({ { kind = 1, item = 2589, name = 'Linen Cloth', quantity = 1, sources = { guid, 1 } } })
	closeLoot()
	units.npc = { guid = VENDOR, name = 'Drake Lindgren', level = 30, faction = 'Alliance', reaction = 5 }
	merchant.items = { { item = 159, name = 'Refreshing Spring Water', price = 24 } }
	advance(61)
	fire('MERCHANT_SHOW')
	fire('TRADE_SKILL_SHOW')
	fire('ENCOUNTER_START', 2741, "Rhahk'Zor", 1, 5)
	quest = { id = 33, title = 'Wolves Across the Border' }
	fire('QUEST_COMPLETE')
	fire('QUEST_TURNED_IN', 33, 450, 50)
	gain(72, 250)
	fire('UPDATE_FACTION')
	advance(2)
end
everything('Creature-0-5250-0-12-299-0000123430')
assert(same(snapshot, ChainReactionCompanionGameData), 'nothing recorded with the switch off')
-- No connected Sidekick on this computer (the release's empty LootSync.lua): nothing recorded either.
ChainReactionLootSync = nil
everything('Creature-0-5250-0-12-299-0000123429')
assert(same(snapshot, ChainReactionCompanionGameData), 'nothing recorded without Sidekick')
assert(GD.Why() == 'sidekick')
printed = {}
GD.Status()
assert(printed[1] == L.GD_PREFIX .. L.GD_OFF_SIDEKICK, printed[1])
ChainReactionLootSync = { version = 1, features = { loot = true, gamedata = false } }
printed = {}
GD.Status()
assert(printed[1] == L.GD_PREFIX .. L.GD_OFF_FEATURE and printed[2]:find('Thunderstrike', 1, true))
-- On again.
ChainReactionLootSync.features.gamedata = nil
everything('Creature-0-5250-0-12-299-0000123431')
assert(not same(snapshot, ChainReactionCompanionGameData))
assert(GD.errors == 0, GD.lastError)

-- A /reload keeps the bucket and goes on counting into it.
local saved = ChainReactionCompanionGameData
local windows = saved.buckets[1].loot.sources['npc:299'].windows
boot()
everything('Creature-0-5250-0-12-299-0000123432')
assert(ChainReactionCompanionGameData == saved and #saved.buckets == 1
	and saved.buckets[1].loot.sources['npc:299'].windows == windows + 1)

-- Another client (Classic Era's interface, or a version 2.x): nothing at all.
for _, other in ipairs({ { '1.15.7', '61582', 'Oct 1 2026', 11507 }, { '2.5.4', '44833', 'Oct 1 2026', 16001 } }) do
	build = other
	ChainReactionCompanionGameData = nil
	boot()
	everything('Creature-0-5250-0-12-299-0000123440')
	assert(ChainReactionCompanionGameData == nil, other[1])
	printed = {}
	addon.GameData.Status()
	assert(printed[1] == L.GD_PREFIX .. string.format(L.GD_OFF_CLIENT, other[1], tostring(other[4])))
end
-- A client without the game data's calls at all does no harm.
build = { '1.60.1', '71542', 'Dec 1 2026', 16001 }
ChainReactionCompanionGameData = nil
for _, name in ipairs({ 'UnitPosition', 'CanLootUnit', 'GetLootSourceInfo', 'C_Map', 'C_Reputation', 'C_MerchantFrame',
	'C_TooltipInfo', 'C_TradeSkillUI', 'C_QuestLog', 'C_Item', 'C_Spell', 'C_GossipInfo', 'GetMoney', 'C_Timer' }) do
	_G[name] = nil
end
boot()
everything('Creature-0-5250-0-12-299-0000123450')
assert(addon.GameData.errors == 0, addon.GameData.lastError)
assert(ChainReactionCompanionGameData.buckets[1].creatures.creatures[299].deaths == 1)

-- The creatures' looks: an unseen model set to the unit tells its CreatureDisplayInfo ID, at once or when the model
-- has loaded; three spawns of a creature a session; a boss whose GUID the game keeps secret, by its encounter; a
-- secret ID never.
do
	local make, models = CreateFrame, {}
	function CreateFrame(kind, ...)
		local f = make(kind, ...)
		if kind == 'PlayerModel' then
			models[#models + 1] = f
			function f:ClearModel() self.unit = nil end
			function f:SetUnit(unit) self.unit = unit end
			function f:GetDisplayInfo() local x = self.unit and units[self.unit] return x and x.display or 0 end
		end
		return f
	end
	function UnitExists(unit) return units[unit] ~= nil end
	C_Timer = { After = function() end }
	ChainReactionCompanionGameData = nil
	ChainReactionLootSync = { version = 1, features = { gamedata = true } }
	units = {}
	boot()
	local function aim(n, display)
		units.target = { guid = 'Creature-0-5250-0-12-299-00001237' .. n, name = 'Wolf', level = 2, display = display }
		fire('PLAYER_TARGET_CHANGED')
	end
	aim('01', 903)
	aim('01', 903)
	aim('02', 0) -- not loaded yet
	local rec = ds('creatures', 'creatures')[299]
	assert(rec.displays[903] == 1 and #models == 1, 'a GUID once, one model')
	units.target.display = 604
	models[1].scripts.OnModelLoaded(models[1])
	assert(rec.displays[604] == 1, 'told once the model has loaded')
	aim('03', SECRET)
	models[1].scripts.OnModelLoaded(models[1])
	aim('04', 903)
	aim('05', 903)
	assert(rec.displays[903] == 2 and rec.displays[604] == 1, 'three looks a session, a secret one never')
	local SECRET_GUID = 'Creature-0-5250-36-12-645-0000BBBB09'
	secrets[SECRET_GUID] = true
	units.boss1 = { guid = SECRET_GUID, name = 'Boss', level = 20, display = 7001 }
	units.boss2 = { guid = 'Creature-0-5250-36-12-646-0000BBBB02', name = 'Second', level = 20, display = 7002 }
	fire('ENCOUNTER_START', 2742, 'Two', 1, 5)
	fire('INSTANCE_ENCOUNTER_ENGAGE_UNIT')
	assert(ds('encounters', 'encounters')[2742].displays[7001] == 1, 'a boss the game does not name: by the encounter')
	assert(ds('encounters', 'encounters')[2742].displays[7002] == nil
		and ds('creatures', 'creatures')[646].displays[7002] == 1, 'one it names: by the creature')
	assert(addon.GameData.errors == 0, addon.GameData.lastError)
	CreateFrame, units = make, {}
end

-- A client that names no realm (WoW Forever gives GetRealmName() nothing on some builds): the realm from
-- GetNormalizedRealmName or UnitFullName if they give one, else Forever's own; it records all the same.
for _, case in ipairs({ { '', nil, nil, 'Forever' }, { SECRET, nil, nil, 'Forever' }, { '', 'Обычный', nil, 'Обычный' },
	{ '', nil, 'Thunder', 'Thunder' } }) do
	function GetRealmName() return case[1] end
	function GetNormalizedRealmName() return case[2] end
	function UnitFullName(unit) if unit == 'player' then return PLAYER.name, case[3] end end
	ChainReactionCompanionGameData = nil
	ChainReactionLootSync = { version = 1, features = { gamedata = true } }
	boot()
	assert(addon.GameData.Why() == nil, tostring(addon.GameData.Why()))
	assert(ChainReactionCompanionGameData and ChainReactionCompanionGameData.buckets[1].realm == case[4],
		case[4] .. ': ' .. tostring(ChainReactionCompanionGameData and ChainReactionCompanionGameData.buckets[1].realm))
end

print('game data game tests passed')
