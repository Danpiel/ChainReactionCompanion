-- The members' face of the Raid tab, for any guild rank: the guild's coming raids on the left, each with the player's
-- answer, and the signup of the one picked on the right, row by row — the answer (coming, maybe, cannot come), the
-- spec among the class's (the class's only one, or the last one picked, comes chosen), the soft reserves picked
-- (each a button that gives it back), and the raid's loot list to pick them from, boss by boss: the bosses in a
-- column, the items of the boss picked beside it (PickBox, which the randoms' page shares). How the signup stands —
-- not sent, sending, accepted (by whom), not accepted, on the site — is told in the window's bottom strip. With none
-- picked, the first raid is shown. The raids come from an officer's addon online, or from the site's data when this
-- is an officer's addon with CR Sidekick (SignupGame.lua). RaidUI.lua shows this face or the officers' management;
-- LootUI.lua owns the window.
local _, addon = ...
local L, Style, LootCore, Core = addon.L, addon.Style, addon.LootCore, addon.SignupCore
local UI = {}
addon.SignupUI = UI

local LW, RW = Style.LW, Style.RW
local X = LW + 14
local LIST_ROWS = Style.Rows(5, 57)
local LABEL_W = 64
local MAX_SPECS, MAX_SR = 4, 3 -- the most specs a class has; the most soft reserves a raid gives
local BOSS_W, PICK_ROW, PICK_ROWS = 156, 24, Style.Rows(9, 24)
local ANSWER_COLOR = { yes = "good", maybe = "warn", no = "bad" }
local ANSWER_ICONS = { yes = "check", maybe = "clock", no = "close" }
local STATUS_COLOR = { open = "good", locked = "warn", done = "muted" }
local STATE_COLOR = { none = "dim", draft = "warn", waiting = "warn", sending = "warn", handed = "info", saved = "info",
	refused = "bad", site = "good" }
local ROLE_ICONS = { tank = "tank", healer = "healer", dps = "dps" }
-- The item qualities' colours, as the game's links have them.
local QUALITY = { [0] = "9d9d9d", "ffffff", "1eff00", "0070dd", "a335ee", "ff8000", "e6cc80" }
local v, f -- this face (made when first shown) and the window
local openID -- the raid whose signup is shown; nil: the first one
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
UI.ItemOf = itemOf

local function iconOf(id)
	return (C_Item and C_Item.GetItemIconByID and Loot().Safe(C_Item.GetItemIconByID, id))
		or (GetItemIcon and Loot().Safe(GetItemIcon, id)) or 134400
end
UI.IconOf = iconOf

-- ItemLabel is an item's name in its quality's colour.
function UI.ItemLabel(raid, id)
	local name, quality = itemOf(raid, id)
	return string.format("|cff%s%s|r", QUALITY[quality] or QUALITY[4], name)
end

-- specs are the spec keys of the player's class.
local function specs()
	local _, class = Loot().Safe(UnitClass, "player")
	return Core.SPECS[class] or {}
end

-- pick is the raid to show: the one picked, else the first.
local function pick(view, id)
	for _, raid in ipairs(view.raids) do
		if raid.id == id then return raid end
	end
	return view.raids[1]
end

-- stateOf is how a signup stands as a word key of L.SIGNUP_STATES: a pending one goes to an officer online, or waits
-- for one.
local function stateOf(shown, view)
	if shown.state == "pending" then return view.officer and "sending" or "waiting" end
	return shown.state
end

local function change(fields)
	local raid = Signup() and pick(Signup().View(), openID)
	if not raid then return end
	local ok, why = Signup().Change(raid.id, fields)
	hint = not ok and why or nil
	UI.Refresh()
end

-- The pick box ------------------------------------------------------------------------------------------------------------

local function itemTooltip(row)
	if type(row.item) ~= "number" then return end
	GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
	pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. row.item)
	GameTooltip:Show()
end

-- itemRow is a row of the box's items, w wide: a box to tick, the item's icon and name, a tag at the right end. A
-- click calls pick(item id), a shift-click puts its link in the chat instead; the mouse wheel calls wheel(delta).
local function itemRow(parent, w, pickItem, wheel)
	local row = CreateFrame("Button", nil, parent)
	row:SetSize(w, PICK_ROW)
	row.hover = Style.Round(row, row, Style.C.hover, 0.55, 5, "BACKGROUND", 2)
	row.hover:SetShown(false)
	row.box = CreateFrame("Frame", nil, row)
	row.box:SetSize(14, 14)
	row.box:SetPoint("LEFT", 5, 0)
	row.panel = Style.Panel(row.box, row.box, Style.C.bg, Style.C.edge, 4, "BACKGROUND", 0)
	row.mark = Style.Icon(row.box, "check", 11, "gold", "ARTWORK")
	row.mark:SetPoint("CENTER", 0, 0)
	row.icon = row:CreateTexture(nil, "ARTWORK")
	row.icon:SetSize(18, 18)
	row.icon:SetPoint("LEFT", row.box, "RIGHT", 7, 0)
	row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	row.name = text(row, "GameFontHighlightSmall", w - 90)
	row.name:SetPoint("LEFT", row.icon, "RIGHT", 7, 0)
	row.name:SetWordWrap(false)
	row.tag = text(row, "GameFontHighlightSmall", 44, "muted")
	row.tag:SetPoint("RIGHT", -6, 0)
	row.tag:SetJustifyH("RIGHT")
	row:EnableMouseWheel(true)
	row:SetScript("OnMouseWheel", function(_, delta) wheel(delta) end)
	row:SetScript("OnEnter", function(self)
		self.hover:SetShown(true)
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
		pickItem(self.item)
	end)
	return row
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

-- bossRow is a boss of the box's column: its name and how many items it drops; the boss picked stands lit.
local function bossRow(parent, w, onClick, wheel)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(w, PICK_ROW)
	b.ground = Style.Round(b, b, Style.C.hover, 1, 5, "BACKGROUND", 2)
	b.name = text(b, "GameFontHighlightSmall", w - 36, "muted")
	b.name:SetPoint("LEFT", 8, 0)
	b.name:SetWordWrap(false)
	b.count = text(b, "GameFontHighlightSmall", 26, "dim")
	b.count:SetPoint("RIGHT", -6, 0)
	b.count:SetJustifyH("RIGHT")
	local function paint(self)
		local on = self.selected
		self.ground:SetShown(on or self:IsMouseOver())
		self.ground:SetColor(Style.C.hover, on and 1 or 0.5)
		local c = Style.C[on and "gold" or "muted"]
		self.name:SetTextColor(c[1], c[2], c[3])
	end
	function b:SetSelected(on)
		self.selected = on and true or false
		paint(self)
	end
	b:SetScript("OnEnter", paint)
	b:SetScript("OnLeave", paint)
	b:SetScript("OnClick", onClick)
	b:EnableMouseWheel(true)
	b:SetScript("OnMouseWheel", function(_, delta) wheel(delta) end)
	return b
end

-- PickBox is the loot list to pick soft reserves from, w by h on parent: the raid's bosses in a column on the left,
-- the items of the boss picked on the right, each scrolled by the mouse wheel; rows is how many rows each column
-- shows (PICK_ROWS by default). A click on an item calls pickItem(item id). Show(raid, picked, enabled) fills it:
-- picked is a set of the item ids ticked, enabled(id, on) says whether an item's box is live. A hard reserve is
-- greyed out with no box. It returns whether the raid has a loot list. onChange runs after a boss is picked or a
-- list scrolled.
function UI.PickBox(parent, w, h, pickItem, onChange, rows)
	local n = rows or PICK_ROWS
	local box = Style.Box(parent, w, h)
	box.bossOffset, box.itemOffset, box.boss = 0, 0, 1
	local rule = Style.Rule(box, true)
	rule:SetPoint("TOPLEFT", box, "TOPLEFT", BOSS_W, -1)
	rule:SetPoint("BOTTOMLEFT", box, "BOTTOMLEFT", BOSS_W, 1)
	local function bossWheel(delta)
		box.bossOffset = box.bossOffset - delta
		onChange()
	end
	local function itemWheel(delta)
		box.itemOffset = box.itemOffset - delta * 3
		onChange()
	end
	box.bosses, box.items = {}, {}
	for i = 1, n do
		local b = bossRow(box, BOSS_W - 10, function(self)
			if self.index then
				box.boss, box.itemOffset = self.index, 0
				onChange()
			end
		end, bossWheel)
		b:SetPoint("TOPLEFT", 5, -5 - (i - 1) * PICK_ROW)
		box.bosses[i] = b
		local r = itemRow(box, w - BOSS_W - 14, pickItem, itemWheel)
		r:SetPoint("TOPLEFT", BOSS_W + 6, -5 - (i - 1) * PICK_ROW)
		box.items[i] = r
	end
	box.itemScroll = Style.Scroll(box, n * PICK_ROW)
	box.itemScroll:SetPoint("TOPRIGHT", box, "TOPRIGHT", -3, -5)
	box.empty = text(box, "GameFontHighlightSmall", w - BOSS_W - 24, "dim")
	box.empty:SetPoint("TOPLEFT", BOSS_W + 12, -12)
	box:EnableMouseWheel(true)
	box:SetScript("OnMouseWheel", function(_, delta) itemWheel(delta) end)

	function box:Show(raid, picked, enabled)
		if self.raidID ~= raid.id then
			self.raidID, self.boss, self.bossOffset, self.itemOffset = raid.id, 1, 0, 0
		end
		local list = type(raid.loot) == "table" and raid.loot or {}
		self.boss = math.max(1, math.min(self.boss, #list))
		self.bossOffset = math.max(0, math.min(self.bossOffset, #list - n))
		for i, b in ipairs(self.bosses) do
			local k = self.bossOffset + i
			local x = list[k]
			b.index = x and k or nil
			if x then
				b.name:SetText(x.boss ~= "" and x.boss or "?")
				local n = type(x.items) == "table" and #x.items or 0
				local mine = 0
				for _, id in ipairs(type(x.items) == "table" and x.items or {}) do
					if picked[id] then mine = mine + 1 end
				end
				b.count:SetText(mine > 0 and Style.Color("info", "SR") or tostring(n))
				b:SetSelected(k == self.boss)
				b:Show()
			else
				b:Hide()
			end
		end
		local items = list[self.boss] and type(list[self.boss].items) == "table" and list[self.boss].items or {}
		self.itemOffset = math.max(0, math.min(self.itemOffset, #items - n))
		for i, row in ipairs(self.items) do
			local id = items[self.itemOffset + i]
			row.item = id
			if id then
				local hard = LootCore.Hard(raid, id)
				local on = picked[id] and true or false
				row.name:SetText(UI.ItemLabel(raid, id))
				row.name:SetAlpha(hard and 0.5 or 1)
				row.icon:SetTexture(iconOf(id))
				row.icon:SetAlpha(hard and 0.5 or 1)
				row.tag:SetText(hard and Style.Color("warn", "HR") or on and Style.Color("info", "SR") or "")
				paintBox(row, on, enabled(id, on) and not hard)
				row.box:SetShown(not hard)
				row:Show()
			else
				row:Hide()
			end
		end
		self.itemScroll:Set(self.itemOffset, n, #items)
		self.empty:SetText(#list == 0 and L.SIGNUP_NO_LOOT_BOX or "")
		return #list > 0
	end
	return box
end

-- Chips are the reserves picked, as buttons in a row after a label (on parent, max of them, w wide each): a click
-- gives the item back. Set(raid, ids, sr, enabled, onClick) fills them and the free slots' note.
function UI.Chips(parent, anchor, w, onClick)
	local c = { buttons = {} }
	for i = 1, MAX_SR do
		local b = Style.Button(parent, "", w, function(self) if self.item then onClick(self.item) end end, "primary", 24,
			"close", true)
		if i == 1 then b:SetPoint("LEFT", anchor, "LEFT", LABEL_W, 0) else b:SetPoint("LEFT", c.buttons[i - 1], "RIGHT", 6, 0) end
		Style.Tooltip(b, function(self, tt)
			if self.item then pcall(tt.SetHyperlink, tt, "item:" .. self.item) end
		end)
		c.buttons[i] = b
	end
	c.free = text(parent, "GameFontHighlightSmall", nil, "dim")
	function c:Set(raid, ids, sr, enabled, note)
		local last
		for i, b in ipairs(self.buttons) do
			local id = ids[i]
			b.item = id
			if id then
				b:SetText(UI.ItemLabel(raid, id))
				b:SetEnabled(enabled)
				b:Show()
				last = b
			else
				b:Hide()
			end
		end
		self.free:ClearAllPoints()
		if last then
			self.free:SetPoint("LEFT", last, "RIGHT", 8, 0)
		else
			self.free:SetPoint("LEFT", anchor, "LEFT", LABEL_W, 0)
		end
		local left = math.max(0, (sr or 0) - #ids)
		local s = left > 0 and string.format(L.SIGNUP_SLOTS_FREE, left) or string.format(L.SIGNUP_PICKED, #ids, sr or 0)
		self.free:SetText(note and note ~= "" and s .. " · " .. note or s)
	end
	return c
end

-- The face ----------------------------------------------------------------------------------------------------------------

local function buildList()
	local l = CreateFrame("Frame", nil, v)
	l:SetAllPoints(v)
	v.list = l
	l.head = Style.Head(l, "invite", L.SIGNUP_HEADER, LW - 20)
	l.head:SetPoint("TOPLEFT", 10, -10)
	Style.Info(l.head, L.SIGNUP_HINT)
	l.entries = {}
	local prev = l.head
	for i = 1, LIST_ROWS do
		local e = Style.Entry(l, LW - 20, function(self) if self.raid then UI.Open(self.raid.id) end end)
		e:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, i == 1 and -8 or -5)
		l.entries[i] = e
		prev = e
	end
	l.more = text(l, "GameFontHighlightSmall", LW - 20, "dim")
	l.more:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 2, -5)
	-- Ask the officers online again (a member's addon; an officer's with the site's data has the raids itself).
	l.action = Style.Button(l, L.SIGNUP_ASK, LW - 20, function()
		Signup().Refresh()
		UI.Refresh()
	end, nil, 24, "sync")
	l.action:SetPoint("BOTTOMLEFT", l, "BOTTOMLEFT", 10, 10)
	-- Where the raids come from, how old they are, and why the player cannot sign up, if so.
	l.status = text(l, "GameFontHighlightSmall", LW - 20, "dim")
	l.status:SetPoint("BOTTOMLEFT", l.action, "TOPLEFT", 0, 8)
	l.status:SetSpacing(2)
	l.empty = text(l, "GameFontHighlight", RW, "muted")
	l.empty:SetPoint("TOPLEFT", X, -16)
end

local function row(parent, s, anchor, y)
	local fs = Style.Label(parent, s, LABEL_W - 6)
	if anchor then fs:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, y) else fs:SetPoint("TOPLEFT", 0, 0) end
	return fs
end

local function buildDetail()
	local d = CreateFrame("Frame", nil, v)
	-- While a cooldown between changes of reserves runs, the face counts it down once a second (refreshDetail sets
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
	d.pane = Style.Pane(d, RW, X, -12)
	d.content = CreateFrame("Frame", nil, d)
	d.content:SetSize(RW, 1)
	local c = d.content

	-- The answer: one button each, the chosen one gold.
	d.answerLabel = row(c, L.SIGNUP_ANSWER)
	d.answers = {}
	local prev
	for _, k in ipairs(Core.ANSWERS) do
		local b = Style.Button(c, L.ANSWERS[k], 118, function() change({ status = k }) end, nil, 26, ANSWER_ICONS[k])
		if prev then b:SetPoint("LEFT", prev, "RIGHT", 6, 0) else b:SetPoint("LEFT", d.answerLabel, "LEFT", LABEL_W, 0) end
		d.answers[k] = b
		prev = b
	end

	-- The spec: the class's, with the role each gives.
	d.specLabel = row(c, L.SIGNUP_SPEC_SHORT, d.answerLabel, -6)
	d.specs = {}
	for i = 1, MAX_SPECS do
		d.specs[i] = Style.Button(c, "", 96, function(self)
			if type(self.spec) == "string" then change({ spec = self.spec }) end
		end, nil, 26, "dps")
	end

	-- The reserves picked: a click on one gives it back.
	d.srLabel = row(c, L.SIGNUP_RESERVE, d.specLabel, -6)
	d.chips = UI.Chips(c, d.srLabel, 150, function(item) change({ item = item }) end)
	d.note = text(c, "GameFontHighlightSmall", RW, "dim")
	d.note:SetPoint("TOPLEFT", d.srLabel, "BOTTOMLEFT", 0, -6)
	d.note:SetWordWrap(false)

	-- The loot list, boss by boss.
	d.box = UI.PickBox(c, RW, PICK_ROWS * PICK_ROW + 10, function(item) change({ item = item }) end, UI.Refresh)
	d.box:SetPoint("TOPLEFT", d.note, "BOTTOMLEFT", 0, -8)
end

-- Attach makes the face in the Raid tab's view (parent) of the window frame, the first time.
function UI.Attach(parent, frame)
	if v then return end
	f = frame
	v = CreateFrame("Frame", nil, parent)
	v:SetAllPoints(parent)
	v:Hide()
	buildList()
	buildDetail()
end

-- SetShown shows or hides the face; shown anew, it asks for the raids when none came yet in this session.
function UI.SetShown(shown)
	if not v then return end
	local was = v:IsShown()
	v:SetShown(shown)
	if shown and not was and Signup() then Signup().Opened() end
end

-- Shown says the face is on screen.
function UI.Shown()
	return v ~= nil and v:IsVisible() and true or false
end

-- Open shows a raid's signup; nil shows the first one.
function UI.Open(id)
	openID, hint = id, nil
	UI.Refresh()
end

-- Current is the id of the raid whose signup is shown, nil without one.
function UI.Current()
	local raid = Signup() and pick(Signup().View(), openID)
	return raid and raid.id
end

-- Refresh ----------------------------------------------------------------------------------------------------------------

-- answerLine is a list entry's last line: the answer, the spec, the reserves picked and how the signup stands.
local function answerLine(raid, shown, view)
	local parts = {}
	if shown.status then
		parts[1] = Style.Color(ANSWER_COLOR[shown.status], L.ANSWERS[shown.status])
	else
		parts[1] = Style.Color("warn", L.SIGNUP_STATES.none)
	end
	if shown.spec and L.SPECS[shown.spec] then parts[#parts + 1] = L.SPECS[shown.spec] end
	if (raid.sr or 0) > 0 and shown.status and shown.status ~= "no" then
		parts[#parts + 1] = string.format(L.SIGNUP_SR, #shown.reserves, raid.sr)
	end
	local state = stateOf(shown, view)
	if state ~= "none" and state ~= "site" then
		parts[#parts + 1] = Style.Color(STATE_COLOR[state] or "muted", L.SIGNUP_STATES[state])
	end
	return table.concat(parts, " · ")
end

-- statusText is the list's foot: where the raids come from and how old they are, that no officer is online to take a
-- signup (only then), and why the player cannot sign up, if so.
local function statusText(view)
	local lines = {}
	if view.relay then
		lines[1] = string.format(L.SIGNUP_FROM_SITE, when(view.generated))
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

local function refreshList(view, raid)
	local l = v.list
	l.status:SetText(statusText(view))
	l.action:SetShown(not view.relay)
	for i, e in ipairs(l.entries) do
		local r = view.raids[i]
		e.raid = r
		if r then
			local shown = Core.Shown(view.member, r)
			e:Set(when(r.starts), Style.Color(STATUS_COLOR[r.status] or "muted", L.RAID_STATUS[r.status] or r.status or "?"),
				r.title or "?", answerLine(r, shown, view))
			e:SetSelected(raid ~= nil and r.id == raid.id)
			e:Show()
		else
			e:Hide()
		end
	end
	local n = #view.raids
	l.more:SetText(n > LIST_ROWS and string.format(L.INV_MORE, n - LIST_ROWS) or "")
	l.empty:SetText(n == 0 and ((view.relay or view.at) and L.SIGNUP_NONE or L.SIGNUP_WAITING) or "")
end

-- stateText is how the signup shown stands, in a sentence, for the bottom strip.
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
	return Style.Color(color, s), color
end

local STATE_ICONS = { none = "info", draft = "clock", waiting = "clock", sending = "sync", handed = "done", saved = "clock",
	refused = "close", site = "check" }

local function refreshDetail(view, raid)
	local d = v.detail
	local shown = Core.Shown(view.member, raid)
	local can, why = Signup().CanSignUp()
	d.pane.title:SetText(raid.title or "?")
	local sr
	if raid.status ~= "open" then
		sr = L.SIGNUP_CLOSED
	elseif (raid.locks or 0) > 0 then
		sr = string.format(L.SIGNUP_LOCKS, when(raid.locks))
	else
		sr = L.SIGNUP_SR_OPEN
	end
	d.pane.info:SetText(string.format("%s · %s · %s", raid.zoneName and raid.zoneName ~= "" and raid.zoneName or "?",
		when(raid.starts), string.format(L.SIGNUP_SR_COUNT, raid.sr or 0)))
	d.pane.badge:Set(STATUS_COLOR[raid.status] or "muted", sr)
	d.content:ClearAllPoints()
	d.content:SetPoint("TOPLEFT", v, "TOPLEFT", X, addon.RaidUI.Top())
	for k, b in pairs(d.answers) do
		b:SetLook(shown.status == k and "primary" or nil)
		b:SetEnabled(can)
	end

	-- The spec: the one chosen, else the one an answer will take (SignupGame.DefaultSpec).
	local spec = shown.spec or (shown.status ~= "no" and Signup().DefaultSpec()) or nil
	local keys = specs()
	local n = math.min(#keys, MAX_SPECS)
	local w = n > 0 and math.min(120, math.floor((RW - LABEL_W - 6 * (n - 1)) / n)) or 0
	for i, b in ipairs(d.specs) do
		local key = i <= n and keys[i] or nil
		b.spec = key
		if key then
			b:SetWidth(w)
			b:ClearAllPoints()
			b:SetPoint("LEFT", d.specLabel, "LEFT", LABEL_W + (i - 1) * (w + 6), 0)
			b:SetText(L.SPECS[key])
			b:SetIcon(ROLE_ICONS[Core.RoleOf(key)] or "dps")
			b:SetLook(spec == key and "primary" or nil)
			b:SetEnabled(can)
			b:Show()
		else
			b:Hide()
		end
	end

	-- The soft reserves.
	local picked = {}
	for _, id in ipairs(shown.reserves) do picked[id] = true end
	local coming = shown.status == "yes" or shown.status == "maybe"
	local open = can and raid.status == "open" and coming
	-- The cooldown between changes: what is picked stays until it is over (a free reserve is filled at any time).
	local wait = open and #shown.reserves > 0 and Signup().Wait(view.member, raid) or 0
	d.counting = wait > 0
	d.chips:Set(raid, shown.reserves, raid.sr or 0, open and wait <= 0,
		wait > 0 and Style.Color("warn", string.format(L.SIGNUP_COOLDOWN_SHORT, clock(wait))) or nil)
	local listed = d.box:Show(raid, picked, function(_, on) return open and not (on and wait > 0) end)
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
			or string.format(L.SIGNUP_COOLDOWN, Core.SR_COOLDOWN))
	end
	d.note:SetText(note)
	local state = stateOf(shown, view)
	local s, color = stateText(shown, view)
	addon.LootUI.SetStatus(s, STATE_ICONS[state] or "info", color)
end

function UI.Refresh()
	if not v or not v:IsShown() or not Signup() then return end
	local view = Signup().View()
	local raid = pick(view, openID)
	if openID and (not raid or raid.id ~= openID) then openID = nil end -- the raid is no longer coming
	refreshList(view, raid)
	v.detail:SetShown(raid ~= nil)
	addon.LootUI.Frame().subtitle:SetText(L.TAB_RAID .. " · " .. (raid and (raid.title or "?") or L.SIGNUP_HEADER))
	if raid then
		refreshDetail(view, raid)
	else
		addon.LootUI.SetStatus("")
	end
end
