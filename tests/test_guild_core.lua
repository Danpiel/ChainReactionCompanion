-- GuildCore.lua without the game. Runs in English, then again with a Russian client's GetLocale.
local LOCALE = ... or 'enUS'
function GetLocale() return LOCALE end
local function tr(en, ru) return LOCALE == 'ruRU' and ru or en end
local addon = {}
assert(loadfile('Locale.lua'))('test', addon)
assert(addon.Locale == LOCALE)
assert(loadfile('LootCore.lua'))('test', addon)
assert(loadfile('GuildCore.lua'))('test', addon)
local Core = addon.GuildCore

local function copy(t, changes)
	local c = {}
	for k, v in pairs(t) do c[k] = v end
	for k, v in pairs(changes or {}) do c[k] = v end
	return c
end

-- Names and texts as the game prints them: no links, colours, brackets or realm.
assert(Core.Name('|cff00ff00|Hplayer:Тошка-Realm:1|h[Тошка]|h|r') == 'Тошка')
assert(Core.Name('[Вася]') == 'Вася' and Core.Name(' Коля-Сервер ') == 'Коля' and Core.Name(nil) == '')
assert(Core.Text('|cffffd100Старший офицер|r ') == 'Старший офицер')
assert(Core.Cut('Огненные Недра', 4) == 'Огне' and Core.Cut('abc', 5) == 'abc' and Core.Cut(nil, 3) == '')

-- Format strings: plain, positional, Russian declension and plural forms; names do not swallow the text after them.
local v = Core.Parser('%s has been kicked out of the guild by %s.')('Тошка has been kicked out of the guild by Данпиэль.')
assert(v[1] == 'Тошка' and v[2] == 'Данпиэль')
assert(Core.Parser('%s has been kicked out of the guild by %s.')('Тошка has joined the guild.') == nil)
v = Core.Parser('%2$s исключает %1$s из гильдии.')('Данпиэль исключает Тошка из гильдии.')
assert(v[1] == 'Тошка' and v[2] == 'Данпиэль')
v = Core.Parser('%s повышает |3-3(%s) до звания %s.')('Данпиэль повышает Тошку до звания Старший офицер.')
assert(v[1] == 'Данпиэль' and v[2] == 'Тошку' and v[3] == 'Старший офицер')
v = Core.Parser('%s has promoted %s to %s.')('Данпиэль has promoted Тошка to Officer to be.')
assert(v[1] == 'Данпиэль' and v[2] == 'Тошка' and v[3] == 'Officer to be')
v = Core.Parser('%d |4день:дня:дней; назад: %s (100%%)')('3 дня назад: Вася (100%)')
assert(v[1] == 3 and v[2] == 'Вася')
assert(Core.Parser(nil) == nil and Core.Parser('') == nil)

-- Roster messages: English where the game has no string, each kind with its name, actor and rank.
local en = Core.RosterParsers({})
local ev = Core.ParseRoster(en, 'Тошка has been kicked out of the guild by Данпиэль.')
assert(ev.Kind == 'kick' and ev.Name == 'Тошка' and ev.Actor == 'Данпиэль' and ev.Rank == '')
ev = Core.ParseRoster(en, 'Данпиэль has promoted Тошка to Officer.')
assert(ev.Kind == 'promote' and ev.Name == 'Тошка' and ev.Actor == 'Данпиэль' and ev.Rank == 'Officer')
ev = Core.ParseRoster(en, 'Данпиэль has demoted Тошка to |cffffffffRaider|r.')
assert(ev.Kind == 'demote' and ev.Name == 'Тошка' and ev.Rank == 'Raider')
ev = Core.ParseRoster(en, 'You have invited Вася-Realm to join your guild.')
assert(ev.Kind == 'invite' and ev.Name == 'Вася' and ev.Actor == '')
ev = Core.ParseRoster(en, '|Hplayer:Коля-Realm:12|h[Коля]|h has joined the guild.')
assert(ev.Kind == 'join' and ev.Name == 'Коля' and ev.Actor == '')
assert(Core.ParseRoster(en, 'Коля has left the guild.').Kind == 'leave')
assert(Core.ParseRoster(en, 'Коля rolls 5 (1-100)') == nil)
assert(Core.ParseRoster(en, 'The whole raid has left the guild.') == nil) -- not a character's name
-- Forever's names have surnames.
ev = Core.ParseRoster(en, 'Sarkicist Ion has promoted Ты Жив to Officer.')
assert(ev.Kind == 'promote' and ev.Actor == 'Sarkicist Ion' and ev.Name == 'Ты Жив' and ev.Rank == 'Officer')
assert(Core.ParseRoster(en, 'Ты Жив has joined the guild.').Name == 'Ты Жив')
-- The client's strings take the place of the English ones, positional forms too.
local ru = Core.RosterParsers({ ERR_GUILD_JOIN_S = '%s вступает в гильдию.', ERR_GUILD_REMOVE_SS = '%2$s исключает из гильдии |3-1(%1$s).' })
ev = Core.ParseRoster(ru, 'Данпиэль исключает из гильдии Тошка.')
assert(ev.Kind == 'kick' and ev.Name == 'Тошка' and ev.Actor == 'Данпиэль')
assert(Core.ParseRoster(ru, 'Вася вступает в гильдию.').Kind == 'join')
assert(Core.ParseRoster(ru, 'Вася has joined the guild.') == nil)

-- The guild data sits next to loot, apart from collections.
local saved = { loot = { Version = 1 }, collections = { x = 1 } }
local db = Core.DB(saved)
assert(saved.guild == db and db.Version == 1 and db.Counter == 0 and #db.Roster == 0 and #db.BankLog == 0)
assert(db.Bank == nil and db.Calendar == nil and saved.loot.Version == 1 and saved.collections.x == 1)
assert(Core.DB(saved) == db)

-- Roster changes: the same kind and name within 60 s is one.
local rec, added = Core.RecordRoster(db, { Kind = 'kick', Name = 'Тошка', Actor = 'Данпиэль', Rank = '', Guild = 'Chain Reaction' },
	'Player-1-ABC', 1000000)
assert(added and rec.Uid == 'Player-1-ABC-1000000-1' and rec.At == 1000000 and rec.Guild == 'Chain Reaction' and rec.Actor == 'Данпиэль')
local again, twice = Core.RecordRoster(db, { Kind = 'kick', Name = 'тошка', Guild = 'Chain Reaction' }, 'Player-1-ABC', 1000060)
assert(not twice and again == rec and #db.Roster == 1)
assert(select(2, Core.RecordRoster(db, { Kind = 'leave', Name = 'Тошка' }, 'P', 1000010)))
assert(select(2, Core.RecordRoster(db, { Kind = 'kick', Name = 'Тошка' }, 'P', 1000061)))
assert(#db.Roster == 3 and db.Counter == 3 and db.Roster[2].Actor == '' and db.Roster[2].Rank == '' and db.Roster[3].Uid == 'P-1000061-3')

-- Bank log entries: ages in whole hours ago, items from links, money entries on tab 0.
assert(Core.Age(1, 2, 3, 4) == ((365 + 60 + 3) * 24 + 4) * 3600 and Core.Age() == 0)
local link = '|cffffffff|Hitem:13444::::::::60:::::|h[Major Mana Potion]|h|r'
local cap = 2000000
local e = Core.ItemEntry(1, cap, 'withdraw', 'Тошка-Realm', link, 5, nil, nil, 0, 0, 1, 2)
assert(e.Tab == 1 and e.Kind == 'withdraw' and e.Name == 'Тошка' and e.Item == 13444 and e.ItemName == 'Major Mana Potion' and
	e.Count == 5 and e.Money == 0 and e.ToTab == 0 and e.At == cap - 26 * 3600)
local m = Core.ItemEntry(2, cap, 'move', 'Вася', link, 3, 1, 3, 0, 0, 0, 0)
assert(m.Tab == 1 and m.ToTab == 3 and m.Kind == 'move' and m.At == cap)
assert(Core.ItemEntry(1, cap, 'deposit', 'X', 13444, 1).Item == 13444)
assert(Core.ItemEntry(1, cap, 'withdraw', 'X', nil, 1) == nil and Core.ItemEntry(1, cap, 'unknown', 'X', link, 1) == nil)
local d = Core.MoneyEntry(cap, 'deposit', 'Коля', 50000, 0, 0, 0, 1)
assert(d.Tab == 0 and d.Kind == 'depositMoney' and d.Item == 0 and d.ItemName == '' and d.Count == 0 and d.Money == 50000 and
	d.ToTab == 0 and d.At == cap - 3600)
assert(Core.MoneyEntry(cap, 'withdraw', 'Коля', 1).Kind == 'withdrawMoney' and Core.MoneyEntry(cap, 'repair', 'Коля', 1).Kind == 'repair')
assert(Core.MoneyEntry(cap, 'buyTab', 'Коля', 1).Kind == 'buyTab' and Core.MoneyEntry(cap, 'withdrawForTab', 'Коля', 1).Kind == 'buyTab')
assert(Core.MoneyEntry(cap, 'depositSummary', '', 1).Kind == 'depositMoney' and Core.MoneyEntry(cap, 'nonsense', 'Коля', 1) == nil)

-- Uids: a hash of the fields and the hour.
local u = Core.BankUid(e)
assert(u:match('^b1%-' .. string.rep('%x', 16) .. '$') and Core.BankUid(copy(e)) == u)
assert(Core.BankUid(copy(e, { Count = 6 })) ~= u and Core.BankUid(copy(e, { Name = 'Вася' })) ~= u)
assert(Core.BankUid(copy(e, { At = e.At + 1000 })) == u) -- the same hour
assert(Core.BankUid(copy(e, { At = e.At + 2000 })) ~= u) -- the next hour
assert(Core.BankUid(copy(e, { ItemName = 'other' })) == u)

-- Merging captures of the log: an entry seen again (an hour older to the game) is the one already there; two equal
-- transactions in one capture are two entries.
local bdb = Core.DB({})
local c1 = 2000000
local function withdraw(c, hours) return Core.ItemEntry(1, c, 'withdraw', 'Тошка', link, 5, nil, nil, 0, 0, 0, hours) end
local new = Core.MergeBankLog(bdb, { withdraw(c1, 2), withdraw(c1, 2), Core.MoneyEntry(c1, 'repair', 'Вася', 1234, 0, 0, 0, 0) }, c1)
assert(#new == 3 and #bdb.BankLog == 3 and bdb.BankLog[2].Uid == bdb.BankLog[1].Uid .. '-2' and bdb.BankLog[3].Uid:match('^b1%-'))
local c2 = c1 + 3000
new = Core.MergeBankLog(bdb, { withdraw(c2, 3), withdraw(c2, 3), Core.MoneyEntry(c2, 'repair', 'Вася', 1234, 0, 0, 0, 1),
	Core.ItemEntry(1, c2, 'deposit', 'Коля', link, 20, nil, nil, 0, 0, 0, 0) }, c2)
assert(#new == 1 and new[1].Kind == 'deposit' and new[1].Name == 'Коля' and #bdb.BankLog == 4)
local c3 = c2 + 600
new = Core.MergeBankLog(bdb, { withdraw(c3, 3), withdraw(c3, 3), withdraw(c3, 0) }, c3)
assert(#new == 1 and new[1].At == c3 and #bdb.BankLog == 5)
-- Old entries (their months and days rough) still match; entries older than 60 days are not added.
local old = Core.MergeBankLog(bdb, { Core.MoneyEntry(c3, 'deposit', 'Давний', 7, 0, 1, 10, 0) }, c3)
assert(#old == 1)
assert(#Core.MergeBankLog(bdb, { Core.MoneyEntry(c3 + 86400 * 2, 'deposit', 'Давний', 7, 0, 1, 12, 5) }, c3 + 86400 * 2) == 0)
assert(#Core.MergeBankLog(bdb, { Core.MoneyEntry(c3, 'deposit', 'Старый', 1, 0, 2, 2, 0) }, c3) == 0)
assert(#bdb.BankLog == 6)

-- The guild's event log (GetGuildEventInfo): each type as a roster change, whole names, a rank only for promotions
-- and demotions, the time of the read kept apart.
local lc = 3000000
local le = Core.LogEntry(lc, 'invite', 'Sarkicist Ion', 'Ты Жив', 'Глава гильдии', 0, 0, 17, 0)
assert(le.Kind == 'invite' and le.Actor == 'Sarkicist Ion' and le.Name == 'Ты Жив' and le.Rank == '' and
	le.At == lc - 17 * 86400 and le.Seen == lc and le.Uid == nil and le.Guild == nil)
le = Core.LogEntry(lc, 'join', 'Ты Жив', nil, 'Новичок', 0, 0, 0, 2)
assert(le.Kind == 'join' and le.Name == 'Ты Жив' and le.Actor == '' and le.Rank == '' and le.At == lc - 7200)
le = Core.LogEntry(lc, 'promote', 'Данпиэль', 'Тошка-Realm', '|cffffffffОфицер|r', 0, 0, 0, 0)
assert(le.Kind == 'promote' and le.Actor == 'Данпиэль' and le.Name == 'Тошка' and le.Rank == 'Офицер' and le.At == lc)
assert(Core.LogEntry(lc, 'demote', 'Данпиэль', 'Тошка', 'Рейдер').Rank == 'Рейдер')
le = Core.LogEntry(lc, 'remove', 'Данпиэль', 'Тошка', 'Рейдер', 0, 0, 1, 0)
assert(le.Kind == 'kick' and le.Actor == 'Данпиэль' and le.Name == 'Тошка' and le.Rank == '')
le = Core.LogEntry(lc, 'quit', 'Петя', nil, 'Рейдер')
assert(le.Kind == 'leave' and le.Name == 'Петя' and le.Actor == '' and le.At == lc)
assert(Core.LogEntry(lc, 'invite', nil, 'Вася').Actor == '') -- an actor the log lost
assert(Core.LogEntry(lc, 'motd', 'Петя') == nil and Core.LogEntry(lc, 'join', '') == nil and Core.LogEntry(lc, 'join', nil) == nil)
assert(Core.LogEntry(lc, 'join', 'Весь рейд сразу') == nil)
-- Uids: a hash of kind, name, actor, rank and the hour; letter case aside, surnames tell namesakes apart.
local function removal(hours, actor, name) return Core.LogEntry(lc, 'remove', actor or 'Данпиэль', name or 'Ты Жив', '', 0, 0, 0, hours) end
local ru = Core.RosterUid(removal(1))
assert(ru:match('^r1%-' .. string.rep('%x', 16) .. '$') and Core.RosterUid(removal(1)) == ru)
assert(Core.RosterUid(removal(1, 'данпиэль', 'ТЫ ЖИВ')) == ru)
assert(Core.RosterUid(removal(1, nil, 'Ты Другой')) ~= ru and Core.RosterUid(removal(1, 'Вася')) ~= ru)
assert(Core.RosterUid(removal(3)) ~= ru and Core.RosterUid(Core.LogEntry(lc, 'quit', 'Ты Жив', nil, '', 0, 0, 0, 1)) ~= ru)

-- Merging reads of the log into Roster: an entry read again an hour later (an hour older to the game) is the one
-- already there; the same change twice in one read is two; older than 60 days is not added.
local rdb = Core.DB({})
assert(select(2, Core.RecordRoster(rdb, { Kind = 'leave', Name = 'Петя', Guild = 'Chain Reaction' }, 'P', lc - 100)))
local function guildLog(c, hours)
	return {
		Core.LogEntry(c, 'invite', 'Sarkicist Ion', 'Ты Жив', 'Глава гильдии', 0, 0, 0, hours + 5),
		Core.LogEntry(c, 'join', 'Ты Жив', nil, '', 0, 0, 0, hours + 5),
		Core.LogEntry(c, 'promote', 'Sarkicist Ion', 'Ты Жив', 'Рейдер', 0, 0, 0, hours),
		Core.LogEntry(c, 'promote', 'Sarkicist Ion', 'Ты Жив', 'Рейдер', 0, 0, 0, hours),
		Core.LogEntry(c, 'join', 'Ты Другой', nil, '', 0, 0, 0, hours + 5),
		Core.LogEntry(c, 'quit', 'Давний', nil, '', 0, 2, 2, 0),
	}
end
new = Core.MergeRosterLog(rdb, guildLog(lc, 1), lc, 'Chain Reaction')
assert(#new == 5 and #rdb.Roster == 6 and new[1] == rdb.Roster[2] and rdb.Roster[2].Guild == 'Chain Reaction')
assert(rdb.Roster[2].Uid:match('^r1%-') and rdb.Roster[5].Uid == rdb.Roster[4].Uid .. '-2' and rdb.Roster[6].Name == 'Ты Другой')
assert(rdb.Roster[6].Uid ~= rdb.Roster[3].Uid and rdb.Counter == 1)
local lc2 = lc + 3000
assert(#Core.MergeRosterLog(rdb, guildLog(lc2, 2), lc2, 'Chain Reaction') == 0 and #rdb.Roster == 6)
-- The same entries read later in days: still the ones there.
local lc3 = lc + 30 * 3600
new = Core.MergeRosterLog(rdb, { Core.LogEntry(lc3, 'join', 'Ты Жив', nil, '', 0, 0, 1, 12),
	Core.LogEntry(lc3, 'quit', 'Петя', nil, '', 0, 0, 0, 0) }, lc3, 'Chain Reaction')
assert(#new == 1 and new[1].Kind == 'leave' and new[1].At == lc3 and #rdb.Roster == 7)

-- The bank's last look: the tabs read in order, items by slot, numbers for icons, money -1 when unknown.
local snap = Core.BankSnapshot('Chain Reaction', 2000000, 12345678, {
	{ Index = 2, Name = 'Рецепты', Icon = 'Interface\\Icons\\X', Items = {} },
	{ Index = 1, Name = 'Расходка', Icon = 133784, Items = { { Slot = 5, Item = 2, Count = 1, Name = 'B' },
		{ Slot = 1, Item = 13444, Count = 20, Name = 'Major Mana Potion' } } },
})
assert(snap.At == 2000000 and snap.Guild == 'Chain Reaction' and snap.Money == 12345678 and #snap.Tabs == 2)
assert(snap.Tabs[1].Index == 1 and snap.Tabs[1].Name == 'Расходка' and snap.Tabs[1].Icon == 133784 and snap.Tabs[1].Items[1].Slot == 1 and
	snap.Tabs[1].Items[1].Item == 13444 and snap.Tabs[1].Items[1].Count == 20 and snap.Tabs[1].Items[1].Name == 'Major Mana Potion')
assert(snap.Tabs[2].Icon == 0 and #snap.Tabs[2].Items == 0)
assert(Core.BankSnapshot('G', 1, nil, {}).Money == -1 and Core.BankSnapshot('G', 1, -5, {}).Money == -1)

-- Calendar: event types, guild events and announcements only, uids, one entry per event.
local enum = { Raid = 0, Dungeon = 1, PvP = 2, Meeting = 3, Other = 4, HeroicDeprecated = 5 }
assert(Core.EventType(0, enum) == 'raid' and Core.EventType(1, enum) == 'dungeon' and Core.EventType(2, enum) == 'pvp' and
	Core.EventType(3, enum) == 'meeting' and Core.EventType(4, enum) == 'other' and Core.EventType(5, enum) == 'dungeon')
assert(Core.EventType(2) == 'pvp' and Core.EventType('MEETING') == 'meeting' and Core.EventType(nil) == 'other' and Core.EventType(99) == 'other')
local raid = Core.CalendarEvent({ title = 'ОН рейд', calendarType = 'GUILD_EVENT', eventType = 0, invitedBy = 'Данпиэль' }, 1796420700, enum)
assert(raid.Uid == 'cal-1796420700-ОН рейд' and raid.Title == 'ОН рейд' and raid.CalendarType == 'GUILD_EVENT' and raid.Type == 'raid' and
	raid.Starts == 1796420700 and raid.Creator == 'Данпиэль' and raid.Description == '')
assert(Core.CalendarEvent({ title = 'x', calendarType = 'PLAYER' }, 1, enum) == nil)
assert(Core.CalendarEvent({ title = 'x', calendarType = 'HOLIDAY' }, 1, enum) == nil)
assert(Core.CalendarEvent({ title = 'x', calendarType = 'GUILD_ANNOUNCEMENT', eventType = 3 }, nil, enum) == nil)
local a = Core.CalendarEvent({ title = 'Б', calendarType = 'GUILD_ANNOUNCEMENT', eventType = 3 }, 3000, enum)
local b = Core.CalendarEvent({ title = 'А', calendarType = 'GUILD_EVENT', eventType = 0 }, 2000, enum)
local b2 = Core.CalendarEvent({ title = 'А', calendarType = 'GUILD_EVENT', eventType = 0 }, 2000, enum)
local outside = Core.CalendarEvent({ title = 'В', calendarType = 'GUILD_EVENT', eventType = 0 }, 9000, enum)
local prev = { Events = { { Uid = a.Uid, Description = 'Сбор у входа', Creator = 'Вася' } } }
local cs = Core.CalendarSnapshot('Chain Reaction', 5000, 1000, 8000, { a, b, b2, outside }, prev)
assert(cs.At == 5000 and cs.Guild == 'Chain Reaction' and cs.From == 1000 and cs.To == 8000 and #cs.Events == 2)
assert(cs.Events[1].Title == 'А' and cs.Events[2].Description == 'Сбор у входа' and cs.Events[2].Creator == 'Вася')
-- The site's rule: the same day, within 2 hours.
assert(Core.InCalendar(cs, 3000 + 7200) and not Core.InCalendar(cs, 3000 + 7201) and not Core.InCalendar(nil, 1))
assert(not Core.InCalendar(cs, 4000, function(t) return t < 3500 and 1 or 2 end) and Core.InCalendar(cs, 4000))

-- Features: on without data or a switch; data of another version does not count.
assert(Core.Feature(nil, 'bank') and Core.Feature({ version = 1 }, 'bank') and Core.Feature({ version = 1, features = { bank = true } }, 'bank'))
assert(not Core.Feature({ version = 1, features = { bank = false } }, 'bank'))
assert(Core.Feature({ version = 2, features = { bank = false } }, 'bank'))
assert(Core.Allowed({ version = 1, guild = 'Chain Reaction' }, 'roster', 'Chain Reaction') and Core.Allowed(nil, 'roster', 'Any'))
assert(select(2, Core.Allowed({ version = 1, guild = 'Chain Reaction' }, 'roster', 'Other')) == 'other')
assert(select(2, Core.Allowed(nil, 'roster', nil)) == 'guild')
assert(select(2, Core.Allowed({ version = 1, features = { roster = false } }, 'roster', 'X')) == 'off')

-- The site's events: what is offered for the calendar.
local now = 1796400000
local data = { version = 1, guild = 'Chain Reaction', features = { events = true }, events = {
	{ id = 'raid-14', title = 'Логово Ониксии', starts = now + 5 * 86400, kind = 'raid', zoneName = 'Логово Ониксии', signups = 9,
		url = 'https://cr.danpiel.net/loot/14', calendar = true },
	{ id = 'raid-12', title = 'Огненные Недра', starts = now + 86400, kind = 'raid', zoneName = 'Огненные Недра', signups = 18,
		url = 'https://cr.danpiel.net/loot/12', calendar = false },
	{ id = 'raid-13', title = 'Логово Крыла Тьмы', starts = now + 2 * 86400, kind = 'raid', zoneName = 'Логово Крыла Тьмы', signups = 12,
		url = 'https://cr.danpiel.net/loot/13', calendar = false },
	{ id = 'raid-11', title = 'Давно', starts = now - 3 * 3600, calendar = false },
	{ id = 'raid-10', title = 'Идёт', starts = now - 3600, calendar = false },
} }
local gdb = Core.DB({})
local cal = { Events = { { Starts = now + 2 * 86400 + 1800 } } }
local up = Core.Upcoming(data, gdb, now, cal)
assert(#up == 4 and up[1].id == 'raid-10' and not up[1].missing)
assert(up[2].id == 'raid-12' and up[2].missing and up[2].signups == 18 and up[2].url == 'https://cr.danpiel.net/loot/12' and
	up[2].zoneName == 'Огненные Недра' and not up[2].calendar)
assert(up[3].id == 'raid-13' and up[3].inGame and not up[3].missing)
assert(up[4].id == 'raid-14' and up[4].calendar and not up[4].missing)
gdb.Added['raid-12'] = now + 86400
up = Core.Upcoming(data, gdb, now, cal)
assert(up[2].added and not up[2].missing)
data.events[2].starts = now + 86400 + 3 * 3600 -- moved on the site: offered again
up = Core.Upcoming(data, gdb, now, cal)
assert(up[2].id == 'raid-12' and not up[2].added and up[2].missing)
data.features.events = false
assert(#Core.Upcoming(data, gdb, now, cal) == 0 and #Core.Upcoming(nil, gdb, now) == 0)

-- What an added event says.
assert(Core.EventTitle({ title = string.rep('Я', 40), zoneName = '' }) == string.rep('Я', 31))
assert(Core.EventTitle({ title = '', zoneName = 'Огненные Недра' }) == 'Огненные Недра')
assert(Core.EventTitle({ title = '', zoneName = '' }) == tr('Raid', 'Рейд'))
assert(Core.EventDescription({ title = 'MC', zoneName = 'Огненные Недра', url = 'https://cr.danpiel.net/loot/12' }) ==
	tr('Chain Reaction: Огненные Недра. Sign-ups and reserves: https://cr.danpiel.net/loot/12',
		'Chain Reaction: Огненные Недра. Запись и резервы: https://cr.danpiel.net/loot/12'))
assert(Core.EventDescription({ title = 'X', zoneName = 'X', url = '' }) ==
	tr('Chain Reaction. Sign-ups and reserves: cr.danpiel.net', 'Chain Reaction. Запись и резервы: cr.danpiel.net'))
local long = Core.EventDescription({ title = 'X', zoneName = string.rep('Я', 300), url = 'u' })
assert(Core.Cut(long, 255) == long and Core.Cut(long .. 'z', 255) == long)

-- Pruning: roster and bank log after 60 days, added events two days after their start.
local pdb = Core.DB({})
pdb.Roster = { { At = 100 }, { At = 100 + Core.KEEP } }
pdb.BankLog = { { At = 50 }, { At = 200 + Core.KEEP }, 'junk' }
pdb.Added = { ['raid-1'] = 0, ['raid-2'] = 100 + Core.KEEP, ['raid-3'] = 'x' }
Core.Prune(pdb, 150 + Core.KEEP)
assert(#pdb.Roster == 1 and pdb.Roster[1].At == 100 + Core.KEEP and #pdb.BankLog == 1)
assert(pdb.Added['raid-1'] == nil and pdb.Added['raid-2'] and pdb.Added['raid-3'] == nil)

print('guild core tests passed (' .. LOCALE .. ')')
-- The same tests on a Russian client.
if LOCALE == 'enUS' then assert(loadfile(arg[0]))('ruRU') end
