-- The members' view of the Raid tab, for any guild rank: the guild's coming raids and the player's signup in each — the
-- answer (coming, maybe, cannot come), the spec among the class's (the class's only one, or the last one picked, comes
-- chosen), the soft reserves picked boss by boss from the raid's loot list, the picks on top — and how the signup
-- stands, in plain words: not sent, sending, accepted (by whom), not accepted, on the site. A click on a raid opens its
-- signup. The raids come from an officer's addon online, or from the site's data when this is an
-- officer's addon with CR Sidekick (SignupGame.lua). RaidUI.lua shows this view or the officers' management of the
-- site's raids; LootUI.lua owns the window.
local _, addon = ...
local L, Style, LootCore, Core = addon.L, addon.Style, addon.LootCore, addon.SignupCore
local UI = {}
addon.SignupUI = UI

local CW = Style.CW
local LIST_ROWS, ROW_H = 7, 50
local LOOT_ROWS, LOOT_H = 13, 20
local MAX_SPECS, SPEC_W = 4, 140 -- the most specs a class has; the widest a spec button gets
local ANSWER_COLOR = { yes = "good", maybe = "warn", no = "bad" }
local ANSWER_ICONS = { yes = "check", maybe = "clock", no = "close" }
local STATUS_COLOR = { open = "good", locked = "warn", done = "muted" }
local STATE_COLOR = { none = "dim", draft = "warn", waiting = "warn", sending = "warn", handed = "info", saved = "info",
	refused = "bad", site = "good" }
local ROLE_ICONS = { tank = "tank", healer = "healer", dps = "dps" }
-- The item qualities' colours, as the game's links have them.
local QUALITY = { [0] = "9d9d9d", "ffffff", "1eff00", "0070dd", "a335ee", "ff8000", "e6cc80" }
local v, f -- this view (made when first shown) and the window
local openID -- the raid whose signup is open; nil: the list
local offset = 0 -- the loot list's first row shown
local hint -- why the last change was not taken, until the next one

local function Signup() return addon.Signup end
local function Loot() return addon.Loot end

local function text(parent, font, width, color)
	return Style.Text(parent, font, width, color)
end

local function when(t)
	return Loot().Date(t or 0)
end

-- clock writes seconds as minutes and seconds: "4:05".
local function clock(sec)
	sec = math.max(0, math.ceil(sec or 0))
	return string.format("%d:%02d", math.floor(sec / 60), sec % 60)
end

-- itemOf is an item's name and quality: as the officer's data names it, else as the client knows it.
local function itemOf(raid, id)
	local it = type(raid.items) == "table" and raid.items[id]
	local name = type(it) == "table" and type(it.name) == "string" and it.name ~= "" and it.name or nil
	local quality = type(it) == "table" and type(it.quality) == "number" and it.quality or nil
	if not name or not quality then
		local info = { Loot().Safe((C_Item and C_Item.GetItemInfo) or GetItemInfo, id) }
		name = name or info[1]
		quality = quality or info[3]
	end
	return name or string.format(L.ITEM, id), quality or 4
end

local function iconOf(id)
	return (C_Item and C_Item.GetItemIconByID and Loot().Safe(C_Item.GetItemIconByID, id))
		or (GetItemIcon and Loot().Safe(GetItemIcon, id)) or 134400
end

-- specs are the spec keys of the player's class.
local function specs()
	local _, class = Loot().Safe(UnitClass, "player")
	return Core.SPECS[class] or {}
end

local function raidOf(view, id)
	for _, raid in ipairs(view.raids) do
		if raid.id == id then return raid end
	end
end

-- stateOf is how a signup stands as a word key of L.SIGNUP_STATES: a pending one goes to an officer online, or waits
-- for one.
local function stateOf(shown, view)
	if shown.state == "pending" then return view.officer and "sending" or "waiting" end
	return shown.state
end

local function change(fields)
	if not openID then return end
	local ok, why = Signup().Change(openID, fields)
	hint = not ok and why or nil
	UI.Refresh()
end

-- The list ---------------------------------------------------------------------------------------------------------------

local function buildList()
	local l = CreateFrame("Frame", nil, v)
	l:SetAllPoints(v)
	v.list = l

	l.header = Style.Section(l, "invite", L.SIGNUP_HEADER, f.top, 1)
	Style.Info(l.header, L.SIGNUP_HINT)
	l.status = text(l, "GameFontHighlightSmall", CW - 140)
	l.status:SetPoint("TOPLEFT", l.header, "BOTTOMLEFT", 0, -6)
	l.status:SetSpacing(2)
	-- Ask the officers online again (a member's addon; an officer's with the site's data has the raids itself).
	l.action = Style.Button(l, L.SIGNUP_ASK, 132, function()
		Signup().Refresh()
		UI.Refresh()
	end, nil, 24, "sync")
	l.action:SetPoint("TOPRIGHT", l.header, "BOTTOMRIGHT", 0, -6)

	l.rows = {}
	for i = 1, LIST_ROWS do
		local row = CreateFrame("Button", nil, l)
		row:SetSize(CW + 8, ROW_H - 4)
		row:SetPoint("TOPLEFT", l.status, "BOTTOMLEFT", -4, -12 - (i - 1) * ROW_H)
		row.hover = Style.Round(row, row, Style.C.hover, 0.55, 8, "BACKGROUND", 2)
		row.hover:SetShown(false)
		row.title = text(row, "GameFontNormal", CW - 30)
		row.title:SetPoint("TOPLEFT", 6, -4)
		row.title:SetWordWrap(false)
		row.when = text(row, "GameFontHighlightSmall", CW - 30)
		row.when:SetPoint("TOPLEFT", row.title, "BOTTOMLEFT", 0, -3)
		row.when:SetWordWrap(false)
		row.answer = text(row, "GameFontHighlightSmall", CW - 30)
		row.answer:SetPoint("TOPLEFT", row.when, "BOTTOMLEFT", 0, -2)
		row.answer:SetWordWrap(false)
		row.go = Style.Icon(row, "chevron", 13, "dim")
		row.go:SetPoint("RIGHT", -8, 0)
		row:SetScript("OnEnter", function(self) self.hover:SetShown(true) end)
		row:SetScript("OnLeave", function(self) self.hover:SetShown(false) end)
		row:SetScript("OnClick", function(self) if self.raid then UI.Open(self.raid.id) end end)
		l.rows[i] = row
	end
	l.empty = text(l, "GameFontHighlightSmall", CW, "dim")
	l.empty:SetPoint("TOPLEFT", l.status, "BOTTOMLEFT", 0, -12)
	l.last = CreateFrame("Frame", nil, l)
	l.last:SetSize(CW, 1)
	Style.Card(l, l.header, l.last)
	-- The officers' management of the site's raids (theirs only), last: the view's other buttons come first.
	l.manage = Style.Button(l.header, L.RAIDS_HEADER, 112, function() addon.RaidUI.SetMode("manage") end, nil, 20, "raid")
	l.manage:SetPoint("RIGHT", l.header, "RIGHT", -22, 0)
end

-- The signup of a raid -----------------------------------------------------------------------------------------------------

local function scroll(delta)
	offset = offset - delta * 3
	UI.Refresh()
end

local function itemTooltip(row)
	if type(row.item) ~= "number" then return end -- a boss row
	GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
	pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. row.item)
	GameTooltip:Show()
end

-- LootRow makes a row of a loot list in parent under prev (first: the list's first row, set a little lower): a box to
-- tick, the item's icon and name and a tag at the right end, or a boss's name (PaintLootRow fills it). A click on an
-- item calls pick(item id), a shift-click puts its link in the chat instead; the mouse wheel calls wheel(delta). The
-- randoms' reserves (GuestUI.lua) are picked in the same rows.
function UI.LootRow(parent, prev, first, pick, wheel)
	local row = CreateFrame("Button", nil, parent)
	row:SetSize(CW, LOOT_H)
	row:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, first and -6 or 0)
	row.hover = Style.Round(row, row, Style.C.hover, 0.55, 5, "BACKGROUND", 2)
	row.hover:SetShown(false)
	row.box = CreateFrame("Frame", nil, row)
	row.box:SetSize(14, 14)
	row.box:SetPoint("LEFT", 3, 0)
	row.panel = Style.Panel(row.box, row.box, Style.C.bg, Style.C.edge, 4, "BACKGROUND", 0)
	row.mark = Style.Icon(row.box, "check", 11, "gold", "ARTWORK")
	row.mark:SetPoint("CENTER", 0, 0)
	row.icon = row:CreateTexture(nil, "ARTWORK")
	row.icon:SetSize(16, 16)
	row.icon:SetPoint("LEFT", row.box, "RIGHT", 7, 0)
	row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	row.name = text(row, "GameFontHighlightSmall", CW - 100)
	row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
	row.name:SetWordWrap(false)
	row.tag = text(row, "GameFontHighlightSmall", 60, "muted")
	row.tag:SetPoint("RIGHT", -4, 0)
	row.tag:SetJustifyH("RIGHT")
	row.boss = text(row, "GameFontHighlightSmall", CW - 8, "gold")
	row.boss:SetPoint("LEFT", 3, -2)
	row.boss:SetWordWrap(false)
	row:EnableMouseWheel(true)
	row:SetScript("OnMouseWheel", function(_, delta) wheel(delta) end)
	row:SetScript("OnEnter", function(self)
		self.hover:SetShown(type(self.item) == "number")
		itemTooltip(self)
	end)
	row:SetScript("OnLeave", function(self)
		self.hover:SetShown(false)
		GameTooltip:Hide()
	end)
	row:SetScript("OnClick", function(self)
		if type(self.item) ~= "number" then return end
		if IsModifiedClick and IsModifiedClick("CHATLINK") and ChatEdit_InsertLink then
			local link = select(2, Loot().Safe((C_Item and C_Item.GetItemInfo) or GetItemInfo, self.item))
			if link then
				ChatEdit_InsertLink(link)
				return
			end
		end
		pick(self.item)
	end)
	return row
end

local function buildDetail()
	local d = CreateFrame("Frame", nil, v)
	-- While a cooldown between changes of reserves runs, the view counts it down once a second (refreshDetail sets
	-- counting).
	d:SetScript("OnUpdate", function(self, elapsed)
		if not self.counting then return end
		self.tick = (self.tick or 0) + elapsed
		if self.tick < 1 then return end
		self.tick = 0
		UI.Refresh()
	end)
	d:SetAllPoints(v)
	v.detail = d

	d.header = Style.Section(d, "raid", "", f.top, 1)
	d.badge = Style.Badge(d.header)
	d.badge:SetPoint("RIGHT", d.header, "RIGHT", -104, 0)
	d.info = text(d, "GameFontHighlightSmall", CW)
	d.info:SetPoint("TOPLEFT", d.header, "BOTTOMLEFT", 0, -6)
	d.info:SetSpacing(3)

	-- The answer: one button each, the chosen one gold.
	local bw = math.floor((CW - 12) / 3)
	d.answers = {}
	for i, k in ipairs(Core.ANSWERS) do
		local b = Style.Button(d, L.ANSWERS[k], bw, function() change({ status = k }) end, nil, 26, ANSWER_ICONS[k])
		b:SetPoint("TOPLEFT", d.info, "BOTTOMLEFT", (i - 1) * (bw + 6), -10)
		d.answers[k] = b
	end

	-- The spec: the class's, with the role each gives.
	d.specLabel = text(d, "GameFontHighlightSmall", CW, "muted")
	d.specLabel:SetPoint("TOPLEFT", d.answers.yes, "BOTTOMLEFT", 0, -10)
	d.specLabel:SetText(L.SIGNUP_SPEC)
	d.specRow = CreateFrame("Frame", nil, d)
	d.specRow:SetSize(CW, 24)
	d.specRow:SetPoint("TOPLEFT", d.specLabel, "BOTTOMLEFT", 0, -5)
	d.specs = {}
	for i = 1, MAX_SPECS do
		d.specs[i] = Style.Button(d, "", 80, function(self)
			if type(self.spec) == "string" then change({ spec = self.spec }) end
		end, nil, 24, "dps")
	end
	d.state = text(d, "GameFontHighlightSmall", CW)
	d.state:SetPoint("TOPLEFT", d.specRow, "BOTTOMLEFT", 0, -10)
	d.state:SetSpacing(2)
	Style.Card(d, d.header, d.state)

	-- The soft reserves, boss by boss; the mouse wheel scrolls.
	d.lootHeader = Style.Section(d, "loot", L.SIGNUP_RESERVES, d.state)
	Style.Info(d.lootHeader, L.SIGNUP_RESERVES_HINT)
	d.lootHeader.right:SetPoint("RIGHT", -22, 0)
	d.note = text(d, "GameFontHighlightSmall", CW, "dim")
	d.note:SetPoint("TOPLEFT", d.lootHeader, "BOTTOMLEFT", 0, -6)
	d.rows = {}
	local prev = d.note
	for i = 1, LOOT_ROWS do
		d.rows[i] = UI.LootRow(d, prev, i == 1, function(item) change({ item = item }) end, scroll)
		prev = d.rows[i]
	end
	d.more = text(d, "GameFontHighlightSmall", CW, "dim")
	d.more:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, -4)
	d.lootCard = Style.Card(d, d.lootHeader, d.more)
	d.lootCard:EnableMouseWheel(true)
	d.lootCard:SetScript("OnMouseWheel", function(_, delta) scroll(delta) end)
	-- Back to the list, made last: the view's other buttons come first.
	d.back = Style.Button(d.header, L.RAIDS_BACK, 96, function() UI.Open(nil) end, nil, 20, "undo")
	d.back:SetPoint("RIGHT", d.header, "RIGHT", 0, 0)
end

-- Attach makes the view in the Raid tab's view (parent) of the window frame, the first time.
function UI.Attach(parent, frame)
	if v then return end
	f = frame
	v = CreateFrame("Frame", nil, parent)
	v:SetAllPoints(parent)
	v:Hide()
	buildList()
	buildDetail()
end

-- SetShown shows or hides the view; shown anew, it asks for the raids when none came yet in this session.
function UI.SetShown(shown)
	if not v then return end
	local was = v:IsShown()
	v:SetShown(shown)
	if shown and not was and Signup() then Signup().Opened() end
end

-- Shown says the view is on screen.
function UI.Shown()
	return v ~= nil and v:IsVisible() and true or false
end

-- Open shows a raid's signup; nil goes back to the list.
function UI.Open(id)
	openID, offset, hint = id, 0, nil
	UI.Refresh()
end

-- Refresh ----------------------------------------------------------------------------------------------------------------

-- answerLine is a list row's last line: the answer, the spec, the reserves picked and how the signup stands.
local function answerLine(raid, shown, view)
	local parts = {}
	if shown.status then
		parts[1] = Style.Color(ANSWER_COLOR[shown.status], L.ANSWERS[shown.status])
	else
		parts[1] = Style.Color("dim", L.SIGNUP_STATES.none)
	end
	if shown.spec and L.SPECS[shown.spec] then parts[#parts + 1] = L.SPECS[shown.spec] end
	if (raid.sr or 0) > 0 and shown.status ~= "no" then
		parts[#parts + 1] = string.format(L.SIGNUP_SR, #shown.reserves, raid.sr)
	end
	local state = stateOf(shown, view)
	if state ~= "none" then
		local word = L.SIGNUP_STATES[state]
		if state == "handed" then
			word = string.format("%s (%s)", word, shown.rec and shown.rec.Officer or shown.officer or "?")
		end
		parts[#parts + 1] = Style.Color(STATE_COLOR[state] or "muted", word)
	end
	return table.concat(parts, " · ")
end

-- statusText is the list head: where the raids come from and how old they are, that no officer is online to take a
-- signup (only then), and why the player cannot sign up, if so.
local function statusText(view)
	local lines = {}
	if view.relay then
		lines[1] = string.format(L.SIGNUP_FROM_SITE, when(view.generated))
		lines[2] = Style.Color("dim", L.SIGNUP_RELAY)
	else
		if view.at and view.relayBy then
			lines[1] = Style.Color("warn", string.format(L.SIGNUP_FROM_RELAY, view.relayBy, view.from or "?", when(view.at),
				when(view.generated)))
		elseif view.at then
			lines[1] = string.format(L.SIGNUP_FROM_OFFICER, view.from or "?", when(view.at), when(view.generated))
		else
			lines[1] = view.asking and L.SIGNUP_ASKING or L.SIGNUP_NO_DATA
		end
		if not view.officer then lines[2] = Style.Color("warn", L.SIGNUP_OFFICER_OFF) end
	end
	local can, why = Signup().CanSignUp()
	if not can then lines[#lines + 1] = Style.Color("bad", L.SIGNUP_CANNOT[why]) end
	return table.concat(lines, "\n")
end

local function refreshList(view)
	local l = v.list
	l.status:SetText(statusText(view))
	l.action:SetShown(not view.relay)
	l.header.right:SetText("")
	l.manage:SetShown(Loot().IsOfficer())
	local prev
	for i, row in ipairs(l.rows) do
		local raid = view.raids[i]
		row.raid = raid
		if raid then
			local shown = Core.Shown(view.member, raid)
			row.title:SetText(Style.Color("gold", raid.title or "?") .. "  " ..
				Style.Color(STATUS_COLOR[raid.status] or "muted", L.RAID_STATUS[raid.status] or raid.status or "?"))
			row.when:SetText(when(raid.starts) .. (raid.zoneName and raid.zoneName ~= "" and
				Style.Color("dim", " · " .. raid.zoneName) or ""))
			row.answer:SetText(answerLine(raid, shown, view))
			row:Show()
			prev = row
		else
			row:Hide()
		end
	end
	local n = #view.raids
	local empty = ""
	if n == 0 then
		empty = (view.relay or view.at) and L.SIGNUP_NONE or ""
	elseif n > LIST_ROWS then
		empty = string.format(L.INV_MORE, n - LIST_ROWS)
	end
	l.empty:SetText(empty)
	l.empty:ClearAllPoints()
	if prev then
		l.empty:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 4, -2)
	else
		l.empty:SetPoint("TOPLEFT", l.status, "BOTTOMLEFT", 0, -12)
	end
	l.last:ClearAllPoints()
	l.last:SetPoint("TOPLEFT", l.empty, "BOTTOMLEFT", 0, -4)
end

-- stateText is how the open signup stands, in a sentence.
local function stateText(shown, view)
	local state, rec = stateOf(shown, view), shown.rec
	local color = STATE_COLOR[state] or "muted"
	local s
	if state == "sending" then
		s = string.format(L.SIGNUP_STATE_SENDING, view.officer.name or "?")
	elseif state == "handed" then
		s = string.format(L.SIGNUP_STATE_HANDED, rec and rec.Officer or shown.officer or "?",
			when(rec and (rec.Handed or rec.At) or 0))
	elseif state == "refused" then
		s = string.format(L.SIGNUP_STATE_REFUSED, rec.Officer or "?", L.SIGNUP_WHY[rec.Why] or tostring(rec.Why))
	else
		s = L.SIGNUP_STATE[state] or ""
	end
	return Style.Color(color, s)
end

-- LootRows are the loot list's rows: the picks first (under label; the player's own by default), then each boss and
-- its items (the picks among them too, ticked); the second value says whether the raid has a loot list.
function UI.LootRows(raid, picked, label)
	local rows = {}
	if #picked > 0 then
		rows[1] = { boss = label or L.SIGNUP_MINE }
		for _, id in ipairs(picked) do rows[#rows + 1] = { item = id } end
	end
	local list = type(raid.loot) == "table" and raid.loot or {}
	for _, b in ipairs(list) do
		rows[#rows + 1] = { boss = b.boss or "" }
		for _, id in ipairs(type(b.items) == "table" and b.items or {}) do rows[#rows + 1] = { item = id } end
	end
	return rows, #list > 0
end

local function paintBox(row, on, enabled)
	local C = Style.C
	if on then
		row.panel:SetColors(C.glow, 1, enabled and C.gold or C.edge, enabled and 0.8 or 0.5)
	else
		row.panel:SetColors(C.bg, 1, C.edge, enabled and 1 or 0.4)
	end
	row.mark:SetShown(on and true or false)
	row.mark:SetAlpha(enabled and 1 or 0.45)
end

-- PaintLootRow shows x, one of LootRows' rows of raid, in a LootRow (nil: hides it): a boss's name, or an item ticked
-- when on, its box live when enabled, tag at the right end (SR when ticked, by default). A hard reserve is greyed out
-- with no box.
function UI.PaintLootRow(row, raid, x, on, enabled, tag)
	row.item = x and x.item or nil
	if not x then
		row:Hide()
		return
	end
	if x.boss then
		row.boss:SetText(x.boss ~= "" and x.boss or "?")
		row.boss:Show()
		row.box:Hide()
		row.icon:Hide()
		row.name:Hide()
		row.tag:Hide()
		row:Show()
		return
	end
	local name, quality = itemOf(raid, x.item)
	local hard = LootCore.Hard(raid, x.item)
	row.boss:Hide()
	row.name:SetText(string.format("|cff%s%s|r", QUALITY[quality] or QUALITY[4], name))
	row.name:SetAlpha(hard and 0.5 or 1)
	row.icon:SetTexture(iconOf(x.item))
	row.icon:SetAlpha(hard and 0.5 or 1)
	row.tag:SetText(hard and Style.Color("warn", "HR") or tag or on and Style.Color("info", "SR") or "")
	paintBox(row, on, enabled and not hard)
	row.box:SetShown(not hard)
	row.icon:Show()
	row.name:Show()
	row.tag:Show()
	row:Show()
end

local function refreshDetail(view, raid)
	local d = v.detail
	local shown = Core.Shown(view.member, raid)
	local can, why = Signup().CanSignUp()
	d.header:SetText(raid.title or "?")
	d.badge:Set(STATUS_COLOR[raid.status] or "muted", L.RAID_STATUS[raid.status] or raid.status or "?")
	local sr
	if raid.status ~= "open" then
		sr = L.SIGNUP_CLOSED
	elseif (raid.locks or 0) > 0 then
		sr = string.format(L.SIGNUP_LOCKS, when(raid.locks))
	else
		sr = L.SIGNUP_SR_OPEN
	end
	d.info:SetText(string.format("%s · %s\n%s", raid.zoneName and raid.zoneName ~= "" and raid.zoneName or "?",
		when(raid.starts), string.format(L.SIGNUP_SR_COUNT, raid.sr or 0) .. " · " .. sr))
	for k, b in pairs(d.answers) do
		b:SetLook(shown.status == k and "primary" or nil)
		b:SetEnabled(can)
	end

	-- The spec: the one chosen, else the one an answer will take (SignupGame.DefaultSpec).
	local spec = shown.spec or (shown.status ~= "no" and Signup().DefaultSpec()) or nil
	local keys = specs()
	local n = math.min(#keys, MAX_SPECS)
	local w = n > 0 and math.min(SPEC_W, math.floor((CW - 6 * (n - 1)) / n)) or 0
	for i, b in ipairs(d.specs) do
		local key = i <= n and keys[i] or nil
		b.spec = key
		if key then
			b:SetWidth(w)
			b:ClearAllPoints()
			b:SetPoint("LEFT", d.specRow, "LEFT", (i - 1) * (w + 6), 0)
			b:SetText(L.SPECS[key])
			b:SetIcon(ROLE_ICONS[Core.RoleOf(key)] or "dps")
			b:SetLook(spec == key and "primary" or nil)
			b:SetEnabled(can)
			b:Show()
		else
			b:Hide()
		end
	end
	d.state:SetText(stateText(shown, view))

	-- The soft reserves.
	local picked = {}
	for _, id in ipairs(shown.reserves) do picked[id] = true end
	local coming = shown.status == "yes" or shown.status == "maybe"
	local open = can and raid.status == "open" and coming
	-- The cooldown between changes: what is picked stays until it is over (a free reserve is filled at any time).
	local wait = open and #shown.reserves > 0 and Signup().Wait(view.member, raid) or 0
	d.counting = wait > 0
	d.lootHeader.right:SetText(string.format(L.SIGNUP_PICKED, #shown.reserves, raid.sr or 0))
	local rows, listed = UI.LootRows(raid, shown.reserves)
	local note
	if hint and hint ~= "cooldown" and L.SIGNUP_CANNOT[hint] then
		note = Style.Color("warn", L.SIGNUP_CANNOT[hint])
	elseif not can then
		note = Style.Color("bad", L.SIGNUP_CANNOT[why])
	elseif raid.status ~= "open" then
		note = L.SIGNUP_CANNOT.closed
	elseif not coming then
		note = L.SIGNUP_CANNOT.answer
	elseif not listed then
		note = L.SIGNUP_NO_LOOT
	else
		note = string.format(L.SIGNUP_PICK, raid.sr or 0) .. "\n" .. (wait > 0
			and Style.Color("warn", string.format(L.SIGNUP_COOLDOWN_LEFT, clock(wait)))
			or string.format(L.SIGNUP_COOLDOWN, math.floor(Core.SR_COOLDOWN / 60)))
	end
	d.note:SetText(note)
	offset = math.max(0, math.min(offset, #rows - LOOT_ROWS))
	for i, row in ipairs(d.rows) do
		local x = rows[offset + i]
		local on = x and x.item and picked[x.item] or false
		UI.PaintLootRow(row, raid, x, on, open and not (on and wait > 0))
	end
	if #rows > LOOT_ROWS then
		d.more:SetText(string.format(L.AWARDED_SCROLL, offset + 1, offset + LOOT_ROWS, #rows))
	else
		d.more:SetText("")
	end
end

function UI.Refresh()
	if not v or not v:IsShown() or not Signup() then return end
	local view = Signup().View()
	local raid = openID and raidOf(view, openID)
	if openID and not raid then openID = nil end -- the raid is no longer coming
	v.list:SetShown(raid == nil)
	v.detail:SetShown(raid ~= nil)
	addon.LootUI.Frame().subtitle:SetText(L.TAB_RAID .. " · " .. (raid and (raid.title or "?") or L.SIGNUP_HEADER))
	if raid then refreshDetail(view, raid) else refreshList(view) end
end
