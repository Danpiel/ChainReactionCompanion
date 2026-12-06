-- Chain Reaction guild data in the game: roster changes from the guild's event log (or the system chat), the guild
-- bank when the player opens it, the guild calendar after login, and the site's events added to the in-game calendar on a click. Everything goes
-- into ChronicleCompanionForeverDB.guild with the contract's field names (docs/guild.md); the rules are
-- GuildCore.lua's and the view is GuildUI.lua's. None of the game calls below is verified on the WoW Forever client:
-- each one is checked for existence and called under pcall.
local ADDON_NAME, addon = ...
local Core, L = addon.GuildCore, addon.L
local Guild = {}
addon.Guild = Guild

local OPEN_CALENDAR_AFTER = 5 -- seconds after login
local LOG_AFTER, LOG_EVERY, LOG_AFTER_CHAT = 10, 600, 2 -- seconds: the guild's log after login, then, after a message
local BANK_SETTLE, CALENDAR_SETTLE = 1.5, 2 -- seconds a burst of events is waited out before reading

-- Game calls -------------------------------------------------------------------------------------------------------

local function pass(ok, ...)
	if ok then return ... end
end
-- safe calls a game function that may be missing or fail on this client: its results, or nil.
local function safe(fn, ...)
	if type(fn) == "function" then return pass(pcall(fn, ...)) end
end
Guild.Safe = safe

local function secret(v)
	return type(issecretvalue) == "function" and issecretvalue(v) == true
end

local function now()
	return safe(time) or 0
end

-- after runs fn in sec seconds; false when the client has no timers.
local function after(sec, fn)
	if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
		C_Timer.After(sec, fn)
		return true
	end
	return false
end

local function say(msg)
	if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage(L.GUILD_PREFIX .. msg) end
end
Guild.Print = say

local function refresh()
	if addon.LootUI then addon.LootUI.Refresh() end
end

local function str(v)
	return type(v) == "string" and not secret(v) and v ~= "" and v or nil
end

-- Data ---------------------------------------------------------------------------------------------------------------

function Guild.DB()
	if type(ChronicleCompanionForeverDB) ~= "table" then ChronicleCompanionForeverDB = {} end
	return Core.DB(ChronicleCompanionForeverDB)
end

-- Data is the site's data Sidekick wrote (LootSync.lua): features, events, the guild's name.
function Guild.Data()
	return _G.ChronicleLootSync
end

-- Name is the player's guild as the game shows it; nil outside a guild or before the game knows it.
function Guild.Name()
	return str(safe(GetGuildInfo, "player"))
end

function Guild.Allowed(feature)
	return Core.Allowed(Guild.Data(), feature, Guild.Name())
end

local function me()
	return str(safe(UnitName, "player"))
end

local function dayOf(t)
	return safe(date, "%Y-%m-%d", t)
end

-- Roster -------------------------------------------------------------------------------------------------------------
--
-- The guild's event log has the roster changes with whole names (surnames too, none declined). It is asked for
-- (QueryGuildEventLog; GUILD_EVENT_LOG_UPDATE says it arrived) LOG_AFTER seconds after login, every LOG_EVERY seconds
-- and LOG_AFTER_CHAT seconds after a roster message in the chat. A client without the log records the chat's
-- messages instead.

local function hasLog()
	return type(QueryGuildEventLog) == "function" and type(GetNumGuildEvents) == "function" and
		type(GetGuildEventInfo) == "function"
end

-- QueryLog asks the server for the guild's event log; false when the client has none or the roster is not captured.
function Guild.QueryLog()
	if not Guild.loaded or not hasLog() or not Guild.Allowed("roster") then return false end
	safe(QueryGuildEventLog)
	return true
end

-- ReadLog reads the guild's event log the server sent: the roster changes the log has not had yet are kept
-- (GuildCore.MergeRosterLog).
function Guild.ReadLog()
	if not Guild.loaded or not hasLog() then return end
	local guild = Guild.Name()
	if not Core.Allowed(Guild.Data(), "roster", guild) then return end
	local capture, entries = now(), {}
	local n = safe(GetNumGuildEvents)
	for i = 1, type(n) == "number" and math.min(n, 1000) or 0 do
		local v = { safe(GetGuildEventInfo, i) }
		local hidden = false
		for k = 1, 8 do hidden = hidden or secret(v[k]) end
		if not hidden then entries[#entries + 1] = Core.LogEntry(capture, unpack(v, 1, 8)) end
	end
	if #Core.MergeRosterLog(Guild.DB(), entries, capture, guild) > 0 then refresh() end
end

local logSoon = false -- a query after a roster message is waiting
local function queryLogSoon()
	if logSoon then return end
	logSoon = true
	local function ask()
		logSoon = false
		Guild.QueryLog()
	end
	if not after(LOG_AFTER_CHAT, ask) then ask() end
end

-- OnSystem reads a system message: a roster change of the player's guild asks for the guild's log, or without one is
-- logged once (GuildCore.RecordRoster).
function Guild.OnSystem(line)
	if not Guild.loaded or not Guild.parsers or type(line) ~= "string" or secret(line) then return end
	local ev = Core.ParseRoster(Guild.parsers, line)
	if not ev then return end
	local guild = Guild.Name()
	if not Core.Allowed(Guild.Data(), "roster", guild) then return end
	if hasLog() then return queryLogSoon() end
	if ev.Kind == "invite" then ev.Actor = me() or "" end
	ev.Guild = guild
	local _, added = Core.RecordRoster(Guild.DB(), ev, str(safe(UnitGUID, "player")) or me() or "?", now())
	if added then refresh() end
end

-- The guild bank -----------------------------------------------------------------------------------------------------
--
-- On opening, the viewable tabs are asked for one at a time (QueryGuildBankTab; GUILDBANKBAGSLOTS_CHANGED says the
-- asked tab arrived, else it is given up after 2 s), each tab's log and the money log too (QueryGuildBankLog). Each
-- burst of bank events is read BANK_SETTLE seconds later: the tabs that arrived (or show items), the money and the
-- logs. A tab that never arrived is left out, so an unread tab is never sent as empty.

local bank = { open = false, openedAt = 0, queue = {}, loaded = {}, token = 0 }
Guild.bank = bank

local function guildBanker()
	local types = Enum and Enum.PlayerInteractionType
	return type(types) == "table" and types.GuildBanker or 10
end

local function numTabs()
	local n = safe(GetNumGuildBankTabs)
	return type(n) == "number" and n or 0
end

local function moneyTabs()
	if type(MAX_GUILDBANK_TABS) == "number" then return { MAX_GUILDBANK_TABS + 1 } end
	return { 7, 9 } -- the money log is the tab after the last: 6 tabs in older clients, 8 in newer
end

local pump
local function later(sec)
	bank.token = bank.token + 1
	local token = bank.token
	return after(sec, function()
		if bank.token == token then pump() end
	end)
end

pump = function()
	bank.waiting = nil
	if not bank.open then return end
	local job = table.remove(bank.queue, 1)
	if not job then return end
	if job.money then
		for _, tab in ipairs(moneyTabs()) do safe(QueryGuildBankLog, tab) end
		if not later(0.3) then pump() end
	elseif job.log then
		safe(QueryGuildBankLog, job.tab)
		if not later(0.3) then pump() end
	else
		bank.waiting = job.tab
		safe(QueryGuildBankTab, job.tab)
		if not later(2) then pump() end
	end
end

local function startQueries()
	if not bank.open or bank.queued or numTabs() == 0 then return end
	bank.queued, bank.queue = true, {}
	for tab = 1, numTabs() do
		local _, _, viewable = safe(GetGuildBankTabInfo, tab)
		if viewable then
			bank.queue[#bank.queue + 1] = { tab = tab }
			bank.queue[#bank.queue + 1] = { tab = tab, log = true }
		end
	end
	bank.queue[#bank.queue + 1] = { money = true }
	pump()
end

local function bankChanged()
	if not bank.open or bank.scheduled then return end
	bank.scheduled = true
	if not after(BANK_SETTLE, Guild.CaptureBank) then Guild.CaptureBank() end
end

local function bankOpened()
	if bank.open and now() - bank.openedAt < 3 then return end -- both opening events of one opening
	if not Guild.loaded or not Guild.Allowed("bank") then return end
	bank.open, bank.openedAt, bank.queued, bank.queue, bank.loaded, bank.moneySeen = true, now(), false, {}, {}, false
	startQueries()
	bankChanged()
end

local function bankClosed()
	bank.open, bank.queue, bank.waiting = false, {}, nil
	bank.token = bank.token + 1
end

local function tabArrived()
	if bank.waiting then
		bank.loaded[bank.waiting] = true
		if not later(0.3) then pump() end
	end
	bankChanged()
end

-- readTab is a viewable tab's items, or nil when it did not arrive.
local function readTab(tab, name, icon)
	local items = {}
	local slots = type(MAX_GUILDBANK_SLOTS_PER_TAB) == "number" and MAX_GUILDBANK_SLOTS_PER_TAB or 98
	for slot = 1, slots do
		local link = str(safe(GetGuildBankItemLink, tab, slot))
		local id = link and tonumber(link:match("item:(%d+)"))
		if id then
			local _, count = safe(GetGuildBankItemInfo, tab, slot)
			items[#items + 1] = { Slot = slot, Item = id, Count = type(count) == "number" and count > 0 and count or 1,
				Name = link:match("%[(.-)%]") or "" }
		end
	end
	if not bank.loaded[tab] and #items == 0 then return nil end
	return { Index = tab, Name = str(name) or "", Icon = icon, Items = items }
end

-- CaptureBank reads the open bank into Bank (when any tab or the money was read) and the logs into BankLog.
function Guild.CaptureBank()
	bank.scheduled = false
	if not bank.open then return end
	local guild = Guild.Name()
	if not Core.Allowed(Guild.Data(), "bank", guild) then return end
	local db, t = Guild.DB(), now()
	local tabs, entries = {}, {}
	for tab = 1, numTabs() do
		local name, icon, viewable = safe(GetGuildBankTabInfo, tab)
		if viewable then
			tabs[#tabs + 1] = readTab(tab, name, icon)
			local n = safe(GetNumGuildBankTransactions, tab)
			for i = 1, type(n) == "number" and n or 0 do
				entries[#entries + 1] = Core.ItemEntry(tab, t, safe(GetGuildBankTransaction, tab, i))
			end
		end
	end
	local n = safe(GetNumGuildBankMoneyTransactions)
	for i = 1, type(n) == "number" and n or 0 do
		entries[#entries + 1] = Core.MoneyEntry(t, safe(GetGuildBankMoneyTransaction, i))
	end
	local money = safe(GetGuildBankMoney)
	if type(money) ~= "number" or secret(money) or money == 0 and not bank.moneySeen then money = -1 end
	if #tabs > 0 or money >= 0 then db.Bank = Core.BankSnapshot(guild, t, money, tabs) end
	Core.MergeBankLog(db, entries, t)
	refresh()
end

-- The guild calendar -------------------------------------------------------------------------------------------------
--
-- C_Calendar.OpenCalendar a few seconds after login asks the server for the calendar; every CALENDAR_UPDATE_EVENT_LIST
-- (that answer, or a change) reads the current and the next month. Times are the realm's as the client shows them,
-- made unix with time{} on this computer: right when the computer's time zone is the realm's (see docs/guild.md).
-- The day list has no description, so each guild event is opened once per session (C_Calendar.OpenEvent →
-- CALENDAR_OPEN_EVENT → GetEventInfo → CloseEvent) while the game's calendar window is closed.

local cal = { ready = false, queue = {}, tried = {}, token = 0 }
Guild.cal = cal

local function calendarShown()
	local frame = _G.CalendarFrame
	return type(frame) == "table" and frame.IsShown and frame:IsShown() and true or false
end

local function eventTypes()
	return Enum and type(Enum.CalendarEventType) == "table" and Enum.CalendarEventType or nil
end

-- unixOf is a CalendarTime ({year, month, monthDay, hour, minute}) as unix time, read on this computer's clock.
local function unixOf(ct)
	if type(ct) ~= "table" or type(ct.year) ~= "number" or type(ct.month) ~= "number" or type(ct.monthDay) ~= "number" then
		return nil
	end
	local t = safe(time, { year = ct.year, month = ct.month, day = ct.monthDay, hour = ct.hour or 0, min = ct.minute or 0, sec = 0 })
	return type(t) == "number" and t or nil
end

-- today is the realm's date ({year, month}), else this computer's.
local function today()
	local ct = type(C_DateAndTime) == "table" and safe(C_DateAndTime.GetCurrentCalendarTime)
	if type(ct) == "table" and type(ct.year) == "number" and type(ct.month) == "number" then return ct end
	local d = safe(date, "*t")
	return type(d) == "table" and d or nil
end

local function describe(uid, description, creator)
	local snap = Guild.DB().Calendar
	for _, e in ipairs(type(snap) == "table" and snap.Events or {}) do
		if e.Uid == uid then
			if str(description) then e.Description = description end
			if str(creator) then e.Creator = Core.Name(creator) end
		end
	end
end

local function nextDescription()
	cal.current = nil
	local C = C_Calendar
	if calendarShown() then
		cal.queue = {}
		return
	end
	local job = table.remove(cal.queue, 1)
	if not job then return refresh() end
	if not pcall(C.OpenEvent, job.offset, job.day, job.index) then return nextDescription() end
	cal.current = job
	cal.token = cal.token + 1
	local token = cal.token
	after(3, function()
		if cal.token == token and cal.current then
			safe(C.CloseEvent)
			nextDescription()
		end
	end)
end

-- OnOpenEvent takes the description and creator of the event opened for them.
function Guild.OnOpenEvent()
	local job, C = cal.current, C_Calendar
	if not job or type(C) ~= "table" then return end
	local info = safe(C.GetEventInfo)
	if type(info) == "table" and info.title == job.title then describe(job.uid, info.description, info.creator) end
	safe(C.CloseEvent)
	cal.current = nil
	cal.token = cal.token + 1
	if not after(0.2, nextDescription) then nextDescription() end
end

local function queueDescriptions(where)
	local C = C_Calendar
	if cal.current or #cal.queue > 0 or calendarShown() or type(C.OpenEvent) ~= "function"
		or type(C.GetEventInfo) ~= "function" then
		return
	end
	for _, e in ipairs(Guild.DB().Calendar.Events) do
		local w = where[e.Uid]
		if w and not cal.tried[e.Uid] then
			cal.tried[e.Uid] = true
			cal.queue[#cal.queue + 1] = { uid = e.Uid, title = e.Title, offset = w[1], day = w[2], index = w[3] }
		end
	end
	if #cal.queue > 0 and not after(1, nextDescription) then nextDescription() end
end

function Guild.OpenCalendar()
	if type(C_Calendar) == "table" then safe(C_Calendar.OpenCalendar) end
end

-- ReadCalendar reads the guild events and announcements of the current and the next month into Calendar.
function Guild.ReadCalendar()
	cal.scheduled = false
	local guild, C = Guild.Name(), C_Calendar
	if not Core.Allowed(Guild.Data(), "calendar", guild) or type(C) ~= "table"
		or type(C.GetNumDayEvents) ~= "function" or type(C.GetDayEvent) ~= "function" then
		return
	end
	local d = today()
	if not d then return end
	-- Day events are asked by month offsets from the calendar's month, which the game's window may have moved;
	-- the client holds the month before and after it.
	local first = 0
	local shown = safe(C.GetMonthInfo, 0)
	if type(shown) == "table" and type(shown.month) == "number" and type(shown.year) == "number" then
		first = (d.year - shown.year) * 12 + d.month - shown.month
	end
	if first < -1 or first > 0 then
		if not calendarShown() then safe(C.SetAbsMonth, d.month, d.year) end
		return
	end
	local events, where, types = {}, {}, eventTypes()
	for k = 0, 1 do
		local offset = first + k
		local info = safe(C.GetMonthInfo, offset)
		local days = type(info) == "table" and type(info.numDays) == "number" and info.numDays or 31
		for day = 1, days do
			local n = safe(C.GetNumDayEvents, offset, day)
			for i = 1, type(n) == "number" and n or 0 do
				local ev = safe(C.GetDayEvent, offset, day, i)
				local e = type(ev) == "table" and Core.CalendarEvent(ev, unixOf(ev.startTime), types)
				if e and not where[e.Uid] then
					events[#events + 1] = e
					where[e.Uid] = { offset, day, i }
				end
			end
		end
	end
	local ny, nm = d.year, d.month + 2
	if nm > 12 then ny, nm = ny + 1, nm - 12 end
	local from = unixOf({ year = d.year, month = d.month, monthDay = 1 })
	local to = unixOf({ year = ny, month = nm, monthDay = 1 })
	if not from or not to then return end
	local db = Guild.DB()
	db.Calendar = Core.CalendarSnapshot(guild, now(), from, to, events, db.Calendar)
	queueDescriptions(where)
	refresh()
end

local function calendarChanged()
	cal.ready = true
	if not Guild.loaded or cal.scheduled then return end
	cal.scheduled = true
	if not after(CALENDAR_SETTLE, Guild.ReadCalendar) then Guild.ReadCalendar() end
end

-- The site's events in the calendar ----------------------------------------------------------------------------------

-- Upcoming is the site's events (GuildCore.Upcoming); the calendar read counts only while `calendar` is on.
function Guild.Upcoming()
	local data, db = Guild.Data(), Guild.DB()
	local snap = Core.Feature(data, "calendar") and db.Calendar or nil
	return Core.Upcoming(data, db, now(), snap, dayOf)
end

local WHY = {
	off = L.WHY_OFF,
	guild = L.WHY_GUILD,
	other = L.WHY_OTHER,
}

-- CanAdd says the player may add the site's events to the guild calendar: the client can make guild events, the
-- events feature is on, the guild is the site's, and the game says the player may create guild events
-- (C_Calendar.CanAddEvent and CanEditGuildEvent, those of them the client has). False and why.
function Guild.CanAdd()
	local C = C_Calendar
	if type(C) ~= "table" or type(C.AddEvent) ~= "function"
		or type(C.CreateGuildSignUpEvent) ~= "function" and type(C.CreateGuildAnnouncementEvent) ~= "function" then
		return false, L.CAL_NO_API
	end
	local ok, why = Guild.Allowed("events")
	if not ok then return false, WHY[why] end
	local checks = 0
	for _, fn in ipairs({ C.CanAddEvent or false, _G.CanEditGuildEvent or false }) do
		if type(fn) == "function" then
			checks = checks + 1
			if safe(fn) ~= true then return false, L.CAL_NO_RIGHT end
		end
	end
	if checks == 0 then return false, L.CAL_UNKNOWN_RIGHT end
	return true
end

local function raidType()
	local types = eventTypes()
	return types and types.Raid or 0
end

-- AddToCalendar makes a site event ({id, title, starts, zoneName, url}, from Upcoming) a guild event of the in-game
-- calendar: sign-ups (an announcement where the client has no sign-up events), the realm's date and time, type raid,
-- the site's link in the description. Call it only from a click: the game takes calendar changes only from a
-- hardware event. The event is remembered as added, so it is not offered again before the site sees it.
function Guild.AddToCalendar(e)
	if type(e) ~= "table" or type(e.starts) ~= "number" or not e.id then return false end
	if e.starts <= now() then
		say(L.EVENT_STARTED)
		return false
	end
	local ok, why = Guild.CanAdd()
	if not ok then
		say(why)
		return false
	end
	local C = C_Calendar
	if not cal.ready then
		Guild.OpenCalendar()
		say(L.CAL_LOADING)
		return false
	end
	if safe(C.IsActionPending) == true then
		say(L.CAL_BUSY)
		return false
	end
	local d = safe(date, "*t", e.starts)
	if type(d) ~= "table" then return false end
	local title = Core.EventTitle(e)
	local create = type(C.CreateGuildSignUpEvent) == "function" and "CreateGuildSignUpEvent" or "CreateGuildAnnouncementEvent"
	local steps = {
		{ create },
		{ "EventSetTitle", title },
		{ "EventSetDescription", Core.EventDescription(e) },
		{ "EventSetDate", d.month, d.day, d.year },
		{ "EventSetTime", d.hour, d.min },
		{ "EventSetType", raidType() },
		{ "AddEvent" },
	}
	for _, step in ipairs(steps) do
		local fn, done, err = C[step[1]], false, L.NO_FUNCTION
		if type(fn) == "function" then done, err = pcall(fn, unpack(step, 2)) end
		if not done then
			if step[1] ~= create then safe(C.CloseEvent) end
			say(string.format(L.ADD_FAILED, title, step[1], tostring(err)))
			return false
		end
	end
	Guild.DB().Added[e.id] = e.starts
	say(string.format(L.ADDED, title, safe(date, L.DATE, e.starts) or "?"))
	refresh()
	return true
end

-- Events ---------------------------------------------------------------------------------------------------------------

local frame = CreateFrame("Frame")
local handlers = {
	ADDON_LOADED = function(name)
		if name ~= ADDON_NAME then return end
		Guild.loaded = true
		Core.Prune(Guild.DB(), now())
		Guild.parsers = Core.RosterParsers(_G)
	end,
	PLAYER_LOGIN = function()
		local data = Guild.Data()
		if Core.Feature(data, "calendar") or Core.Feature(data, "events") then
			if not after(OPEN_CALENDAR_AFTER, Guild.OpenCalendar) then Guild.OpenCalendar() end
		end
		if hasLog() then
			after(LOG_AFTER, Guild.QueryLog)
			if type(C_Timer) == "table" and not Guild.logTicker then
				Guild.logTicker = safe(C_Timer.NewTicker, LOG_EVERY, function() Guild.QueryLog() end)
			end
		end
	end,
	CHAT_MSG_SYSTEM = Guild.OnSystem,
	GUILD_EVENT_LOG_UPDATE = Guild.ReadLog,
	GUILDBANKFRAME_OPENED = bankOpened,
	GUILDBANKFRAME_CLOSED = bankClosed,
	PLAYER_INTERACTION_MANAGER_FRAME_SHOW = function(kind)
		if kind == guildBanker() then bankOpened() end
	end,
	PLAYER_INTERACTION_MANAGER_FRAME_HIDE = function(kind)
		if kind == guildBanker() then bankClosed() end
	end,
	GUILDBANK_UPDATE_TABS = function()
		startQueries()
		bankChanged()
	end,
	GUILDBANKBAGSLOTS_CHANGED = tabArrived,
	GUILDBANK_UPDATE_MONEY = function()
		bank.moneySeen = true
		bankChanged()
	end,
	GUILDBANKLOG_UPDATE = bankChanged,
	CALENDAR_UPDATE_EVENT_LIST = calendarChanged,
	CALENDAR_OPEN_EVENT = Guild.OnOpenEvent,
	PLAYER_GUILD_UPDATE = refresh,
}
for event in pairs(handlers) do pcall(frame.RegisterEvent, frame, event) end
frame:SetScript("OnEvent", function(_, event, ...) handlers[event](...) end)
