-- The Guild tab of the /cr window (/cr guild), in two columns: on the left how the addon's data stands with the site
-- (SyncStatus.lua), a row and a badge per part; on the right the site's upcoming events with an "Add to calendar"
-- button for those missing from the in-game calendar, and the latest roster changes. LootUI.lua owns the window and
-- its tabs; the texts are Locale.lua's.
local _, addon = ...
local Core, Guild, L, Style, Sync = addon.GuildCore, addon.Guild, addon.L, addon.Style, addon.SyncStatus
local UI = {}
addon.GuildUI = UI

local CW, EVENT_ROWS, ROSTER_ROWS, ADD_W = Style.CW, 5, Style.Rows(8, 16), 112
local FEATURES = { "loot", "roster", "bank", "calendar", "events" }
local PARTS = { "awards", "roster", "bank", "calendar" }
local PART_ICONS = { awards = "awards", roster = "roster", bank = "bank", calendar = "calendar" }
local v -- the view, made when first shown

local function text(parent, font, width, color)
	return Style.Text(parent, font, width, color)
end

local function at(t)
	return Guild.Safe(date, L.DATE, t) or "?"
end

-- when is a time with its weekday: "Fri Dec 05 20:45", "пт 05.12 20:45".
local function when(t)
	local d = Guild.Safe(date, "*t", t)
	return (type(d) == "table" and L.WEEKDAYS[d.wday] .. " " or "") .. at(t)
end

local function money(m)
	if type(m) ~= "number" or m < 0 then return L.MONEY_UNKNOWN end
	return string.format(L.MONEY, math.floor(m / 10000), math.floor(m / 100) % 100, m % 100)
end

local function rosterLine(r)
	local s = string.format("%s  %s — %s", Style.Color("dim", at(r.At or 0)), r.Name or "?",
		L.ROSTER_KINDS[r.Kind] or tostring(r.Kind))
	if (r.Rank or "") ~= "" then s = s .. string.format(L.ROSTER_RANK, r.Rank) end
	if (r.Actor or "") ~= "" then s = s .. string.format(L.ROSTER_BY, r.Actor) end
	return s
end

local function addTooltip(self, tt)
	local e = self:GetParent().event
	if not e then return end
	tt:AddLine(L.ADD_TT)
	tt:AddLine(string.format(L.ADD_TT_EVENT, Core.EventTitle(e), when(e.starts)), 1, 1, 1, true)
	tt:AddLine(L.ADD_TT_NOTE, 0.7, 0.7, 0.7, true)
end

local function build(f)
	v = CreateFrame("Frame", nil, f.body)
	v:SetAllPoints(f.body)
	v:Hide()
	-- The two columns' tops.
	local left, right = CreateFrame("Frame", nil, v), CreateFrame("Frame", nil, v)
	left:SetSize(CW, 1)
	left:SetPoint("TOPLEFT", Style.M + Style.PAD, -Style.M - Style.PADY)
	right:SetSize(CW, 1)
	right:SetPoint("TOPLEFT", 2 * Style.M + Style.COL + Style.PAD, -Style.M - Style.PADY)

	-- The sync with the site: the guild and the site's data, then a row per part.
	v.syncHeader = Style.Section(v, "sync", L.SYNC_HEADER, left, 1)
	Style.Info(v.syncHeader, L.GUILD_HINT)
	v.status = text(v, "GameFontHighlightSmall", CW)
	v.status:SetPoint("TOPLEFT", v.syncHeader, "BOTTOMLEFT", 0, -6)
	v.status:SetSpacing(3)
	v.parts = {}
	local prev = v.status
	for i, name in ipairs(PARTS) do
		local row = CreateFrame("Frame", nil, v)
		row:SetSize(CW, 34)
		row:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, i == 1 and -6 or 0)
		row.icon = Style.Icon(row, PART_ICONS[name], 16, "muted")
		row.icon:SetPoint("LEFT", 0, 0)
		row.label = text(row, "GameFontHighlightSmall", CW - 140)
		row.label:SetPoint("TOPLEFT", 26, -2)
		row.label:SetText(L.SYNC_PARTS[name])
		row.detail = text(row, "GameFontHighlightSmall", CW - 140, "dim")
		row.detail:SetPoint("BOTTOMLEFT", 26, 2)
		row.detail:SetWordWrap(false)
		row.badge = Style.Badge(row)
		row.badge:SetPoint("RIGHT", 0, 0)
		v.parts[name] = row
		prev = row
	end
	v.note = text(v, "GameFontHighlightSmall", CW)
	v.note:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, -6)
	Style.Card(v, v.syncHeader, v.note)

	-- The site's events.
	v.eventsHeader = Style.Section(v, "events", L.EVENTS_HEADER, right, 1)
	v.eventsEmpty = text(v, "GameFontHighlightSmall", CW, "dim")
	v.eventsEmpty:SetPoint("TOPLEFT", v.eventsHeader, "BOTTOMLEFT", 0, -8)
	v.events = {}
	prev = v.eventsHeader
	for i = 1, EVENT_ROWS do
		local row = CreateFrame("Frame", nil, v)
		row:SetSize(CW, 24)
		row:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, i == 1 and -6 or 0)
		row.text = text(row, "GameFontHighlightSmall", CW - 8 - ADD_W)
		row.text:SetPoint("LEFT")
		row.text:SetWordWrap(false)
		row.state = text(row, "GameFontHighlightSmall", ADD_W)
		row.state:SetPoint("RIGHT")
		row.state:SetJustifyH("RIGHT")
		-- A click is the hardware event the game needs for a calendar change.
		row.add = Style.Button(row, L.ADD_BUTTON, ADD_W, function(self) Guild.AddToCalendar(self:GetParent().event) end,
			"primary", 20, "calendar")
		row.add:SetPoint("RIGHT")
		Style.Tooltip(row.add, addTooltip)
		v.events[i] = row
		prev = row
	end
	Style.Card(v, v.eventsHeader, prev)

	-- The roster changes, newest first.
	v.rosterHeader = Style.Section(v, "roster", L.ROSTER_HEADER, prev)
	v.roster = {}
	prev = v.rosterHeader
	for i = 1, ROSTER_ROWS do
		local fs = text(v, "GameFontHighlightSmall", CW)
		fs:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, i == 1 and -8 or -3)
		fs:SetWordWrap(false)
		v.roster[i] = fs
		prev = fs
	end
	Style.Card(v, v.rosterHeader, prev)
end

-- Attach shows or hides the view in the window f, making it the first time.
function UI.Attach(f, shown)
	if shown and not v then build(f) end
	if v then v:SetShown(shown) end
end

-- statusText is the sync card's top: the guild, the site's data, what Sidekick has switched off.
local function statusText(data, site, guild)
	local t = Guild.Safe(time) or 0
	local lines = {}
	if not guild then
		lines[1] = L.NOT_IN_GUILD
	elseif site and type(site.guild) == "string" and site.guild ~= "" and site.guild ~= guild then
		lines[1] = string.format(L.OTHER_GUILD, guild, site.guild)
	else
		lines[1] = string.format(L.GUILD_NAME, guild)
	end
	if site and site.generated then
		lines[#lines + 1] = Style.Color("dim", string.format(L.SITE_DATA_FROM, at(site.generated), Sync.Ago(L, t - site.generated)))
	end
	if not site then lines[#lines + 1] = L.NO_SITE_DATA_GUILD end
	local off = {}
	for _, name in ipairs(FEATURES) do
		if not Core.Feature(data, name) then off[#off + 1] = L.FEATURES[name] end
	end
	if #off > 0 then lines[#lines + 1] = Style.Color("dim", string.format(L.SWITCHED_OFF, table.concat(off, ", "))) end
	return table.concat(lines, "\n")
end

-- detail is a part row's second line.
local function detail(name, p, db)
	if name == "bank" then
		local b = db.Bank
		if type(b) == "table" and b.At then
			return string.format(L.BANK_DETAIL, at(b.At), #(b.Tabs or {}), money(b.Money), #db.BankLog)
		end
		return L.BANK_NONE
	elseif name == "calendar" then
		local c = db.Calendar
		if type(c) == "table" and c.At then return string.format(L.CALENDAR_DETAIL, at(c.At), #(c.Events or {})) end
		return L.CALENDAR_NONE
	end
	return string.format(L.SYNC_COUNT, p.count)
end

function UI.Refresh()
	if not v or not v:IsShown() then return end
	local data, guild, db = Guild.Data(), Guild.Name(), Guild.DB()
	local site, t = Core.Site(data), Guild.Safe(time) or 0
	local st = Sync.Compute(data, ChronicleCompanionForeverDB, t)
	v.status:SetText(statusText(data, site, guild))
	addon.LootUI.SetStatus(site and site.generated and string.format(L.SITE_DATA_FROM, at(site.generated),
		Sync.Ago(L, t - site.generated)) or L.NO_SITE_DATA_GUILD, "sync")
	for _, name in ipairs(PARTS) do
		local row, p = v.parts[name], st.parts[name]
		row.detail:SetText(detail(name, p, db))
		if p.off then
			row.badge:Set("dim", L.BADGE_OFF)
		else
			local word, color = Sync.State(L, p)
			row.badge:Set(color, word)
		end
		row.icon:SetVertexColor(Style.C.muted[1], Style.C.muted[2], Style.C.muted[3], p.off and 0.45 or 1)
	end
	if site and not st.known then
		v.note:SetText(Style.Inline("info", 12, "dim") .. " " .. L.SYNC_OLD)
	elseif st.pending > 0 then
		v.note:SetText(Style.Inline("clock", 12, "warn") .. " " .. string.format(L.SYNC_WAITING, st.pending))
	else
		v.note:SetText(Style.Inline("done", 12, "good") .. " " .. Style.Color("dim", L.SYNC_ALL_DONE))
	end

	local events, can = Guild.Upcoming(), Guild.CanAdd()
	v.eventsHeader:SetText(#events > 0 and string.format(L.EVENTS_COUNT, #events) or L.EVENTS_HEADER)
	local empty = ""
	if not Core.Feature(data, "events") then
		empty = L.EVENTS_OFF
	elseif not site then
		empty = L.EVENTS_NO_DATA
	elseif #events == 0 then
		empty = L.EVENTS_NONE
	end
	v.eventsEmpty:SetText(empty)
	for i, row in ipairs(v.events) do
		local e = events[i]
		row.event = e
		if e then
			row.text:SetText(string.format(L.EVENT_ROW, Style.Color("muted", when(e.starts)), e.title, e.signups))
			local offer = e.missing and can
			row.add:SetShown(offer and true or false)
			local state = ""
			if e.calendar or e.inGame then
				state = L.STATE_IN_CALENDAR
			elseif e.added then
				state = L.STATE_ADDED
			elseif e.starts <= t then
				state = L.STATE_UNDER_WAY
			elseif not offer then
				state = L.STATE_MISSING
			end
			row.state:SetText(state)
			row:Show()
		else
			row:Hide()
		end
	end

	local roster = db.Roster
	v.rosterHeader:SetText(#roster > 0 and string.format(L.ROSTER_COUNT, #roster) or L.ROSTER_HEADER)
	for i, fs in ipairs(v.roster) do
		local r = roster[#roster - i + 1]
		if i == 1 and not r then
			fs:SetText(L.ROSTER_EMPTY)
		else
			fs:SetText(r and rosterLine(r) or "")
		end
	end
end
