-- The guild view of the /crl window (/crl guild, or the Guild button in its header): the site's upcoming events with
-- an "Add to calendar" button for those missing from the in-game calendar, the last bank and calendar reads, and the
-- latest roster changes. LootUI.lua owns the window and switches between its views; the texts are Locale.lua's.
local _, addon = ...
local Core, Guild, L = addon.GuildCore, addon.Guild, addon.L
local UI = {}
addon.GuildUI = UI

local W, EVENT_ROWS, ROSTER_ROWS, ADD_W = 470, 6, 8, 116
local FEATURES = { "roster", "bank", "calendar", "events" }
local v -- the view, made when first shown

local function text(parent, font, width)
	local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
	fs:SetJustifyH("LEFT")
	if width then fs:SetWidth(width) end
	return fs
end

local function header(parent, label, anchor, y)
	local h = text(parent, "GameFontNormal")
	h:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, y or -10)
	h:SetText(label)
	return h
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

local function addTooltip(self)
	local e = self:GetParent().event
	if not e then return end
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	GameTooltip:AddLine(L.ADD_TT)
	GameTooltip:AddLine(string.format(L.ADD_TT_EVENT, Core.EventTitle(e), when(e.starts)), 1, 1, 1, true)
	GameTooltip:AddLine(L.ADD_TT_NOTE, 0.7, 0.7, 0.7, true)
	GameTooltip:Show()
end

local function build(f)
	v = CreateFrame("Frame", nil, f)
	v:SetAllPoints(f)
	v:Hide()
	v.status = text(v, "GameFontHighlightSmall", W - 28)
	v.status:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -8)

	-- The site's events.
	v.eventsHeader = header(v, L.EVENTS_HEADER, v.status, -12)
	v.eventsEmpty = text(v, "GameFontDisableSmall", W - 28)
	v.eventsEmpty:SetPoint("TOPLEFT", v.eventsHeader, "BOTTOMLEFT", 0, -6)
	v.events = {}
	local prev = v.eventsHeader
	for i = 1, EVENT_ROWS do
		local row = CreateFrame("Frame", nil, v)
		row:SetSize(W - 28, 22)
		row:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, i == 1 and -4 or 0)
		row.text = text(row, "GameFontHighlightSmall", W - 36 - ADD_W)
		row.text:SetPoint("LEFT")
		row.text:SetWordWrap(false)
		row.state = text(row, "GameFontHighlightSmall", ADD_W)
		row.state:SetPoint("RIGHT")
		row.state:SetJustifyH("RIGHT")
		row.add = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
		row.add:SetSize(ADD_W, 20)
		row.add:SetText(L.ADD_BUTTON)
		row.add:SetPoint("RIGHT")
		-- A click is the hardware event the game needs for a calendar change.
		row.add:SetScript("OnClick", function(self) Guild.AddToCalendar(self:GetParent().event) end)
		row.add:SetScript("OnEnter", addTooltip)
		row.add:SetScript("OnLeave", function() GameTooltip:Hide() end)
		v.events[i] = row
		prev = row
	end

	-- The last looks at the bank and the calendar.
	v.dataHeader = header(v, L.DATA_HEADER, prev, -12)
	v.bank = text(v, "GameFontHighlightSmall", W - 28)
	v.bank:SetPoint("TOPLEFT", v.dataHeader, "BOTTOMLEFT", 0, -6)
	v.calendar = text(v, "GameFontHighlightSmall", W - 28)
	v.calendar:SetPoint("TOPLEFT", v.bank, "BOTTOMLEFT", 0, -4)

	-- The roster changes, newest first.
	v.rosterHeader = header(v, L.ROSTER_HEADER, v.calendar, -12)
	v.roster = {}
	prev = v.rosterHeader
	for i = 1, ROSTER_ROWS do
		local fs = text(v, "GameFontHighlightSmall", W - 28)
		fs:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, i == 1 and -6 or -2)
		fs:SetWordWrap(false)
		v.roster[i] = fs
		prev = fs
	end
	v.hint = text(v, "GameFontDisableSmall", W - 28)
	v.hint:SetPoint("BOTTOMLEFT", 14, 12)
	v.hint:SetText(L.GUILD_HINT)
end

-- Attach shows or hides the view in the loot window f, making it the first time.
function UI.Attach(f, shown)
	if shown and not v then build(f) end
	if v then v:SetShown(shown) end
end

local function statusText(data, site, guild)
	local lines = {}
	if not guild then
		lines[1] = L.NOT_IN_GUILD
	elseif site and type(site.guild) == "string" and site.guild ~= "" and site.guild ~= guild then
		lines[1] = string.format(L.OTHER_GUILD, guild, site.guild)
	else
		lines[1] = string.format(L.GUILD_NAME, guild)
	end
	if site then
		lines[1] = lines[1] .. (site.generated and string.format(L.SITE_DATA_FROM, at(site.generated)) or "")
	else
		lines[#lines + 1] = L.NO_SITE_DATA_GUILD
	end
	local off = {}
	for _, name in ipairs(FEATURES) do
		if not Core.Feature(data, name) then off[#off + 1] = L.FEATURES[name] end
	end
	if #off > 0 then lines[#lines + 1] = string.format(L.SWITCHED_OFF, table.concat(off, ", ")) end
	return table.concat(lines, "\n")
end

function UI.Refresh()
	if not v or not v:IsShown() then return end
	local data, guild, db = Guild.Data(), Guild.Name(), Guild.DB()
	local site, t = Core.Site(data), Guild.Safe(time) or 0
	v.status:SetText(statusText(data, site, guild))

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

	local b, off = db.Bank, not Core.Feature(data, "bank") and L.OFF_IN_SIDEKICK or ""
	if type(b) == "table" and b.At then
		v.bank:SetText(string.format(L.BANK_LINE, off, at(b.At), #(b.Tabs or {}), money(b.Money), #db.BankLog))
	else
		v.bank:SetText(string.format(L.BANK_NONE, off))
	end
	local c = db.Calendar
	off = not Core.Feature(data, "calendar") and L.OFF_IN_SIDEKICK or ""
	if type(c) == "table" and c.At then
		v.calendar:SetText(string.format(L.CALENDAR_LINE, off, at(c.At), #(c.Events or {})))
	else
		v.calendar:SetText(string.format(L.CALENDAR_NONE, off))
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
