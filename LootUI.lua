-- The Chain Reaction window (/cr): a soft window (Style.lua) with tabs on a segmented strip. Loot, here: the site's
-- raid the loot is for, and what the raid got and who it went to. The rolls themselves are in the master looter's
-- small loot window (LootPopup.lua). Raid (RaidUI.lua): the site's raids, each one's details, changes and sign-ups,
-- and the members' signup. Craft (CraftUI.lua): the craft orders, everyone's. Guild (GuildUI.lua): the sync with the
-- site, its events for the calendar, the roster. Settings (OptionsUI.lua). Loot and Guild are the guild master's and
-- the officers' (UI.Tabs): a member needs no CR Sidekick and sees the Raid tab's signup, the Craft tab and the
-- Settings. The title bar holds what waits for a reload (a click
-- reloads) and the combat log's switch. The window stays where the player drags it (settings.windows.main).
local _, addon = ...
local Core, Loot, L, Style = addon.LootCore, addon.Loot, addon.L, addon.Style
local UI = {}
addon.LootUI = UI

local W, H, CW = Style.W, Style.H, Style.CW
local AWARD_ROWS, AWARD_H = 18, 24
UI.W, UI.H = W, H
-- The tabs by rank: the guild master and officers have all five; anyone else the Raid tab, the Craft tab and the
-- Settings. A member sees the drops and the rolls in the roll window (RollUI.lua).
local OFFICER_TABS = { "loot", "raid", "craft", "guild", "options" }
local MEMBER_TABS = { "raid", "craft", "options" }
local TAB_LABELS = { loot = L.TAB_LOOT, raid = L.TAB_RAID, craft = L.TAB_CRAFT, guild = L.TAB_GUILD,
	options = L.TAB_OPTIONS }
local TAB_ICONS = { loot = "loot", raid = "raid", craft = "craft", guild = "guild", options = "options" }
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

-- RaidChoices are the raid picker's choices: by itself (by the instance and the time), then the site's raids, the
-- latest first (at most 15), each with its start.
function UI.RaidChoices()
	local out = { { value = 0, label = L.RAID_PICK_AUTO, short = L.RAID_PICK_AUTO_SHORT } }
	local raids = addon.LootCore.SortedRaids(Loot.Sync())
	for i = #raids, math.max(1, #raids - 14), -1 do
		local r = raids[i]
		out[#out + 1] = { value = r.id, label = r.title or "?", short = r.title or "?",
			sub = Loot.Date(r.starts or 0) .. " · " .. (L.RAID_STATUS[r.status] or r.status or "?") }
	end
	return out
end

-- PickRaid sets the raid the loot is for (0: by itself).
function UI.PickRaid(id)
	Loot.DB().ActiveRaid = id ~= 0 and id or nil
	UI.Refresh()
end

-- The views of the tabs other than Loot: each has Attach(f, shown) and Refresh().
local function views()
	return { raid = addon.RaidUI, craft = addon.CraftUI, guild = addon.GuildUI, options = addon.OptionsUI }
end

-- Tabs are the window's tabs for the player's rank (Loot.IsOfficer), those this build has.
function UI.Tabs()
	local out = {}
	for _, name in ipairs(Loot.IsOfficer() and OFFICER_TABS or MEMBER_TABS) do
		if name == "loot" or views()[name] then out[#out + 1] = name end
	end
	return out
end

-- Allowed says the player's rank has the view's tab.
function UI.Allowed(view)
	for _, name in ipairs(UI.Tabs()) do
		if name == view then return true end
	end
	return false
end

-- Waiting is what waits for a reload, for the title bar's pill: raid changes, sign-ups taken here, the loot given
-- out and the guild's data for the site, and craft orders and answers taken here. Only with this computer's CR
-- Sidekick (Loot.OwnSync): it takes them from the SavedVariables, which the game writes at a reload or logout, and
-- brings the site's newest the same way.
function UI.Waiting()
	if not Loot.OwnSync() then return 0, 0, 0, 0 end
	local sync = addon.SyncStatus and addon.SyncStatus.Now().pending or 0
	local orders = addon.Craft and addon.Craft.Pending() or 0
	return Loot.PendingEdits(), Loot.PendingSignups(), sync, orders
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
	f:SetScript("OnShow", function()
		UI.Refresh()
		-- Each opening asks for newer raids (at most every half minute): of an officer online, of the other officers
		-- for an officer, of a member when no officer is online.
		if addon.Signup then addon.Signup.Check() end
	end)

	-- Combat logging at hand in every tab, left of the close button: the click itself switches it (addon.Logging), so
	-- it works where the game refused the addon's own call. Red with a stop mark while the log is written.
	f.logButton = Style.IconButton(f.bar, "record", 26, function()
		if addon.Logging then addon.Logging.Toggle() end
	end, "bad", 14)
	f.logButton:SetPoint("RIGHT", f.close, "LEFT", -2, 0)
	Style.Tooltip(f.logButton, function(self, tt)
		tt:AddLine(self.logging and L.LOG_ON_TT or L.LOG_OFF_TT)
		tt:AddLine(self.logging and L.LOG_STOP or L.LOG_START, 0.7, 0.7, 0.7)
	end)

	-- What waits for a reload (UI.Waiting), with the reload a click away; hidden while nothing waits.
	f.pill = Style.Button(f.bar, "", 132, function() Loot.Reload() end, "primary", 22, "sync")
	f.pill:SetPoint("RIGHT", f.logButton, "LEFT", -6, 0)
	f.pill:Hide()
	Style.Tooltip(f.pill, function(_, tt)
		local edits, signups, sync, orders = UI.Waiting()
		tt:AddLine(L.RELOAD_TT_HEAD)
		if edits > 0 then tt:AddLine(string.format(L.RELOAD_TT_EDITS, edits), 1, 1, 1) end
		if signups > 0 then tt:AddLine(string.format(L.RELOAD_TT_SIGNUPS, signups), 1, 1, 1) end
		if orders > 0 then tt:AddLine(string.format(L.RELOAD_TT_ORDERS, orders), 1, 1, 1) end
		if sync > 0 then tt:AddLine(string.format(L.RELOAD_TT_SYNC, sync), 1, 1, 1) end
		tt:AddLine(L.RELOAD_TT_HINT, 0.7, 0.7, 0.7, true)
	end)
	f.subtitle:SetJustifyH("LEFT")

	-- The tabs: a segmented strip under the title bar, laid out for the player's rank (layoutTabs).
	local track = CreateFrame("Frame", nil, f)
	track:SetPoint("TOPLEFT", Style.MARGIN, -44)
	track:SetPoint("TOPRIGHT", -Style.MARGIN, -44)
	track:SetHeight(32)
	Style.Round(f, track, Style.C.panel, 1, 9, "BACKGROUND", -4)
	f.track = track
	f.tabs = {}
	for _, name in ipairs(OFFICER_TABS) do
		f.tabs[name] = Style.Tab(track, TAB_LABELS[name], 100, function() UI.SetView(name) end, TAB_ICONS[name])
		f.tabs[name]:Hide()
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
	f.raidButton = Style.Dropdown(f.raidHeader, 170, UI.RaidChoices, function() return Loot.DB().ActiveRaid or 0 end,
		UI.PickRaid, 20)
	f.raidButton:SetPoint("RIGHT", f.raidHeader, "RIGHT", 0, 0)
	f.popupButton = Style.Button(f.raidHeader, L.POPUP_OPEN, 116, function()
		if addon.LootPopup then addon.LootPopup.Show(true) end
	end, nil, 20, "loot")
	f.popupButton:SetPoint("RIGHT", f.raidButton, "LEFT", -6, 0)
	f.raid = text(v, "GameFontHighlightSmall", CW)
	f.raid:SetPoint("TOPLEFT", f.raidHeader, "BOTTOMLEFT", 0, -6)
	f.raid:SetSpacing(3)
	Style.Card(v, f.raidHeader, f.raid)

	-- What the raid got and who it went to, the latest at the bottom; the mouse wheel scrolls.
	f.awardsHeader = Style.Section(v, "awards", L.AWARDED_HEADER, f.raid)
	Style.Info(f.awardsHeader, L.LOOT_HINT)
	f.awardsHeader.right:SetPoint("RIGHT", -22, 0)
	f.awardsEmpty = text(v, "GameFontHighlightSmall", CW, "dim")
	f.awardsEmpty:SetPoint("TOPLEFT", f.awardsHeader, "BOTTOMLEFT", 0, -8)
	f.awards = {}
	local prev = f.awardsHeader
	for i = 1, AWARD_ROWS do
		local row = CreateFrame("Frame", nil, v)
		row:SetSize(CW, AWARD_H)
		row:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, i == 1 and -6 or 0)
		row.icon = row:CreateTexture(nil, "ARTWORK")
		row.icon:SetSize(20, 20)
		row.icon:SetPoint("LEFT", 1, 0)
		row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
		Style.Round(row, row.icon, Style.C.edge, 1, 3, "BORDER", 0, -1)
		row.link = CreateFrame("Button", nil, row)
		row.link:SetSize(164, 20)
		row.link:SetPoint("LEFT", row.icon, "RIGHT", 7, 0)
		row.link.text = text(row.link, "GameFontHighlightSmall", 164)
		row.link.text:SetPoint("LEFT")
		row.link.text:SetWordWrap(false)
		linkTooltip(row.link)
		row.who = text(row, "GameFontHighlightSmall", 112)
		row.who:SetPoint("LEFT", row.link, "RIGHT", 4, 0)
		row.who:SetWordWrap(false)
		row.kind = text(row, "GameFontHighlightSmall", 54)
		row.kind:SetPoint("LEFT", row.who, "RIGHT", 4, 0)
		row.kind:SetWordWrap(false)
		row.at = text(row, "GameFontHighlightSmall", 36, "dim")
		row.at:SetPoint("LEFT", row.kind, "RIGHT", 2, 0)
		row.at:SetWordWrap(false)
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
	f.awardsMore = text(v, "GameFontHighlightSmall", CW, "dim")
	f.awardsMore:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, -4)
	f.awardsCard = Style.Card(v, f.awardsHeader, f.awardsMore)
	f.awardsCard:EnableMouseWheel(true)
	f.awardsCard:SetScript("OnMouseWheel", function(_, delta)
		f.awardsOffset = (f.awardsOffset or 0) - delta * 3
		f.awardsFollow = false
		UI.Refresh()
	end)
end

-- The item qualities' colours, as the game's links have them.
local QUALITY = { [0] = "9d9d9d", "ffffff", "1eff00", "0070dd", "a335ee", "ff8000", "e6cc80" }

local function itemOf(raid, a)
	local name = (a.itemName and a.itemName ~= "" and a.itemName) or Core.ItemName(raid, a.item)
	local quality = raid and type(raid.items) == "table" and type(raid.items[a.item]) == "table" and raid.items[a.item].quality
	local info = { Loot.Safe((C_Item and C_Item.GetItemInfo) or GetItemInfo, a.item) }
	name = name or info[1] or string.format(L.ITEM, a.item)
	quality = quality or info[3] or 4
	local link = info[2] or ("item:" .. a.item)
	return string.format("|cff%s%s|r", QUALITY[quality] or QUALITY[4], name), link
end

local function refreshLoot()
	local sync, raid = Loot.Sync(), Loot.Raid()
	f.raid:SetText(UI.RaidText(sync, raid))
	f.raidButton:SetShown(sync ~= nil and #sync.raids > 0)
	f.raidButton:Refresh()

	local awards = Loot.Awards()
	local plus, rows, who = {}, {}, {}
	for _, a in ipairs(awards) do
		local key = Core.Fold(a.name)
		who[key] = true
		local adds = Core.AddsPlus(a, Loot.GameQuality) -- an MS win of an epic: below epic it adds no +1
		if adds then plus[key] = (plus[key] or 0) + 1 end
		rows[#rows + 1] = { a = a, plus = adds and plus[key] or nil }
	end
	local people = 0
	for _ in pairs(who) do people = people + 1 end
	f.awardsHeader:SetText(raid and L.AWARDED_HEADER or L.AWARDED_NO_RAID)
	f.awardsHeader.right:SetText(#rows > 0 and string.format(L.AWARDED_COUNT, #rows, people) or "")
	f.awardsEmpty:SetText(#rows == 0 and L.AWARDED_EMPTY or "")

	local most = math.max(0, #rows - AWARD_ROWS)
	if f.awardsFollow ~= false or (f.awardsOffset or 0) >= most then
		f.awardsOffset, f.awardsFollow = most, true
	end
	f.awardsOffset = math.max(0, math.min(f.awardsOffset or 0, most))
	for i, row in ipairs(f.awards) do
		local x = rows[f.awardsOffset + i]
		if x then
			local a = x.a
			local name, link = itemOf(raid, a)
			row.icon:SetTexture((C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(a.item))
				or (GetItemIcon and GetItemIcon(a.item)) or 134400)
			row.link.link = link
			row.link.text:SetText(name)
			row.who:SetText(Style.Color("dim", "→ ") .. Style.Color("text", a.name or "?"))
			row.kind:SetText(Style.Color(a.kind == "sr" and "info" or a.kind == "ms" and "gold" or "muted",
				Core.KIND_NAMES[a.kind] or a.kind or "?") .. (x.plus and Style.Color("dim", " +" .. x.plus) or "")
				.. (a.site and (" " .. Style.Inline("sync", 10, "dim")) or "")) -- given out on the site
			row.at:SetText(Loot.Date(a.at or 0):sub(-5))
			row.undo.uid = a.uid
			row:Show()
		else
			row:Hide()
		end
	end
	if #rows > AWARD_ROWS then
		f.awardsMore:SetText(string.format(L.AWARDED_SCROLL, f.awardsOffset + 1, f.awardsOffset + math.min(AWARD_ROWS, #rows), #rows))
	else
		f.awardsMore:SetText("")
	end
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


-- RefreshLog shows the combat log's state on the title bar's switch: red with a stop mark while the log is written.
function UI.RefreshLog()
	if not f then return end
	local on = addon.Logging and addon.Logging.IsLogging() and true or false
	if f.logButton.logging == on then return end
	f.logButton.logging = on
	f.logButton:SetIcon(on and "stop" or "record")
	f.logButton:SetTint(on and "bad" or nil)
end
if addon.Logging then addon.Logging.OnChange(UI.RefreshLog) end

-- refreshPill shows what waits for a reload; the subtitle gives way to it.
local function refreshPill()
	local edits, signups, sync, orders = UI.Waiting()
	local n = edits + signups + sync + orders
	f.pill:SetShown(n > 0)
	if n > 0 then f.pill:SetText(string.format(L.RELOAD_PILL, n)) end
	f.subtitle:SetPoint("RIGHT", n > 0 and f.pill or f.logButton, "LEFT", -8, 0)
end

-- layoutTabs lays the strip out for the player's tabs, which may change with the rank (the guild's data comes after
-- login).
local function layoutTabs()
	local names = UI.Tabs()
	local key = table.concat(names, ",")
	if f.tabsKey == key then return end
	f.tabsKey = key
	local n = #names
	local tw = math.floor((W - 2 * Style.MARGIN - 6 - (n - 1) * 3) / n)
	for _, tab in pairs(f.tabs) do tab:Hide() end
	for i, name in ipairs(names) do
		local tab = f.tabs[name]
		tab:SetWidth(tw)
		tab:ClearAllPoints()
		tab:SetPoint("LEFT", f.track, "LEFT", 3 + (i - 1) * (tw + 3), 0)
		tab:SetText(TAB_LABELS[name])
		tab:Show()
	end
end

function UI.Refresh()
	if not f or not f:IsShown() then return end
	layoutTabs()
	if not UI.Allowed(f.view) then return UI.SetView(UI.Tabs()[1]) end
	UI.RefreshLog()
	refreshPill()
	if f.view == "loot" then
		refreshLoot()
	else
		local view = views()[f.view]
		if view then view.Refresh() end
	end
end

-- SetView switches the window to a tab: "loot", "raid", "craft", "guild" or "options"; one the player's rank does not
-- have gives the first of theirs.
function UI.SetView(view)
	if not f then create() end
	if not UI.Allowed(view) then view = UI.Tabs()[1] end
	f.view = view
	f.lootView:SetShown(view == "loot")
	for name, mod in pairs(views()) do mod.Attach(f, name == view) end
	layoutTabs()
	for name, tab in pairs(f.tabs) do tab:SetActive(name == view) end
	f.subtitle:SetText(TAB_LABELS[view])
	UI.Refresh()
end

-- Show opens the window in a view: the one shown last (at first the rank's first: Loot for officers, Raid for the
-- others) unless view names one.
function UI.Show(view)
	if not f then create() end
	UI.SetView(view or f.view or UI.Tabs()[1])
	f:Show()
	UI.Refresh()
end

function UI.Toggle()
	if f and f:IsShown() then f:Hide() else UI.Show() end
end

-- IsShown says the window is open (without making it).
function UI.IsShown()
	return f ~= nil and f:IsShown() and true or false
end

-- Frame is the window, made if needed (the other views build into it).
function UI.Frame()
	if not f then create() end
	return f
end
