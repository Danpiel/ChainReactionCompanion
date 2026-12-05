-- The Guild tab of the /crl window (/crl guild): how the addon's data stands with the site (SyncStatus.lua), the
-- site's upcoming events with an "Add to calendar" button for those missing from the in-game calendar, and the latest
-- roster changes. LootUI.lua owns the window and its tabs; the texts are Locale.lua's.
local _, addon = ...
local Core, Guild, L, Style, Sync = addon.GuildCore, addon.Guild, addon.L, addon.Style, addon.SyncStatus
local UI = {}
addon.GuildUI = UI

local W, EVENT_ROWS, ROSTER_ROWS, ADD_W = 470, 6, 6, 116
local FEATURES = { "loot", "roster", "bank", "calendar", "events" }
local v -- the view, made when first shown

local function text(parent, font, width, color)
	return Style.Text(parent, font, width, color)
end

local function header(parent, label, anchor, y)
	return Style.Header(parent, label, anchor, y, W - 28)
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
	local s = string.format("%s  %s — %s", at(r.At or 0), r.Name or "?", L.ROSTER_KINDS[r.Kind] or tostring(r.Kind))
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
	v = CreateFrame("Frame", nil, f)
	v:SetAllPoints(f)
	v:Hide()

	-- The sync with the site.
	v.syncHeader = header(v, L.SYNC_HEADER, f.top, 1)
	v.status = text(v, "GameFontHighlightSmall", W - 28)
	v.status:SetPoint("TOPLEFT", v.syncHeader, "BOTTOMLEFT", 0, -8)
	v.status:SetSpacing(3)

	-- The site's events.
	v.eventsHeader = header(v, L.EVENTS_HEADER, v.status, -14)
	v.eventsEmpty = text(v, "GameFontHighlightSmall", W - 28, "dim")
	v.eventsEmpty:SetPoint("TOPLEFT", v.eventsHeader, "BOTTOMLEFT", 0, -8)
	v.events = {}
	local prev = v.eventsHeader
	for i = 1, EVENT_ROWS do
		local row = CreateFrame("Frame", nil, v)
		row:SetSize(W - 28, 24)
		row:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, i == 1 and -6 or 0)
		row.text = text(row, "GameFontHighlightSmall", W - 36 - ADD_W)
		row.text:SetPoint("LEFT")
		row.text:SetWordWrap(false)
		row.state = text(row, "GameFontHighlightSmall", ADD_W)
		row.state:SetPoint("RIGHT")
		row.state:SetJustifyH("RIGHT")
		-- A click is the hardware event the game needs for a calendar change.
		row.add = Style.Button(row, L.ADD_BUTTON, ADD_W, function(self) Guild.AddToCalendar(self:GetParent().event) end, "primary", 20)
		row.add:SetPoint("RIGHT")
		Style.Tooltip(row.add, addTooltip)
		v.events[i] = row
		prev = row
	end

	-- The roster changes, newest first.
	v.rosterHeader = header(v, L.ROSTER_HEADER, prev, -14)
	v.roster = {}
	prev = v.rosterHeader
	for i = 1, ROSTER_ROWS do
		local fs = text(v, "GameFontHighlightSmall", W - 28)
		fs:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, i == 1 and -8 or -3)
		fs:SetWordWrap(false)
		v.roster[i] = fs
		prev = fs
	end
	v.hint = text(v, "GameFontHighlightSmall", W - 28, "dim")
	v.hint:SetPoint("BOTTOMLEFT", 14, 12)
	v.hint:SetText(L.GUILD_HINT)
end

-- Attach shows or hides the view in the window f, making it the first time.
function UI.Attach(f, shown)
	if shown and not v then build(f) end
	if v then v:SetShown(shown) end
end

local function statusText(data, site, guild, db)
	local t = Guild.Safe(time) or 0
	local st = Sync.Compute(data, ChronicleCompanionForeverDB, t)
	local lines = {}
	local first
	if not guild then
		first = L.NOT_IN_GUILD
	elseif site and type(site.guild) == "string" and site.guild ~= "" and site.guild ~= guild then
		first = string.format(L.OTHER_GUILD, guild, site.guild)
	else
		first = string.format(L.GUILD_NAME, guild)
	end
	if site and site.generated then
		first = first .. string.format(L.SITE_DATA_FROM, at(site.generated), Sync.Ago(L, t - site.generated))
	end
	lines[1] = first
	if not site then lines[#lines + 1] = L.NO_SITE_DATA_GUILD end
	local off = {}
	for _, name in ipairs(FEATURES) do
		if not Core.Feature(data, name) then off[#off + 1] = L.FEATURES[name] end
	end
	if #off > 0 then lines[#lines + 1] = string.format(L.SWITCHED_OFF, table.concat(off, ", ")) end

	local function offText(p) return p.off and L.OFF_IN_SIDEKICK or "" end
	local p = st.parts.awards
	lines[#lines + 1] = string.format(L.SYNC_AWARDS, offText(p), p.count, Sync.State(L, p))
	p = st.parts.roster
	lines[#lines + 1] = string.format(L.SYNC_ROSTER, offText(p), p.count, Sync.State(L, p))
	local b = db.Bank
	p = st.parts.bank
	if type(b) == "table" and b.At then
		lines[#lines + 1] = string.format(L.BANK_LINE, offText(p), at(b.At), #(b.Tabs or {}), money(b.Money), #db.BankLog, Sync.State(L, p))
	else
		lines[#lines + 1] = string.format(L.BANK_NONE, offText(p))
	end
	local c = db.Calendar
	p = st.parts.calendar
	if type(c) == "table" and c.At then
		lines[#lines + 1] = string.format(L.CALENDAR_LINE, offText(p), at(c.At), #(c.Events or {}), Sync.State(L, p))
	else
		lines[#lines + 1] = string.format(L.CALENDAR_NONE, offText(p))
	end
	if site and not st.known then
		lines[#lines + 1] = L.SYNC_OLD
	elseif st.pending > 0 then
		lines[#lines + 1] = L.SYNC_RELOAD
	end
	return table.concat(lines, "\n")
end

function UI.Refresh()
	if not v or not v:IsShown() then return end
	local data, guild, db = Guild.Data(), Guild.Name(), Guild.DB()
	local site, t = Core.Site(data), Guild.Safe(time) or 0
	v.status:SetText(statusText(data, site, guild, db))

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
			row.text:SetText(string.format(L.EVENT_ROW, when(e.starts), e.title, e.signups))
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
