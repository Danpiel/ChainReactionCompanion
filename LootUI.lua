-- The Chain Reaction window (/crl): a flat window (Style.lua) with four tabs. Loot, here: the site's raid, the loot
-- in the open loot window with its reserves, the rolls under way and the loot given out in the raid. Raid (RaidUI.lua):
-- the raid's sign-ups and invites. Guild (GuildUI.lua): the sync with the site, its events for the calendar, the
-- roster. Settings (OptionsUI.lua). The title bar holds the button that starts and stops combat logging.
local _, addon = ...
local Core, Loot, L, Style = addon.LootCore, addon.Loot, addon.L, addon.Style
local UI = {}
addon.LootUI = UI

local W, H, ITEM_ROWS, ROLL_ROWS, AWARD_ROWS = 470, 640, 6, 8, 6
UI.W, UI.H = W, H
local TABS = { "loot", "raid", "guild", "options" }
local TAB_LABELS = { loot = L.TAB_LOOT, raid = L.TAB_RAID, guild = L.TAB_GUILD, options = L.TAB_OPTIONS }
local TITLES = { loot = L.TITLE_LOOT, raid = L.TITLE_RAID, guild = L.TITLE_GUILD, options = L.TITLE_OPTIONS }
local f -- the window, made when first shown

local function text(parent, font, width, color)
	return Style.Text(parent, font, width, color)
end

local function button(parent, label, width, onClick, kind)
	return Style.Button(parent, label, width, onClick, kind)
end

local function linkTooltip(owner, link)
	owner:SetScript("OnEnter", function(self)
		if not self.link then return end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		pcall(GameTooltip.SetHyperlink, GameTooltip, self.link)
		GameTooltip:Show()
	end)
	owner:SetScript("OnLeave", function() GameTooltip:Hide() end)
	owner:SetScript("OnClick", function(self)
		if self.link and IsModifiedClick and IsModifiedClick("CHATLINK") and ChatEdit_InsertLink then ChatEdit_InsertLink(self.link) end
	end)
end

local function header(parent, label, anchor, y)
	return Style.Header(parent, label, anchor, y, W - 28)
end

-- NextRaid chooses the next of the site's raids: chosen by itself → each raid of the site → by itself.
function UI.NextRaid()
	local sync, db = Loot.Sync(), Loot.DB()
	if not sync or #sync.raids == 0 then return end
	local next
	for i, r in ipairs(sync.raids) do
		if r.id == db.ActiveRaid then next = sync.raids[i + 1] end
	end
	if db.ActiveRaid == nil then next = sync.raids[1] end
	db.ActiveRaid = next and next.id or nil
	UI.Refresh()
end

-- The views of the tabs other than Loot: each has Attach(f, shown) and Refresh().
local function views()
	return { raid = addon.RaidUI, guild = addon.GuildUI, options = addon.OptionsUI }
end

local function create()
	f = CreateFrame("Frame", "ChronicleLootFrame", UIParent)
	f:SetSize(W, H)
	f:SetPoint("CENTER", UIParent, "CENTER", 260, 40)
	Style.Window(f, L.TITLE_LOOT)
	f:Hide()
	f:SetScript("OnShow", UI.Refresh)

	-- Combat logging at hand in every tab, left of the close button: the click itself switches it (addon.Logging), so
	-- it works where the game refused the addon's own call. A long title gives way to it.
	f.logButton = Style.Button(f.bar, L.LOG_START, 150, function()
		if addon.Logging then addon.Logging.Toggle() end
	end, nil, 22)
	f.logButton:SetPoint("RIGHT", f.close, "LEFT", -6, 0)
	f.title:SetPoint("RIGHT", f.logButton, "LEFT", -8, 0)
	f.title:SetWordWrap(false)

	-- The tabs, under the title bar.
	f.tabs = {}
	local x = 10
	for _, name in ipairs(TABS) do
		local tab = Style.Tab(f, TAB_LABELS[name], 100, function() UI.SetView(name) end)
		tab:SetPoint("TOPLEFT", x, -38)
		f.tabs[name] = tab
		x = x + 104
	end
	local rule = f:CreateTexture(nil, "ARTWORK")
	rule:SetTexture("Interface\\Buttons\\WHITE8X8")
	rule:SetVertexColor(Style.C.line[1], Style.C.line[2], Style.C.line[3])
	rule:SetHeight(1)
	rule:SetPoint("TOPLEFT", 1, -62)
	rule:SetPoint("TOPRIGHT", -1, -62)
	-- Every view starts its content at f.top.
	f.top = CreateFrame("Frame", nil, f)
	f.top:SetSize(W - 28, 1)
	f.top:SetPoint("TOPLEFT", 14, -72)

	local v = CreateFrame("Frame", nil, f)
	v:SetAllPoints(f)
	f.lootView = v

	f.raidButton = button(v, L.RAID_BUTTON, 74, UI.NextRaid)
	f.raidButton:SetPoint("TOPRIGHT", -14, -70)
	f.raid = text(v, "GameFontHighlightSmall", W - 28 - 82)
	f.raid:SetPoint("TOPLEFT", f.top, "TOPLEFT")

	-- The loot window's items.
	f.itemsHeader = header(v, L.LOOT_HEADER, f.raid, -14)
	f.itemsEmpty = text(v, "GameFontHighlightSmall", W - 28, "dim")
	f.itemsEmpty:SetPoint("TOPLEFT", f.itemsHeader, "BOTTOMLEFT", 0, -8)
	f.items = {}
	local prev = f.itemsHeader
	for i = 1, ITEM_ROWS do
		local row = CreateFrame("Frame", nil, v)
		row:SetSize(W - 28, 24)
		row:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, i == 1 and -6 or 0)
		row.icon = row:CreateTexture(nil, "ARTWORK")
		row.icon:SetSize(20, 20)
		row.icon:SetPoint("LEFT")
		row.link = CreateFrame("Button", nil, row)
		row.link:SetSize(190, 20)
		row.link:SetPoint("LEFT", row.icon, "RIGHT", 4, 0)
		row.link.text = text(row.link, "GameFontHighlightSmall", 190)
		row.link.text:SetPoint("LEFT")
		row.link.text:SetWordWrap(false)
		linkTooltip(row.link)
		row.info = text(row, "GameFontHighlightSmall", 150)
		row.info:SetPoint("LEFT", row.link, "RIGHT", 4, 0)
		row.info:SetWordWrap(false)
		row.roll = button(row, L.ROLL, 56, function(self) Loot.Start(self:GetParent().item) end, "primary")
		row.roll:SetPoint("RIGHT")
		f.items[i] = row
		prev = row
	end

	-- The rolls under way.
	f.rollHeader = header(v, L.ROLL, prev, -12)
	f.rollItem = CreateFrame("Button", nil, v)
	f.rollItem:SetSize(W - 120, 16)
	f.rollItem:SetPoint("LEFT", f.rollHeader, "RIGHT", 8, 0)
	f.rollItem.text = text(f.rollItem, "GameFontHighlight", W - 120)
	f.rollItem.text:SetPoint("LEFT")
	f.rollItem.text:SetWordWrap(false)
	linkTooltip(f.rollItem)
	f.rolls = {}
	prev = f.rollHeader
	for i = 1, ROLL_ROWS do
		local fs = text(v, "GameFontHighlightSmall", W - 28)
		fs:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, i == 1 and -8 or -2)
		f.rolls[i] = fs
		prev = fs
	end
	f.result = text(v, "GameFontNormal", W - 28, "gold")
	f.result:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, -6)
	f.stop = button(v, L.STOP, 64, Loot.Stop)
	f.stop:SetPoint("TOPLEFT", f.result, "BOTTOMLEFT", 0, -6)
	f.reroll = button(v, L.REROLL, 100, Loot.Reroll)
	f.reroll:SetPoint("LEFT", f.stop, "RIGHT", 4, 0)
	f.award = button(v, L.AWARD, 170, function()
		local r = Loot.result
		if r and r.winners and #r.winners == 1 then Loot.Award(r.item, r.winners[1], r.kind, r.roll) end
	end, "primary")
	f.award:SetPoint("LEFT", f.reroll, "RIGHT", 4, 0)
	f.cancel = button(v, L.CANCEL, 70, Loot.Cancel)
	f.cancel:SetPoint("LEFT", f.award, "RIGHT", 4, 0)

	-- The loot given out.
	f.awardsHeader = header(v, string.format(L.AWARDED, "", 0), f.stop, -14)
	f.awards = {}
	prev = f.awardsHeader
	for i = 1, AWARD_ROWS do
		local row = CreateFrame("Frame", nil, v)
		row:SetSize(W - 28, 18)
		row:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, i == 1 and -6 or 0)
		row.text = text(row, "GameFontHighlightSmall", W - 60)
		row.text:SetPoint("LEFT")
		row.text:SetWordWrap(false)
		row.undo = Style.Button(row, "×", 22, function(self)
			if IsShiftKeyDown() and self.uid then Loot.Undo(self.uid) end
		end, nil, 16)
		row.undo:SetPoint("RIGHT")
		Style.Tooltip(row.undo, function(_, tt)
			tt:AddLine(L.UNDO_TT)
			tt:AddLine(L.UNDO_TT_SITE, 0.7, 0.7, 0.7)
		end)
		f.awards[i] = row
		prev = row
	end
	f.hint = text(v, "GameFontHighlightSmall", W - 28, "dim")
	f.hint:SetPoint("BOTTOMLEFT", 14, 12)
	f.hint:SetText(L.LOOT_HINT)
end

local function itemLabel(raid, item, present)
	local plan = Core.Plan(raid, item.id, present)
	if plan.mode == "hr" then return Style.Color("warn", "HR") .. " " .. plan.note end
	local s
	if plan.winner then
		s = Style.Color("info", "SR") .. " " .. plan.winner
	elseif plan.eligible then
		s = Style.Color("info", "SR") .. " " .. Core.List(plan.eligible, 3)
	else
		s = "MS / OS"
	end
	if #plan.absent > 0 then s = s .. string.format(L.ABSENT, Core.List(plan.absent, 2)) end
	return s
end

-- RaidText is the site raid's line, shared by the Loot and Raid tabs.
function UI.RaidText(sync, raid)
	if not sync then return L.NO_SITE_DATA_UI end
	local age = sync.generated and string.format(L.SITE_DATA_AT, Loot.Date(sync.generated)) or L.SITE_DATA
	if not raid then return string.format(L.NO_RAID_CHOSEN, age) end
	local ml = Loot.IsMasterLooter() and L.YOU_ML or ""
	return string.format("%s · %s · SR %d · %s%s%s\n%s", Style.Color("gold", raid.title or "?"), Loot.Date(raid.starts or 0),
		raid.sr or 0, L.RAID_STATUS[raid.status] or raid.status or "?", Loot.DB().ActiveRaid and L.CHOSEN or "", ml,
		Style.Color("dim", age))
end

local function refreshLoot()
	local sync, raid, present = Loot.Sync(), Loot.Raid(), Loot.Present()
	f.raid:SetText(UI.RaidText(sync, raid))
	f.raidButton:SetShown(sync ~= nil and #sync.raids > 0)

	local items = Loot.items or {}
	f.itemsEmpty:SetText(#items == 0 and L.ITEMS_EMPTY or "")
	local busy = Loot.session and not Loot.session.closed
	for i, row in ipairs(f.items) do
		local it = items[i]
		row.item = it
		if it then
			row.icon:SetTexture((C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(it.id)) or (GetItemIcon and GetItemIcon(it.id)) or 134400)
			row.link.link = it.link
			row.link.text:SetText(it.link)
			row.info:SetText(itemLabel(raid, it, present))
			row.roll:SetEnabled(not busy)
			row:Show()
		else
			row:Hide()
		end
	end

	local s, r = Loot.session, Loot.result
	local item = (s and s.item) or (r and r.item)
	f.rollItem.link = item and item.link
	if s and not s.closed then
		f.rollItem.text:SetText(item.link .. string.format(L.ROLL_STATE, s.mode == "sr" and L.MODE_SR or s.mode == "reroll" and L.MODE_REROLL
			or "MS / OS", math.max(0, (s.ends or 0) - (Loot.Safe(time) or 0))))
	else
		f.rollItem.text:SetText(item and item.link or L.NONE)
	end
	local lines = {}
	if s then
		for _, roll in ipairs(s:Sorted()) do
			lines[#lines + 1] = string.format("%s — %d %s%s", roll.name, roll.roll, Core.KIND_NAMES[roll.kind],
				roll.kind == "ms" and (" (+" .. roll.plus .. ")") or "")
		end
		for k = #s.ignored, math.max(1, #s.ignored - 1), -1 do
			local x = s.ignored[k]
			lines[#lines + 1] = Style.Color("dim", string.format("%s — %d: %s", x.name, x.roll or 0, L.IGNORED[x.why] or x.why))
		end
	end
	for i, fs in ipairs(f.rolls) do
		local line = lines[i]
		if i == 1 and line and r and not r.tie and r.winners and #r.winners == 1 then line = Style.Color("good", line) end
		fs:SetText(line or "")
	end
	if r then
		if #(r.winners or {}) == 0 then
			f.result:SetText(L.NOBODY_ROLLED)
		elseif r.tie then
			f.result:SetText(string.format(L.TIE, Core.KIND_NAMES[r.kind], r.roll, Core.List(r.winners)))
		else
			f.result:SetText(string.format(L.WINS, r.winners[1], Core.KIND_NAMES[r.kind], (r.roll or 0) > 0 and (" " .. r.roll) or ""))
		end
	else
		f.result:SetText(busy and L.ROLLING or "")
	end
	f.stop:SetEnabled(busy and true or false)
	f.reroll:SetEnabled(r and r.tie and true or false)
	local one = r and not r.tie and r.winners and #r.winners == 1
	f.award:SetEnabled(one and true or false)
	f.award:SetText(one and string.format(L.AWARD_TO, r.winners[1], Core.KIND_NAMES[r.kind]) or L.AWARD)
	f.cancel:SetEnabled((s or r) and true or false)

	local awards = Loot.Awards()
	f.awardsHeader:SetText(string.format(L.AWARDED, raid and L.AWARDED_IN_RAID or "", #awards))
	local plus, rows = {}, {}
	for _, a in ipairs(awards) do
		local key = Core.Fold(a.name)
		if a.kind == "ms" then plus[key] = (plus[key] or 0) + 1 end
		rows[#rows + 1] = { a = a, plus = a.kind == "ms" and plus[key] or nil }
	end
	for i, row in ipairs(f.awards) do
		local x = rows[#rows - AWARD_ROWS + i] -- the latest at the bottom
		if #rows < AWARD_ROWS then x = rows[i] end
		if x then
			local a = x.a
			local name = (a.itemName and a.itemName ~= "" and a.itemName) or Core.ItemName(raid, a.item) or string.format(L.ITEM, a.item)
			row.text:SetText(string.format("%s  %s → %s  %s%s%s", Loot.Date(a.at or 0):sub(-5), name, a.name, Core.KIND_NAMES[a.kind] or a.kind,
				x.plus and (" +" .. x.plus) or "", a.site and L.SITE_TAG or ""))
			row.undo.uid = a.uid
			row:Show()
		else
			row:Hide()
		end
	end
end

-- RefreshLog names the window's logging button after what a click on it does.
function UI.RefreshLog()
	if not f then return end
	local on = addon.Logging and addon.Logging.IsLogging()
	f.logButton:SetText(on and L.LOG_STOP or L.LOG_START)
end
if addon.Logging then addon.Logging.OnChange(UI.RefreshLog) end

function UI.Refresh()
	if not f or not f:IsShown() then return end
	UI.RefreshLog()
	if f.view == "loot" then
		refreshLoot()
	else
		local view = views()[f.view]
		if view then view.Refresh() end
	end
end

-- SetView switches the window to a tab: "loot", "raid", "guild" or "options".
function UI.SetView(view)
	if not f then create() end
	if view ~= "loot" and not views()[view] then view = "loot" end
	f.view = view
	f.lootView:SetShown(view == "loot")
	for name, mod in pairs(views()) do mod.Attach(f, name == view) end
	for name, tab in pairs(f.tabs) do
		tab:SetActive(name == view)
		tab:SetShown(name == "loot" or views()[name] ~= nil)
	end
	f.title:SetText(TITLES[view])
	UI.Refresh()
end

-- Show opens the window in a view: the one shown last (Loot at first) unless view names one.
function UI.Show(view)
	if not f then create() end
	UI.SetView(view or f.view or "loot")
	f:Show()
	UI.Refresh()
end

function UI.Toggle()
	if f and f:IsShown() then f:Hide() else UI.Show() end
end

-- Frame is the window, made if needed (the other views build into it).
function UI.Frame()
	if not f then create() end
	return f
end
