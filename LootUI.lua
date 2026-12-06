-- The Chain Reaction window (/crl): a soft window (Style.lua) with four tabs on a segmented strip. Loot, here: the
-- site's raid, the loot in the open loot window with its reserves, the rolls under way and the loot given out in the
-- raid, each on a card. Raid (RaidUI.lua): the raid's sign-ups and invites. Guild (GuildUI.lua): the sync with the
-- site, its events for the calendar, the roster. Settings (OptionsUI.lua). The title bar holds the button that starts
-- and stops combat logging. The window stays where the player drags it (settings.windows.main).
local _, addon = ...
local Core, Loot, L, Style = addon.LootCore, addon.Loot, addon.L, addon.Style
local UI = {}
addon.LootUI = UI

local W, H, CW = Style.W, Style.H, Style.CW
local ITEM_ROWS, ROLL_ROWS, AWARD_ROWS = 6, 6, 5
UI.W, UI.H = W, H
local TABS = { "loot", "raid", "guild", "options" }
local TAB_LABELS = { loot = L.TAB_LOOT, raid = L.TAB_RAID, guild = L.TAB_GUILD, options = L.TAB_OPTIONS }
local TAB_ICONS = { loot = "loot", raid = "raid", guild = "guild", options = "options" }
local f -- the window, made when first shown

local function text(parent, font, width, color)
	return Style.Text(parent, font, width, color)
end

local function linkTooltip(owner)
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

local function windows()
	return addon.Options.Get().windows
end

local function create()
	f = CreateFrame("Frame", "ChronicleLootFrame", UIParent)
	f:SetSize(W, H)
	Style.Window(f, "Chain Reaction", { moved = function(frame) windows().main = Style.Position(frame) end })
	Style.Place(f, windows().main, { "CENTER", 260, 40 })
	f:Hide()
	f:SetScript("OnShow", UI.Refresh)

	-- Combat logging at hand in every tab, left of the close button: the click itself switches it (addon.Logging), so
	-- it works where the game refused the addon's own call.
	f.logButton = Style.Button(f.bar, L.LOG_START, 160, function()
		if addon.Logging then addon.Logging.Toggle() end
	end, nil, 26, "record")
	f.logButton:SetPoint("RIGHT", f.close, "LEFT", -8, 0)

	-- The tabs: a segmented strip under the title bar.
	local track = CreateFrame("Frame", nil, f)
	track:SetPoint("TOPLEFT", Style.MARGIN, -44)
	track:SetPoint("TOPRIGHT", -Style.MARGIN, -44)
	track:SetHeight(32)
	Style.Round(f, track, Style.C.panel, 1, 9, "BACKGROUND", -4)
	f.tabs = {}
	local tw = math.floor((W - 2 * Style.MARGIN - 6 - 3 * 3) / 4)
	for i, name in ipairs(TABS) do
		local tab = Style.Tab(track, TAB_LABELS[name], tw, function() UI.SetView(name) end, TAB_ICONS[name])
		tab:SetPoint("LEFT", track, "LEFT", 3 + (i - 1) * (tw + 3), 0)
		f.tabs[name] = tab
	end
	-- Every view starts its first card at f.top.
	f.top = CreateFrame("Frame", nil, f)
	f.top:SetSize(CW, 1)
	f.top:SetPoint("TOPLEFT", Style.MARGIN + Style.PAD, Style.TOP)

	local v = CreateFrame("Frame", nil, f)
	v:SetAllPoints(f)
	f.lootView = v

	-- The site's raid.
	f.raidHeader = Style.Section(v, "raid", L.SITE_RAID, f.top, 1)
	f.raidButton = Style.Button(f.raidHeader, L.RAID_BUTTON, 76, UI.NextRaid, nil, 20, "chevron", true)
	f.raidButton:SetPoint("RIGHT", f.raidHeader, "RIGHT", 0, 0)
	f.raid = text(v, "GameFontHighlightSmall", CW)
	f.raid:SetPoint("TOPLEFT", f.raidHeader, "BOTTOMLEFT", 0, -6)
	f.raid:SetSpacing(3)
	Style.Card(v, f.raidHeader, f.raid)

	-- The loot window's items.
	f.itemsHeader = Style.Section(v, "loot", L.LOOT_HEADER, f.raid)
	f.itemsEmpty = text(v, "GameFontHighlightSmall", CW, "dim")
	f.itemsEmpty:SetPoint("TOPLEFT", f.itemsHeader, "BOTTOMLEFT", 0, -8)
	f.items = {}
	local prev = f.itemsHeader
	for i = 1, ITEM_ROWS do
		local row = CreateFrame("Frame", nil, v)
		row:SetSize(CW, 22)
		row:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, i == 1 and -6 or 0)
		row.icon = row:CreateTexture(nil, "ARTWORK")
		row.icon:SetSize(18, 18)
		row.icon:SetPoint("LEFT", 1, 0)
		row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
		Style.Round(row, row.icon, Style.C.edge, 1, 3, "BORDER", 0, -1)
		row.link = CreateFrame("Button", nil, row)
		row.link:SetSize(180, 20)
		row.link:SetPoint("LEFT", row.icon, "RIGHT", 8, 0)
		row.link.text = text(row.link, "GameFontHighlightSmall", 180)
		row.link.text:SetPoint("LEFT")
		row.link.text:SetWordWrap(false)
		linkTooltip(row.link)
		row.info = text(row, "GameFontHighlightSmall", 136)
		row.info:SetPoint("LEFT", row.link, "RIGHT", 6, 0)
		row.info:SetWordWrap(false)
		row.roll = Style.Button(row, L.ROLL, 66, function(self) Loot.Start(self:GetParent().item) end, "primary", 20,
			"roll")
		row.roll:SetPoint("RIGHT")
		f.items[i] = row
		prev = row
	end
	Style.Card(v, f.itemsHeader, prev)

	-- The rolls under way.
	f.rollHeader = Style.Section(v, "roll", L.ROLL, prev)
	f.rollItem = CreateFrame("Button", nil, f.rollHeader)
	f.rollItem:SetHeight(16)
	f.rollItem:SetPoint("LEFT", f.rollHeader.label, "RIGHT", 10, 0)
	f.rollItem:SetPoint("RIGHT", f.rollHeader, "RIGHT", 0, 0)
	f.rollItem.text = text(f.rollItem, "GameFontHighlight")
	f.rollItem.text:SetPoint("LEFT")
	f.rollItem.text:SetPoint("RIGHT")
	f.rollItem.text:SetWordWrap(false)
	linkTooltip(f.rollItem)
	f.rolls = {}
	prev = f.rollHeader
	for i = 1, ROLL_ROWS do
		local fs = text(v, "GameFontHighlightSmall", CW)
		fs:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, i == 1 and -8 or -2)
		f.rolls[i] = fs
		prev = fs
	end
	f.result = text(v, "GameFontNormal", CW, "gold")
	f.result:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, -8)
	f.stop = Style.Button(v, L.STOP, 66, Loot.Stop, nil, 24)
	f.stop:SetPoint("TOPLEFT", f.result, "BOTTOMLEFT", 0, -8)
	f.reroll = Style.Button(v, L.REROLL, 92, Loot.Reroll, nil, 24)
	f.reroll:SetPoint("LEFT", f.stop, "RIGHT", 4, 0)
	f.award = Style.Button(v, L.AWARD, 178, function()
		local r = Loot.result
		if r and r.winners and #r.winners == 1 then Loot.Award(r.item, r.winners[1], r.kind, r.roll) end
	end, "primary", 24)
	f.award:SetPoint("LEFT", f.reroll, "RIGHT", 4, 0)
	f.cancel = Style.Button(v, L.CANCEL, 74, Loot.Cancel, nil, 24)
	f.cancel:SetPoint("LEFT", f.award, "RIGHT", 4, 0)
	Style.Card(v, f.rollHeader, f.stop)

	-- The loot given out, the latest at the bottom.
	f.awardsHeader = Style.Section(v, "awards", string.format(L.AWARDED, "", 0), f.stop)
	Style.Info(f.awardsHeader, L.LOOT_HINT)
	f.awards = {}
	prev = f.awardsHeader
	for i = 1, AWARD_ROWS do
		local row = CreateFrame("Frame", nil, v)
		row:SetSize(CW, 18)
		row:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, i == 1 and -6 or 0)
		row.text = text(row, "GameFontHighlightSmall", CW - 28)
		row.text:SetPoint("LEFT")
		row.text:SetWordWrap(false)
		row.undo = Style.IconButton(row, "undo", 18, function(self)
			if IsShiftKeyDown() and self.uid then Loot.Undo(self.uid) end
		end, "bad", 12)
		row.undo:SetPoint("RIGHT", 2, 0)
		Style.Tooltip(row.undo, function(_, tt)
			tt:AddLine(L.UNDO_TT)
			tt:AddLine(L.UNDO_TT_SITE, 0.7, 0.7, 0.7)
		end)
		f.awards[i] = row
		prev = row
	end
	Style.Card(v, f.awardsHeader, prev)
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
		s = Style.Color("muted", "MS / OS")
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
	f.itemsHeader.right:SetText(#items > 0 and tostring(#items) or "")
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
			row.text:SetText(string.format("%s  %s → %s  %s%s%s", Style.Color("dim", Loot.Date(a.at or 0):sub(-5)), name,
				a.name, Core.KIND_NAMES[a.kind] or a.kind, x.plus and (" +" .. x.plus) or "", a.site and L.SITE_TAG or ""))
			row.undo.uid = a.uid
			row:Show()
		else
			row:Hide()
		end
	end
end

-- RefreshLog names the window's logging button after what a click on it does; while the log is written the button
-- turns red with a stop mark.
function UI.RefreshLog()
	if not f then return end
	local on = addon.Logging and addon.Logging.IsLogging()
	if f.logOn == on then return end
	f.logOn = on
	f.logButton:SetText(on and L.LOG_STOP or L.LOG_START)
	f.logButton:SetLook(on and "recording" or nil)
	f.logButton:SetIcon(on and "stop" or "record", "bad")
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
	f.subtitle:SetText(TAB_LABELS[view])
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
