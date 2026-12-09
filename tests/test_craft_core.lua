-- CraftCore.lua without the game: the crafts catalog and its search, what each answer to an order needs, the checks
-- on a member's order and answer, the records an officer's addon keeps for CR Sidekick (Uid, replacing, dropping) and
-- how they lie over the site's orders, and a member's own queue: settled by an officer's reply, shown, told of.
function GetLocale() return 'enUS' end
local addon = {}
assert(loadfile('Locale.lua'))('test', addon)
assert(loadfile('LootCore.lua'))('test', addon)
assert(loadfile('CraftCore.lua'))('test', addon)
local C = addon.CraftCore

local NOW = 1764870000
local function sync(t)
	local s = {
		version = 1, generated = NOW - 100, raids = {},
		crafts = {
			professions = { { id = 197, name = 'Портняжное дело' }, { id = 164, name = 'Кузнечное дело' } },
			crafters = {
				{ slug = 'danpiel-evergrowing', name = 'Danpiel', skills = { { profession = 197, skill = 300, max = 300 } } },
				{ slug = 'тошка-ф', name = 'Тошка', skills = { { profession = 197, skill = 260, max = 300 },
					{ profession = 164, skill = 150, max = 225 } } },
			},
			recipes = {
				{ id = 99903, profession = 197, name = 'Плащ из рунной ткани', nameEn = 'Runecloth Cloak', item = 13860,
					search = 'плащ из рунной ткани runecloth cloak', crafters = { 'danpiel-evergrowing', 'тошка-ф' } },
				{ id = 99904, profession = 197, name = 'Сумка из рунной ткани', nameEn = 'Runecloth Bag', item = 14046,
					search = 'сумка из рунной ткани runecloth bag', crafters = { 'тошка-ф' } },
				{ id = 99905, profession = 164, name = 'Ёжиковый молот', nameEn = 'Hedgehog Hammer', item = 0,
					search = 'ёжиковый молот hedgehog hammer', crafters = { 'тошка-ф' } },
				{ id = 99906, profession = 164, name = 'Железная пряжка', nameEn = 'Iron Buckle', item = 7071,
					crafters = { 'тошка-ф' } }, -- no search: made from the names
			},
		},
		orders = {
			{ id = 42, recipe = 99903, name = 'Плащ из рунной ткани', profession = 197, crafter = 'danpiel-evergrowing',
				crafterName = 'Danpiel', forSlug = 'тошка-ф', forName = 'Тошка', note = 'к пятнице', status = 'open',
				at = NOW - 3000, updated = NOW - 3000 },
			{ id = 41, recipe = 99904, name = 'Сумка из рунной ткани', profession = 197, crafter = 'тошка-ф',
				crafterName = 'Тошка', forSlug = 'коля-к', forName = 'Коля', note = '', status = 'accepted',
				at = NOW - 5000, updated = NOW - 4000 },
			{ id = 40, recipe = 99904, name = 'Сумка из рунной ткани', profession = 197, crafter = 'тошка-ф',
				crafterName = 'Тошка', forSlug = 'danpiel-evergrowing', forName = 'Danpiel', note = '', status = 'done',
				at = NOW - 9000, updated = NOW - 8000 },
		},
		uploaded = { orders = NOW - 500 },
	}
	for k, v in pairs(t or {}) do s[k] = v end
	return s
end

-- The catalog: read once per data, empty without one; the site's search line, or one made from the names.
local s = sync()
local crafts = C.Crafts(s)
assert(crafts == C.Crafts(s), 'read once')
assert(#crafts.recipes == 4 and crafts.byId[99903].name == 'Плащ из рунной ткани' and crafts.professions[164] == 'Кузнечное дело')
assert(crafts.crafters['тошка-ф'].skills[164].skill == 150 and crafts.byId[99906].search == 'железная пряжка iron buckle')
assert(#C.Crafts(nil).recipes == 0 and #C.Crafts({ version = 1, raids = {} }).recipes == 0, 'an older Sidekick sends none')
assert(#C.Crafts(sync({ crafts = { recipes = { { id = 'x' }, 'junk', { id = 5, crafters = { 1, 'a' } } } } })).recipes == 1)

-- The search: every word, either language, any case (Cyrillic too, "ё" as "е"); an item; the first few and the count.
local function ids(list)
	local out = {}
	for i, r in ipairs(list) do out[i] = r.id end
	return table.concat(out, ',')
end
local found, total = C.Search(crafts, 'РУННОЙ ткани', 0)
assert(ids(found) == '99903,99904' and total == 2)
assert(ids((C.Search(crafts, 'runecloth CLOAK', 0))) == '99903')
assert(ids((C.Search(crafts, 'ежиковый', 0))) == '99905' and ids((C.Search(crafts, 'ЁЖИК', 0))) == '99905')
assert(ids((C.Search(crafts, 'buckle', 0))) == '99906')
assert(ids((C.Search(crafts, '', 14046))) == '99904', 'by the item made')
assert(ids((C.Search(crafts, 'плащ', 99999))) == '99903', 'no recipe makes the item: by its name')
assert(#C.Search(crafts, '', 0) == 0 and #C.Search(crafts, 'нет такого', 0) == 0)
found, total = C.Search(crafts, 'r', 0, 1)
assert(#found == 1 and total == 4, 'the first max, and how many')
local r = C.Result(crafts, crafts.byId[99903])
assert(r.id == 99903 and r.item == 13860 and #r.crafters == 2 and r.crafters[1].name == 'Danpiel' and r.crafters[1].skill == 300)
assert(r.crafters[2].slug == 'тошка-ф' and r.crafters[2].skill == 260, 'the skill in the recipe\'s profession')
-- What the player typed: words, an item link (by the item, its name kept), an item id; at most QUERY_MAX characters.
local text, item = C.Query('  плащ  ')
assert(text == 'плащ' and item == 0)
text, item = C.Query('|cff1eff00|Hitem:13860::::::::60:::::|h[Runecloth Cloak]|h|r')
assert(text == 'Runecloth Cloak' and item == 13860)
text, item = C.Query('13860')
assert(text == '' and item == 13860)
assert(C.Chars(C.Query(string.rep('ж', 80))) == C.QUERY_MAX)
assert(C.Chars('плащ') == 4 and C.Cut('плащ', 2) == 'пл' and C.Cut('abc', 5) == 'abc')
assert(C.Fold('ЁЖ Ёж ёж') == 'еж еж еж')

-- What an answer needs: the crafter accepts, makes, declines; the asker cancels; only from the statuses the site allows.
local o42 = C.OrderByID(s, 42)
assert(C.Allowed(o42, 'accepted', 'Danpiel') and C.Allowed(o42, 'declined', 'danpiel-Realm'))
assert(C.Allowed(o42, 'done', 'Danpiel'), 'done from open too, as the site takes it')
assert(not C.Allowed(o42, 'accepted', 'Тошка') and C.Allowed(o42, 'cancelled', 'тошка'))
assert(not C.Allowed(o42, 'cancelled', 'Danpiel') and not C.Allowed(o42, 'open', 'Danpiel') and not C.Allowed(nil, 'done', 'X'))
local o41 = C.OrderByID(s, 41)
assert(C.Allowed(o41, 'done', 'Тошка') and C.Allowed(o41, 'declined', 'Тошка') and not C.Allowed(o41, 'accepted', 'Тошка'))
assert(not C.Allowed(C.OrderByID(s, 40), 'cancelled', 'Danpiel'), 'a done order is done')

-- An officer's checks of a member's order: the sender in the guild, the recipe in the catalog, a crafter who knows it
-- and is not the sender, a note of at most 100 characters, not too many waiting for the site.
local db = {}
local member = { class = 'MAGE' }
local function order(t)
	local m = { recipe = 99903, crafter = 'danpiel-evergrowing', at = NOW - 10, note = 'к пятнице' }
	for k, v in pairs(t or {}) do m[k] = v end
	return m
end
local o, why = C.Check(order(), 'Тошка', member, crafts, db, s)
assert(o and o.Name == 'Тошка' and o.Recipe == 99903 and o.Crafter == 'danpiel-evergrowing' and o.Note == 'к пятнице' and o.At == NOW - 10)
o, why = C.Check(order(), 'Тошка', nil, crafts, db, s)
assert(not o and why == 'guild')
assert(select(2, C.Check(order({ recipe = 1 }), 'Тошка', member, crafts, db, s)) == 'recipe')
assert(select(2, C.Check(order({ crafter = 'коля-к' }), 'Тошка', member, crafts, db, s)) == 'crafter')
assert(select(2, C.Check(order({ recipe = 99904, crafter = 'тошка-ф' }), 'Тошка', member, crafts, db, s)) == 'self',
	'not from oneself')
assert(select(2, C.Check(order({ note = string.rep('ж', 101) }), 'Тошка', member, crafts, db, s)) == 'note')
assert(C.Check(order({ note = string.rep('ж', 100) }), 'Тошка', member, crafts, db, s), '100 Cyrillic characters fit')
assert(select(2, C.Check(order({ at = 'x' }), 'Тошка', member, crafts, db, s)) == 'bad')

-- The records: Uid o:<Name>:<At>, the same order again changes nothing, Changed when stored, By the officer.
o = C.Check(order(), 'Тошка', member, crafts, db, s)
local rec, changed = C.PutNew(db, o, 'Данпиэль', NOW)
assert(changed and rec.Uid == 'o:Тошка:' .. (NOW - 10) and rec.Kind == 'new' and rec.Changed == NOW and rec.By == 'Данпиэль')
assert(rec.Recipe == 99903 and rec.Crafter == 'danpiel-evergrowing' and rec.Note == 'к пятнице' and rec.Name == 'Тошка')
rec, changed = C.PutNew(db, o, 'Данпиэль', NOW + 5)
assert(not changed and rec.Changed == NOW and #db.Orders == 1, 'a retry')
-- Too many waiting for the site: refused, but the same order again is not a new one.
for i = 1, C.HELD_MAX - 1 do C.PutNew(db, { Name = 'Тошка', Recipe = 99903, Crafter = 'danpiel-evergrowing', Note = '', At = NOW + i }, 'Д', NOW) end
assert(select(2, C.Check(order({ at = NOW + 100 }), 'Тошка', member, crafts, db, s)) == 'many')
assert(C.Check(order({ at = NOW + 1, note = '' }), 'Тошка', member, crafts, db, s), 'a retry is not one more')
assert(C.Check(order({ at = NOW + 100, recipe = 99905, crafter = 'тошка-ф' }), 'Коля', member, crafts, db, s), 'per character')
db.Orders = { rec }

-- An answer: the order in the site's data, the crafter or the asker, a status that allows it.
local mv
mv, why = C.CheckMove({ order = 42, status = 'accepted', at = NOW }, 'Danpiel', member, s)
assert(mv and mv.Name == 'Danpiel' and mv.Order == 42 and mv.Status == 'accepted' and mv.At == NOW)
assert(select(2, C.CheckMove({ order = 99, status = 'accepted', at = NOW }, 'Danpiel', member, s)) == 'order')
assert(select(2, C.CheckMove({ order = 42, status = 'accepted', at = NOW }, 'Тошка', member, s)) == 'who')
assert(select(2, C.CheckMove({ order = 42, status = 'cancelled', at = NOW }, 'Danpiel', member, s)) == 'who')
assert(C.CheckMove({ order = 42, status = 'done', at = NOW }, 'Danpiel', member, s), 'done from open, as the site takes it')
assert(select(2, C.CheckMove({ order = 40, status = 'declined', at = NOW }, 'Тошка', member, s)) == 'status')
assert(select(2, C.CheckMove({ order = 42, status = 'open', at = NOW }, 'Danpiel', member, s)) == 'bad')
assert(select(2, C.CheckMove({ order = 42, status = 'accepted', at = NOW }, 'Danpiel', nil, s)) == 'guild')
assert(C.CheckMove({ order = 42, status = 'cancelled', at = NOW }, 'тошка', member, s), 'the asker cancels')
-- Uid m:<Order>:<Name>; a later answer of the same character replaces the record, an older one does not.
rec, changed = C.PutMove(db, mv, 'Данпиэль', NOW + 1)
assert(changed and rec.Uid == 'm:42:Danpiel' and rec.Kind == 'move' and rec.Status == 'accepted' and rec.Changed == NOW + 1)
rec, changed = C.PutMove(db, { Name = 'Danpiel', Order = 42, Status = 'declined', At = NOW + 30 }, 'Данпиэль', NOW + 31)
assert(changed and rec.Status == 'declined' and rec.Changed == NOW + 31 and #db.Orders == 2, 'replaced')
assert(not select(2, C.PutMove(db, { Name = 'Danpiel', Order = 42, Status = 'accepted', At = NOW }, 'Д', NOW + 40)), 'older')
assert(not select(2, C.PutMove(db, { Name = 'Danpiel', Order = 42, Status = 'declined', At = NOW + 30 }, 'Д', NOW + 40)))
assert(C.Find(db, 'm:42:Danpiel').Status == 'declined' and C.PendingCount(db, s) == 2)

-- Laid over the site's orders: an order kept but not on the site comes first (newest) with id 0, an answer kept goes
-- with its order; For picks a character's.
local over = C.Overlay(s, db)
assert(#over == 4 and over[1].id == 0 and over[1].forName == 'Тошка' and over[1].crafterName == 'Danpiel')
assert(over[1].name == 'Плащ из рунной ткани' and over[1].status == 'open' and over[1].held[1].Status == 'new')
assert(over[1].uid == 'o:Тошка:' .. (NOW - 10))
assert(over[2].id == 42 and #over[2].held == 1 and over[2].held[1].Status == 'declined' and over[2].held[1].Name == 'Danpiel')
assert(s.orders[1].held == nil, 'the site\'s data stays as it is')
local mine = C.For(over, 'Коля')
assert(#mine == 1 and mine[1].id == 41)
assert(#C.For(over, 'тошка') == 4 and #C.For(over, 'Danpiel') == 3)

-- Dropped once the site has them (uploaded.orders at least Changed), or KEEP after Changed, or broken.
db.Orders[#db.Orders + 1] = { Uid = 'o:Коля:1', Kind = 'new', Name = 'Коля', Changed = NOW - C.KEEP - 1 }
db.Orders[#db.Orders + 1] = { Kind = 'new', Name = 'Коля', Changed = NOW }
db.Orders[#db.Orders + 1] = 'junk'
C.Prune(db, s, NOW)
assert(#db.Orders == 2)
C.Prune(db, sync({ uploaded = { orders = NOW + 5 } }), NOW)
assert(#db.Orders == 1 and db.Orders[1].Uid == 'm:42:Danpiel', 'the order is on the site; the later answer is not')
C.Prune(db, sync({ uploaded = { orders = NOW + 31 } }), NOW)
assert(#db.Orders == 0)
assert(C.Remove(db, 'nothing') == false)

-- A member's side: the queue. An order's At is unique (it names the order); an answer replaces the one to the same order.
local saved = {}
local m = C.Member(saved, 'Тошка-Forever')
assert(saved.craft.Chars['Тошка-Forever'] == m and #m.Orders == 0 and next(m.Queue) == nil)
local e1 = C.QueueNew(m, { Recipe = 99903, Crafter = 'danpiel-evergrowing', Note = 'к пятнице', Name = 'Плащ из рунной ткани',
	CrafterName = 'Danpiel', Profession = 197, ProfessionName = 'Портняжное дело' }, NOW)
local e2 = C.QueueNew(m, { Recipe = 99904, Crafter = 'тошка-ф', Note = '', Name = 'Сумка' }, NOW)
assert(e1.At == NOW and e2.At == NOW + 1 and m.Queue['o:' .. NOW] == e1 and e1.State == 'pending')
local e3 = C.QueueMove(m, { Order = 42, Status = 'cancelled', Name = 'Плащ' }, NOW + 2)
assert(m.Queue['m:42'] == e3 and e3.Kind == 'move' and e3.At == NOW + 2)
assert(C.QueueKey(m, { what = 'o', ref = 99903, at = NOW }) == 'o:' .. NOW)
assert(C.QueueKey(m, { what = 'o', ref = 99904, at = NOW }) == nil, 'not that recipe')
assert(C.QueueKey(m, { what = 'm', ref = 42, at = NOW + 2 }) == 'm:42' and C.QueueKey(m, { what = 'm', ref = 42, at = NOW }) == nil)
-- Shown before any reply: the orders waiting to go, newest first.
local view = C.View(m.Orders, m, 'Тошка', false)
assert(#view.mine == 2 and view.mine[1].at == NOW + 1 and view.mine[2].state == 'pending' and view.mine[2].key == 'o:' .. NOW)
assert(view.mine[2].professionName == 'Портняжное дело' and view.mine[2].crafterName == 'Danpiel')
-- Handed to the officer Данпиэль: its reply shows the order it keeps (id 0, held) and the site's orders.
e1.State, e1.Officer, e1.Changed = 'handed', 'Данпиэль', NOW + 5
e3.State, e3.Officer, e3.Changed = 'handed', 'Данпиэль', NOW + 6
local reply = { uploaded = NOW - 500, generated = NOW - 100, professions = { [197] = 'Портняжное дело' }, orders = {
	{ id = 0, recipe = 99903, name = 'Плащ из рунной ткани', profession = 197, crafter = 'danpiel-evergrowing',
		crafterName = 'Danpiel', forName = 'Тошка', note = 'к пятнице', status = 'open', at = NOW, updated = NOW,
		held = { { Name = 'Тошка', Status = 'new', At = NOW, Changed = NOW + 5 } } },
	{ id = 42, recipe = 99903, name = 'Плащ из рунной ткани', profession = 197, crafter = 'danpiel-evergrowing',
		crafterName = 'Danpiel', forName = 'Тошка', note = '', status = 'open', at = NOW - 3000, updated = NOW - 3000,
		held = { { Name = 'Тошка', Status = 'cancelled', At = NOW + 2, Changed = NOW + 6 } } },
	{ id = 41, recipe = 99904, name = 'Сумка из рунной ткани', profession = 197, crafter = 'тошка-ф', crafterName = 'Тошка',
		forName = 'Коля', note = '', status = 'open', at = NOW - 5000, updated = NOW - 5000, held = {} },
} }
C.Settle(m, reply, 'Данпиэль', 'Тошка', NOW + 10)
assert(m.Queue['o:' .. NOW] and m.Queue['m:42'], 'the officer still keeps both')
assert(m.From == 'Данпиэль' and m.Uploaded == NOW - 500 and m.Professions[197] == 'Портняжное дело' and m.At == NOW + 10)
view = C.View(m.Orders, m, 'Тошка', false)
assert(#view.mine == 3 and #view.toMe == 1, 'the order kept, the one waiting to go, the site\'s')
local kept, waiting, site
for _, it in ipairs(view.mine) do
	if it.id == 0 and it.state == 'handed' then kept = it end
	if it.id == 0 and it.state == 'pending' then waiting = it end
	if it.id == 42 then site = it end
end
assert(kept and kept.officer == 'Данпиэль' and kept.key == nil, 'handed: no withdrawing')
assert(waiting and waiting.key == 'o:' .. (NOW + 1))
assert(site and site.status == 'open' and site.move.Status == 'cancelled' and site.move.state == 'handed')
assert(view.toMe[1].id == 41 and C.Waiting(view) == 1)
-- The upload came and the site has them: the cancel shows on the site, the order became id 43.
reply.uploaded = NOW + 20
reply.orders[1] = { id = 43, recipe = 99903, name = 'Плащ из рунной ткани', profession = 197, crafter = 'danpiel-evergrowing',
	crafterName = 'Danpiel', forName = 'Тошка', note = 'к пятнице', status = 'open', at = NOW, updated = NOW + 15, held = {} }
reply.orders[2].status, reply.orders[2].held = 'cancelled', {}
C.Settle(m, reply, 'Данпиэль', 'Тошка', NOW + 30)
assert(not m.Queue['o:' .. NOW] and not m.Queue['m:42'] and m.Queue['o:' .. (NOW + 1)], 'settled')
-- An officer that lost a record before any upload: it goes again.
e2.State, e2.Officer, e2.Changed = 'handed', 'Данпиэль', NOW + 40
C.Settle(m, reply, 'Данпиэль', 'Тошка', NOW + 50)
assert(e2.State == 'pending' and m.Queue['o:' .. (NOW + 1)])
-- Handed to another officer: that one's reply settles it, not this one's.
e2.State, e2.Officer = 'handed', 'Другой'
C.Settle(m, reply, 'Данпиэль', 'Тошка', NOW + 60)
assert(e2.State == 'handed')

-- What changed since last seen: nothing the first time, then each order accepted, done or declined.
local seen = { id = 43, name = 'Плащ из рунной ткани', crafterName = 'Danpiel', status = 'open' }
local function told(status)
	seen.status = status
	return C.Changes(m, { mine = { seen }, toMe = {} })
end
m.Seen = nil
assert(#told('open') == 0 and m.Seen[43] == 'open', 'the first time only notes')
assert(#told('open') == 0)
local c = told('accepted')
assert(#c == 1 and c[1].name == 'Плащ из рунной ткани' and c[1].status == 'accepted' and c[1].crafterName == 'Danpiel')
assert(#told('accepted') == 0 and #told('done') == 1 and #told('cancelled') == 0, 'a cancel is the player\'s own')

-- Pruned: entries nobody settled within MEMBER_KEEP.
C.PruneMember(m, NOW + C.MEMBER_KEEP + 5)
assert(next(m.Queue) == nil)

print('craft core tests passed')
