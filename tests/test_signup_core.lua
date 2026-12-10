-- SignupCore.lua without the game: the specs, the records an officer's addon keeps for CR Sidekick, how they lie over
-- the site's data until the site has them, what a member is told, the checks on a member's signup, how the
-- member's own signup stands, and which raids the signup opens by itself for.
function GetLocale() return 'enUS' end
local addon = {}
assert(loadfile('Locale.lua'))('test', addon)
assert(loadfile('LootCore.lua'))('test', addon)
assert(loadfile('SignupCore.lua'))('test', addon)
local S = addon.SignupCore

local function copy(t)
	if type(t) ~= 'table' then return t end
	local out = {}
	for k, v in pairs(t) do out[k] = copy(v) end
	return out
end
local function same(a, b)
	if type(a) ~= 'table' or type(b) ~= 'table' then return a == b end
	for k, v in pairs(a) do if not same(v, b[k]) then return false end end
	for k in pairs(b) do if a[k] == nil then return false end end
	return true
end

-- Specs: the site's keys by class, the role each gives.
assert(S.RoleOf('priest_healer') == 'healer' and S.RoleOf('druid_feralbear') == 'tank' and S.RoleOf('mage_dps') == 'dps')
assert(S.RoleOf('druid_feralcat') == 'dps' and S.RoleOf('nonsense') == nil)
assert(S.ValidSpec('priest_dps', 'PRIEST') and not S.ValidSpec('priest_dps', 'MAGE') and S.ValidSpec('priest_dps'))
assert(not S.ValidSpec('', 'PRIEST') and not S.ValidSpec(nil))
local keys = 0
for class, specs in pairs(S.SPECS) do
	for _, key in ipairs(specs) do
		keys = keys + 1
		assert(addon.Locales.enUS.SPECS[key] and addon.Locales.ruRU.SPECS[key], key .. ' has a name')
		assert(key:find('^' .. class:lower() .. '_'), key)
	end
end
assert(keys == 18, keys)
-- Names: the realm and a surname go, the case stays.
assert(S.Name('Тошка-Forever') == 'Тошка' and S.Name('Danpiel Evergrowing') == 'Danpiel' and S.Name('') == nil)
assert(S.Name(nil) == nil)
assert(S.SameSet({ 1, 2 }, { 2, 1 }) and not S.SameSet({ 1, 2 }, { 1, 1 }) and not S.SameSet({ 1 }, nil))
assert(S.SameSet(nil, nil) and S.SameSet({}, {}))

-- The officer's records ----------------------------------------------------------------------------------------------

local now = 1764870000
local db = {}
local rec, changed = S.Put(db, { Raid = 42, Name = 'Тошка', Status = 'yes', Spec = 'priest_healer',
	Reserves = { 18814, 17076 }, At = now - 10 }, 'Данпиэль', now)
assert(changed and #db.Signups == 1 and db.Signups[1] == rec)
assert(rec.Uid == '42:Тошка' and rec.Raid == 42 and rec.Name == 'Тошка' and rec.Status == 'yes')
assert(rec.Spec == 'priest_healer' and rec.Reserves[2] == 17076 and rec.At == now - 10 and rec.Changed == now)
assert(rec.By == 'Данпиэль')
-- The same signup again, or an older one, changes nothing.
rec, changed = S.Put(db, { Raid = 42, Name = 'тошка', Status = 'yes', Spec = 'priest_healer', Reserves = { 17076, 18814 },
	At = now - 10 }, 'Другой', now + 5)
assert(not changed and rec.Changed == now and rec.By == 'Данпиэль')
rec, changed = S.Put(db, { Raid = 42, Name = 'Тошка', Status = 'no', At = now - 20 }, 'Другой', now + 5)
assert(not changed and rec.Status == 'yes')
-- A newer one replaces the record whole, in its place: a spec left as it was is absent.
rec, changed = S.Put(db, { Raid = 42, Name = 'ТОШКА', Status = 'maybe', At = now }, 'Коля', now + 60)
assert(changed and #db.Signups == 1 and db.Signups[1] == rec and rec.Status == 'maybe' and rec.Spec == nil)
assert(rec.Reserves == nil and rec.Changed == now + 60 and rec.By == 'Коля' and rec.Uid == '42:ТОШКА')
-- Another raid or character is another record.
S.Put(db, { Raid = 43, Name = 'Тошка', Status = 'yes', At = now }, 'Коля', now + 61)
S.Put(db, { Raid = 42, Name = 'Вася', Status = 'no', At = now }, 'Коля', now + 62)
assert(#db.Signups == 3 and S.Find(db, 42, 'вася') == db.Signups[3] and S.Find(db, 44, 'Вася') == nil)
assert(S.Find(db, 42, '') == nil)

-- Pending until Sidekick's upload stamp reaches the record's change; dropped then, after KEEP, or when broken.
local sync = { version = 1, raids = {}, uploaded = { signups = now + 61 } }
assert(S.Uploaded(sync) == now + 61 and S.Uploaded(nil) == 0 and S.Uploaded({ uploaded = {} }) == 0)
assert(not S.Pending(db.Signups[1], sync) and not S.Pending(db.Signups[2], sync) and S.Pending(db.Signups[3], sync))
assert(S.PendingCount(db, sync) == 1)
db.Signups[4] = { Raid = 42, Name = 'Broken' }
db.Signups[5] = 'junk'
S.Prune(db, sync, now + 100)
assert(#db.Signups == 1 and db.Signups[1].Name == 'Вася', 'only the one the site has not answered stays')
-- A record no Sidekick took within KEEP goes too.
local idle = {}
S.Put(idle, { Raid = 44, Name = 'Old', Status = 'yes', At = 1 }, 'Коля', now - S.KEEP - 1)
S.Put(idle, { Raid = 44, Name = 'New', Status = 'yes', At = 1 }, 'Коля', now - S.KEEP + 1)
S.Prune(idle, nil, now)
assert(#idle.Signups == 1 and idle.Signups[1].Name == 'New')
local empty = {}
S.Prune(empty, nil, now)
assert(type(empty.Signups) == 'table' and #empty.Signups == 0)

-- The records over the site's data --------------------------------------------------------------------------------------

local site = {
	version = 1, generated = now, uploaded = { signups = now - 3600 },
	raids = { {
		id = 42, title = 'MC', starts = now + 7200, status = 'open', sr = 2,
		signups = {
			{ name = 'Тошка', slug = 'тошка-а', status = 'yes', role = 'healer', group = 2, spec = 'priest_healer' },
			{ name = 'Коля', slug = 'коля-в', status = 'maybe', role = 'dps', group = 0, spec = '' },
			{ name = 'Петя', slug = 'петя-г', status = 'yes', role = 'tank', group = 1, spec = 'warrior_protection' },
		},
		declined = { { name = 'Вася', slug = 'вася-б' } },
		reserves = { { item = 18814, name = 'Тошка', slug = 'тошка-а' }, { item = 17065, name = 'Коля', slug = 'коля-в' },
			{ item = 18203, name = 'Петя', slug = 'петя-г' } },
		hard = { { item = 17076, note = '' } },
		loot = { { boss = 'Magmadar', items = { 18203, 17065, 18814 } }, { boss = 'Garr', items = { 17076, 18264 } } },
		items = {}, awards = {},
	}, {
		id = 43, title = 'Onyxia', starts = now + 1800, status = 'locked', sr = 1, signups = {}, declined = {},
		reserves = { { item = 17078, name = 'Тошка', slug = 'тошка-а' } }, hard = {}, loot = {}, items = {}, awards = {},
	}, {
		id = 41, title = 'BWL', starts = now - 86400, status = 'done', sr = 1, signups = {}, reserves = {}, hard = {},
		items = {}, awards = {},
	} },
}
local before = copy(site)
db = {}
assert(S.WithSignups(site, db) == site, 'no records: the data itself')
-- Тошка changes the answer and spec, Вася comes after all, Коля cannot come, Миша is new; Тошка reserves too
-- much (a hard reserve, an item off the list, past the SR).
S.Put(db, { Raid = 42, Name = 'Тошка', Status = 'maybe', Spec = 'priest_dps', Reserves = { 17076, 99999, 18203, 18264, 17065 },
	At = now }, 'Данпиэль', now + 1)
S.Put(db, { Raid = 42, Name = 'Вася', Status = 'yes', At = now }, 'Данпиэль', now + 2)
S.Put(db, { Raid = 42, Name = 'Коля', Status = 'no', At = now }, 'Данпиэль', now + 3)
S.Put(db, { Raid = 42, Name = 'Миша', Status = 'yes', Spec = 'druid_feralbear', Reserves = {}, At = now }, 'Данпиэль', now + 4)
-- A closed raid keeps its reserves.
S.Put(db, { Raid = 43, Name = 'Тошка', Status = 'yes', Spec = 'priest_healer', Reserves = { 1 }, At = now }, 'Данпиэль', now + 5)
local over = S.WithSignups(site, db)
assert(over ~= site and same(site, before), 'the site data is not changed')
local mc = addon.LootCore.RaidByID(over, 42)
assert(mc.signupsPending == 4)
local names = {}
for i, su in ipairs(mc.signups) do names[i] = su.name end
assert(table.concat(names, ',') == 'Тошка,Петя,Вася,Миша', table.concat(names, ','))
local t = mc.signups[1]
assert(t.status == 'maybe' and t.spec == 'priest_dps' and t.role == 'dps' and t.group == 2 and t.slug == 'тошка-а')
assert(t.pending == db.Signups[1])
assert(mc.signups[2].pending == nil and mc.signups[2].role == 'tank', 'the others as the site has them')
local v = mc.signups[3]
assert(v.status == 'yes' and v.slug == 'вася-б' and v.role == nil and v.spec == '' and v.group == 0)
assert(mc.signups[4].role == 'tank' and mc.signups[4].slug == '')
assert(#mc.declined == 1 and mc.declined[1].name == 'Коля' and mc.declined[1].slug == 'коля-в' and mc.declined[1].pending)
local res = {}
for _, r in ipairs(mc.reserves) do res[#res + 1] = r.name .. ':' .. r.item end
assert(table.concat(res, ',') == 'Петя:18203,Тошка:18203,Тошка:18264', table.concat(res, ','))
local ony = addon.LootCore.RaidByID(over, 43)
assert(#ony.reserves == 1 and ony.reserves[1].item == 17078, 'SR closed: the reserves stay')
assert(ony.signups[1].name == 'Тошка' and ony.signups[1].status == 'yes')
assert(addon.LootCore.RaidByID(over, 41) == addon.LootCore.RaidByID(site, 41))
-- Once Sidekick's upload stamp passes a record, the site's data shows it and it is no longer laid over.
site.uploaded.signups = now + 3
over = S.WithSignups(site, db)
mc = addon.LootCore.RaidByID(over, 42)
assert(mc.signupsPending == 1 and mc.signups[1].pending == nil and mc.signups[4].name == 'Миша')
site.uploaded.signups = now + 10
assert(S.WithSignups(site, db) == site)
S.Prune(db, site, now + 10)
assert(#db.Signups == 0)
site.uploaded.signups = now - 3600

-- Randoms. The name as the site keeps it: the first one, small letters with a capital, letters only.
assert(S.GuestName('тошка') == 'Тошка' and S.GuestName('ЯША-Forever') == 'Яша' and S.GuestName(' pUG Surname') == 'Pug')
assert(S.GuestName('ёжик') == 'Ёжик' and S.GuestName('Ромa') == 'Ромa' and S.GuestName('Élan') == 'Élan')
assert(S.GuestName('Bob2') == nil and S.GuestName('|cffa335ee|Hitem:18814|h[Choker]|h|r') == nil)
assert(S.GuestName('') == nil and S.GuestName(nil) == nil and S.GuestName('-Forever') == nil)
assert(S.GuestName(string.rep('я', 24)) and S.GuestName(string.rep('я', 25)) == nil, 'at most 24 letters')
-- An officer's change of a random's reserves: within the raid's SR, no hard reserves, only the loot list's items
-- (any item without a list), a second click gives one back; none in a raid done.
local mcSite, onySite = addon.LootCore.RaidByID(site, 42), addon.LootCore.RaidByID(site, 43)
local held = S.GuestEdit(mcSite, {}, 18203)
held = S.GuestEdit(mcSite, held, 18264)
assert(same(held, { 18203, 18264 }))
assert(select(2, S.GuestEdit(mcSite, held, 18814)) == 'full' and select(2, S.GuestEdit(mcSite, {}, 17076)) == 'hard')
assert(select(2, S.GuestEdit(mcSite, {}, 99999)) == 'list' and same(S.GuestEdit(mcSite, held, 18203), { 18264 }))
assert(select(2, S.GuestEdit(addon.LootCore.RaidByID(site, 41), {}, 1)) == 'done')
assert(S.OnList(onySite, 12345) and S.OnList(mcSite, 18264) and not S.OnList(mcSite, 12345))
-- The record: a "yes" with the whole set, Guest and the class; SR closed, it lies over the raid at once.
local su = S.GuestSignup(onySite, 'Рандом', { item = 17078 }, 'WARRIOR', now)
assert(su.Guest and su.Class == 'WARRIOR' and su.Status == 'yes' and same(su.Reserves, { 17078 }) and su.At == now)
assert(select(2, S.GuestSignup(onySite, 'Рандом', {}, nil, now)) == 'item')
assert(select(2, S.GuestSignup(addon.LootCore.RaidByID(site, 41), 'Рандом', { item = 1 }, nil, now)) == 'done')
local rec = S.Put(db, su, 'Данпиэль', now + 1)
assert(rec.Guest == true and rec.Class == 'WARRIOR' and rec.Uid == '43:Рандом' and rec.By == 'Данпиэль')
assert(S.Put(db, { Raid = 42, Name = 'Миша', Status = 'yes', At = now, Class = 'MAGE' }, '', now + 1).Class == nil,
	'a class only for a random')
table.remove(db.Signups)
over = S.WithSignups(site, db)
local ony = addon.LootCore.RaidByID(over, 43)
res = {}
for _, r in ipairs(ony.reserves) do res[#res + 1] = r.name .. ':' .. r.item .. ':' .. r.slug end
assert(table.concat(res, ',') == 'Тошка:17078:тошка-а,Рандом:17078:рандом', table.concat(res, ','))
assert(ony.signups[1].guest and ony.signups[1].slug == 'рандом' and ony.signups[1].status == 'yes')
assert(#addon.LootCore.Reserves(ony, 17078) == 2, 'the rolls count the random')
local guests = S.Guests(ony)
assert(#guests == 1 and guests[1].name == 'Рандом' and same(guests[1].reserves, { 17078 }) and guests[1].pending == rec)
assert(#S.Guests(mc) == 0 and select(2, S.GuestSignup(ony, 'Рандом', { item = 17079 }, nil, now)) == 'full')
-- The site's data marks its randoms; the same item again gives it back, a removal is a "no".
site.raids[2].signups = { { name = 'Рандом', slug = 'рандом', status = 'maybe', role = 'dps', group = 0, guest = true } }
site.raids[2].reserves[2] = { item = 17078, name = 'Рандом', slug = 'рандом' }
db.Signups = {}
ony = addon.LootCore.RaidByID(site, 43)
assert(S.Guests(ony)[1].name == 'Рандом' and S.Guests(ony)[1].pending == nil)
su = S.GuestSignup(ony, 'рандом', { item = 17078 }, nil, now + 5)
assert(su.Status == 'maybe' and same(su.Reserves, {}), 'the answer stays, the reserve goes')
S.Put(db, su, 'Данпиэль', now + 6)
ony = addon.LootCore.RaidByID(S.WithSignups(site, db), 43)
assert(#ony.reserves == 1 and ony.signups[1].guest and ony.signups[1].pending)
su = S.GuestSignup(ony, 'Рандом', { remove = true }, nil, now + 7)
assert(su.Status == 'no' and same(su.Reserves, {}))
S.Put(db, su, 'Данпиэль', now + 8)
ony = addon.LootCore.RaidByID(S.WithSignups(site, db), 43)
assert(#ony.signups == 0 and #ony.declined == 1 and ony.declined[1].guest and #S.Guests(ony) == 0)
-- A raid done takes no random's reserves, even from a record kept before.
S.Put(db, { Raid = 41, Name = 'Рандом', Status = 'yes', Reserves = { 1 }, At = now, Guest = true }, '', now + 9)
assert(#addon.LootCore.RaidByID(S.WithSignups(site, db), 41).reserves == 0)
-- Forget drops a record (a random taken back before any upload).
assert(S.Forget(db, 43, 'РАНДОМ') and not S.Find(db, 43, 'Рандом') and not S.Forget(db, 43, 'Рандом'))
db.Signups = {}
site.raids[2].signups, site.raids[2].reserves[2] = {}, nil

-- What a member is told: the coming raids, soonest first, their answer as the site has it and the record kept for them.
local view = S.View(site, db, 'Тошка-Forever')
assert(#view == 2 and view[1].id == 43 and view[2].id == 42, 'not the finished raid; soonest first')
assert(view[1].mine.status == nil and #view[1].mine.reserves == 1, 'reserved without a signup')
local m42 = view[2].mine
assert(m42.status == 'yes' and m42.spec == 'priest_healer' and #m42.reserves == 1 and m42.reserves[1] == 18814)
assert(view[2].held == nil and view[2].loot == site.raids[1].loot and view[2].hard[1].item == 17076)
assert(S.Answer(site.raids[1], 'Вася').status == 'no' and S.Answer(site.raids[1], 'Коля').spec == nil)
assert(S.Answer(site.raids[1], '').status == nil)
S.Put(db, { Raid = 42, Name = 'Тошка', Status = 'no', At = now }, 'Данпиэль', now + 1)
view = S.View(site, db, 'Тошка')
assert(view[2].held == db.Signups[1] and view[2].mine.status == 'yes', 'mine is the site\'s')
site.uploaded.signups = now + 1
assert(S.View(site, db, 'Тошка')[2].held == nil, 'the site has it')
site.uploaded.signups = now - 3600

-- The checks on a member's signup: the sender in the guild, a raid coming, a spec of their class, a few reserves.
local member = { class = 'PRIEST', rank = 4, level = 60 }
local function msg(t)
	local out = { raid = 42, status = 'yes', at = now }
	for k, x in pairs(t) do out[k] = x end
	return out
end
local su, why = S.Check(msg({ spec = 'priest_dps', reserves = { 18203, 18203, 18264 } }), 'Тошка', member, site)
assert(su and su.Raid == 42 and su.Name == 'Тошка' and su.Status == 'yes' and su.Spec == 'priest_dps' and su.At == now)
assert(#su.Reserves == 2 and su.Reserves[1] == 18203 and su.Reserves[2] == 18264, 'the same item once')
su = S.Check(msg({}), 'Тошка', member, site)
assert(su.Spec == nil and su.Reserves == nil, 'left as they are')
assert(select(2, S.Check(msg({}), 'Тошка', nil, site)) == 'guild')
assert(select(2, S.Check(msg({}), nil, member, site)) == 'guild')
assert(select(2, S.Check(msg({ status = 'perhaps' }), 'Тошка', member, site)) == 'bad')
assert(select(2, S.Check(msg({ at = 'soon' }), 'Тошка', member, site)) == 'bad')
assert(select(2, S.Check(msg({ raid = 99 }), 'Тошка', member, site)) == 'raid')
assert(select(2, S.Check(msg({ raid = 41 }), 'Тошка', member, site)) == 'raid', 'a finished raid')
assert(select(2, S.Check(msg({ spec = 'mage_dps' }), 'Тошка', member, site)) == 'spec')
assert(select(2, S.Check(msg({ spec = 'mage_dps' }), 'Тошка', { rank = 4 }, site)) == nil, 'class unknown: any key')
assert(select(2, S.Check(msg({ spec = 'nonsense' }), 'Тошка', { rank = 4 }, site)) == 'spec')
assert(select(2, S.Check(msg({ reserves = { 1, 2, 3, 4 } }), 'Тошка', member, site)) == 'bad')
assert(select(2, S.Check(msg({ reserves = { 0 } }), 'Тошка', member, site)) == 'bad')
su, why = S.Check(msg({ reserves = {} }), 'Тошка', member, site)
assert(su and #su.Reserves == 0 and why == nil)

-- The member's side ----------------------------------------------------------------------------------------------------

local saved = {}
local m = S.Member(saved, 'Тошка-Forever')
assert(saved.signup.Chars['Тошка-Forever'] == m and #m.Raids == 0 and next(m.Pending) == nil)
assert(S.Member(saved, 'Тошка-Forever') == m and S.Member(saved, 'Другой-Forever') ~= m)
local raid = { id = 42, status = 'open', sr = 2, hard = { { item = 17076 } },
	mine = { status = 'yes', spec = 'priest_healer', reserves = { 18814 } } }
local shown = S.Shown(m, raid)
assert(shown.state == 'site' and shown.status == 'yes' and shown.spec == 'priest_healer' and shown.reserves[1] == 18814)
shown.reserves[1] = 1
assert(raid.mine.reserves[1] == 18814, 'a copy')
assert(S.Shown(m, { id = 1, mine = { reserves = {} } }).state == 'none')
assert(S.Shown(m, { id = 1 }).state == 'none')

-- Changes: an answer, a spec, an item to take or give back.
shown = S.Shown(m, raid)
local r = S.Edit(shown, raid, { item = 18203 })
assert(r.Status == 'yes' and r.Spec == 'priest_healer' and #r.Reserves == 2 and r.Reserves[2] == 18203)
assert(#shown.reserves == 1, 'the shown one is not changed')
shown.reserves = r.Reserves
assert(select(2, S.Edit(shown, raid, { item = 18264 })) == 'full')
r = S.Edit(shown, raid, { item = 18814 })
assert(#r.Reserves == 1 and r.Reserves[1] == 18203, 'given back')
assert(select(2, S.Edit(shown, raid, { item = 17076 })) == 'hard')
assert(select(2, S.Edit(shown, { id = 42, status = 'locked', sr = 2 }, { item = 18264 })) == 'closed')
assert(select(2, S.Edit({ reserves = {} }, raid, { item = 18264 })) == 'answer')
assert(select(2, S.Edit({ status = 'no', reserves = {} }, raid, { item = 18264 })) == 'answer')
r = S.Edit(shown, raid, { status = 'no' })
assert(r.Status == 'no' and #r.Reserves == 0 and r.Spec == 'priest_healer')
r = S.Edit({ reserves = {} }, raid, { spec = 'priest_dps' })
assert(r.Status == nil and r.Spec == 'priest_dps', 'a spec before an answer')

-- What goes to the officer: the reserves only while they are open and the answer is not "no".
local out = S.Outgoing({ Raid = 42, Status = 'yes', Spec = 'priest_dps', Reserves = { 1, 2 }, At = now }, raid)
assert(out.Raid == 42 and out.Status == 'yes' and out.Spec == 'priest_dps' and #out.Reserves == 2 and out.At == now)
assert(S.Outgoing({ Raid = 42, Status = 'no', Reserves = {}, At = now }, raid).Reserves == nil)
assert(S.Outgoing({ Raid = 42, Status = 'yes', Reserves = { 1 }, At = now }, { status = 'locked' }).Reserves == nil)
assert(#S.Outgoing({ Raid = 42, Status = 'maybe', At = now }, raid).Reserves == 0)

-- The site shows a signup as sent.
assert(S.Matches({ Status = 'yes', Spec = 'priest_healer', Reserves = { 18814 } }, raid.mine, raid))
assert(not S.Matches({ Status = 'maybe' }, raid.mine, raid))
assert(not S.Matches({ Status = 'yes', Spec = 'priest_dps' }, raid.mine, raid))
assert(not S.Matches({ Status = 'yes', Reserves = { 18203 } }, raid.mine, raid))
assert(S.Matches({ Status = 'yes', Reserves = { 18203 } }, raid.mine, { status = 'locked' }), 'SR closed: as it is')
assert(S.Matches({ Status = 'no', Reserves = {} }, { status = 'no', reserves = {} }, raid))
assert(S.Matches({ Status = 'no', Spec = 'priest_dps' }, { status = 'no', reserves = {} }, raid), 'no spec on a "no"')
assert(not S.Matches({ Status = 'yes' }, nil, raid))

-- Take: the officer's reply settles the player's own signups.
local function reply(raids, uploaded)
	return { kind = 'R', generated = now, uploaded = uploaded or 0, raids = raids }
end
local function rd(id, mine, held)
	return { id = id, status = 'open', sr = 2, hard = {}, loot = {}, items = {}, mine = mine or { reserves = {} }, held = held }
end
m = S.Member({}, 'Тошка-Forever')
m.Pending = {
	[1] = { Raid = 1, Status = 'yes', At = now, State = 'pending' }, -- the raid is gone
	[2] = { Raid = 2, Status = 'yes', Reserves = { 5 }, At = now, State = 'pending' }, -- the site shows it
	[3] = { Raid = 3, Status = 'maybe', At = now, State = 'handed', Officer = 'Данпиэль', Changed = now + 1 }, -- kept
	[4] = { Raid = 4, Status = 'maybe', At = now, State = 'handed', Officer = 'Данпиэль', Changed = now + 1 }, -- newer held
	[5] = { Raid = 5, Status = 'maybe', At = now, State = 'handed', Officer = 'Данпиэль', Changed = now + 1 }, -- uploaded
	[6] = { Raid = 6, Status = 'maybe', At = now, State = 'handed', Officer = 'Данпиэль', Changed = now + 9 }, -- lost
	[7] = { Raid = 7, Status = 'maybe', At = now, State = 'handed', Officer = 'Коля', Changed = now + 1 }, -- another's
	[8] = { Raid = 8, Spec = 'priest_dps', At = now, State = 'draft' },
	[9] = { Raid = 9, Status = 'no', At = now, State = 'refused', Why = 'spec' },
}
local raids = { rd(2, { status = 'yes', reserves = { 5 } }), rd(3, nil, { Status = 'maybe', At = now, Changed = now + 2 }),
	rd(4, nil, { Status = 'yes', At = now + 50, Changed = now + 60 }), rd(5), rd(6), rd(7), rd(8), rd(9) }
S.Take(m, reply(raids, now + 5), 'Данпиэль-Forever', now + 100)
assert(m.Raids == raids and m.At == now + 100 and m.From == 'Данпиэль-Forever' and m.Generated == now and m.Uploaded == now + 5)
assert(m.Pending[1] == nil and m.Pending[2] == nil, 'gone; on the site')
assert(m.Pending[3] and m.Pending[3].State == 'handed' and m.Pending[3].Changed == now + 2, 'kept, the officer\'s Changed')
assert(m.Pending[4] == nil, 'a later signup of the player is kept by the officer')
assert(m.Pending[5] == nil, 'uploaded: the site has answered')
assert(m.Pending[6] and m.Pending[6].State == 'pending', 'the officer lost it: it goes again')
assert(m.Pending[7] and m.Pending[7].State == 'handed', 'another officer\'s')
assert(m.Pending[8].State == 'draft' and m.Pending[9].State == 'refused')
assert(raids[2].heldBy == 'Данпиэль-Forever' and raids[1].heldBy == nil)
-- How each stands now.
assert(S.Shown(m, raids[2]).state == 'handed' and S.Shown(m, raids[2]).rec == m.Pending[3])
m.Pending[3] = nil
local held = S.Shown(m, raids[2])
assert(held.state == 'handed' and held.officer == 'Данпиэль-Forever' and held.status == 'maybe')
raids[2].here = true
assert(S.Shown(m, raids[2]).state == 'saved')
assert(S.Shown(m, raids[5]).state == 'pending' and S.Shown(m, raids[7]).state == 'draft')

-- Old signups nobody settled go.
m.Pending[6].At = now - S.MEMBER_KEEP - 1
m.Pending[10] = 'junk'
S.PruneMember(m, now)
assert(m.Pending[6] == nil and m.Pending[10] == nil and m.Pending[7])

-- The signup that opens by itself: the coming raids the player has not answered, soonest first, each once ----------------

m = S.Member({}, 'Тошка-Forever')
local function at(id, starts, mine, status)
	local r = rd(id, mine)
	r.starts, r.status = starts, status or 'open'
	return r
end
raids = {
	at(1, now + 7200), -- unanswered, later
	at(2, now + 3600, nil, 'locked'), -- unanswered, the soonest: closed reserves do not close the signup
	at(3, now - 60), -- started
	at(4, now + 600, nil, 'done'),
	at(5, now + 900, { status = 'no', reserves = {} }), -- declined on the site
	at(6, now + 900, { status = 'maybe', reserves = {} }), -- signed up on the site
	at(7, now + 900), at(8, now + 900), at(9, now + 900), at(10, now + 900), -- the player's own signups
	at(11, nil),
	at(12, now + 900), -- kept by the officer's own addon
}
m.Pending = {
	[7] = { Raid = 7, Status = 'yes', At = now, State = 'pending' },
	[8] = { Raid = 8, Status = 'yes', At = now, State = 'handed', Officer = 'Данпиэль' },
	[9] = { Raid = 9, Spec = 'priest_dps', At = now, State = 'draft' },
	[10] = { Raid = 10, Status = 'no', At = now, State = 'refused', Why = 'spec' },
}
raids[12].held, raids[12].here = { Status = 'yes', At = now }, true
assert(S.Unanswered(m, raids[1]) and not S.Unanswered(m, raids[5]) and not S.Unanswered(m, raids[7]))
assert(not S.Unanswered(m, raids[12]))
local due = S.Prompt(m, raids, now)
assert(#due == 2 and due[1].id == 2 and due[2].id == 1, 'the soonest first')
-- Shown, they no longer open; the ones no longer coming are forgotten; a raid posted later opens.
m.Prompted = { [3] = true, [4] = true, [77] = true, [1] = true }
S.Prompted(m, raids, now, due)
assert(same(m.Prompted, { [1] = true, [2] = true }), 'only the coming ones are kept')
assert(#S.Prompt(m, raids, now) == 0)
raids[#raids + 1] = at(13, now + 600)
due = S.Prompt(m, raids, now)
assert(#due == 1 and due[1].id == 13)
-- Without a list it only forgets: a raid that started meanwhile, one no longer in the data.
table.remove(raids, 1)
S.Prompted(m, raids, now + 3600)
assert(same(m.Prompted, {}), 'raid 1 left the data, raid 2 started')
m.Prompted = 'junk'
due = S.Prompt(m, raids, now)
assert(#due == 2 and due[1].id == 13 and due[2].id == 2)

-- The cooldown between changes of reserves: a free reserve is filled at any time, a picked one is given back or
-- swapped SR_COOLDOWN after the last change, wherever it was made.
do
	assert(S.SR_COOLDOWN == 300)
	assert(S.Removes({ 1, 2 }, { 2 }) and S.Removes({ 1 }, { 2 }) and not S.Removes({ 1 }, { 1, 2 }) and not S.Removes(nil, { 1 }))
	assert(S.Wait(nil, now) == 0 and S.Wait(0, now) == 0 and S.Wait(now - 100, now) == 200 and S.Wait(now - 400, now) == 0)
	local loot = { { boss = 'B', items = { 1, 2, 3 } } }
	local raid = { id = 7, status = 'open', sr = 2, loot = loot, hard = {},
		mine = { status = 'yes', reserves = { 1 }, srChanged = now - 100 } }
	-- The last change: the site's, the officer's record's, the player's own in game, whichever came last.
	local m = { Pending = {}, SRAt = { [7] = now - 250 } }
	assert(S.LastChange(m, raid) == now - 100 and S.LastChange(nil, raid) == now - 100)
	m.SRAt[7] = now - 50
	assert(S.LastChange(m, raid) == now - 50)
	raid.held = { SRAt = now - 10 }
	assert(S.LastChange(m, raid) == now - 10)
	raid.held = nil
	assert(S.LastChange({ Pending = {} }, { id = 8, mine = { reserves = {} } }) == 0)
	-- The member's view: the free reserve at once, the picked one only after the cooldown; "no" gives all back.
	local shown = S.Shown(m, raid)
	local rec = S.Edit(shown, raid, { item = 2 }, 250)
	assert(rec and same(rec.Reserves, { 1, 2 }))
	local _, why = S.Edit(shown, raid, { item = 1 }, 250)
	assert(why == 'cooldown')
	rec = S.Edit(shown, raid, { item = 1 }, 0)
	assert(rec and #rec.Reserves == 0)
	rec = S.Edit(shown, raid, { status = 'no' }, 250)
	assert(rec and rec.Status == 'no' and #rec.Reserves == 0)

	-- The officer's addon: against the site's last change, then against the record it keeps.
	local sync = { uploaded = { signups = now - 1000 }, raids = { { id = 7, status = 'open', sr = 2, loot = loot, hard = {},
		signups = { { name = 'Тошка', slug = 'toshka', status = 'yes', srChanged = now - 100 } }, declined = {},
		reserves = { { item = 1, name = 'Тошка', slug = 'toshka' } } } } }
	local site = sync.raids[1]
	assert(S.Answer(site, 'тошка').srChanged == now - 100)
	local db = {}
	local fill = { Raid = 7, Name = 'Тошка', Status = 'yes', Reserves = { 1, 2 }, At = now }
	assert(S.Cooldown(fill, site, db, sync) == 0 and fill.SRAt == now, 'a free reserve is filled at once')
	local early = { Raid = 7, Name = 'Тошка', Status = 'yes', Reserves = { 2 }, At = now }
	assert(S.Cooldown(early, site, db, sync) == 200, 'a reserve given back within the cooldown')
	local later = { Raid = 7, Name = 'Тошка', Status = 'yes', Reserves = { 2 }, At = now + 200 }
	assert(S.Cooldown(later, site, db, sync) == 0 and later.SRAt == now + 200)
	local kept = S.Put(db, later, 'Данпиэль', now + 201)
	assert(kept.SRAt == now + 200, 'the record keeps the last change')
	local swap = { Raid = 7, Name = 'Тошка', Status = 'yes', Reserves = { 3 }, At = now + 260 }
	assert(S.Cooldown(swap, site, db, sync) == 240, 'counted from the record kept')
	local keep = { Raid = 7, Name = 'Тошка', Status = 'maybe', Reserves = { 2 }, At = now + 260 }
	assert(S.Cooldown(keep, site, db, sync) == 0 and keep.SRAt == now + 200, 'the same reserves keep the last change')
	local no = { Raid = 7, Name = 'Тошка', Status = 'no', At = now + 260 }
	assert(S.Cooldown(no, site, db, sync) == 0)
	site.status = 'locked'
	assert(S.Cooldown({ Raid = 7, Name = 'Тошка', Status = 'yes', Reserves = { 3 }, At = now + 260 }, site, db, sync) == 0,
		'closed reserves are the site\'s to keep')

	-- The member's own changes are forgotten as their signups are.
	local pm = { Pending = {}, SRAt = { [1] = now - S.MEMBER_KEEP - 1, [2] = now, [3] = 'junk' } }
	S.PruneMember(pm, now)
	assert(pm.SRAt[1] == nil and pm.SRAt[2] == now and pm.SRAt[3] == nil)
end

print('signup core tests passed')
