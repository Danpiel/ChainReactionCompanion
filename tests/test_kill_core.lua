-- KillCore.lua without the game: a boss kill is kept once per site raid, the saved instances give it its lockout
-- (by the map id, else by the instance's name), the reset is set once, and old records go.
local addon = {}
assert(loadfile('KillCore.lua'))('test', addon)
local Core = addon.KillCore
local now = 1796400000
local DAY = 86400

-- Record: one record per site raid and boss, with the fields of the contract.
local db = {}
local rec, new = Core.Record(db, { Raid = 42, Instance = 409, Zone = 'Molten Core', Encounter = 663, Name = 'Lucifron',
	At = now, By = 'Данпиэль' }, now)
assert(new and #db.Kills == 1 and db.Kills[1] == rec)
assert(rec.Uid == 'k:42:663' and rec.Raid == 42 and rec.Instance == 409 and rec.Zone == 'Molten Core' and
	rec.Encounter == 663 and rec.Name == 'Lucifron' and rec.At == now and rec.By == 'Данпиэль')
assert(rec.Index == nil and rec.Count == nil and rec.Resets == nil)
local fields = 0
for _ in pairs(rec) do fields = fields + 1 end
assert(fields == 8, 'no fields beyond the contract until the lockout is known')

-- The same boss in the same raid again (the event twice) keeps the first record as it was.
local again, new2 = Core.Record(db, { Raid = 42, Instance = 409, Zone = 'Molten Core', Encounter = 663,
	Name = 'Lucifron', At = now + 30, By = 'Тошка' }, now + 30)
assert(not new2 and again == rec and #db.Kills == 1 and rec.At == now and rec.By == 'Данпиэль')
-- Another boss, and the same boss in another site raid, are records of their own.
Core.Record(db, { Raid = 42, Instance = 409, Zone = 'Molten Core', Encounter = 664, Name = 'Magmadar', At = now + 600 },
	now + 600)
Core.Record(db, { Raid = 43, Instance = 409, Zone = 'Molten Core', Encounter = 663, Name = 'Lucifron', At = now + 900 },
	now + 900)
assert(#db.Kills == 3 and db.Kills[2].Uid == 'k:42:664' and db.Kills[2].By == '' and db.Kills[3].Uid == 'k:43:663')
-- Without a raid or an encounter nothing is kept.
assert(Core.Record(db, { Instance = 409, Encounter = 665, Name = 'Gehennas' }, now) == nil)
assert(Core.Record(db, { Raid = 42, Instance = 409, Name = 'Gehennas' }, now) == nil and #db.Kills == 3)
assert(Core.Waiting(db) and Core.Missing(rec))

-- Group: those at the kill in one string, in order, each once; the separators leave the names; nobody is nil.
assert(Core.Group({ { Name = 'Б Я', Class = 'MAGE' }, { Name = ' A;:b ', Class = 'x' }, { Name = 'Б Я', Class = 'MAGE' }, {} }) ==
	'Ab:;Б Я:MAGE')
assert(Core.Group({}) == nil and Core.Group(nil) == nil)
assert(Core.Record({}, { Raid = 1, Encounter = 2, Group = 'A:MAGE' }, now).Group == 'A:MAGE')

-- Fill by the map id: the boss's place among the lockout's bosses, their count, and when the lockout resets.
local bosses = { 'Lucifron', 'Magmadar', 'Gehennas', 'Garr', 'Baron Geddon', 'Shazzrah', 'Sulfuron Harbinger',
	'Golemagg the Incinerator', 'Majordomo Executus', 'Ragnaros' }
local mc = { Name = 'Molten Core', Reset = 5 * DAY, Locked = true, Raid = true, Count = 10, Instance = 409,
	Bosses = bosses }
local ony = { Name = "Onyxia's Lair", Reset = 2 * DAY, Locked = true, Raid = true, Count = 1, Instance = 249,
	Bosses = { 'Onyxia' } }
db = {}
rec = Core.Record(db, { Raid = 42, Instance = 409, Zone = 'Molten Core', Encounter = 664, Name = 'Magmadar', At = now },
	now)
local t = now + 5
assert(Core.Fill(db, { ony, mc }, t) == 1)
assert(rec.Index == 2 and rec.Count == 10 and rec.Resets == t + 5 * DAY and not Core.Waiting(db))

-- Resets is set once: a later answer, its seconds a little off, does not move it.
rec.Index, rec.Count = nil, nil -- as if the boss list had not come the first time
mc.Reset = 5 * DAY - 3600 + 1
assert(Core.Fill(db, { mc }, t + 3600) == 1)
assert(rec.Index == 2 and rec.Resets == t + 5 * DAY)
assert(Core.Fill(db, { mc }, t + 7200) == 0, 'nothing waits')

-- The map id decides when the client gives it: another instance of the same name is not this one.
db = {}
rec = Core.Record(db, { Raid = 42, Instance = 409, Zone = 'Molten Core', Encounter = 672, Name = 'Ragnaros', At = now },
	now)
assert(Core.Fill(db, { { Name = 'Molten Core', Reset = DAY, Locked = true, Raid = true, Count = 10, Instance = 9999,
	Bosses = bosses } }, now) == 0 and rec.Index == nil and rec.Resets == nil)

-- Without the map id, the instance's name: the 14th value of GetSavedInstanceInfo is missing on some clients.
assert(Core.Fill(db, { { Name = 'Molten Core', Reset = DAY, Locked = true, Raid = true, Count = 10, Bosses = bosses } },
	now) == 1)
assert(rec.Index == 10 and rec.Count == 10 and rec.Resets == now + DAY)

-- A boss the lockout does not name by this name: the reset is known, the place is not, and the record keeps waiting.
db = {}
rec = Core.Record(db, { Raid = 42, Instance = 409, Zone = 'Molten Core', Encounter = 670, Name = 'Мажордом', At = now },
	now)
assert(Core.Fill(db, { mc }, now) == 1 and rec.Index == nil and rec.Count == nil and rec.Resets == now + mc.Reset)
assert(Core.Waiting(db))

-- An expired lockout, a dungeon, a list of nothing, a lockout without its bosses or its reset: no harm.
db = {}
rec = Core.Record(db, { Raid = 42, Instance = 409, Zone = 'Molten Core', Encounter = 663, Name = 'Lucifron', At = now },
	now)
assert(Core.Fill(db, { { Name = 'Molten Core', Reset = 0, Locked = false, Raid = true, Count = 10, Instance = 409,
	Bosses = bosses } }, now) == 0)
assert(Core.Fill(db, { { Name = 'Molten Core', Reset = DAY, Locked = true, Raid = false, Count = 10, Instance = 409,
	Bosses = bosses } }, now) == 0)
assert(Core.Fill(db, nil, now) == 0 and Core.Fill(db, {}, now) == 0 and Core.Fill(db, { false, 'x' }, now) == 0)
assert(Core.Fill(db, { { Name = 'Molten Core', Instance = 409 } }, now) == 0)
assert(rec.Index == nil and rec.Resets == nil)
assert(Core.Fill(db, { { Instance = 409, Count = 10, Bosses = {} } }, now) == 0)
-- The boss list alone, the reset unknown (nil or 0): the place is set, Resets waits.
assert(Core.Fill(db, { { Instance = 409, Reset = 0, Count = 10, Bosses = bosses } }, now) == 1)
assert(rec.Index == 1 and rec.Count == 10 and rec.Resets == nil and Core.Waiting(db))

-- The lockout's number: from the character that saw the kill only, once, and for a kill whose place and reset are known
-- already too (one of an older version); another character's lockout is another one.
db = {}
rec = Core.Record(db, { Raid = 42, Instance = 409, Zone = 'Molten Core', Encounter = 664, Name = 'Magmadar', At = now,
	By = 'Данпиэль' }, now)
mc.ID, mc.Reset = '1236', 5 * DAY
assert(Core.Fill(db, { mc }, now, 'Тошка') == 1 and rec.Index == 2 and rec.Resets and rec.Lockout == nil)
assert(not Core.Waiting(db, 'Тошка', now) and not Core.Waiting(db) and Core.Waiting(db, 'Данпиэль', now))
assert(Core.Fill(db, { mc }, now + 60, 'Данпиэль') == 1 and rec.Lockout == '1236' and rec.Resets == now + 5 * DAY)
assert(not Core.Waiting(db, 'Данпиэль', now + 60))
mc.ID = '99'
assert(Core.Fill(db, { mc }, now + 120, 'Данпиэль') == 0 and rec.Lockout == '1236', 'set once')
-- Not from a lockout that resets at another time, nor waited for once the kill's own has reset.
rec.Lockout, mc.Reset = nil, 6 * DAY
assert(Core.Fill(db, { mc }, now + 120, 'Данпиэль') == 0 and rec.Lockout == nil)
assert(Core.Waiting(db, 'Данпиэль', rec.Resets - 1) and not Core.Waiting(db, 'Данпиэль', rec.Resets))
mc.ID, mc.Reset = nil, 5 * DAY - 3600 + 1

-- A lockout that resets more than a week after the kill is a later week's: the kill's own has reset since.
db = {}
rec = Core.Record(db, { Raid = 42, Instance = 409, Zone = 'Molten Core', Encounter = 663, Name = 'Lucifron',
	At = now - 8 * DAY }, now)
assert(Core.Fill(db, { mc }, now) == 0 and rec.Index == nil and rec.Resets == nil)
-- One that resets within the week of the kill is its own.
rec.At = now - 2 * DAY
assert(Core.Fill(db, { mc }, now) == 1 and rec.Resets == now + mc.Reset)

-- Prune: kills older than 14 days go when a kill is added or the lockouts are read; broken records go too.
db = { Kills = {
	{ Uid = 'k:40:663', Raid = 40, Encounter = 663, Name = 'Lucifron', At = now - 15 * DAY },
	{ Uid = 'k:41:663', Raid = 41, Encounter = 663, Name = 'Lucifron', At = now - 13 * DAY },
	'broken', { Raid = 39 }, { Uid = 'k:38:1', At = 'x' },
} }
Core.Record(db, { Raid = 42, Instance = 409, Zone = 'Molten Core', Encounter = 663, Name = 'Lucifron', At = now }, now)
assert(#db.Kills == 2 and db.Kills[1].Uid == 'k:41:663' and db.Kills[2].Uid == 'k:42:663')
Core.Fill(db, {}, now + 2 * DAY)
assert(#db.Kills == 1 and db.Kills[1].Uid == 'k:42:663')
db = { Kills = 'not a list' }
Core.Prune(db, now)
assert(type(db.Kills) == 'table' and #db.Kills == 0 and not Core.Waiting(db))

print('kill core tests passed')
