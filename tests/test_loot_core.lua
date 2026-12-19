-- LootCore.lua without the game. Runs in English, then again with a Russian client's GetLocale.
local LOCALE = ... or 'enUS'
function GetLocale() return LOCALE end
local function tr(en, ru) return LOCALE == 'ruRU' and ru or en end
local addon = {}
assert(loadfile('Locale.lua'))('test', addon)
assert(addon.Locale == LOCALE)
assert(loadfile('LootCore.lua'))('test', addon)
local Core = addon.LootCore

-- Names: first name only, small letters, Cyrillic too.
assert(Core.Fold('Тошка') == 'тошка')
assert(Core.Fold('ЁЖИК-Realm') == 'ёжик')
assert(Core.Fold('Danpiel Evergrowing') == 'danpiel')
assert(Core.Fold('ЀЏЯ') == 'ѐџя')
assert(Core.Fold(nil) == '')

-- Roll lines, English and Russian, and a positional format.
local en = Core.RollParser('%s rolls %d (%d-%d)')
local name, roll, low, high = en('Danpiel rolls 87 (1-100)')
assert(name == 'Danpiel' and roll == 87 and low == 1 and high == 100)
assert(en('Danpiel rolls 87 (1-100) extra') == nil)
assert(en('Something else') == nil)
local ru = Core.RollParser('%s выбрасывает %d (%d-%d)')
name, roll, low, high = ru('Тошка выбрасывает 5 (1-99)')
assert(name == 'Тошка' and roll == 5 and low == 1 and high == 99)
local pos = Core.RollParser('(%3$d-%4$d) %2$d: %1$s')
name, roll, low, high = pos('(1-100) 42: Вася')
assert(name == 'Вася' and roll == 42 and low == 1 and high == 100)

-- The site's data.
local sync = Core.Sync({ version = 1, raids = {
	{ id = 7, zone = 2717, instance = 409, starts = 1000000, title = 'MC',
		reserves = { { item = 1, name = 'Тошка', slug = 'тошка-а' }, { item = 1, name = 'Вася', slug = 'вася-б' },
			{ item = 2, name = 'Тошка', slug = 'тошка-а' }, { item = 3, name = 'Петя', slug = 'петя-в' } },
		hard = { { item = 9, note = 'банк гильдии' } },
		awards = { { uid = 'site-1', item = 4, name = 'Вася', slug = 'вася-б', kind = 'ms', at = 1000100 },
			{ uid = 'site-2', item = 5, name = 'Петя', slug = 'петя-в', kind = 'os', at = 1000200 } },
		items = { [4] = { name = 'Choker', quality = 4 } } },
	{ id = 8, zone = 2159, instance = 249, starts = 1000000 + 7 * 86400 },
} })
assert(sync and Core.Sync({ version = 2, raids = {} }) == nil and Core.Sync(nil) == nil)
assert(Core.PickRaid(sync, nil, 409, 1003600).id == 7)
assert(Core.PickRaid(sync, 8, 409, 1003600).id == 8) -- chosen by hand
assert(Core.PickRaid(sync, nil, nil, 1003600).id == 7) -- the nearest in time
assert(Core.PickRaid(sync, nil, 249, 1003600).id == 7) -- Onyxia's raid is a week away
assert(Core.PickRaid(sync, nil, nil, 2000000) == nil)
-- The raid the window opens by itself for: this instance's, within a day; never outside an instance.
assert(Core.GuildRaid(sync, nil, 409, 1003600).id == 7)
assert(Core.GuildRaid(sync, nil, nil, 1003600) == nil and Core.GuildRaid(sync, nil, 0, 1003600) == nil)
assert(Core.GuildRaid(sync, nil, 249, 1003600) == nil) -- Onyxia's raid is a week away
assert(Core.GuildRaid(sync, 8, 409, 1003600).id == 7) -- the raid chosen by hand is for another instance
assert(Core.GuildRaid(sync, nil, 409, 1000000 + 2 * 86400) == nil) -- MC was two days ago
assert(Core.GuildRaid(nil, nil, 409, 1003600) == nil)
local unknown = Core.Sync({ version = 1, raids = { { id = 9, instance = 0, starts = 1000000 } } })
assert(Core.GuildRaid(unknown, nil, 2000, 1003600).id == 9) -- the site does not know its instance: by time
assert(Core.GuildRaid(unknown, nil, 2000, 1000000 + 13 * 3600) == nil)
local raid = sync.raids[1]
assert(#Core.Reserves(raid, 1) == 2 and Core.Hard(raid, 9) == 'банк гильдии' and Core.Hard(raid, 1) == nil)
assert(Core.SlugOf(raid, 'тошка') == 'тошка-а' and Core.SlugOf(raid, 'Нет') == '')

-- Plans: hard reserve, one reserver, several, reservers not in the group.
local present = { ['тошка'] = 'Тошка', ['вася'] = 'Вася', ['коля'] = 'Коля' }
assert(Core.Plan(raid, 9, present).mode == 'hr')
local plan = Core.Plan(raid, 2, present)
assert(plan.mode == 'sr' and plan.winner == 'Тошка')
plan = Core.Plan(raid, 1, present)
assert(plan.mode == 'sr' and #plan.eligible == 2 and plan.eligible[1] == 'Вася')
plan = Core.Plan(raid, 3, present)
assert(plan.mode == 'open' and plan.absent[1] == 'Петя')
assert(Core.Plan(raid, 6, present).mode == 'open')

-- The award log: +1 from the site's and the log's MS awards.
local saved = { minimapHidden = true, collections = { x = 1 } }
local db = Core.DB(saved)
assert(saved.loot == db and db.Version == 1 and saved.collections.x == 1)
local awards = Core.RaidAwards(db, raid, 1003600)
assert(#awards == 2 and awards[1].uid == 'site-1' and awards[1].itemName == 'Choker')
local plus = Core.Plus(awards)
assert(plus['вася'] == 1 and plus['петя'] == nil)
local rec = Core.Record(db, { Raid = 7, Zone = 2717, Item = 1, ItemName = 'Sword', Name = 'Тошка', Kind = 'ms', Roll = 87 }, 'Player-1', 1003000)
assert(rec.Uid == 'Player-1-1003000-1' and rec.At == 1003000 and rec.Changed == 1003000 and rec.Slug == '')
assert(not pcall(Core.Record, db, { Item = 1, Name = 'X', Kind = 'need' }, 'P', 1))
awards = Core.RaidAwards(db, raid, 1003600)
assert(#awards == 3 and awards[3].uid == rec.Uid and awards[3].mine)
assert(Core.Plus(awards)['тошка'] == 1)
-- The site has the award now (Sidekick uploaded it): it is not counted twice.
raid.awards[3] = { uid = rec.Uid, item = 1, name = 'Тошка', kind = 'ms', at = 1003000 }
assert(#Core.RaidAwards(db, raid, 1003600) == 3)
-- Undo: the log's award is marked, the site's gets a tombstone.
assert(Core.Undo(db, rec.Uid, nil, raid, 1003700) and rec.Deleted and rec.Changed == 1003700)
assert(not Core.Undo(db, rec.Uid, nil, raid, 1003700))
assert(Core.Undo(db, 'site-1', raid.awards[1], raid, 1003800))
local tomb = Core.Find(db, 'site-1')
assert(tomb.Deleted and tomb.Raid == 7 and tomb.Kind == 'ms' and tomb.Name == 'Вася')
awards = Core.RaidAwards(db, raid, 1003900)
assert(#awards == 1 and awards[1].uid == 'site-2')
-- An award logged without a raid that the site put in this raid counts as the site's.
local loose = Core.Record(db, { Item = 11, Name = 'Коля', Kind = 'ms' }, 'Player-1', 1003950)
assert(#Core.RaidAwards(db, nil, 1003960) == 1)
raid.awards[4] = { uid = loose.Uid, item = 11, name = 'Коля', kind = 'ms', at = 1003950 }
assert(Core.Plus(Core.RaidAwards(db, raid, 1003960))['коля'] == 1)
-- Pruning drops what changed more than 60 days ago.
Core.Prune(db, 1003000 + Core.KEEP + 750)
assert(#db.Awards == 2 and Core.Find(db, 'site-1') and Core.Find(db, loose.Uid))

-- A disenchant is an award like the others, but adds no +1.
do
	local d, r = Core.DB({}), { id = 7, zone = 2717 }
	local de = Core.Record(d, { Raid = 7, Item = 5, Quality = 4, Name = 'Вася', Kind = 'de' }, 'P', 100)
	Core.Record(d, { Raid = 7, Item = 6, Quality = 4, Name = 'Вася', Kind = 'ms' }, 'P', 101)
	assert(#d.Awards == 2 and d.Awards[1] == de and de.Kind == 'de')
	local list = Core.RaidAwards(d, r, 200)
	assert(#list == 2 and list[1].kind == 'de' and list[1].name == 'Вася' and list[2].kind == 'ms')
	assert(Core.Plus(list)['вася'] == 1, 'the MS win alone')
	assert(Core.AwardText('[X]', 'Вася', 'de', 1) == '[X] → Вася (DE).')
	assert(Core.Undo(d, de.Uid, nil, r, 300) and de.Deleted and #Core.RaidAwards(d, r, 300) == 1)
end

-- Rolls: reservers only, one roll each, 1-100.
local s = Core.NewSession({ item = { id = 1 }, mode = 'sr', eligible = { 'Тошка', 'Вася' } })
assert(s:Add('Тошка', 40, 1, 100))
assert(select(2, s:Add('Тошка', 99, 1, 100)) == 'again')
assert(select(2, s:Add('Коля', 99, 1, 100)) == 'eligible')
assert(select(2, s:Add('Вася', 50, 1, 99)) == 'range')
assert(s:Add('вася', 41, 1, 100))
local res = s:Result()
assert(res.kind == 'sr' and res.winners[1] == 'вася' and res.roll == 41 and not res.tie)
assert(#s.ignored == 3)

-- Open rolls: MS before OS, fewer +1 first, then the higher roll.
s = Core.NewSession({ item = { id = 6 }, mode = 'open', plus = { ['тошка'] = 1, ['коля'] = 0 } })
assert(select(2, s:Add('Петя', 99, 1, 99)) == 'os')
assert(select(2, s:Add('Тошка', 95, 1, 100)) == 'ms')
assert(select(2, s:Add('Коля', 20, 1, 100)) == 'ms')
assert(select(2, s:Add('Ваня', 10, 1, 50)) == 'range')
res = s:Result()
assert(res.kind == 'ms' and res.winners[1] == 'Коля' and res.plus == 0)
local sorted = s:Sorted()
assert(sorted[1].name == 'Коля' and sorted[2].name == 'Тошка' and sorted[3].name == 'Петя')
-- Off spec only when nobody rolled main spec.
s = Core.NewSession({ item = { id = 6 }, mode = 'open' })
s:Add('Петя', 30, 1, 99)
s:Add('Вася', 60, 1, 99)
res = s:Result()
assert(res.kind == 'os' and res.winners[1] == 'Вася')
assert(#Core.NewSession({ mode = 'open' }):Result().winners == 0)

-- Ties: those tied reroll in their kind.
s = Core.NewSession({ item = { id = 6 }, mode = 'open', plus = { ['коля'] = 1 } })
s:Add('Тошка', 70, 1, 100)
s:Add('Вася', 70, 1, 100)
s:Add('Коля', 90, 1, 100) -- more +1: behind them
res = s:Result()
assert(res.tie and #res.winners == 2 and res.kind == 'ms')
local again = s:Reroll(10)
assert(again.mode == 'reroll' and again.kind == 'ms' and again.ends == 10)
assert(select(2, again:Add('Коля', 100, 1, 100)) == 'eligible')
assert(select(2, again:Add('Тошка', 5, 1, 99)) == 'range')
assert(again:Add('Тошка', 5, 1, 100) and again:Add('Вася', 6, 1, 100))
assert(again:Result().winners[1] == 'Вася' and again:Result().kind == 'ms')
s = Core.NewSession({ mode = 'open' })
s:Add('А', 50, 1, 99)
s:Add('Б', 50, 1, 99)
again = s:Reroll()
assert(again:Add('А', 3, 1, 99) and select(2, again:Add('Б', 3, 1, 100)) == 'range')
s.closed = true
assert(select(2, s:Add('В', 1, 1, 100)) == 'closed')

-- Texts, in the locale under test.
assert(Core.StartText('[X]', { mode = 'hr', note = 'банк' }, 12) ==
	tr('[X] — hard reserve (банк), no roll.', '[X] — хард-резерв (банк), не роллится.'))
assert(Core.StartText('[X]', { mode = 'sr', winner = 'Тошка', absent = {} }, 12) ==
	tr('[X] — SR: Тошка, no roll.', '[X] — SR: Тошка, без ролла.'))
assert(Core.StartText('[X]', { mode = 'sr', eligible = { 'А', 'Б' }, absent = {} }, 12) ==
	tr('[X] — SR: А, Б. Only they roll: /roll (12 s).', '[X] — SR: А, Б. Роллят только они: /roll (12 с).'))
assert(Core.StartText('[X]', { mode = 'reroll', kind = 'os', eligible = { 'А', 'Б' } }, 12) ==
	tr('[X] — tie, А, Б reroll: /roll 99 (12 s).', '[X] — ничья, перебрасывают А, Б: /roll 99 (12 с).'))
assert(Core.StartText('[X]', { mode = 'open', absent = { 'Петя' } }, 12, 'Тошка +1') ==
	tr('[X] — roll: MS /roll, OS /roll 99 (12 s). +1: Тошка +1. (SR, not in the raid: Петя)',
		'[X] — ролл: MS /roll, OS /roll 99 (12 с). +1: Тошка +1. (SR, нет в рейде: Петя)'))
assert(Core.List({ 'А', 'Б', 'В', 'Г' }, 2) == tr('А, Б and 2 more', 'А, Б и ещё 2'))
assert(Core.PlusLine({ ['тошка'] = 2, ['вася'] = 1, ['коля'] = 0 }, present) == 'Вася +1, Тошка +2')
assert(Core.ResultText('[X]', { winners = {} }) == tr('[X] — nobody rolled.', '[X] — никто не роллил.'))
assert(Core.ResultText('[X]', { kind = 'ms', winners = { 'Коля' }, roll = 20, plus = 0 }) ==
	tr('[X] — Коля wins: MS 20, +0.', '[X] — выигрывает Коля: MS 20, +0.'))
assert(Core.ResultText('[X]', { kind = 'os', winners = { 'А', 'Б' }, roll = 50, tie = true }) ==
	tr('[X] — tie (OS 50): А, Б.', '[X] — ничья (OS 50): А, Б.'))
assert(Core.AwardText('[X]', 'Коля', 'ms', 1) == tr('[X] → Коля (MS, now +1).', '[X] → Коля (MS, теперь +1).'))
assert(Core.AwardText('[X]', 'Коля', 'sr') == '[X] → Коля (SR).')

-- +1 only for epics: an MS win below epic adds none; an item whose quality nobody knows counts, as before the rule.
assert(Core.CountsPlus(4) and Core.CountsPlus(5) and Core.CountsPlus(nil) and Core.CountsPlus(0))
assert(not Core.CountsPlus(3) and not Core.CountsPlus(2))
do
	local r = { items = { [10] = { name = 'Blue', quality = 3 }, [11] = { name = 'Purple', quality = 4 }, [12] = { name = 'Old' } },
		awards = { { uid = 's-1', item = 10, name = 'Вася', kind = 'ms', at = 1 },
			{ uid = 's-2', item = 11, name = 'Коля', kind = 'ms', at = 2 },
			{ uid = 's-3', item = 12, name = 'Тошка', kind = 'ms', at = 3 },
			{ uid = 's-4', item = 11, name = 'Петя', kind = 'os', at = 4 } } }
	assert(Core.ItemQuality(r, 10) == 3 and Core.ItemQuality(r, 12) == nil and Core.ItemQuality(nil, 10) == nil)
	local d = Core.DB({})
	local list = Core.RaidAwards(d, r, 10)
	assert(list[1].quality == 3 and list[2].quality == 4 and list[3].quality == nil)
	local p = Core.Plus(list)
	assert(p['вася'] == nil and p['коля'] == 1 and p['тошка'] == 1 and p['петя'] == nil)
	assert(not Core.AddsPlus(list[1]) and Core.AddsPlus(list[2]) and not Core.AddsPlus(list[4]))
	-- The game's item cache knows the item the site does not: rare, no +1.
	p = Core.Plus(list, function(id) return id == 12 and 3 or nil end)
	assert(p['тошка'] == nil and p['коля'] == 1)
	-- The log keeps the quality the item was given with, over the site's data.
	r.id = 5
	local rec = Core.Record(d, { Raid = 5, Item = 11, Quality = 3, Name = 'Петя', Kind = 'ms' }, 'P', 20)
	assert(rec.Quality == 3)
	assert(Core.Record(d, { Raid = 5, Item = 1, Quality = 0, Name = 'Петя', Kind = 'os' }, 'P', 21).Quality == nil)
	p = Core.Plus(Core.RaidAwards(d, r, 30))
	assert(p['петя'] == nil and p['коля'] == 1)
end
-- Rolls for an item below epic: the +1 do not count, the higher roll wins, and the texts say there is no +1.
s = Core.NewSession({ item = { id = 10 }, mode = 'open', plus = { ['коля'] = 2 }, free = true })
s:Add('Коля', 90, 1, 100)
s:Add('Вася', 20, 1, 100)
res = s:Result()
assert(res.winners[1] == 'Коля' and res.plus == 0 and res.free)
assert(s:Reroll(5).free)
assert(Core.ResultText('[X]', res) == tr('[X] — Коля wins: MS 90.', '[X] — выигрывает Коля: MS 90.'))
assert(Core.StartText('[X]', { mode = 'open', absent = {} }, 12, 'Тошка +1', true) ==
	tr('[X] — roll: MS /roll, OS /roll 99 (12 s). Not epic: no +1.', '[X] — ролл: MS /roll, OS /roll 99 (12 с). Не эпик: без +1.'))
assert(Core.AwardText('[X]', 'Коля', 'ms', 2, true) ==
	tr('[X] → Коля (MS, not epic: no +1).', '[X] → Коля (MS, не эпик: без +1).'))
assert(Core.AwardText('[X]', 'Коля', 'os', 2, true) == '[X] → Коля (OS).')

-- The random of the group: the names numbered in the chat, a /roll 1-N over them picks one.
assert(Core.RandomText('[X]', { 'Вася', 'Коля', 'Тошка' }) == tr('[X] — random of the group, /roll 1-3: 1:Вася, 2:Коля, 3:Тошка.',
	'[X] — рандом по группе, /roll 1-3: 1:Вася, 2:Коля, 3:Тошка.'))
assert(Core.RandomWinner({ 'Вася', 'Коля', 'Тошка' }, 2, 1, 3) == 'Коля')
assert(Core.RandomWinner({ 'Вася', 'Коля', 'Тошка' }, 2, 1, 100) == nil, 'another range')
assert(Core.RandomWinner({ 'Вася', 'Коля', 'Тошка' }, 2, 2, 3) == nil)
assert(Core.RandomWinner({}, 1, 1, 0) == nil and Core.RandomWinner(nil, 1, 1, 1) == nil)

-- Raid edits made in the game: one record per raid until Sidekick takes it (uploaded.raids), laid over the site's data
-- meanwhile; a field set back to the site's value leaves the record, a record with nothing left goes.
do
	local db = Core.DB({})
	local site = { version = 1, generated = 900, uploaded = { raids = 500 }, raids = {
		{ id = 7, title = 'MC', starts = 2000, status = 'open', sr = 2 },
		{ id = 8, title = 'BWL', starts = 1500, status = 'open', sr = 1 },
	} }
	site = Core.Sync(site)
	assert(Core.WithEdits(site, db) == site, 'no edits: the data itself')
	local rec = Core.EditRaid(db, site, site.raids[1], { Status = 'locked' }, 'P', 'Данпиэль', 1000)
	assert(rec and rec.Uid == 'P-1000-1' and rec.Raid == 7 and rec.Status == 'locked' and rec.Changed == 1000
		and rec.By == 'Данпиэль' and rec.Title == nil)
	assert(Core.Pending(rec, site) and Core.PendingCount(db, site) == 1)
	local view = Core.WithEdits(site, db)
	assert(view ~= site and view.raids[1].status == 'locked' and view.raids[1].edit == rec and view.raids[1].title == 'MC')
	assert(view.raids[2] == site.raids[2] and site.raids[1].status == 'open', 'the site data stays as it came')
	-- More changes go into the same record; the SR back at the site's value leaves it.
	assert(Core.EditRaid(db, site, site.raids[1], { SR = 3, Title = 'MC 2' }, 'P', 'Данпиэль', 1010) == rec)
	assert(#db.RaidEdits == 1 and rec.SR == 3 and rec.Title == 'MC 2' and rec.Changed == 1010)
	Core.EditRaid(db, site, site.raids[1], { SR = 2 }, 'P', 'Данпиэль', 1020)
	assert(rec.SR == nil and rec.Status == 'locked')
	-- Everything set back: no record.
	assert(Core.EditRaid(db, site, site.raids[1], { Status = 'open', Title = 'MC' }, 'P', 'Данпиэль', 1030) == nil)
	assert(#db.RaidEdits == 0)
	-- Sidekick took it: not pending, not laid over, pruned; the next change makes a new record.
	rec = Core.EditRaid(db, site, site.raids[2], { Status = 'done' }, 'P', 'Данпиэль', 1100)
	local later = Core.Sync({ version = 1, generated = 1200, uploaded = { raids = 1150 }, raids = {
		{ id = 8, title = 'BWL', starts = 1500, status = 'done', sr = 1 } } })
	assert(not Core.Pending(rec, later) and Core.EditOf(db, later, 8) == nil)
	assert(Core.WithEdits(later, db) == later)
	local again = Core.EditRaid(db, later, later.raids[1], { Status = 'locked' }, 'P', 'Данпиэль', 1300)
	assert(again ~= rec and #db.RaidEdits == 1 and db.RaidEdits[1] == again, 'the uploaded record is done with')
	Core.PruneEdits(db, later, 1400)
	assert(#db.RaidEdits == 1)
	Core.PruneEdits(db, later, 1300 + Core.EDIT_KEEP + 1)
	assert(#db.RaidEdits == 0, 'never taken: dropped after a week')
	-- A Sidekick that does not say: pending.
	assert(Core.Uploaded(Core.Sync({ version = 1, raids = {} })) == 0)
	-- Sorted by start.
	local sorted = Core.SortedRaids(site)
	assert(sorted[1].id == 8 and sorted[2].id == 7)
end

-- Start times typed in the window: DD.MM HH:MM, with a year, or HH:MM on the day; nonsense is nil.
do
	local function d(fmt, t) return os.date('!' .. fmt, t) end
	local function t(tab) -- os.time in UTC
		local utc = os.time({ year = 2026, month = 1, day = 1, hour = 0 })
		local loc = os.date('!*t', utc)
		loc.isdst = false
		local offset = utc - os.time(loc)
		return os.time(tab) + offset
	end
	local base = t({ year = 2026, month = 12, day = 7, hour = 18, min = 30 })
	assert(Core.ParseWhen('12.12 20:00', base, d, t) == t({ year = 2026, month = 12, day = 12, hour = 20, min = 0 }))
	assert(Core.ParseWhen(' 9.1 7:05 ', base, d, t) == t({ year = 2027, month = 1, day = 9, hour = 7, min = 5 }),
		'January is next year')
	assert(Core.ParseWhen('01.12.2026 21:15', base, d, t) == t({ year = 2026, month = 12, day = 1, hour = 21, min = 15 }))
	assert(Core.ParseWhen('21:30', base, d, t) == t({ year = 2026, month = 12, day = 7, hour = 21, min = 30 }))
	assert(Core.ParseWhen('12.12. 20.00', base, d, t) == t({ year = 2026, month = 12, day = 12, hour = 20, min = 0 }))
	for _, bad in ipairs({ '', 'завтра', '31.02 20:00', '12.13 20:00', '12.12 25:00', '12.12 20:60', '12.12' }) do
		assert(Core.ParseWhen(bad, base, d, t) == nil, bad)
	end
end

-- A member passes with their addon: shown as passed unless they rolled; the first choice counts.
local ps = Core.NewSession({ item = { id = 9 }, mode = 'open' })
assert(ps:Choose('Тошка', 'pass') and not ps:Choose('ТОШКА', 'ms'))
assert(ps:Choose('Коля', 'pass'))
ps:Add('Коля', 50, 1, 100)
local passed = ps:Passed()
assert(#passed == 1 and passed[1] == 'Тошка')
ps.closed = true
assert(not ps:Choose('Вася', 'pass'))
assert(table.concat(Core.SortedNames({ b = 'Вася', a = 'Афоня' }), ',') == 'Афоня,Вася')

-- Another officer's raids: over this computer's when newer, keeping its uploads; never over newer ones.
local own = { version = 1, generated = 100, guild = 'Chain Reaction', uploaded = { signups = 90 }, events = { 1 },
	raids = { { id = 1, title = 'old MC' }, { id = 2, title = 'BWL', status = 'done' } } }
local peer = { generated = 200, from = 'Данпиэль', at = 205, raids = { { id = 1, title = 'MC' }, { id = 3, title = 'Ony' } } }
local merged = Core.Merge(own, peer)
assert(merged.generated == 200 and merged.uploaded.signups == 90 and merged.events[1] == 1 and merged.guild == 'Chain Reaction')
assert(#merged.raids == 3 and merged.raids[1].title == 'MC' and merged.raids[2].id == 3 and merged.raids[3].id == 2)
assert(merged.peer.from == 'Данпиэль' and own.raids[1].title == 'old MC', 'own data untouched')
assert(Core.Merge(own, { generated = 100, raids = {} }) == own and Core.Merge(own, nil) == own)
local alone = Core.Merge(nil, peer)
assert(alone.version == 1 and #alone.raids == 2 and alone.uploaded and alone.features.loot)
assert(Core.Sync(alone) == alone)
local pr = Core.PeerRaids({ raids = { { id = 1, status = 'open', starts = 0 }, { id = 2, status = 'done', starts = 1000 },
	{ id = 3, status = 'done', starts = 1000 + 3 * 86400 } } }, 1000 + 3 * 86400)
assert(#pr == 2 and pr[1].id == 1 and pr[2].id == 3)

print('loot core tests passed (' .. LOCALE .. ')')
-- The same tests on a Russian client.
if LOCALE == 'enUS' then assert(loadfile(arg[0]))('ruRU') end
