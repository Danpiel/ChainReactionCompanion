-- InviteCore.lua without the game: the keywords, whom of the sign-ups to invite, and how many invites fit.
local addon = {}
assert(loadfile('LootCore.lua'))('test', addon)
assert(loadfile('InviteCore.lua'))('test', addon)
local Core = addon.InviteCore

-- Keywords: split at commas, semicolons and line breaks, trimmed, small letters (Cyrillic too), no repeats.
local kw = Core.Keywords(' inv, ИНВ ;+\n\nInv ,, пати ')
assert(table.concat(kw, '|') == 'inv|инв|+|пати', table.concat(kw, '|'))
assert(#Core.Keywords('') == 0 and #Core.Keywords(nil) == 0 and #Core.Keywords(' , ; ') == 0)

-- Matches: the whole message, any case, spaces around it allowed.
kw = Core.Keywords('inv, инв, +')
assert(Core.Matches('inv', kw) and Core.Matches(' INV ', kw) and Core.Matches('Инв', kw) and Core.Matches('ИНВ', kw))
assert(Core.Matches('+', kw) and Core.Matches(' + ', kw))
assert(not Core.Matches('inv pls', kw) and not Core.Matches('sinv', kw) and not Core.Matches('++', kw))
assert(not Core.Matches('', kw) and not Core.Matches(nil, kw) and not Core.Matches('inv', {}))

-- Leads (the raid gathering): the keyword alone or leading the line before a space or a mark.
assert(Core.Leads('+', kw) and Core.Leads('+ хил', kw) and Core.Leads('Инв пж', kw) and Core.Leads('inv, rogue', kw))
assert(not Core.Leads('+1', kw) and not Core.Leads('++', kw) and not Core.Leads('sinv', kw) and not Core.Leads('invite me', kw))
assert(not Core.Leads('', kw) and not Core.Leads(nil, kw) and not Core.Leads('+', {}))

-- Plan: sign-up order, one per name; "no" never; "maybe" only when asked; the player and the group are counted as
-- there; offline guild members are listed apart; names not in the roster are invited anyway.
local signups = {
	{ name = 'Тошка', status = 'yes' },
	{ name = 'Данпиэль', status = 'yes' },
	{ name = 'Вася', status = 'maybe' },
	{ name = 'Коля', status = 'no' },
	{ name = 'Петя', status = 'yes' },
	{ name = 'тошка', status = 'yes' }, -- again, another case
	{ name = 'Маша', status = 'yes' },
	{ name = 'Оля', status = 'yes' },
	{ name = '', status = 'yes' },
}
local opts = {
	me = 'данпиэль',
	present = { ['петя'] = true },
	online = { ['тошка'] = true, ['вася'] = true, ['маша'] = false, ['коля'] = true },
}
local p = Core.Plan(signups, opts)
assert(table.concat(p.invite, ',') == 'Тошка,Оля', table.concat(p.invite, ','))
assert(table.concat(p.offline, ',') == 'Маша')
assert(p.present == 2 and p.yes == 5 and p.maybe == 1)
opts.maybe = true
p = Core.Plan(signups, opts)
assert(table.concat(p.invite, ',') == 'Тошка,Вася,Оля' and p.yes == 5 and p.maybe == 1)
p = Core.Plan(nil)
assert(#p.invite == 0 and #p.offline == 0 and p.present == 0 and p.yes == 0)

-- State of a sign-up, for the Raid tab's colours.
assert(Core.State('Данпиэль', opts) == 'me' and Core.State('Петя-Realm', opts) == 'group')
assert(Core.State('Тошка', opts) == 'online' and Core.State('Маша', opts) == 'offline')
assert(Core.State('Оля', opts) == 'unknown')

-- Room: a party of five, a raid of forty, the player counted even alone, unanswered invites held.
assert(Core.Room(0, false) == 4 and Core.Room(1, false) == 4 and Core.Room(3, false, 1) == 1)
assert(Core.Room(5, false) == 0 and Core.Room(4, false, 3) == 0)
assert(Core.Room(6, true) == 34 and Core.Room(40, true) == 0 and Core.Room(10, true, 5) == 25)

print('invite core tests passed')
