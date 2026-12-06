-- Chain Reaction guild data, without the game: roster changes from the guild's event log (or the system chat), the
-- guild bank's last look and its transaction log, the guild calendar's last read, and the site's upcoming events.
-- GuildGame.lua drives it from the game's events and GuildUI.lua shows it in the /crl window. CR Sidekick uploads
-- ChronicleCompanionForeverDB.guild to cr.danpiel.net (docs/guild.md; the contract is Sidekick's
-- docs/cr-guild-sync.md) and writes the site's events and feature switches into LootSync.lua.
local _, addon = ...
local Core = {}
addon.GuildCore = Core
local Fold, L = addon.LootCore.Fold, addon.L

Core.VERSION = 1
Core.KEEP = 60 * 86400 -- roster events and bank log entries older than this are dropped
Core.SAME = 60 -- the same roster change (kind and name) seen again within this many seconds is one
Core.NEAR = 2 * 3600 -- a site event and an in-game one this close are one event (the site's rule)

-- The site's data (ChronicleLootSync, LootSync.lua) -----------------------------------------------------------------

-- Site is the site's data when it is usable; nil otherwise.
function Core.Site(data)
	if type(data) == "table" and data.version == 1 then return data end
end

-- Feature says a feature is on: Sidekick switches them in `features`; all are on without data or without a switch.
function Core.Feature(data, name)
	local site = Core.Site(data)
	local features = site and site.features
	return type(features) ~= "table" or features[name] ~= false
end

-- Allowed says the addon may capture a feature for the player's guild: the feature is on and the guild is the site's
-- (the site rejects another guild's data). False and why ("off", "guild": not in a guild, "other": another guild).
function Core.Allowed(data, name, guild)
	if not Core.Feature(data, name) then return false, "off" end
	if type(guild) ~= "string" or guild == "" then return false, "guild" end
	local site = Core.Site(data)
	if site and type(site.guild) == "string" and site.guild ~= "" and site.guild ~= guild then return false, "other" end
	return true
end

-- The guild data (ChronicleCompanionForeverDB.guild) -----------------------------------------------------------------

-- DB is the addon's guild data in the account's SavedVariables, made if missing; next to `loot`, apart from
-- `collections`. Bank and Calendar stay nil until the player first looks. Added (site event id → the start the event
-- was added to the in-game calendar with) is the addon's own; Sidekick ignores it.
function Core.DB(saved)
	if type(saved.guild) ~= "table" then saved.guild = {} end
	local db = saved.guild
	db.Version = Core.VERSION
	if type(db.Counter) ~= "number" then db.Counter = 0 end
	if type(db.Roster) ~= "table" then db.Roster = {} end
	if type(db.BankLog) ~= "table" then db.BankLog = {} end
	if type(db.Added) ~= "table" then db.Added = {} end
	return db
end

-- Prune drops roster events and bank log entries older than KEEP, and what was added to the calendar for events
-- that started more than two days ago.
function Core.Prune(db, now)
	for _, key in ipairs({ "Roster", "BankLog" }) do
		local kept = {}
		for _, x in ipairs(db[key]) do
			if type(x) == "table" and (x.At or 0) >= now - Core.KEEP then kept[#kept + 1] = x end
		end
		db[key] = kept
	end
	for id, starts in pairs(db.Added) do
		if type(starts) ~= "number" or starts < now - 2 * 86400 then db.Added[id] = nil end
	end
end

-- Texts --------------------------------------------------------------------------------------------------------------

-- Text is a game text without colours and links, trimmed.
function Core.Text(s)
	if type(s) ~= "string" then return "" end
	s = s:gsub("|H[^|]*|h(.-)|h", "%1"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
	return s:match("^%s*(.-)%s*$")
end

-- Name is a character's name as the game prints it (on Forever a first name and a surname): no link, brackets or
-- "-Realm".
function Core.Name(s)
	s = Core.Text(s):gsub("^%[(.*)%]$", "%1")
	return (s:gsub("%-.*$", ""))
end

-- isName says s can be a character's name: one word, or a first name and a surname.
local function isName(s)
	return s ~= "" and #s <= 48 and not s:find("%c") and select(2, s:gsub(" ", "")) <= 1
end

-- Cut is a UTF-8 text cut to at most chars characters, never inside one.
function Core.Cut(s, chars)
	if type(s) ~= "string" then return "" end
	local n, i = 0, 1
	while i <= #s do
		n = n + 1
		if n > chars then return s:sub(1, i - 1) end
		local b = s:byte(i)
		i = i + (b >= 240 and 4 or b >= 224 and 3 or b >= 192 and 2 or 1)
	end
	return s
end

-- Parser turns a localized format string of the game (GlobalStrings: "%s has joined the guild.", positional "%2$s",
-- Russian declension "|3-6(%s)", plural forms "|4a:b:c;") into parse(line) → the values in argument order, or nil.
function Core.Parser(format)
	if type(format) ~= "string" or format == "" then return nil end
	format = format:gsub("|3%-%d+%((.-)%)", "%1") -- a declined name is matched as printed
	local pattern, args, convs, n, i = { "^" }, {}, {}, 0, 1
	while i <= #format do
		local c = format:sub(i, i)
		if c == "%" then
			local pos, conv, stop = format:match("^%%(%d*)%$?([sd])()", i)
			if conv then
				n = n + 1
				args[n], convs[n] = tonumber(pos) or n, conv
				pattern[#pattern + 1] = conv == "s" and "(.-)" or "(%-?%d+)"
				i = stop
			else
				pattern[#pattern + 1] = "%%"
				i = i + (format:sub(i + 1, i + 1) == "%" and 2 or 1)
			end
		elseif c == "|" and format:sub(i + 1, i + 1) == "4" and format:find(";", i, true) then
			pattern[#pattern + 1] = ".-"
			i = format:find(";", i, true) + 1
		else
			pattern[#pattern + 1] = c:find("[%^%$%(%)%.%[%]%*%+%-%?]") and "%" .. c or c
			i = i + 1
		end
	end
	pattern[#pattern + 1] = "$"
	pattern = table.concat(pattern)
	return function(line)
		if type(line) ~= "string" or n == 0 then return nil end
		local caps = { line:match(pattern) }
		if #caps ~= n then return nil end
		local v = {}
		for k = 1, n do v[args[k]] = convs[k] == "d" and tonumber(caps[k]) or caps[k] end
		return v
	end
end

-- Roster changes -----------------------------------------------------------------------------------------------------

-- The system messages of roster changes, most specific first: which argument is the name, the actor and the rank.
local ROSTER = {
	{ key = "ERR_GUILD_REMOVE_SS", kind = "kick", name = 1, actor = 2 },
	{ key = "ERR_GUILD_PROMOTE_SSS", kind = "promote", actor = 1, name = 2, rank = 3 },
	{ key = "ERR_GUILD_DEMOTE_SSS", kind = "demote", actor = 1, name = 2, rank = 3 },
	{ key = "ERR_GUILD_INVITE_S", kind = "invite", name = 1 },
	{ key = "ERR_GUILD_JOIN_S", kind = "join", name = 1 },
	{ key = "ERR_GUILD_LEAVE_S", kind = "leave", name = 1 },
}
Core.ROSTER_EN = {
	ERR_GUILD_REMOVE_SS = "%s has been kicked out of the guild by %s.",
	ERR_GUILD_PROMOTE_SSS = "%s has promoted %s to %s.",
	ERR_GUILD_DEMOTE_SSS = "%s has demoted %s to %s.",
	ERR_GUILD_INVITE_S = "You have invited %s to join your guild.",
	ERR_GUILD_JOIN_S = "%s has joined the guild.",
	ERR_GUILD_LEAVE_S = "%s has left the guild.",
}

-- RosterParsers reads the roster messages from strings (the game's globals; English where one is missing).
function Core.RosterParsers(strings)
	local out = {}
	for _, rule in ipairs(ROSTER) do
		local format = type(strings[rule.key]) == "string" and strings[rule.key] or Core.ROSTER_EN[rule.key]
		local parse = Core.Parser(format)
		if parse then out[#out + 1] = { rule = rule, parse = parse } end
	end
	return out
end

-- ParseRoster reads a system message: {Kind, Name, Actor, Rank} or nil. An invite's actor is the player, which the
-- message does not name: it comes back "".
function Core.ParseRoster(parsers, line)
	for _, p in ipairs(parsers) do
		local v = p.parse(line)
		if v then
			local rule = p.rule
			local name = Core.Name(v[rule.name])
			local actor = rule.actor and Core.Name(v[rule.actor]) or ""
			if isName(name) and (not rule.actor or isName(actor)) then
				return { Kind = rule.kind, Name = name, Actor = actor, Rank = rule.rank and Core.Text(v[rule.rank]) or "" }
			end
		end
	end
end

-- RecordRoster adds a roster change ({Kind, Name, Actor, Rank, Guild}) to the log; the same kind and name within
-- SAME seconds is the one already there. prefix makes the uid unique to the player (their GUID). Returns the record
-- and whether it is new.
function Core.RecordRoster(db, ev, prefix, now)
	local key = Fold(ev.Name)
	for i = #db.Roster, 1, -1 do
		local r = db.Roster[i]
		if type(r) == "table" and r.Kind == ev.Kind and Fold(r.Name) == key and math.abs(now - (r.At or 0)) <= Core.SAME then
			return r, false
		end
	end
	db.Counter = db.Counter + 1
	local rec = {
		Uid = string.format("%s-%d-%d", prefix or "?", now, db.Counter),
		Kind = ev.Kind, Name = ev.Name, Actor = ev.Actor or "", Rank = ev.Rank or "", Guild = ev.Guild or "", At = now,
	}
	db.Roster[#db.Roster + 1] = rec
	return rec, true
end

-- The guild bank -----------------------------------------------------------------------------------------------------

-- BankSnapshot is the bank's last look: the tabs read ({Index, Name, Icon, Items = {{Slot, Item, Count, Name}}}),
-- in order; money in copper, -1 when the client did not show it.
function Core.BankSnapshot(guild, at, money, tabs)
	local snap = { At = at, Guild = guild, Money = type(money) == "number" and money >= 0 and money or -1, Tabs = {} }
	for _, t in ipairs(tabs) do
		local items = {}
		for _, it in ipairs(t.Items or {}) do
			items[#items + 1] = { Slot = it.Slot, Item = it.Item, Count = it.Count or 1, Name = it.Name or "" }
		end
		table.sort(items, function(a, b) return a.Slot < b.Slot end)
		snap.Tabs[#snap.Tabs + 1] = { Index = t.Index, Name = t.Name or "", Icon = type(t.Icon) == "number" and t.Icon or 0,
			Items = items }
	end
	table.sort(snap.Tabs, function(a, b) return a.Index < b.Index end)
	return snap
end

-- Age is a log entry's age in seconds: the game gives it only as years, months, days and hours ago.
function Core.Age(years, months, days, hours)
	local function n(x) return type(x) == "number" and x > 0 and x or 0 end
	return ((n(years) * 365 + n(months) * 30 + n(days)) * 24 + n(hours)) * 3600
end

local ITEM_KINDS = { deposit = "deposit", withdraw = "withdraw", move = "move" }
local MONEY_KINDS = { deposit = "depositMoney", withdraw = "withdrawMoney", repair = "repair", buyTab = "buyTab",
	withdrawForTab = "buyTab", depositSummary = "depositMoney" }

-- ItemEntry is an entry of a tab's item log read at capture (GetGuildBankTransaction(tab, i)'s results); nil for a
-- kind the site does not take. A move is the source tab's, to toTab.
function Core.ItemEntry(tab, capture, kind, name, link, count, tab1, tab2, years, months, days, hours)
	kind = ITEM_KINDS[kind]
	local item = type(link) == "number" and link or type(link) == "string" and tonumber(link:match("item:(%d+)"))
	if not kind or not item then return nil end
	local move = kind == "move"
	return {
		Tab = move and type(tab1) == "number" and tab1 or tab, Kind = kind, Name = Core.Name(name), Item = item,
		ItemName = type(link) == "string" and link:match("%[(.-)%]") or "", Count = type(count) == "number" and count or 0,
		Money = 0, ToTab = move and type(tab2) == "number" and tab2 or 0, At = capture - Core.Age(years, months, days, hours),
	}
end

-- MoneyEntry is an entry of the money log read at capture (GetGuildBankMoneyTransaction(i)'s results); tab 0.
function Core.MoneyEntry(capture, kind, name, amount, years, months, days, hours)
	kind = MONEY_KINDS[kind]
	if not kind then return nil end
	return {
		Tab = 0, Kind = kind, Name = Core.Name(name), Item = 0, ItemName = "", Count = 0,
		Money = type(amount) == "number" and amount or 0, ToTab = 0, At = capture - Core.Age(years, months, days, hours),
	}
end

-- A polynomial hash modulo a prime below 2^31: exact in Lua 5.1's doubles, no bit library needed.
local function hash(s, base, mod, h)
	for i = 1, #s do h = (h * base + s:byte(i)) % mod end
	return h
end

-- BankUid is a log entry's uid: "b1-" and a hash of its tab, kind, name, item, count, money and the hour of its
-- approximate time.
function Core.BankUid(e)
	local key = table.concat({ e.Tab or 0, e.Kind or "", e.Name or "", e.Item or 0, e.Count or 0, e.Money or 0,
		math.floor((e.At or 0) / 3600) }, "\31")
	return string.format("b1-%08x%08x", hash(key, 257, 2147483647, 5381), hash(key, 263, 2147483629, 7919))
end

local FIELDS = { "Tab", "Kind", "Name", "Item", "Count", "Money", "ToTab" }
local function fieldsKey(e)
	local parts = {}
	for i, k in ipairs(FIELDS) do parts[i] = tostring(e[k]) end
	return table.concat(parts, "\31")
end

-- mergeLog adds to log a capture's entries it does not have yet, and returns them. Ages come in whole hours, so an
-- entry seen again has another approximate time: a captured entry is the log's entry with the same key nearest in
-- time (within NEAR, more for old entries whose months and years are rougher), each log entry matched once per
-- capture. Two equal entries in one capture stay two (the second uid gets "-2"). Entries older than KEEP are not
-- added: Prune would drop them again.
local function mergeLog(log, entries, now, keyOf, uidOf)
	local index, used, uids, added = {}, {}, {}, {}
	for i, x in ipairs(log) do
		if type(x) == "table" then
			local k = keyOf(x)
			index[k] = index[k] or {}
			table.insert(index[k], i)
			if x.Uid then uids[x.Uid] = true end
		end
	end
	for _, e in ipairs(entries) do
		if type(e) == "table" and (e.At or 0) >= now - Core.KEEP then
			local k = keyOf(e)
			local slack = Core.NEAR + math.max(0, now - e.At) / 20
			local best, bestD
			for _, i in ipairs(index[k] or {}) do
				local d = math.abs((log[i].At or 0) - e.At)
				if not used[i] and d <= slack and (not bestD or d < bestD) then best, bestD = i, d end
			end
			if best then
				used[best] = true
			else
				local base = uidOf(e)
				local uid, n = base, 1
				while uids[uid] do
					n = n + 1
					uid = base .. "-" .. n
				end
				uids[uid] = true
				e.Uid = uid
				log[#log + 1] = e
				used[#log] = true
				added[#added + 1] = e
			end
		end
	end
	return added
end

-- MergeBankLog adds a capture of the bank's logs (ItemEntry, MoneyEntry) to BankLog: the entries it does not have
-- yet, matched by all their fields (mergeLog); returns them.
function Core.MergeBankLog(db, entries, now)
	return mergeLog(db.BankLog, entries, now, fieldsKey, Core.BankUid)
end

-- The guild's event log ----------------------------------------------------------------------------------------------

-- The guild log's types as roster changes: which of the entry's two players is the name and which the actor. Only a
-- promotion's and a demotion's rank is the change's (the new rank); the log gives the others one too.
local LOG_KINDS = {
	invite = { kind = "invite", actor = 1, name = 2 },
	join = { kind = "join", name = 1 },
	promote = { kind = "promote", actor = 1, name = 2, rank = true },
	demote = { kind = "demote", actor = 1, name = 2, rank = true },
	remove = { kind = "kick", actor = 1, name = 2 },
	quit = { kind = "leave", name = 1 },
}

-- LogEntry is an entry of the guild's event log read at capture (GetGuildEventInfo(i)'s results) as a roster change:
-- {Kind, Name, Actor, Rank, At, Seen}, Seen the capture's time; nil for a type the site does not take or a name that
-- is not one. Names come whole, surnames too; the game does not decline them here.
function Core.LogEntry(capture, kind, player1, player2, rank, years, months, days, hours)
	local rule = LOG_KINDS[kind]
	if not rule then return nil end
	local players = { player1, player2 }
	local name = Core.Name(players[rule.name])
	if not isName(name) then return nil end
	local actor = rule.actor and Core.Name(players[rule.actor]) or ""
	return { Kind = rule.kind, Name = name, Actor = isName(actor) and actor or "", Rank = rule.rank and Core.Text(rank) or "",
		At = capture - Core.Age(years, months, days, hours), Seen = capture }
end

local function lower(s)
	return type(s) == "string" and addon.LootCore.Lower(s) or ""
end
local function rosterKey(e)
	return table.concat({ tostring(e.Kind), lower(e.Name), lower(e.Actor), tostring(e.Rank or "") }, "\31")
end

-- RosterUid is a guild log entry's uid: "r1-" and a hash of its kind, name, actor, rank and the hour of its
-- approximate time. Another player's addon reading the same entry in the same hour makes the same one.
function Core.RosterUid(e)
	local key = rosterKey(e) .. "\31" .. math.floor((e.At or 0) / 3600)
	return string.format("r1-%08x%08x", hash(key, 257, 2147483647, 5381), hash(key, 263, 2147483629, 7919))
end

-- MergeRosterLog adds a capture of the guild's event log (LogEntry) to Roster: the changes it does not have yet,
-- matched by kind, name, actor and rank (mergeLog), as the player's guild's; returns them.
function Core.MergeRosterLog(db, entries, now, guild)
	local added = mergeLog(db.Roster, entries, now, rosterKey, Core.RosterUid)
	for _, e in ipairs(added) do e.Guild = guild or "" end
	return added
end

-- The guild calendar -------------------------------------------------------------------------------------------------

local TYPE_NAMES = { [0] = "raid", [1] = "dungeon", [2] = "pvp", [3] = "meeting", [4] = "other", [5] = "dungeon" }

-- EventType maps the game's event type (Enum.CalendarEventType's number, given enum when the client has it, or an
-- old API's name) to raid, dungeon, pvp, meeting or other.
function Core.EventType(t, enum)
	local name = type(t) == "string" and t or nil
	if type(t) == "number" and type(enum) == "table" then
		for k, v in pairs(enum) do
			if v == t then name = k end
		end
	end
	if name then
		name = name:lower()
		for _, kind in ipairs({ "raid", "dungeon", "pvp", "meeting" }) do
			if name:find(kind, 1, true) then return kind end
		end
		return name:find("heroic", 1, true) and "dungeon" or "other"
	end
	return TYPE_NAMES[t] or "other"
end

local GUILD_TYPES = { GUILD_EVENT = true, GUILD_ANNOUNCEMENT = true }

-- CalendarEvent is a day's event (C_Calendar.GetDayEvent's table) starting at starts (unix): only guild events and
-- guild announcements; nil for others (personal, holidays, lockouts).
function Core.CalendarEvent(ev, starts, enum)
	if type(ev) ~= "table" or not GUILD_TYPES[ev.calendarType] or type(starts) ~= "number" then return nil end
	local title = type(ev.title) == "string" and ev.title or ""
	return {
		Uid = string.format("cal-%d-%s", starts, title), Title = title, CalendarType = ev.calendarType,
		Type = Core.EventType(ev.eventType, enum), Starts = starts, Creator = Core.Name(ev.invitedBy), Description = "",
	}
end

-- CalendarSnapshot is a read of the calendar: the events starting in [from, to), one per uid (an event of several
-- days shows on each), soonest first. A description or creator the read did not get comes from the previous read.
function Core.CalendarSnapshot(guild, at, from, to, events, previous)
	local snap = { At = at, Guild = guild, From = from, To = to, Events = {} }
	local old, seen = {}, {}
	if type(previous) == "table" and type(previous.Events) == "table" then
		for _, e in ipairs(previous.Events) do
			if type(e) == "table" and e.Uid then old[e.Uid] = e end
		end
	end
	for _, e in ipairs(events) do
		if not seen[e.Uid] and e.Starts >= from and e.Starts < to then
			seen[e.Uid] = true
			local o = old[e.Uid]
			if o and e.Description == "" then e.Description = o.Description or "" end
			if o and e.Creator == "" then e.Creator = o.Creator or "" end
			snap.Events[#snap.Events + 1] = e
		end
	end
	table.sort(snap.Events, function(a, b)
		if a.Starts ~= b.Starts then return a.Starts < b.Starts end
		return a.Uid < b.Uid
	end)
	return snap
end

-- InCalendar says the calendar read has an event on the same day (dayOf: unix → day, optional) starting within NEAR
-- of starts: the site's rule for its `calendar` flag.
function Core.InCalendar(cal, starts, dayOf)
	if type(cal) ~= "table" or type(cal.Events) ~= "table" then return false end
	for _, e in ipairs(cal.Events) do
		local s = type(e) == "table" and e.Starts
		if type(s) == "number" and math.abs(s - starts) <= Core.NEAR and (not dayOf or dayOf(s) == dayOf(starts)) then
			return true
		end
	end
	return false
end

-- The site's events ----------------------------------------------------------------------------------------------------

-- Upcoming is the site's events from NEAR ago on, soonest first; none when `events` is off. Each:
-- {id, title, starts, kind, zoneName, signups, url, calendar (the site saw it in the calendar), added (the addon
-- added it), inGame (the calendar read, cal, has it), missing (none of these, and it is still ahead)}.
function Core.Upcoming(data, db, now, cal, dayOf)
	local site = Core.Site(data)
	if not site or not Core.Feature(site, "events") or type(site.events) ~= "table" then return {} end
	local out = {}
	for _, e in ipairs(site.events) do
		if type(e) == "table" and e.id ~= nil and type(e.starts) == "number" and e.starts >= now - Core.NEAR then
			local x = {
				id = tostring(e.id), title = type(e.title) == "string" and e.title or "", starts = e.starts,
				kind = e.kind or "raid", zoneName = type(e.zoneName) == "string" and e.zoneName or "",
				signups = type(e.signups) == "number" and e.signups or 0, url = type(e.url) == "string" and e.url or "",
				calendar = e.calendar == true,
			}
			x.added = db ~= nil and db.Added[x.id] == e.starts
			x.inGame = Core.InCalendar(cal, e.starts, dayOf)
			x.missing = not x.calendar and not x.added and not x.inGame and e.starts > now
			out[#out + 1] = x
		end
	end
	table.sort(out, function(a, b)
		if a.starts ~= b.starts then return a.starts < b.starts end
		return a.id < b.id
	end)
	return out
end

-- EventTitle and EventDescription are what an event added to the in-game calendar says (the game's limits: a title
-- of 31 characters, a description of 255).
function Core.EventTitle(e)
	local title = e.title ~= "" and e.title or e.zoneName ~= "" and e.zoneName or L.EVENT_TITLE
	return Core.Cut(title, 31)
end

function Core.EventDescription(e)
	local zone = e.zoneName ~= "" and e.zoneName ~= e.title and ": " .. e.zoneName or ""
	return Core.Cut(string.format(L.EVENT_DESCRIPTION, zone, e.url ~= "" and e.url or "cr.danpiel.net"), 255)
end
