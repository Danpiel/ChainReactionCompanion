-- GuildGame.lua against a mocked client: roster messages, the guild bank, the calendar, adding the site's events to
-- it, and the feature switches. Runs in English, then again with a Russian client's GetLocale.
local LOCALE = ... or 'enUS'
function GetLocale() return LOCALE end
local function tr(en, ru) return LOCALE == 'ruRU' and ru or en end
local clock = os.time({ year = 2026, month = 12, day = 5, hour = 18, min = 0, sec = 0 })
local printed, frames, timers, calls, tickers = {}, {}, {}, {}, {}

function time(t)
	if t then return os.time(t) end
	return math.floor(clock)
end
date = os.date
function CreateFrame()
	local f = { events = {}, scripts = {} }
	function f:RegisterEvent(e) self.events[e] = true end
	function f:SetScript(k, v) self.scripts[k] = v end
	frames[#frames + 1] = f
	return f
end
C_Timer = {
	After = function(sec, fn) timers[#timers + 1] = { at = clock + sec, fn = fn } end,
	NewTicker = function(sec, fn)
		tickers[#tickers + 1] = { every = sec, fn = fn }
		return { Cancel = function() end }
	end,
}
-- run lets seconds pass, running the timers due in order (those they start too).
local function run(seconds)
	local stop = clock + seconds
	for _ = 1, 1000 do
		local due
		for i, t in ipairs(timers) do
			if t.at <= stop + 0.001 and (not due or t.at < timers[due].at) then due = i end
		end
		if not due then break end
		local t = table.remove(timers, due)
		clock = math.max(clock, t.at)
		t.fn()
	end
	clock = stop
end
local function count(name)
	local n = 0
	for _, c in ipairs(calls) do
		if c.name == name then n = n + 1 end
	end
	return n
end
local function keys(t)
	local out = {}
	for k in pairs(t) do out[#out + 1] = k end
	table.sort(out)
	return table.concat(out, ',')
end

DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) printed[#printed + 1] = m end }
SlashCmdList = {}
local guildName = 'Chain Reaction'
function GetGuildInfo(unit) if unit == 'player' then return guildName, 'Officer', 1 end end
function UnitName(unit) if unit == 'player' then return 'Данпиэль' end end
function UnitGUID() return 'Player-1-ABC' end
ERR_GUILD_JOIN_S = '%s has joined the guild.'
ERR_GUILD_LEAVE_S = '%s has left the guild.'
ERR_GUILD_REMOVE_SS = '%s has been kicked out of the guild by %s.'
ERR_GUILD_INVITE_S = 'You have invited %s to join your guild.'
ERR_GUILD_PROMOTE_SSS = '%s has promoted %s to %s.'
ERR_GUILD_DEMOTE_SSS = '%s has demoted %s to %s.'
Enum = { CalendarEventType = { Raid = 0, Dungeon = 1, PvP = 2, Meeting = 3, Other = 4, HeroicDeprecated = 5 },
	PlayerInteractionType = { GuildBanker = 10, Banker = 8 } }

-- The guild bank: three tabs, the third not viewable; a tab shows its items once the server has sent it.
local function link(id, name) return string.format('|cffffffff|Hitem:%d::::::::60:::::|h[%s]|h|r', id, name) end
local MANA, HEAL = link(13444, 'Major Mana Potion'), link(13446, 'Major Healing Potion')
local bankTabs = {
	{ name = 'Расходка', icon = 133784, viewable = true, items = { [1] = { MANA, 20 }, [5] = { HEAL, 7 } } },
	{ name = 'Пусто', icon = 134400, viewable = true, items = {} },
	{ name = 'Офицерская', icon = 134401, viewable = false, items = { [1] = { link(1, 'Secret'), 1 } } },
}
local served, queries, logQueries = {}, {}, {}
local moneyArrived, logsServed = false, false
function GetNumGuildBankTabs() return #bankTabs end
function GetGuildBankTabInfo(tab) local t = bankTabs[tab] return t.name, t.icon, t.viewable, true, 0, 0 end
function GetGuildBankItemLink(tab, slot) local it = served[tab] and bankTabs[tab].items[slot] return it and it[1] end
function GetGuildBankItemInfo(tab, slot)
	local it = served[tab] and bankTabs[tab].items[slot]
	if it then return 'icon', it[2], false, false, 1 end
end
function GetGuildBankMoney() return moneyArrived and 12345678 or 0 end
function QueryGuildBankTab(tab) queries[#queries + 1] = tab end
function QueryGuildBankLog(tab) logQueries[#logQueries + 1] = tab end
MAX_GUILDBANK_TABS = 6
local itemLog = {
	[1] = { { 'withdraw', 'Тошка', MANA, 5, nil, nil, 0, 0, 0, 2 }, { 'deposit', 'Коля-Realm', HEAL, 7, nil, nil, 0, 0, 1, 0 } },
	[2] = { { 'move', 'Вася', MANA, 3, 1, 2, 0, 0, 0, 1 } },
	[3] = { { 'withdraw', 'Тайный', MANA, 1, nil, nil, 0, 0, 0, 0 } },
}
local moneyLog = { { 'repair', 'Вася', 15000, 0, 0, 0, 3 }, { 'deposit', 'Коля', 100000, 0, 0, 0, 0 } }
function GetNumGuildBankTransactions(tab) return logsServed and itemLog[tab] and #itemLog[tab] or 0 end
function GetGuildBankTransaction(tab, i) return unpack(itemLog[tab][i], 1, 10) end
function GetNumGuildBankMoneyTransactions() return logsServed and #moneyLog or 0 end
function GetGuildBankMoneyTransaction(i) return unpack(moneyLog[i], 1, 7) end

-- The calendar: December 2026 and January 2027, guild events, an announcement and others' entries.
local function ct(y, mo, d, h, mi) return { year = y, month = mo, monthDay = d, hour = h, minute = mi } end
local dayEvents = {
	[0] = {
		[6] = { { title = 'ОН рейд', calendarType = 'GUILD_EVENT', eventType = 0, invitedBy = 'Данпиэль', startTime = ct(2026, 12, 6, 20, 45) },
			{ title = 'Мой день', calendarType = 'PLAYER', eventType = 4, startTime = ct(2026, 12, 6, 12, 0) } },
		[7] = { { title = 'Ярмарка', calendarType = 'HOLIDAY', eventType = 4, startTime = ct(2026, 12, 7, 0, 0) } },
		[10] = { { title = 'Собрание', calendarType = 'GUILD_ANNOUNCEMENT', eventType = 3, invitedBy = 'Вася', startTime = ct(2026, 12, 10, 19, 0) } },
		[12] = { { title = 'Фарм', calendarType = 'GUILD_EVENT', eventType = 1, startTime = ct(2026, 12, 12, 18, 0) } },
		[13] = { { title = 'Фарм', calendarType = 'GUILD_EVENT', eventType = 1, startTime = ct(2026, 12, 12, 18, 0) } },
	},
	[1] = {
		[3] = { { title = 'Арена', calendarType = 'GUILD_EVENT', eventType = 2, startTime = ct(2027, 1, 3, 21, 0) } },
	},
}
local eventInfo = { ['ОН рейд'] = { description = 'Сбор у входа', creator = 'Данпиэль' },
	['Арена'] = { description = 'Арена 2x2', creator = 'Коля-Realm' } }
local opened
local canAdd, pending, failing = true, false, nil
local function record(name, ...) calls[#calls + 1] = { name = name, ... } end
local monthShown = { 2026, 12 }
C_Calendar = {
	OpenCalendar = function() record('OpenCalendar') end,
	GetMonthInfo = function(offset)
		local y, m = monthShown[1], monthShown[2] + offset
		if m > 12 then y, m = y + 1, m - 12 end
		return { month = m, year = y, numDays = 31, firstWeekday = 1 }
	end,
	GetNumDayEvents = function(offset, day) local d = dayEvents[offset] and dayEvents[offset][day] return d and #d or 0 end,
	GetDayEvent = function(offset, day, i) return dayEvents[offset][day][i] end,
	OpenEvent = function(offset, day, i)
		opened = dayEvents[offset][day][i]
		record('OpenEvent', offset, day, i)
	end,
	GetEventInfo = function()
		local info = opened and eventInfo[opened.title] or {}
		return { title = opened and opened.title, description = info.description, creator = info.creator }
	end,
	CloseEvent = function() opened = nil record('CloseEvent') end,
	SetAbsMonth = function(m, y) record('SetAbsMonth', m, y) end,
	CanAddEvent = function() return canAdd end,
	IsActionPending = function() return pending end,
}
for _, name in ipairs({ 'CreateGuildSignUpEvent', 'EventSetTitle', 'EventSetDescription', 'EventSetDate', 'EventSetTime', 'EventSetType', 'AddEvent' }) do
	C_Calendar[name] = function(...)
		if failing == name then error('CALENDAR_ERROR_' .. name) end
		record(name, ...)
	end
end
function CanEditGuildEvent() return true end
C_DateAndTime = { GetCurrentCalendarTime = function() return ct(2026, 12, 5, 18, 0) end }

-- The site's data from Sidekick.
local function at(d, h, mi) return os.time({ year = 2026, month = 12, day = d, hour = h, min = mi, sec = 0 }) end
ChainReactionLootSync = { version = 1, site = 'https://cr.danpiel.net', guild = 'Chain Reaction', generated = clock - 60,
	features = { loot = true, roster = true, bank = true, calendar = true, events = true }, raids = {},
	events = {
		{ id = 'raid-12', title = 'Огненные Недра', starts = at(6, 20, 45), kind = 'raid', zoneName = 'Огненные Недра', signups = 18,
			url = 'https://cr.danpiel.net/loot/12', calendar = false },
		{ id = 'raid-13', title = 'Логово Крыла Тьмы', starts = at(8, 20, 0), kind = 'raid', zoneName = 'Логово Крыла Тьмы', signups = 12,
			url = 'https://cr.danpiel.net/loot/13', calendar = false },
		{ id = 'raid-14', title = 'Логово Ониксии', starts = at(9, 19, 0), kind = 'raid', zoneName = 'Логово Ониксии', signups = 9,
			url = 'https://cr.danpiel.net/loot/14', calendar = true },
	} }

local addon, refreshed, shown = {}, 0, nil
addon.LootUI = { Refresh = function() refreshed = refreshed + 1 end, Show = function(view) shown = view end }
assert(loadfile('Locale.lua'))('ChainReactionCompanion', addon)
assert(addon.Locale == LOCALE)
assert(loadfile('LootCore.lua'))('ChainReactionCompanion', addon)
assert(loadfile('LootGame.lua'))('ChainReactionCompanion', addon)
local lootFrame = frames[#frames]
assert(loadfile('GuildCore.lua'))('ChainReactionCompanion', addon)
assert(loadfile('GuildGame.lua'))('ChainReactionCompanion', addon)
local Guild = addon.Guild
local events = frames[#frames]
local function fire(event, ...) events.scripts.OnEvent(events, event, ...) end
for _, e in ipairs({ 'ADDON_LOADED', 'PLAYER_LOGIN', 'CHAT_MSG_SYSTEM', 'GUILDBANKFRAME_OPENED', 'GUILDBANKFRAME_CLOSED',
	'PLAYER_INTERACTION_MANAGER_FRAME_SHOW', 'GUILDBANKBAGSLOTS_CHANGED', 'GUILDBANK_UPDATE_MONEY', 'GUILDBANKLOG_UPDATE',
	'CALENDAR_UPDATE_EVENT_LIST', 'CALENDAR_OPEN_EVENT', 'GUILD_EVENT_LOG_UPDATE' }) do
	assert(events.events[e], e)
end

-- Nothing is recorded before the saved variables are there.
ChainReactionCompanionDB = { minimapHidden = true, loot = { Version = 1, Awards = {} }, collections = { scouting = {} } }
fire('CHAT_MSG_SYSTEM', 'Тошка has joined the guild.')
assert(ChainReactionCompanionDB.guild == nil)
lootFrame.scripts.OnEvent(lootFrame, 'ADDON_LOADED', 'ChainReactionCompanion')
fire('ADDON_LOADED', 'ChainReactionCompanion')
local db = ChainReactionCompanionDB.guild
assert(db.Version == 1 and db.Counter == 0 and #db.Roster == 0 and #db.BankLog == 0)
assert(ChainReactionCompanionDB.loot.Version == 1 and ChainReactionCompanionDB.collections.scouting and ChainReactionCompanionDB.minimapHidden)

-- Roster changes from the system chat, each once.
fire('CHAT_MSG_SYSTEM', 'Тошка has been kicked out of the guild by Данпиэль.')
fire('CHAT_MSG_SYSTEM', 'Тошка has been kicked out of the guild by Данпиэль.')
fire('CHAT_MSG_SYSTEM', 'You have invited Вася to join your guild.')
fire('CHAT_MSG_SYSTEM', '|Hplayer:Коля-Realm:1|h[Коля]|h has joined the guild.')
fire('CHAT_MSG_SYSTEM', 'Данпиэль has promoted Коля to Officer.')
fire('CHAT_MSG_SYSTEM', 'Данпиэль has demoted Коля to Raider.')
fire('CHAT_MSG_SYSTEM', 'Петя has left the guild.')
fire('CHAT_MSG_SYSTEM', 'Коля rolls 50 (1-100)')
assert(#db.Roster == 6)
local r = db.Roster[1]
assert(keys(r) == 'Actor,At,Guild,Kind,Name,Rank,Uid')
assert(r.Uid == 'Player-1-ABC-' .. clock .. '-1' and r.Kind == 'kick' and r.Name == 'Тошка' and r.Actor == 'Данпиэль' and r.Rank == '' and
	r.Guild == 'Chain Reaction' and r.At == clock)
assert(db.Roster[2].Kind == 'invite' and db.Roster[2].Name == 'Вася' and db.Roster[2].Actor == 'Данпиэль')
assert(db.Roster[3].Kind == 'join' and db.Roster[3].Name == 'Коля' and db.Roster[3].Actor == '')
assert(db.Roster[4].Kind == 'promote' and db.Roster[4].Rank == 'Officer' and db.Roster[4].Actor == 'Данпиэль' and db.Roster[4].Name == 'Коля')
assert(db.Roster[5].Kind == 'demote' and db.Roster[5].Rank == 'Raider')
assert(db.Roster[6].Kind == 'leave' and db.Roster[6].Name == 'Петя')
assert(refreshed > 0)
-- Another guild's (an alt's), outside a guild, and with roster switched off: nothing.
guildName = 'Other Guild'
fire('CHAT_MSG_SYSTEM', 'Ваня has joined the guild.')
guildName = nil
fire('CHAT_MSG_SYSTEM', 'Ваня has joined the guild.')
guildName = 'Chain Reaction'
ChainReactionLootSync.features.roster = false
fire('CHAT_MSG_SYSTEM', 'Ваня has joined the guild.')
ChainReactionLootSync.features.roster = true
assert(#db.Roster == 6)

-- The guild bank: the viewable tabs are asked for one at a time; a tab that never arrives is left out.
local t0 = clock
fire('PLAYER_INTERACTION_MANAGER_FRAME_SHOW', 8) -- the vault, not the guild bank
assert(#queries == 0)
fire('PLAYER_INTERACTION_MANAGER_FRAME_SHOW', 10)
fire('GUILDBANKFRAME_OPENED') -- the old event of the same opening
assert(#queries == 1 and queries[1] == 1)
served[1] = true
fire('GUILDBANKBAGSLOTS_CHANGED')
moneyArrived = true
fire('GUILDBANK_UPDATE_MONEY')
run(0.3)
assert(logQueries[1] == 1)
run(0.3)
assert(#queries == 2 and queries[2] == 2)
run(1) -- the first read: tab 1 and the money; tab 2 has not arrived
local bank = db.Bank
assert(bank and keys(bank) == 'At,Guild,Money,Tabs' and bank.At == t0 + 1 and bank.Guild == 'Chain Reaction' and bank.Money == 12345678)
assert(#bank.Tabs == 1 and keys(bank.Tabs[1]) == 'Icon,Index,Items,Name' and bank.Tabs[1].Index == 1 and bank.Tabs[1].Name == 'Расходка' and
	bank.Tabs[1].Icon == 133784 and #bank.Tabs[1].Items == 2)
local item = bank.Tabs[1].Items[2]
assert(keys(item) == 'Count,Item,Name,Slot' and item.Slot == 5 and item.Item == 13446 and item.Count == 7 and item.Name == 'Major Healing Potion')
assert(#db.BankLog == 0)
logsServed = true
fire('GUILDBANKLOG_UPDATE')
run(1) -- tab 2 given up; its log
assert(logQueries[2] == 2)
run(0.3) -- the money log
assert(logQueries[3] == 7 and #logQueries == 3)
run(0.5)
local capture = t0 + 3
assert(db.Bank.At == capture and #db.Bank.Tabs == 1 and #db.BankLog == 5)
local w = db.BankLog[1]
assert(keys(w) == 'At,Count,Item,ItemName,Kind,Money,Name,Tab,ToTab,Uid')
assert(w.Kind == 'withdraw' and w.Tab == 1 and w.Name == 'Тошка' and w.Item == 13444 and w.ItemName == 'Major Mana Potion' and w.Count == 5 and
	w.Money == 0 and w.ToTab == 0 and w.At == capture - 7200 and w.Uid:match('^b1%-'))
assert(db.BankLog[2].Kind == 'deposit' and db.BankLog[2].Name == 'Коля' and db.BankLog[2].At == capture - 86400)
assert(db.BankLog[3].Kind == 'move' and db.BankLog[3].Tab == 1 and db.BankLog[3].ToTab == 2 and db.BankLog[3].Count == 3)
assert(db.BankLog[4].Kind == 'repair' and db.BankLog[4].Tab == 0 and db.BankLog[4].Money == 15000 and db.BankLog[4].Item == 0)
assert(db.BankLog[5].Kind == 'depositMoney' and db.BankLog[5].Money == 100000 and db.BankLog[5].At == capture)
fire('GUILDBANKFRAME_CLOSED')
local nq = #queries
served[2] = true
fire('GUILDBANKBAGSLOTS_CHANGED') -- after closing: nothing read
run(5)
assert(db.Bank.At == capture and #queries == nq)

-- An hour later: the same log an hour older to the game, one new entry; tab 2 answers this time.
run(3600)
itemLog[1][1][10], itemLog[1][2][10], itemLog[2][1][10] = 3, 1, 2
moneyLog[1][7], moneyLog[2][7] = 4, 1
moneyLog[3] = { 'deposit', 'Ваня', 500, 0, 0, 0, 0 }
local t1 = clock
fire('GUILDBANKFRAME_OPENED')
fire('GUILDBANKBAGSLOTS_CHANGED')
run(0.3)
run(0.3)
assert(queries[#queries] == 2)
fire('GUILDBANKBAGSLOTS_CHANGED')
run(0.3)
run(0.3)
run(2)
assert(db.Bank.At > t1 and #db.Bank.Tabs == 2 and db.Bank.Tabs[2].Name == 'Пусто' and #db.Bank.Tabs[2].Items == 0)
assert(#db.BankLog == 6 and db.BankLog[6].Name == 'Ваня' and db.BankLog[6].Kind == 'depositMoney')
fire('GUILDBANKFRAME_CLOSED')
-- Bank switched off: the bank is not even asked.
ChainReactionLootSync.features.bank = false
nq = #queries
local before = db.Bank.At
run(60)
fire('GUILDBANKFRAME_OPENED')
fire('GUILDBANKBAGSLOTS_CHANGED')
run(5)
assert(db.Bank.At == before and #queries == nq)
fire('GUILDBANKFRAME_CLOSED')
ChainReactionLootSync.features.bank = true

-- The calendar: opened a few seconds after login, read on the event list's update.
fire('PLAYER_LOGIN')
assert(count('OpenCalendar') == 0)
run(5)
assert(count('OpenCalendar') == 1)
fire('CALENDAR_UPDATE_EVENT_LIST')
fire('CALENDAR_UPDATE_EVENT_LIST')
run(2)
local cal = db.Calendar
assert(cal and keys(cal) == 'At,Events,From,Guild,To' and cal.Guild == 'Chain Reaction' and cal.At == math.floor(clock))
assert(cal.From == os.time({ year = 2026, month = 12, day = 1, hour = 0, min = 0, sec = 0 }) and
	cal.To == os.time({ year = 2027, month = 2, day = 1, hour = 0, min = 0, sec = 0 }))
assert(#cal.Events == 4)
local ev = cal.Events[1]
assert(keys(ev) == 'CalendarType,Creator,Description,Starts,Title,Type,Uid')
assert(ev.Uid == 'cal-' .. at(6, 20, 45) .. '-ОН рейд' and ev.Title == 'ОН рейд' and ev.CalendarType == 'GUILD_EVENT' and ev.Type == 'raid' and
	ev.Starts == at(6, 20, 45) and ev.Creator == 'Данпиэль' and ev.Description == '')
assert(cal.Events[2].Title == 'Собрание' and cal.Events[2].CalendarType == 'GUILD_ANNOUNCEMENT' and cal.Events[2].Type == 'meeting' and
	cal.Events[2].Creator == 'Вася')
assert(cal.Events[3].Title == 'Фарм' and cal.Events[3].Type == 'dungeon')
assert(cal.Events[4].Title == 'Арена' and cal.Events[4].Type == 'pvp' and
	cal.Events[4].Starts == os.time({ year = 2027, month = 1, day = 3, hour = 21, min = 0, sec = 0 }))
-- Descriptions: each event opened once, one at a time; one that never opens is given up.
run(1)
assert(calls[#calls].name == 'OpenEvent' and calls[#calls][1] == 0 and calls[#calls][2] == 6 and calls[#calls][3] == 1)
fire('CALENDAR_OPEN_EVENT')
assert(cal.Events[1].Description == 'Сбор у входа' and calls[#calls].name == 'CloseEvent')
run(0.2)
assert(calls[#calls].name == 'OpenEvent' and calls[#calls][2] == 10)
fire('CALENDAR_OPEN_EVENT')
run(0.2)
assert(calls[#calls].name == 'OpenEvent' and calls[#calls][2] == 12)
run(3)
assert(calls[#calls - 1].name == 'CloseEvent' and calls[#calls].name == 'OpenEvent' and calls[#calls][1] == 1 and calls[#calls][2] == 3)
fire('CALENDAR_OPEN_EVENT')
run(1)
assert(cal.Events[4].Description == 'Арена 2x2' and cal.Events[4].Creator == 'Коля' and cal.Events[2].Description == '')
assert(count('OpenEvent') == 4 and count('CloseEvent') == 4)
-- A later read keeps the descriptions and opens nothing again.
run(60)
fire('CALENDAR_UPDATE_EVENT_LIST')
run(5)
assert(db.Calendar ~= cal and db.Calendar.Events[1].Description == 'Сбор у входа' and db.Calendar.Events[4].Creator == 'Коля')
assert(count('OpenEvent') == 4)
cal = db.Calendar
-- The game's calendar window moved to another month: it is put back instead of read.
monthShown = { 2027, 2 }
run(60)
fire('CALENDAR_UPDATE_EVENT_LIST')
run(5)
assert(db.Calendar == cal and calls[#calls].name == 'SetAbsMonth' and calls[#calls][1] == 12 and calls[#calls][2] == 2026)
monthShown = { 2026, 12 }

-- The site's events: raid-12 is in the calendar the addon read, raid-14 in the one the site saw; raid-13 is missing.
local up = Guild.Upcoming()
assert(#up == 3 and up[1].id == 'raid-12' and up[1].inGame and not up[1].missing)
assert(up[2].id == 'raid-13' and up[2].missing and up[3].id == 'raid-14' and up[3].calendar and not up[3].missing)
assert(Guild.CanAdd())
local n = #calls
assert(Guild.AddToCalendar(up[2]))
local made = {}
for i = n + 1, #calls do made[#made + 1] = calls[i].name end
assert(table.concat(made, ',') == 'CreateGuildSignUpEvent,EventSetTitle,EventSetDescription,EventSetDate,EventSetTime,EventSetType,AddEvent')
assert(calls[n + 2][1] == 'Логово Крыла Тьмы')
assert(calls[n + 3][1] == tr('Chain Reaction. Sign-ups and reserves: https://cr.danpiel.net/loot/13',
	'Chain Reaction. Запись и резервы: https://cr.danpiel.net/loot/13'))
assert(calls[n + 4][1] == 12 and calls[n + 4][2] == 8 and calls[n + 4][3] == 2026)
assert(calls[n + 5][1] == 20 and calls[n + 5][2] == 0 and calls[n + 6][1] == 0)
assert(db.Added['raid-13'] == at(8, 20, 0) and printed[#printed] == tr(
	'|cfff2c351CR guild:|r "Логово Крыла Тьмы" added to the guild calendar: Dec 08 20:00.',
	'|cfff2c351CR гильдия:|r «Логово Крыла Тьмы» добавлено в календарь гильдии: 08.12 20:00.'))
up = Guild.Upcoming()
assert(up[2].added and not up[2].missing)
-- No right to create guild events, a busy calendar, another guild, a past event: nothing is made.
local ev13 = up[2]
db.Added['raid-13'] = nil
n = #calls
canAdd = false
assert(not Guild.CanAdd() and not Guild.AddToCalendar(ev13) and printed[#printed]:find(tr('you may not', 'нет права'), 1, true))
canAdd = true
pending = true
assert(not Guild.AddToCalendar(ev13) and printed[#printed]:find(tr('is busy', 'занят'), 1, true))
pending = false
guildName = 'Other Guild'
assert(not Guild.CanAdd() and not Guild.AddToCalendar(ev13))
guildName = 'Chain Reaction'
assert(not Guild.AddToCalendar({ id = 'raid-1', title = 'Прошло', zoneName = '', url = '', starts = clock - 60 }))
assert(#calls == n and db.Added['raid-13'] == nil)
-- A failing step is printed and the half-made event closed; the event is not remembered.
failing = 'AddEvent'
assert(not Guild.AddToCalendar(ev13))
assert(calls[#calls].name == 'CloseEvent' and printed[#printed]:find('C_Calendar.AddEvent', 1, true) and db.Added['raid-13'] == nil)
failing = nil

-- Calendar switched off: no read, and the addon's read no longer hides the site's events.
ChainReactionLootSync.features.calendar = false
local read = db.Calendar.At
run(60)
fire('CALENDAR_UPDATE_EVENT_LIST')
run(5)
assert(db.Calendar.At == read)
assert(Guild.Upcoming()[1].id == 'raid-12' and Guild.Upcoming()[1].missing)
-- Events switched off: none shown or added; with both off the calendar is not opened at login.
ChainReactionLootSync.features.events = false
assert(#Guild.Upcoming() == 0 and not Guild.CanAdd() and not Guild.AddToCalendar(ev13))
n = count('OpenCalendar')
fire('PLAYER_LOGIN')
run(10)
assert(count('OpenCalendar') == n)
ChainReactionLootSync.features.calendar, ChainReactionLootSync.features.events = true, true

-- A client with the guild's event log: asked for 10 s after login and every 10 minutes, its roster changes kept once
-- (read again an hour later, an hour older to the game), with whole names.
local logAsked, guildLog = 0, {}
function QueryGuildEventLog() logAsked = logAsked + 1 end
function GetNumGuildEvents() return #guildLog end
function GetGuildEventInfo(i) return unpack(guildLog[i], 1, 8) end
local function aged(hours)
	guildLog = {
		{ 'invite', 'Sarkicist Ion', 'Ты Жив', 'Глава гильдии', 0, 0, 0, hours + 3 },
		{ 'join', 'Ты Жив', nil, 'Новичок', 0, 0, 0, hours + 3 },
		{ 'promote', 'Sarkicist Ion', 'Ты Жив', 'Рейдер', 0, 0, 0, hours },
		{ 'motd', 'Sarkicist Ion', nil, nil, 0, 0, 0, hours },
		{ 'quit', 'Петя Старый', nil, 'Рейдер', 0, 3, 0, 0 },
	}
end
local function logTicker()
	for _, t in ipairs(tickers) do
		if t.every == 600 then return t end
	end
end
aged(1)
local nr = #db.Roster
fire('PLAYER_LOGIN')
assert(logAsked == 0 and logTicker())
run(10)
assert(logAsked == 1)
logTicker().fn()
assert(logAsked == 2)
local read0 = math.floor(clock)
fire('GUILD_EVENT_LOG_UPDATE')
assert(#db.Roster == nr + 3)
local inv = db.Roster[nr + 1]
assert(keys(inv) == 'Actor,At,Guild,Kind,Name,Rank,Seen,Uid')
assert(inv.Kind == 'invite' and inv.Actor == 'Sarkicist Ion' and inv.Name == 'Ты Жив' and inv.Rank == '' and
	inv.Guild == 'Chain Reaction' and inv.At == read0 - 4 * 3600 and inv.Seen == read0 and inv.Uid:match('^r1%-'))
assert(db.Roster[nr + 2].Kind == 'join' and db.Roster[nr + 2].Actor == '' and db.Roster[nr + 3].Kind == 'promote' and
	db.Roster[nr + 3].Rank == 'Рейдер' and db.Roster[nr + 3].Name == 'Ты Жив')
run(3600)
aged(2)
fire('GUILD_EVENT_LOG_UPDATE')
assert(#db.Roster == nr + 3)
-- A second login starts no second ticker.
local nt = #tickers
fire('PLAYER_LOGIN')
run(10)
assert(#tickers == nt and logAsked == 3)
-- A roster message in the chat asks for the log 2 s later, once for a burst, and is not recorded itself.
logAsked = 0
fire('CHAT_MSG_SYSTEM', 'Ваня Новый has joined the guild.')
fire('CHAT_MSG_SYSTEM', 'Sarkicist Ion has promoted Ваня Новый to Raider.')
fire('CHAT_MSG_SYSTEM', 'Коля rolls 50 (1-100)')
assert(logAsked == 0 and #db.Roster == nr + 3)
run(2)
assert(logAsked == 1)
table.insert(guildLog, { 'join', 'Ваня Новый', nil, 'Новичок', 0, 0, 0, 0 })
fire('GUILD_EVENT_LOG_UPDATE')
assert(#db.Roster == nr + 4 and db.Roster[nr + 4].Name == 'Ваня Новый' and db.Roster[nr + 4].At == math.floor(clock))
-- Roster switched off, or another guild: the log is neither asked for nor read.
table.insert(guildLog, { 'quit', 'Ваня Новый', nil, 'Новичок', 0, 0, 0, 0 })
ChainReactionLootSync.features.roster = false
logAsked = 0
logTicker().fn()
fire('CHAT_MSG_SYSTEM', 'Ваня Новый has left the guild.')
run(2)
fire('GUILD_EVENT_LOG_UPDATE')
assert(logAsked == 0 and #db.Roster == nr + 4)
ChainReactionLootSync.features.roster = true
guildName = 'Other Guild'
fire('GUILD_EVENT_LOG_UPDATE')
assert(Guild.QueryLog() == false and logAsked == 0 and #db.Roster == nr + 4)
guildName = 'Chain Reaction'
fire('GUILD_EVENT_LOG_UPDATE')
assert(#db.Roster == nr + 5 and db.Roster[nr + 5].Kind == 'leave')
QueryGuildEventLog, GetNumGuildEvents, GetGuildEventInfo = nil, nil, nil -- the Russian run starts without the log

-- Pruning at load: 60 days on.
clock = clock + 61 * 86400
fire('ADDON_LOADED', 'ChainReactionCompanion')
assert(#db.Roster == 0 and #db.BankLog == 0 and next(db.Added) == nil and db.Bank and db.Calendar)

-- /crl guild opens the window's guild view.
SlashCmdList.CRLOOT('guild')
assert(shown == 'guild')

print('guild game tests passed (' .. LOCALE .. ')')
-- The same tests on a Russian client.
if LOCALE == 'enUS' then assert(loadfile(arg[0]))('ruRU') end
