-- GameDataCore.lua without the game: the WoW Forever gate, buckets (one per build, locale and realm, six at most) and
-- their record cap, counters that rise instead of a second record, counters per value, positions merged within
-- 5 yards (0.005 of a map) and at most 20 a record, turn-in observations, reputation changes and who paid them.
local addon = {}
assert(loadfile('GameDataCore.lua'))('test', addon)
local Core = addon.GameDataCore

-- The gate: WoW Forever's interface (16000–16999) and version (1.N.N) with a build number; nothing else.
assert(Core.Forever('1.60.1', '71542', 16001))
assert(Core.Forever('1.61.0', 71900, 16100))
assert(not Core.Forever('1.15.7', '61582', 11507), 'Classic Era')
assert(not Core.Forever('2.5.4', '44833', 16001), 'version 2.x')
assert(not Core.Forever('11.0.7', '58238', 110007), 'retail')
assert(not Core.Forever('1.60', '71542', 16001), 'version without a patch')
assert(not Core.Forever('1.60.1', 'x1', 16001), 'build not a number')
assert(not Core.Forever('1.60.1', '71542', 17000))
assert(not Core.Forever(nil, nil, nil))

-- Buckets: one per build, locale and realm; the root mended.
local root = Core.Root(nil)
assert(root.format == 1 and #root.buckets == 0)
assert(Core.Root({ format = 1, buckets = { 'junk', { build = '1.60.1.71542' } } }).buckets[1].build == '1.60.1.71542')
assert(#Core.Root({ format = 2, buckets = { { build = 'x' } } }).buckets == 0, 'an unknown format starts again')
-- A bucket from before the axes' mark has worldX and worldY the other way round: turned once, never twice.
local old = { format = 1, buckets = { { build = '1.60.1.71542',
	loot = { sources = { ['npc:1'] = { positions = { { instance = 0, uiMap = 1429, mapX = 0.4, mapY = 0.6, worldX = 62.5,
		worldY = -9460.3, n = 2 }, { uiMap = 1429, mapX = 0.1, mapY = 0.2, n = 1 } } } } },
	vendors = { vendors = { [5] = { positions = { { instance = 1, worldX = 1, worldY = 2, n = 1 } } } } } } } }
for _ = 1, 2 do
	local x = Core.Root(old).buckets[1]
	local p = x.loot.sources['npc:1'].positions
	assert(x.axes == 1 and p[1].worldX == -9460.3 and p[1].worldY == 62.5 and p[1].mapX == 0.4 and p[1].mapY == 0.6)
	assert(p[2].worldX == nil and x.vendors.vendors[5].positions[1].worldX == 2)
end
local function info(realm, locale, build)
	return { build = build or '1.60.1.71542', interface = 16001, locale = locale or 'ruRU', realm = realm,
		region = 3, portal = 'eu', project = 14 }
end
local b1 = Core.Bucket(root, info('Thunderstrike'), 100)
assert(b1.build == '1.60.1.71542' and b1.interface == 16001 and b1.locale == 'ruRU' and b1.realm == 'Thunderstrike'
	and b1.axes == 1 and b1.region == 3 and b1.portal == 'eu' and b1.project == 14 and b1.first == 100 and b1.last == 100)
assert(Core.Bucket(root, info('Thunderstrike'), 150) == b1 and b1.first == 100 and b1.last == 150, 'the same bucket')
assert(Core.Bucket(root, info('Thunderstrike', 'enUS'), 160) ~= b1, 'another locale')
assert(Core.Bucket(root, info('Thunderstrike', nil, '1.60.2.72000'), 170) ~= b1, 'another build')
assert(#root.buckets == 3)
-- Six kept: a seventh drops the one with the oldest last (b1 was touched last, so realm A goes).
Core.Bucket(root, info('A'), 101)
Core.Bucket(root, info('B'), 200)
Core.Bucket(root, info('C'), 201)
assert(#root.buckets == 6)
Core.Bucket(root, info('Thunderstrike'), 300)
Core.Bucket(root, info('D'), 301)
assert(#root.buckets == 6 and not Core.FindBucket(root, info('A')) and Core.FindBucket(root, info('D')))
assert(Core.FindBucket(root, info('Thunderstrike')) == b1)
Core.Bucket(root, info('E'), 302)
assert(#root.buckets == 6 and not Core.FindBucket(root, info('Thunderstrike', 'enUS')), 'the next oldest')

-- Counters rise; the same observation is never a second record.
local b = Core.Bucket(Core.Root(nil), info('Thunderstrike'), 1000)
local key = Core.SourceKey('npc', 299, { quest = true, group = true })
assert(key == 'npc:299|quest|group')
assert(Core.SourceKey('object', 1731, { spell = 2575 }) == 'object:1731|spell:2575')
assert(Core.SourceKey('npc', 299, { spell = 8613 }) == 'npc:299|spell:8613')
Core.Kill(b, 'npc:299', 5, 1000)
Core.Kill(b, 'npc:299', 5, 1010)
Core.Kill(b, 'npc:299', 6, 1020)
Core.KillLoot(b, 'npc:299', 'empty', 1021)
Core.KillLoot(b, 'npc:299', 'unknown', 1022)
Core.KillLoot(b, 'npc:299', 'bogus', 1023)
local kill = b.loot.kills['npc:299']
assert(kill.deaths == 3 and kill.empty == 1 and kill.unknown == 1 and kill.levels[5] == 2 and kill.levels[6] == 1)
assert(kill.first == 1000 and kill.last == 1022 and b.last == 1022)
local function window(t)
	Core.Loot(b, { sources = { { key = 'npc:299', items = { [2589] = { drops = 1, quantity = 2 } }, currencies = {},
		coins = true } }, position = { instance = 0, uiMap = 1429, mapX = 0.41234, mapY = 0.5, worldX = 100.04,
		worldY = 200 } }, t)
end
window(1030)
window(1040)
local src = b.loot.sources['npc:299']
assert(src.windows == 2 and src.items[2589].drops == 2 and src.items[2589].quantity == 4 and src.coins == 2)
assert(#src.positions == 1 and src.positions[1].n == 2 and src.positions[1].mapX == 0.4123
	and src.positions[1].worldX == 100)
Core.Copper(b, 'npc:299', 35, 1041)
Core.Copper(b, 'npc:299', 0, 1042)
assert(src.copper == 35)
-- Two corpses of one creature in one window count twice.
Core.Loot(b, { sources = { { key = 'npc:300', items = { [1] = { drops = 1, quantity = 1 } } },
	{ key = 'npc:300', items = { [1] = { drops = 1, quantity = 3 } } } } }, 1050)
assert(b.loot.sources['npc:300'].windows == 2 and b.loot.sources['npc:300'].items[1].quantity == 4)

-- Creatures: a spawn counts seen, its level, classification and reaction by the player's side.
Core.Creature(b, 299, { name = 'Diseased Young Wolf', level = 1, classification = 'normal', side = 'Alliance',
	reaction = 2 }, 1000)
Core.Creature(b, 299, { name = 'Diseased Young Wolf', level = 2, classification = 'normal', side = 'Alliance',
	reaction = 2 }, 1001)
Core.Creature(b, 299, { level = 2, classification = 'normal', side = 'Horde', reaction = 2 }, 1002)
local wolf = b.creatures.creatures[299]
assert(wolf.name == 'Diseased Young Wolf' and wolf.seen == 3 and wolf.levels[1] == 1 and wolf.levels[2] == 2)
assert(wolf.classifications.normal == 3 and wolf.reactions.Alliance[2] == 2 and wolf.reactions.Horde[2] == 1)
Core.CreatureDeath(b, 299, 1003)
Core.CreatureRep(b, 299, 'Human', { { factionId = 72, change = 5 } }, 1004)
Core.CreatureRep(b, 299, 'Human', { { factionId = 72, change = 5 } }, 1005)
Core.CreatureRep(b, 299, 'Human', { { factionId = 72, change = 4 } }, 1006)
assert(wolf.deaths == 1 and wolf.rep.Human[72][5] == 2 and wolf.rep.Human[72][4] == 1)

-- Values that can disagree are counted per value: a vendor's prices per standing.
local function visit(standing, price, t)
	Core.Vendor(b, 1250, { name = 'Drake Lindgren', repairs = false, standing = standing, entries = {
		{ key = 'item:159', itemId = 159, name = 'Refreshing Spring Water', stack = 1, price = price, usable = true,
			costItems = {} },
		{ key = 'item:159#2', itemId = 159, name = 'Refreshing Spring Water', stack = 5, price = price * 5,
			limited = true, stock = 3 },
	} }, t)
end
visit(4, 25, 1100)
visit(4, 25, 1101)
visit(5, 24, 1102)
visit(4, 20, 1103)
local vendor = b.vendors.vendors[1250]
local water = vendor.entries['item:159']
assert(vendor.visits == 4 and vendor.repairs == false and vendor.name == 'Drake Lindgren')
assert(water.prices[4][25] == 2 and water.prices[4][20] == 1 and water.prices[5][24] == 1 and water.seen == 4)
assert(water.usable['true'] == 4 and water.costItems == nil and water.limited == nil)
assert(vendor.entries['item:159#2'].limited == true and vendor.entries['item:159#2'].stockMax == 3)

-- A trainer: its services' prices per standing; a level of 0 (a spell the character knows) does not replace one.
local function train(level, t)
	Core.Trainer(b, 1103, { name = 'Eldrin', standing = 5, services = {
		{ spellId = 2018, name = 'Blacksmithing', rankText = 'Apprentice', icon = 136241, level = level, price = 10 },
	} }, t)
end
train(5, 1200)
train(0, 1201)
local svc = b.trainers.trainers[1103].services[2018]
assert(svc.level == 5 and svc.prices[5][10] == 2 and svc.seen == 2 and b.trainers.trainers[1103].seen == 2)

-- Recipes: reagents per signature (by item ID), colour per rank, learned per answer.
assert(Core.Signature({ { itemId = 2840, count = 2 }, { itemId = 2589, count = 1 } }) == '2589x1,2840x2')
assert(Core.Signature({}) == nil)
local function read(reagents, rank, colour, learned, t)
	Core.Recipe(b, 2660, { name = 'Rough Sharpening Stone', skillLine = 164, item = 2862, made = { min = 1, max = 1 },
		reagents = reagents, rank = rank, colour = colour, learned = learned }, t)
end
read({ { itemId = 2835, count = 1 } }, 15, 'optimal', true, 1300)
read({ { itemId = 2835, count = 1 } }, 15, 'optimal', true, 1301)
read({ { itemId = 2835, count = 2 } }, 30, 'medium', false, 1302)
read({}, 30, 'purple', nil, 1303)
local stone = b.recipes.recipes[2660]
assert(stone.seen == 4 and stone.reagentVariants['2835x1'] == 2 and stone.reagentVariants['2835x2'] == 1)
assert(stone.difficulty[15].optimal == 2 and stone.difficulty[30].medium == 1 and stone.difficulty[30].purple == nil)
assert(stone.learned['true'] == 2 and stone.learned['false'] == 1 and stone.made.min == 1 and stone.skillLine == 164)

-- Turn-ins: the same observation raises seen; another is a new one; at most 20, the least seen goes.
local function turnIn(q, xp, rep, t)
	return Core.TurnIn(b, q, { level = 10, race = 'Human', faction = 'Alliance', xp = xp, money = 50, rep = rep }, t)
end
turnIn(33, 450, { { factionId = 72, change = 250 } }, 1400)
turnIn(33, 450, { { factionId = 72, change = 250 } }, 1401)
turnIn(33, 450, { { factionId = 72, change = 275 } }, 1402)
turnIn(33, 450, nil, 1403)
turnIn(33, 450, {}, 1404)
local obs = b.turn_ins.quests[33]
assert(#obs == 4 and obs[1].seen == 2 and obs[1].repFrom == 'comparison' and obs[1].rep[1].change == 250)
assert(obs[1].first == 1400 and obs[1].last == 1401 and obs.first == nil, 'the list has no dates of its own')
assert(obs[3].rep == nil and obs[3].repFrom == nil, 'reputation not read')
assert(obs[4].rep == nil and obs[4].repFrom == 'comparison', 'read: nothing paid')
for i = 1, 16 do turnIn(33, 1000 + i, nil, 1500 + i) end
assert(#obs == 20)
turnIn(33, 2000, nil, 1600)
assert(#obs == 20 and obs[1].xp == 450 and obs[1].seen == 2, 'the most seen stays')
assert(obs[20].xp == 2000)

-- Reputation: the changes between two readings, and the kill that paid them.
local diff = Core.RepDiff({ [72] = 100, [47] = 0, [54] = 9 }, { [72] = 350, [47] = 0, [69] = 3000, [54] = 4 })
assert(#diff == 2 and diff[1].factionId == 54 and diff[1].change == -5 and diff[2].factionId == 72
	and diff[2].change == 250)
assert(#Core.RepDiff(nil, { [72] = 1 }) == 0)
assert(Core.Payer({ { npc = 299, at = 10 } }, {}, 11) == 299)
assert(Core.Payer({ { npc = 299, at = 10 } }, {}, 13) == nil, 'too long after')
assert(Core.Payer({ { npc = 299, at = 10 }, { npc = 300, at = 10.5 } }, {}, 11) == nil, 'two kills')
assert(Core.Payer({ { npc = 299, at = 10 } }, { 11.5 }, 11) == nil, 'a turn-in paid at the same time')

-- Positions: within 5 yards (0.005 of a map) one, with a count; at most 20, a further one adds to the nearest.
local rec = {}
Core.AddPosition(rec, { instance = 0, worldX = 0, worldY = 0 })
Core.AddPosition(rec, { instance = 0, worldX = 3, worldY = 3.9 })
assert(#rec.positions == 1 and rec.positions[1].n == 2, 'under 5 yards: one')
Core.AddPosition(rec, { instance = 0, worldX = 5, worldY = 0 })
assert(#rec.positions == 2, '5 yards: two')
Core.AddPosition(rec, { instance = 1, worldX = 0, worldY = 0 })
assert(#rec.positions == 3, 'another instance')
rec = {}
Core.AddPosition(rec, { uiMap = 1429, mapX = 0.5, mapY = 0.5 })
Core.AddPosition(rec, { uiMap = 1429, mapX = 0.503, mapY = 0.503 })
assert(#rec.positions == 1 and rec.positions[1].n == 2, 'under 0.005 of the map: one')
Core.AddPosition(rec, { uiMap = 1429, mapX = 0.506, mapY = 0.5 })
assert(#rec.positions == 2)
Core.AddPosition(rec, { instance = 0, uiMap = 1429, mapX = 0.5001, mapY = 0.5, worldX = 10, worldY = 10 })
assert(#rec.positions == 2 and rec.positions[1].n == 3 and rec.positions[1].worldX == 10, 'filled in')
-- Inside an instance with no coordinates, the same instance is one place.
rec = {}
Core.AddPosition(rec, { instance = 409 })
Core.AddPosition(rec, { instance = 409 })
assert(#rec.positions == 1 and rec.positions[1].n == 2)
Core.AddPosition(rec, {})
assert(#rec.positions == 1, 'nothing to keep')
-- The cap.
rec = {}
for i = 1, 20 do Core.AddPosition(rec, { instance = 0, worldX = i * 100, worldY = 0 }) end
assert(#rec.positions == 20)
Core.AddPosition(rec, { instance = 0, worldX = 590, worldY = 0 })
assert(#rec.positions == 20 and rec.positions[6].n == 2, 'to the nearest (600)')
Core.AddPosition(rec, { instance = 5, worldX = 0, worldY = 0 })
assert(#rec.positions == 20 and rec.positions[6].n == 3, 'none comparable: to the most seen')
-- Rounding and ranges.
local p = Core.Position({ instance = 0, uiMap = 1429, mapX = 1.5, mapY = 0.2, worldX = 12.345, worldY = -7.06 })
assert(p.mapX == nil and p.mapY == nil and p.worldX == 12.3 and p.worldY == -7.1 and p.uiMap == 1429)
assert(Core.Position({ uiMap = 0, mapX = 0.1, mapY = 0.1 }) == nil)

-- The record cap: no new record past it, counters of existing ones still rise.
local small = Core.Bucket(Core.Root(nil), info('Cap'), 1)
local cap = Core.RECORDS
Core.RECORDS = 3
assert(Core.Item(small, 1, 1) and Core.Item(small, 2, 1))
Core.Kill(small, 'npc:1', 1, 1)
assert(Core.Count(small) == 3)
assert(Core.Item(small, 3, 2) == nil and Core.Kill(small, 'npc:2', 1, 2) == nil)
assert(small.items.items[3] == nil and small.loot.kills['npc:2'] == nil)
Core.Item(small, 1, 3)
Core.Kill(small, 'npc:1', 1, 3)
assert(small.items.items[1].seen == 2 and small.loot.kills['npc:1'].deaths == 2, 'existing ones rise')
local counts, total = Core.Counts(small)
assert(total == 3 and counts.items == 2 and counts.loot == 1 and counts.vendors == 0)
Core.RECORDS = cap
-- A bucket read back from the SavedVariables is counted once, then kept up.
local saved = { format = 1, buckets = { { build = '1.60.1.71542', locale = 'enUS', realm = 'X', last = 5,
	items = { items = { [1] = { seen = 1 }, [2] = { seen = 1 } } }, npcs = { npcs = { [3] = {} }, hidden = { [4] = {} } } } } }
local back = Core.Bucket(Core.Root(saved), { build = '1.60.1.71542', locale = 'enUS', realm = 'X' }, 10)
assert(Core.Count(back) == 4)
Core.Item(back, 9, 10)
assert(Core.Count(back) == 5)

-- Item facts; GUIDs; the session sets.
local item = Core.Item(b, 2589, 1)
Core.ItemFacts(item, { name = 'Linen Cloth', quality = 1, itemLevel = 5, equipLoc = '', sellPrice = 13, classId = 7 })
assert(item.name == 'Linen Cloth' and item.equipLoc == nil and item.sellPrice == 13 and item.seen == 1)
assert(select(2, Core.ParseGUID('Creature-0-3110-0-12345-299-0000ABCDEF')) == 299)
assert(Core.ParseGUID('GameObject-0-3110-0-12345-1731-0000ABCDEF') == 'GameObject')
assert(Core.ParseGUID('Player-1-0ABCDEF') == 'Player' and select(2, Core.ParseGUID('Player-1-0ABCDEF')) == nil)
assert(Core.ParseGUID('Creature-0-broken') == nil and Core.ParseGUID(nil) == nil)
local set = Core.Set(2)
set:Add('a')
set:Add('b')
assert(set:Has('a') and set:Has('b') and set:Count() == 2)
set:Add('c')
assert(set:Has('c') and not set:Has('a') and set:Count() == 1, 'full: starts again')

print('game data core tests passed')
