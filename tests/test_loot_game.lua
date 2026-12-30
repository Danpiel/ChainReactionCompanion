-- LootGame.lua against a mocked client: the loot window, the rolls in the raid chat, master loot and the log. Runs in
-- English, then again as a Russian client (its GetLocale and roll line).
local LOCALE = ... or 'enUS'
function GetLocale() return LOCALE end
local function tr(en, ru) return LOCALE == 'ruRU' and ru or en end
local clock = 1000000
local sent, printed, given = {}, {}, {}
local timers = {}
local frames = {}

function time() return clock end
function date(fmt, t) return os.date('!' .. fmt, t) end
function CreateFrame()
	local f = { events = {}, scripts = {} }
	function f:RegisterEvent(e) self.events[e] = true end
	function f:SetScript(k, v) self.scripts[k] = v end
	frames[#frames + 1] = f
	return f
end
C_Timer = { NewTicker = function(_, fn)
	local t = { fn = fn }
	function t:Cancel() self.cancelled = true end
	timers[#timers + 1] = t
	return t
end }
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) printed[#printed + 1] = m end }
SendChatMessage = function(msg, channel) sent[#sent + 1] = { msg = msg, channel = channel } end
RANDOM_ROLL_RESULT = tr('%s rolls %d (%d-%d)', '%s выбрасывает %d (%d-%d)')
local function roll(name, n, low, high) return string.format(RANDOM_ROLL_RESULT, name, n, low, high) end
SlashCmdList = {}
local group = { player = 'Данпиэль', raid1 = 'Данпиэль', raid2 = 'Тошка', raid3 = 'Вася', raid4 = 'Коля' }
function UnitName(unit) return group[unit] end
function UnitGUID() return 'Player-1-ABC' end
function IsInRaid() return true end
function IsInGroup() return true end
function UnitIsGroupLeader() return true end
local guildRank = 1 -- an officer; 0 is the guild master, nil outside a guild
function GetGuildInfo(unit) if unit == 'player' and guildRank then return 'Chain Reaction', 'Officer', guildRank end end
function IsInInstance() return true, 'raid' end
function GetInstanceInfo() return 'Molten Core', 'raid', 9, '', 40, 0, false, 409 end
C_PartyInfo = { GetLootMethod = function() return 2, 0, 1 end }
local slots = {
	{ link = '|cffa335ee|Hitem:18814::::::::60:::::|h[Choker of the Fire Lord]|h|r', quality = 4 },
	{ link = '|cffa335ee|Hitem:16800::::::::60:::::|h[Arcanist Boots]|h|r', quality = 4 },
	{ link = '|cff1eff00|Hitem:7078::::::::60:::::|h[Essence of Fire]|h|r', quality = 2 },
}
function GetNumLootItems() return #slots end
function GetLootSlotLink(i) return slots[i] and slots[i].link end
function GetLootSlotInfo(i) return 'icon', 'name', 1, nil, slots[i].quality end
function GetMasterLootCandidate(_, i) return ({ 'Данпиэль', 'Тошка', 'Вася', 'Коля' })[i] end
function GiveMasterLoot(slot, i) given[#given + 1] = { slot = slot, cand = i } end
function LootSlot() end
function hooksecurefunc(name, hook)
	local original = _G[name]
	_G[name] = function(...)
		original(...)
		hook(...)
	end
end

ChainReactionLootSync = { version = 1, generated = clock - 60, raids = { {
	id = 42, title = 'MC', zone = 2717, instance = 409, starts = clock - 1800, status = 'locked', sr = 1,
	reserves = { { item = 18814, name = 'Тошка', slug = 'тошка-а' } },
	hard = {}, items = {},
	awards = { { uid = 'site-5', item = 1, name = 'Вася', slug = 'вася-б', kind = 'ms', at = clock - 900 } },
} } }

local menus = {}
Menu = { ModifyMenu = function(tag, fn) menus[tag] = fn end }

local addon = {}
assert(loadfile('Locale.lua'))('ChainReactionCompanion', addon)
assert(addon.Locale == LOCALE)
assert(loadfile('LootCore.lua'))('ChainReactionCompanion', addon)
assert(loadfile('LootGame.lua'))('ChainReactionCompanion', addon)
local Loot = addon.Loot
local events = frames[#frames]
local function fire(event, ...) events.scripts.OnEvent(events, event, ...) end
assert(events.events.CHAT_MSG_SYSTEM and events.events.LOOT_OPENED)
ChainReactionCompanionDB = { minimapHidden = true, collections = { scouting = {} } }
fire('ADDON_LOADED', 'ChainReactionCompanion')
assert(ChainReactionCompanionDB.loot.Version == 1 and ChainReactionCompanionDB.collections.scouting)
assert(Loot.Raid().id == 42)

-- The master looter's loot panel: epics and reserved items, not the green. It opens by itself: master loot is on, the player gives
-- the loot out, and the site's raid 42 is for this instance (Molten Core, 409), half an hour ago.
local shown = 0
addon.LootPanel = { Show = function() shown = shown + 1 end, Refresh = function() end, LootClosed = function() end,
	LootOpened = function() end, LootChanged = function() end }
fire('LOOT_OPENED')
assert(#Loot.items == 2 and Loot.items[1].id == 18814 and Loot.items[2].name == 'Arcanist Boots')
assert(shown == 1)

-- Not in another instance, nor without master loot, nor for another master looter; AutoOpen off keeps it shut.
local instanceInfo, lootMethod = GetInstanceInfo, C_PartyInfo.GetLootMethod
function GetInstanceInfo() return "Onyxia's Lair", 'raid', 9, '', 40, 0, false, 249 end
fire('LOOT_OPENED')
assert(shown == 1)
GetInstanceInfo = instanceInfo
C_PartyInfo.GetLootMethod = function() return 0 end -- free for all
fire('LOOT_OPENED')
assert(shown == 1)
C_PartyInfo.GetLootMethod = function() return 2, nil, 2 end -- raid2 gives the loot out
fire('LOOT_OPENED')
assert(shown == 1)
local st = ChainReactionCompanionDB.loot.Settings
C_PartyInfo.GetLootMethod = lootMethod
st.AutoOpen = false
fire('LOOT_OPENED')
assert(shown == 1)
st.AutoOpen = nil
fire('LOOT_OPENED')
assert(shown == 2)

-- Only the guild master (rank 0) and officers (rank 1) give the loot out, as on the site. A master looter of a lower
-- rank, or outside a guild, gets no window and one line in the chat, once a session; rolls, awards and undo are
-- refused with the same line, by /cr too.
local L = addon.L
local officersOnly = L.LOOT_PREFIX .. L.OFFICERS_ONLY
assert(Loot.IsOfficer() and Loot.AutoOpens())
guildRank = 0
assert(Loot.IsOfficer() and Loot.AutoOpens())
guildRank = 2
assert(not Loot.IsOfficer() and not Loot.AutoOpens())
local lines, said = #printed, #sent
fire('LOOT_OPENED')
fire('LOOT_READY')
assert(shown == 2 and #printed == lines + 1 and printed[#printed] == officersOnly)
Loot.Start(Loot.items[1])
assert(not Loot.session and not Loot.result and shown == 2)
assert(#printed == lines + 2 and printed[#printed] == officersOnly)
Loot.Award(Loot.items[1], 'Тошка', 'sr', 0)
SlashCmdList.CRLOOT('award Коля ms ' .. slots[1].link)
SlashCmdList.CRLOOT('roll ' .. slots[2].link)
Loot.Undo('site-5')
assert(#ChainReactionCompanionDB.loot.Awards == 0 and #given == 0 and not Loot.session and #sent == said)
assert(#printed == lines + 6 and printed[#printed] == officersOnly)
guildRank = nil
assert(not Loot.IsOfficer())
fire('LOOT_OPENED')
assert(shown == 2 and #printed == lines + 6)
guildRank = 1

-- A lone reserver in the raid wins without a roll; the award goes by master loot, and into the log once the server has
-- emptied the slot.
Loot.Start(Loot.items[1])
assert(sent[1].channel == 'RAID_WARNING' and sent[1].msg:find(tr('SR: Тошка, no roll', 'SR: Тошка, без ролла'), 1, true))
assert(Loot.result.winners[1] == 'Тошка' and Loot.result.kind == 'sr' and not Loot.session)
Loot.Award(Loot.result.item, 'Тошка', 'sr', 0)
assert(given[1].slot == 1 and given[1].cand == 2)
assert(#ChainReactionCompanionDB.loot.Awards == 0 and Loot.result, 'the game may still refuse')
fire('LOOT_SLOT_CLEARED', 1)
local rec = ChainReactionCompanionDB.loot.Awards[1]
assert(rec.Raid == 42 and rec.Zone == 2717 and rec.Item == 18814 and rec.ItemName == 'Choker of the Fire Lord' and
	rec.Name == 'Тошка' and rec.Slug == 'тошка-а' and rec.Kind == 'sr' and rec.By == 'Данпиэль' and
	rec.Uid == 'Player-1-ABC-1000000-1')
assert(sent[#sent].channel == 'RAID' and sent[#sent].msg:find('— Тошка (SR).', 1, true))
assert(Loot.result == nil)

-- Open rolls: MS /roll, OS /roll 99; Вася has +1 from the site, so Коля's lower roll wins.
Loot.Start(Loot.items[2])
local s = Loot.session
assert(s and s.mode == 'open' and s.ends == clock + 30, 'a roll lasts 30 s until set')
assert(sent[#sent].msg:find('+1: Вася +1', 1, true))
fire('CHAT_MSG_SYSTEM', roll('Вася', 90, 1, 100))
fire('CHAT_MSG_SYSTEM', roll('Коля', 30, 1, 100))
fire('CHAT_MSG_SYSTEM', roll('Тошка', 99, 1, 99))
fire('CHAT_MSG_SYSTEM', roll('Коля', 100, 1, 100)) -- a second roll does not count
fire('CHAT_MSG_SYSTEM', 'Someone says hi')
assert(#s.rolls == 3 and #s.ignored == 1)
local ticker = timers[#timers]
clock = clock + 28
ticker.fn()
assert(sent[#sent].msg:find('— 2...', 1, true))
clock = clock + 2
ticker.fn()
assert(s.closed and ticker.cancelled)
assert(sent[#sent].msg:find(tr('Коля wins: MS 30, +0.', 'выигрывает Коля: MS 30, +0.'), 1, true))
assert(Loot.result.winners[1] == 'Коля' and Loot.result.kind == 'ms' and Loot.result.roll == 30)
-- A roll after the end does not count.
fire('CHAT_MSG_SYSTEM', roll('Данпиэль', 100, 1, 100))
assert(#s.rolls == 3)
Loot.Award(Loot.result.item, 'Коля', 'ms', 30)
assert(given[2].slot == 2 and given[2].cand == 4 and not Loot.Plus()['коля'], 'no +1 before he has it')
fire('LOOT_SLOT_CLEARED', 2)
assert(sent[#sent].msg:find(tr('— Коля (MS, now +1).', '— Коля (MS, теперь +1).'), 1, true))
assert(Loot.Plus()['коля'] == 1 and Loot.Plus()['вася'] == 1)

-- A tie: those with the same highest roll roll again by themselves once the time is up, with the full time, as often as
-- they tie; anyone else's roll, a lower one's too, does not count then. One line in the chat tells of both.
Loot.Start(Loot.items[2])
fire('CHAT_MSG_SYSTEM', roll('Тошка', 50, 1, 100))
fire('CHAT_MSG_SYSTEM', roll('Данпиэль', 50, 1, 100))
fire('CHAT_MSG_SYSTEM', roll('Вася', 100, 1, 99))
do
	local first, said = Loot.session, #sent
	ticker = timers[#timers]
	clock = clock + 30
	ticker.fn()
	assert(first.closed and ticker.cancelled and not Loot.result and Loot.Busy() == first.item)
	s = Loot.session
	assert(s ~= first and s.mode == 'reroll' and s.kind == 'ms' and s.ends == clock + 30 and #sent == said + 1 and
		sent[#sent].msg:find(tr('tie (MS 50), Данпиэль, Тошка reroll: /roll (30 s)',
			'ничья (MS 50), перебрасывают Данпиэль, Тошка: /roll (30 с)'), 1, true))
	fire('CHAT_MSG_SYSTEM', roll('Вася', 100, 1, 100))
	fire('CHAT_MSG_SYSTEM', roll('Тошка', 7, 1, 100))
	fire('CHAT_MSG_SYSTEM', roll('Данпиэль', 7, 1, 100))
	assert(#s.rolls == 2)
	Loot.Stop()
	assert(Loot.session ~= s and Loot.session.mode == 'reroll' and not Loot.result, 'tied again')
	fire('CHAT_MSG_SYSTEM', roll('Тошка', 7, 1, 100))
	fire('CHAT_MSG_SYSTEM', roll('Данпиэль', 8, 1, 100))
	ticker = timers[#timers]
	clock = clock + 30
	ticker.fn()
	assert(#Loot.result.winners == 1 and Loot.result.winners[1] == 'Данпиэль' and Loot.result.kind == 'ms' and ticker.cancelled)
	-- Off spec ties roll again with /roll 99.
	Loot.Cancel()
	assert(Loot.result == nil and Loot.session == nil)
	Loot.Start(Loot.items[2])
	fire('CHAT_MSG_SYSTEM', roll('Тошка', 60, 1, 99))
	fire('CHAT_MSG_SYSTEM', roll('Данпиэль', 60, 1, 99))
	fire('CHAT_MSG_SYSTEM', roll('Вася', 20, 1, 99))
	Loot.Stop()
	assert(Loot.session.kind == 'os' and not Loot.session.eligible['вася'] and sent[#sent].msg:find('/roll 99', 1, true))
	Loot.Cancel()
	assert(Loot.result == nil and Loot.session == nil and sent[#sent].msg:find(tr('roll cancelled', 'ролл отменён'), 1, true))
end

-- Undo: the log's award is marked, the site's gets a tombstone; both leave the +1.
Loot.Undo(ChainReactionCompanionDB.loot.Awards[2].Uid)
Loot.Undo('site-5')
assert(ChainReactionCompanionDB.loot.Awards[2].Deleted)
local tomb = ChainReactionCompanionDB.loot.Awards[3]
assert(tomb.Uid == 'site-5' and tomb.Deleted and tomb.Raid == 42)
assert(next(Loot.Plus()) == nil)

-- Given from the game's own loot window, outside the rolls: once the server empties the slot, the master looter is
-- asked what for (Loot.asks, LootPanel.lua asks), and the answer is logged and told to the raid.
do
	local db = ChainReactionCompanionDB.loot
	local logged, said, refreshed = #db.Awards, #sent, 0
	addon.Main = { Refresh = function() refreshed = refreshed + 1 end }
	GiveMasterLoot(2, 3)
	assert(#Loot.asks == 0, 'not given yet: the game may refuse')
	fire('LOOT_SLOT_CLEARED', 1)
	assert(#Loot.asks == 0, 'another slot')
	fire('LOOT_SLOT_CLEARED', 2)
	local q = Loot.asks[1]
	assert(#Loot.asks == 1 and q.item.id == 16800 and q.name == 'Вася' and refreshed > 0)
	assert(#db.Awards == logged and #sent == said, 'nothing logged before the answer')
	fire('LOOT_SLOT_CLEARED', 2)
	assert(#Loot.asks == 1, 'asked once')
	Loot.Answer('sr?')
	assert(#Loot.asks == 1, 'no such answer')
	Loot.Answer('ms')
	local rec = db.Awards[logged + 1]
	assert(#Loot.asks == 0 and rec.Name == 'Вася' and rec.Kind == 'ms' and rec.Item == 16800 and rec.Quality == 4 and rec.Roll == 0)
	assert(sent[#sent].msg:find(tr('— Вася (MS, now +1).', '— Вася (MS, теперь +1).'), 1, true))
	assert(Loot.Undo(rec.Uid) == nil and rec.Deleted)

	-- Two in a row wait in turn; a disenchant is logged with the awards, adds no +1, can be undone.
	GiveMasterLoot(2, 4)
	fire('LOOT_SLOT_CLEARED', 2)
	GiveMasterLoot(2, 3)
	fire('LOOT_SLOT_CLEARED', 2)
	assert(#Loot.asks == 2 and Loot.asks[1].name == 'Коля' and Loot.asks[2].name == 'Вася')
	Loot.Answer('de')
	local de = db.Awards[logged + 2]
	assert(#Loot.asks == 1 and #db.Awards == logged + 2 and de.Name == 'Коля' and de.Kind == 'de')
	assert(sent[#sent].msg:find('— Коля (DE).', 1, true) and next(Loot.Plus()) == nil)
	local awards = Loot.Awards()
	assert(#awards == 2 and awards[2].kind == 'de', 'among what the raid got')
	Loot.Undo(de.Uid)
	assert(#Loot.Awards() == 1)
	-- Closed without an answer: not logged, and the chat says how to.
	said = #sent
	Loot.DropAsk()
	assert(#Loot.asks == 0 and #db.Awards == logged + 2 and #sent == said and printed[#printed]:find('/cr award Вася', 1, true))
	Loot.DropAsk()
	Loot.Answer('ms')
	assert(#db.Awards == logged + 2, 'nothing waits')

	-- Nothing to ask: one who reserved the item gets it as SR, and the winner of its rolls as they ended.
	GiveMasterLoot(1, 2)
	fire('LOOT_SLOT_CLEARED', 1)
	rec = db.Awards[#db.Awards]
	assert(#Loot.asks == 0 and rec.Name == 'Тошка' and rec.Kind == 'sr' and rec.Item == 18814)
	Loot.Undo(rec.Uid)
	Loot.Start(Loot.items[2])
	fire('CHAT_MSG_SYSTEM', roll('Коля', 77, 1, 99))
	Loot.Stop()
	GiveMasterLoot(2, 4)
	fire('LOOT_SLOT_CLEARED', 2)
	rec = db.Awards[#db.Awards]
	assert(#Loot.asks == 0 and not Loot.result and rec.Name == 'Коля' and rec.Kind == 'os' and rec.Roll == 77)
	Loot.Undo(rec.Uid)
	-- Someone else than the winner: asked, and the result no longer waits.
	Loot.Start(Loot.items[2])
	fire('CHAT_MSG_SYSTEM', roll('Коля', 77, 1, 99))
	Loot.Stop()
	GiveMasterLoot(2, 3)
	fire('LOOT_SLOT_CLEARED', 2)
	assert(#Loot.asks == 1 and Loot.asks[1].name == 'Вася' and not Loot.result)
	Loot.DropAsk()

	-- No question: an award of the addon's own, a green nobody reserved, a hand-out the server refused (the loot closes
	-- with the item in it), loot outside the guild's raids, a master looter who is not an officer.
	logged = #db.Awards
	Loot.Award(Loot.items[2], 'Коля', 'os', 0)
	fire('LOOT_SLOT_CLEARED', 2)
	assert(#Loot.asks == 0 and #db.Awards == logged + 1)
	Loot.Undo(db.Awards[#db.Awards].Uid)
	GiveMasterLoot(3, 3)
	fire('LOOT_SLOT_CLEARED', 3)
	GiveMasterLoot(2, 3)
	fire('LOOT_CLOSED')
	fire('LOOT_SLOT_CLEARED', 2)
	function GetInstanceInfo() return "Onyxia's Lair", 'raid', 9, '', 40, 0, false, 249 end
	GiveMasterLoot(2, 3)
	fire('LOOT_SLOT_CLEARED', 2)
	GetInstanceInfo = instanceInfo
	guildRank = 2
	GiveMasterLoot(2, 3)
	fire('LOOT_SLOT_CLEARED', 2)
	guildRank = 1
	assert(#Loot.asks == 0 and #db.Awards == logged + 1)

	-- With the loot window's own opening off the question comes all the same: then the game's window gives the loot out.
	st.AutoOpen = false
	GiveMasterLoot(2, 3)
	fire('LOOT_SLOT_CLEARED', 2)
	assert(#Loot.asks == 1)
	Loot.DropAsk()
	st.AutoOpen = nil

	-- The server refuses an award of the addon's (full bags): nothing is logged, no +1, the chat says so, and the result
	-- waits. Given to another then, only they are logged.
	local later
	C_Timer.After = function(_, fn) later = fn end
	logged = #db.Awards
	Loot.Start(Loot.items[2])
	fire('CHAT_MSG_SYSTEM', roll('Коля', 77, 1, 100))
	Loot.Stop()
	Loot.Award(Loot.result.item, 'Коля', 'ms', 77)
	later()
	assert(#db.Awards == logged and next(Loot.Plus()) == nil and Loot.result and #Loot.Waiting() == 0)
	assert(printed[#printed] == L.LOOT_PREFIX .. string.format(L.GIVE_REFUSED, slots[2].link, 'Коля'))
	Loot.Award(Loot.result.item, 'Вася', 'ms', 0)
	fire('LOOT_SLOT_CLEARED', 2)
	assert(#db.Awards == logged + 1 and db.Awards[#db.Awards].Name == 'Вася' and not Loot.result and not Loot.Plus()['коля'])
	local lines = #printed
	later()
	assert(#printed == lines, 'given: nothing to say')
	Loot.Undo(db.Awards[#db.Awards].Uid)
	-- A refused award called off: the slot given to nobody of the addon's later on is not logged as his.
	Loot.Award(Loot.items[2], 'Коля', 'ms', 0)
	Loot.Start(Loot.items[2])
	fire('LOOT_SLOT_CLEARED', 2)
	assert(#db.Awards == logged + 1 and Loot.session)
	Loot.Cancel()
	-- The game itself fails: said, not logged.
	local give = GiveMasterLoot
	GiveMasterLoot = function() error('no') end
	Loot.Award(Loot.items[2], 'Коля', 'ms', 0)
	GiveMasterLoot = give
	fire('LOOT_SLOT_CLEARED', 2)
	assert(#db.Awards == logged + 1 and #Loot.Waiting() == 0 and printed[#printed]:find(L.ML_REFUSED, 1, true))

	-- The loot closed before the server answered: it waits to be handed over. Given from the loot after all, it no longer does.
	Loot.Award(Loot.items[2], 'Коля', 'ms', 5)
	fire('LOOT_CLOSED')
	local w = Loot.Waiting()[1]
	assert(#db.Awards == logged + 1 and #Loot.Waiting() == 1 and w == db.Waiting[1] and w.Name == 'Коля' and w.Kind == 'ms'
		and w.Item == 16800 and w.Roll == 5 and w.Raid == 42 and w.Zone == 2717 and w.Quality == 4)
	fire('LOOT_OPENED')
	GiveMasterLoot(2, 4)
	fire('LOOT_SLOT_CLEARED', 2)
	assert(#Loot.Waiting() == 0 and #Loot.asks == 0 and db.Awards[#db.Awards].Name == 'Коля' and db.Awards[#db.Awards].Kind == 'ms')
	Loot.Undo(db.Awards[#db.Awards].Uid)

	-- Won out of the bags: logged, with the +1, once a trade with the winner went through with the item in it. A trade
	-- called off, with someone else, or of another item logs nothing.
	local thing = { id = 99999, link = '|cffa335ee|Hitem:99999::::::::60:::::|h[Thing]|h|r', name = 'Thing' }
	local traded = {}
	function GetTradePlayerItemLink(i) return traded[i] end
	ERR_TRADE_COMPLETE = 'Trade complete.'
	local function trade(with, item, done)
		group.NPC = with
		traded = {}
		fire('TRADE_SHOW')
		traded = { [3] = item, [7] = thing.link }
		fire('TRADE_ACCEPT_UPDATE', 1, 0)
		traded = {}
		fire('TRADE_ACCEPT_UPDATE', 0, 0)
		if not done then fire('UI_INFO_MESSAGE', 1, 'Trade cancelled.') end
		if done then fire('UI_INFO_MESSAGE', 1, ERR_TRADE_COMPLETE) end
		group.NPC = nil
	end
	logged, said = #db.Awards, #sent
	Loot.Award(thing, 'Вася', 'ms', 50)
	assert(#Loot.Waiting() == 1 and #db.Awards == logged and #sent == said and not Loot.Plus()['вася'])
	assert(printed[#printed]:find(tr('over to Вася yourself', 'вручную, получает Вася'), 1, true))
	trade('Вася', thing.link)
	trade('Коля', thing.link, true)
	trade('Вася', slots[2].link, true)
	fire('UI_INFO_MESSAGE', 1, ERR_TRADE_COMPLETE) -- no trade under way
	assert(#Loot.Waiting() == 1 and #db.Awards == logged)
	trade('Вася-Realm', thing.link, true)
	rec = db.Awards[#db.Awards]
	assert(#Loot.Waiting() == 0 and #db.Awards == logged + 1 and rec.Item == 99999 and rec.Name == 'Вася' and rec.Kind == 'ms'
		and rec.Roll == 50 and rec.Raid == 42 and rec.ItemName == 'Thing' and rec.Quality == 4 and Loot.Plus()['вася'] == 1)
	assert(sent[#sent].msg:find(tr('Вася (MS, now +1)', 'Вася (MS, теперь +1)'), 1, true))
	Loot.Undo(rec.Uid)
	-- By hand: given or not. Two of an item for one player wait apart. What nobody took is forgotten in two days.
	Loot.Award(thing, 'Вася', 'ms', 1)
	Loot.Award(thing, 'Вася', 'os', 2)
	logged = #db.Awards
	Loot.HandedOver(Loot.Waiting()[2])
	assert(#Loot.Waiting() == 1 and Loot.Waiting()[1].Kind == 'ms' and db.Awards[#db.Awards].Kind == 'os')
	Loot.Undo(db.Awards[#db.Awards].Uid)
	Loot.NotHandedOver(Loot.Waiting()[1])
	Loot.HandedOver({})
	assert(#Loot.Waiting() == 0 and #db.Awards == logged + 1 and printed[#printed]:find(string.format(L.WAIT_DROPPED, thing.link, 'Вася'), 1, true))
	Loot.Award(thing, 'Вася', 'os', 2)
	addon.LootCore.Prune(db, clock + 86400)
	assert(#Loot.Waiting() == 1)
	addon.LootCore.Prune(db, clock + 3 * 86400)
	assert(#Loot.Waiting() == 0)
	-- Logged at once: the master looter's own out of the bags, and what /cr award says is given.
	Loot.Award(thing, 'Данпиэль', 'os', 0)
	assert(#Loot.Waiting() == 0 and db.Awards[#db.Awards].Name == 'Данпиэль')
	Loot.Undo(db.Awards[#db.Awards].Uid)
	Loot.Award(thing, 'Коля', 'ms', 9)
	SlashCmdList.CRLOOT('award Коля os ' .. thing.link)
	assert(#Loot.Waiting() == 0 and db.Awards[#db.Awards].Name == 'Коля' and db.Awards[#db.Awards].Kind == 'os', 'no longer waits')
	Loot.Undo(db.Awards[#db.Awards].Uid)
	C_Timer.After = nil
	addon.Main = nil
	Loot.Cancel() -- the rolls above, over
	assert(next(Loot.Plus()) == nil and not Loot.session and not Loot.result)
	for i = #db.Awards, 4, -1 do db.Awards[i] = nil end
end

-- The game's master loot menu after quick looting: another addon calls LootSlot, no row of the game's window is clicked,
-- and "Assign Loot" still lists the group for that very item. The menu's functions are as the game has them
-- (Blizzard_UIPanels_Game, GroupLootFrame.lua); the client refuses GetMasterLootCandidate without a slot.
do
	local candidate, mine = GetMasterLootCandidate, { [2] = true, [3] = true }
	function GetMasterLootCandidate(slot, i)
		if type(slot) ~= 'number' then error('Usage: GetMasterLootCandidate(slot, index)') end
		return mine[slot] and candidate(slot, i) or nil
	end
	LootFrame = {}
	local function assign()
		local names = {}
		for i = 1, 40 do names[#names + 1] = GetMasterLootCandidate(LootFrame.selectedSlot, i) end
		assert(LootFrame.selectedLootFrame, 'the list has a place to stand')
		return names
	end
	assert(not pcall(assign), 'the error as it was')
	for slot = 1, #slots do LootSlot(slot) end
	assert(#assign() == 4 and LootFrame.selectedSlot == 3 and LootFrame.selectedItemLink == slots[3].link
		and LootFrame.selectedQuality == 2 and LootFrame.selectedItemName == 'name' and LootFrame.selectedTexture == 'icon')
	local n, asks = #given, #Loot.asks
	GiveMasterLoot(LootFrame.selectedSlot, 1)
	fire('LOOT_SLOT_CLEARED', 3)
	assert(#given == n + 1 and given[#given].slot == 3 and #Loot.asks == asks, 'a green to oneself: no roll, no question')
	-- The slot clicked on the last corpse does not stay for this one's item.
	LootFrame.selectedSlot, LootFrame.selectedItemLink, LootFrame.selectedItemName = 1, 'old', 'Old'
	mine[3] = nil
	for slot = 1, #slots do LootSlot(slot) end
	assert(LootFrame.selectedSlot == 2 and LootFrame.selectedItemLink == slots[2].link and LootFrame.selectedItemName == 'name')
	-- What the game's own click set is left alone, and so is everything without an item to give out.
	local row = {}
	LootFrame = { selectedSlot = 2, selectedItemLink = slots[2].link, selectedLootFrame = row }
	LootSlot(2)
	LootSlot(1)
	LootSlot(9)
	assert(LootFrame.selectedSlot == 2 and LootFrame.selectedLootFrame == row)
	LootFrame = nil
	LootSlot(2)
	GetMasterLootCandidate = candidate
end

-- "Take it": the master looter takes an item without a roll, from a card of the panel or in the game's menu.
do
	local db = ChainReactionCompanionDB.loot
	local candidate, method = GetMasterLootCandidate, C_PartyInfo.GetLootMethod
	local n, logged, said = #given, #db.Awards, #sent
	local boots = Loot.items[2]
	assert(Loot.CanTake(boots) and not Loot.CanTake(nil) and not Loot.CanTake({ id = 99999, link = '[Thing]' }))
	Loot.Take(boots)
	assert(#given == n + 1 and given[#given].slot == 2 and given[#given].cand == 1, 'to the player')
	assert(#Loot.asks == 0 and #db.Awards == logged, 'full bags: the game may refuse')
	fire('LOOT_SLOT_CLEARED', 2)
	assert(#Loot.asks == 1 and Loot.asks[1].name == 'Данпиэль' and Loot.asks[1].item.id == 16800, 'asked what for')
	Loot.DropAsk()
	-- The loot is no longer there, another gives it out, the item cannot go to the player, no officer.
	Loot.Take({ id = 99999, link = '[Thing]' })
	assert(#given == n + 1 and printed[#printed]:find('[Thing]: ' .. L.ML_NOT_IN_WINDOW, 1, true))
	C_PartyInfo.GetLootMethod = function() return 2, nil, 2 end
	assert(not Loot.CanTake(boots))
	C_PartyInfo.GetLootMethod = method
	function GetMasterLootCandidate(slot, i) if slot ~= 2 or i > 1 then return candidate(slot, i) end end
	assert(not Loot.CanTake(boots) and Loot.CanTake(Loot.items[1]))
	guildRank = 2
	Loot.Take(Loot.items[1])
	guildRank = 1
	assert(#given == n + 1 and printed[#printed] == officersOnly)

	-- The game's menu: a green goes to the bags without a question or a line to the raid.
	local entry
	menus.MENU_GROUP_LOOT(nil, { CreateButton = function(_, text, fn) entry = { text = text, fn = fn } end })
	assert(entry.text == tr('Take it', 'Забрать'))
	LootFrame = {}
	LootSlot(3)
	entry.fn()
	fire('LOOT_SLOT_CLEARED', 3)
	assert(#given == n + 2 and given[#given].slot == 3 and given[#given].cand == 1)
	assert(#Loot.asks == 0 and #db.Awards == logged and #sent == said, 'no roll, no question')
	-- By the game's own function where it is, which asks first about an epic.
	local picked
	function MasterLooterFrame_SelectLootRecipient(i, name) picked = { i, name } end
	entry.fn()
	assert(#given == n + 2 and picked[1] == 1 and picked[2] == 'Данпиэль')
	MasterLooterFrame_SelectLootRecipient = nil
	-- An item that cannot go to the player, or none.
	LootFrame.selectedSlot = 2
	entry.fn()
	assert(#given == n + 2 and printed[#printed]:find(string.format(L.ML_NOT_CANDIDATE, 'Данпиэль'), 1, true))
	LootFrame = nil
	entry.fn()
	assert(#given == n + 2)
	GetMasterLootCandidate = candidate
end

-- Without master loot the player is told to trade it, and the award is logged after that.
GiveMasterLoot = nil
local function hand() Loot.HandedOver(Loot.Waiting()[#Loot.Waiting()]) end
Loot.Award(Loot.items[2], 'Вася', 'os', 0)
assert(#ChainReactionCompanionDB.loot.Awards == 3 and printed[#printed]:find(L.ML_NONE, 1, true))
hand()
assert(#ChainReactionCompanionDB.loot.Awards == 4)

-- +1 only for epics. An epic MS win adds +1; a blue item rolls without the +1 (the higher roll wins), adds none, and
-- the chat says so.
local awards = ChainReactionCompanionDB.loot.Awards
Loot.Award(Loot.items[2], 'Коля', 'ms', 0)
hand()
assert(sent[#sent].msg:find(tr('— Коля (MS, now +1).', '— Коля (MS, теперь +1).'), 1, true) and awards[#awards].Quality == 4)
local blue = Loot.ItemOf('|cff0070dd|Hitem:13000::::::::60:::::|h[Blue Thing]|h|r')
assert(Loot.Quality(blue) == 3 and Loot.Quality(Loot.items[2]) == 4, 'from the link, from the loot window')
Loot.Start(blue)
assert(Loot.session.free and sent[#sent].msg:find(tr('Not epic: no +1.', 'Не эпик: без +1.'), 1, true)
	and not sent[#sent].msg:find('+1:', 1, true))
fire('CHAT_MSG_SYSTEM', roll('Коля', 90, 1, 100))
fire('CHAT_MSG_SYSTEM', roll('Вася', 20, 1, 100))
Loot.Stop()
assert(Loot.result.winners[1] == 'Коля', 'his +1 does not count for a blue')
assert(sent[#sent].msg:find(tr('Коля wins: MS 90.', 'выигрывает Коля: MS 90.'), 1, true))
Loot.Award(Loot.result.item, 'Коля', 'ms', 90)
hand()
assert(awards[#awards].Item == 13000 and awards[#awards].Quality == 3 and awards[#awards].Kind == 'ms')
assert(sent[#sent].msg:find(tr('— Коля (MS, not epic: no +1).', '— Коля (MS, не эпик: без +1).'), 1, true))
assert(Loot.Plus()['коля'] == 1, 'the blue adds no +1')
-- An award without its quality (an older log, another officer's from the site): the game's item cache knows it.
awards[#awards].Quality = nil
assert(Loot.Plus()['коля'] == 2, 'not known: counted, as before the rule')
GetItemInfo = function(id) if id == 13000 then return 'Blue Thing', nil, 3 end end
assert(Loot.Plus()['коля'] == 1)
GetItemInfo = nil
awards[#awards].Quality = 3

-- Random of the group: the loot window's candidates for the item, numbered in the raid chat (not a raid warning); the
-- master looter's own /roll 1-N picks, anyone else's or another range does not; the result waits for Award, as OS.
local rolled
function RandomRoll(low, high) rolled = { low, high } end
Loot.Random(Loot.items[1])
local rr = Loot.random
assert(rr and #rr.names == 4 and rr.names[1] == 'Вася' and rr.names[4] == 'Тошка' and rolled[1] == 1 and rolled[2] == 4)
assert(sent[#sent].channel == 'RAID' and sent[#sent].msg:find('/roll 1-4: 1:Вася, 2:Данпиэль, 3:Коля, 4:Тошка.', 1, true))
-- Nothing else starts meanwhile.
local said = #sent
Loot.Start(Loot.items[2])
Loot.Random(Loot.items[2])
assert(Loot.random == rr and not Loot.session and #sent == said and printed[#printed]:find(Loot.items[1].link, 1, true))
fire('CHAT_MSG_SYSTEM', roll('Тошка', 2, 1, 4)) -- not the master looter's
fire('CHAT_MSG_SYSTEM', roll('Данпиэль', 2, 1, 100)) -- another range
assert(Loot.random == rr and not Loot.result)
fire('CHAT_MSG_SYSTEM', roll('Данпиэль', 3, 1, 4))
assert(not Loot.random and Loot.result.random and Loot.result.winners[1] == 'Коля' and Loot.result.kind == 'os'
	and Loot.result.roll == 3)
assert(sent[#sent].msg:find(tr('random 3: Коля.', 'рандом 3: Коля.'), 1, true))
Loot.Award(Loot.result.item, 'Коля', 'os', 3)
hand()
assert(awards[#awards].Kind == 'os' and awards[#awards].Roll == 3 and awards[#awards].Name == 'Коля' and not Loot.result)
assert(Loot.Plus()['коля'] == 1, 'a random adds no +1')
-- Outside the loot window: the group online. Without RandomRoll the master looter types the roll; Cancel ends it.
function UnitIsConnected(unit) return unit ~= 'raid4' end
RandomRoll = nil
local names = Loot.RandomNames({ id = 99999 })
assert(#names == 3 and names[1] == 'Вася' and names[2] == 'Данпиэль' and names[3] == 'Тошка')
Loot.Random({ id = 99999, link = '[Thing]' })
assert(Loot.random and printed[#printed]:find('/roll 3', 1, true))
Loot.Cancel()
assert(not Loot.random and sent[#sent].msg:find('[Thing]', 1, true))
fire('CHAT_MSG_SYSTEM', roll('Данпиэль', 1, 1, 3))
assert(not Loot.result, 'a roll after the cancel picks nobody')
UnitIsConnected = nil

-- Long messages are cut at sentence ends within the chat's limit.
local parts = Loot.Split(string.rep('слово ', 15) .. '. ' .. string.rep('ещё ', 60))
assert(#parts == 3 and parts[1]:sub(-1) == '.' and #parts[2] <= 250 and #parts[3] <= 250 and not parts[2]:find('^ '))

-- /cr
SlashCmdList.CRLOOT('raid 42')
assert(ChainReactionCompanionDB.loot.ActiveRaid == 42)
SlashCmdList.CRLOOT('raid auto')
assert(ChainReactionCompanionDB.loot.ActiveRaid == nil)
SlashCmdList.CRLOOT('time 20')
assert(Loot.Seconds() == 20 and
	printed[#printed] == tr('|cfff2c351CR loot:|r a roll lasts 20 s.', '|cfff2c351CR лут:|r ролл длится 20 с.'))
-- The help by rank: a member's six lines, an officer's the loot and raid commands besides.
guildRank = 2
local lines = #printed
SlashCmdList.CRLOOT('help')
assert(#printed == lines + 6 and printed[#printed]:find('/cr mapshots', 1, true), "a member's help")
local memberHelp = table.concat(printed, '\n', lines + 1)
assert(memberHelp:find('/cr craft', 1, true) and not memberHelp:find('/cr award', 1, true), "everyone's craft orders")
guildRank = 1
lines = #printed
SlashCmdList.CRLOOT('help')
local help = table.concat(printed, '\n', lines + 1)
assert(#printed == lines + 12 and help:find('/cr loot', 1, true) and not help:find('/cr guild', 1, true))
assert(help:find('/cr awards', 1, true) and printed[#printed - 1]:find('/cr invite', 1, true)
	and printed[#printed]:find('/cr guest', 1, true), 'the randoms last')
SlashCmdList.CRLOOT('award Коля ms ' .. slots[1].link)
assert(awards[#awards].Name == 'Коля' and awards[#awards].Kind == 'ms')
SlashCmdList.CRLOOT('roll ' .. slots[2].link)
assert(Loot.session and Loot.session.ends == clock + 20)
fire('LOOT_CLOSED')
assert(#Loot.items == 0)

-- Only the guild master and officers change the site's raids: anyone else is told so and nothing is recorded.
guildRank = 2
Loot.EditRaid(42, { Status = 'open', SR = 2 })
assert(#ChainReactionCompanionDB.loot.RaidEdits == 0 and Loot.Raid().status == 'locked')
assert(printed[#printed] == L.LOOT_PREFIX .. L.RAID_OFFICERS_ONLY)
guildRank = 1

-- A raid changed here: the record waits in the SavedVariables, the raid shows the change until Sidekick has taken it.
Loot.EditRaid(42, { Status = 'open', SR = 2 })
local edit = ChainReactionCompanionDB.loot.RaidEdits[1]
assert(edit and edit.Raid == 42 and edit.Status == 'open' and edit.SR == 2 and edit.By == 'Данпиэль'
	and edit.Uid:find('^Player%-1%-ABC%-'))
assert(Loot.Raid().status == 'open' and Loot.Raid().sr == 2 and Loot.SiteSync().raids[1].status == 'locked')
assert(Loot.PendingEdits() == 1)
Loot.EditRaid(99, { Status = 'done' }) -- not in the site's data
assert(#ChainReactionCompanionDB.loot.RaidEdits == 1)
ChainReactionLootSync.uploaded = { raids = edit.Changed }
assert(Loot.PendingEdits() == 0 and Loot.Raid().status == 'locked', 'taken by Sidekick: the site says')
fire('ADDON_LOADED', 'ChainReactionCompanion')
assert(#ChainReactionCompanionDB.loot.RaidEdits == 0, 'pruned at the next load')
ChainReactionLootSync.uploaded = nil

-- No site data: the raid is unknown, awards are logged without one.
ChainReactionLootSync = nil
assert(Loot.Raid() == nil)

-- What went to the chat has none of the signs the game's fonts for a Russian client lack (Style.Glyphs): boxes there.
for _, sign in ipairs({ '→', '·', '…' }) do
	for _, m in ipairs(sent) do assert(not m.msg:find(sign, 1, true), m.msg) end
	for _, m in ipairs(printed) do assert(not m:find(sign, 1, true), m) end
end

print('loot game tests passed (' .. LOCALE .. ')')
-- The same tests on a Russian client.
if LOCALE == 'enUS' then assert(loadfile(arg[0]))('ruRU') end
