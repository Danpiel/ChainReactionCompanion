-- The Chain Reaction window (/cr): a wide soft window (Style.lua). The title bar holds the combat log's switch; the
-- column on the left holds the tabs; the strip at the bottom says how the tab's data stands and, while something
-- waits for a reload, holds the pill that reloads (a click). The tab's view fills the body between them (f.body).
--
-- Loot, here: on the left the raid the loot is for (found automatically, or one of the site's raids picked by hand) and the
-- button that opens the master looter's loot window (LootPopup.lua); on the right what the raid got and who it went
-- to. Raid (RaidUI.lua): the site's raids, the members' signup and the officers' management. Craft (CraftUI.lua): the
-- craft orders, everyone's. Guild (GuildUI.lua): the sync with the site, its events for the calendar, the roster.
-- Settings (OptionsUI.lua). Loot and Guild are the guild master's and the officers' (UI.Tabs): a member needs no CR
-- Sidekick and sees the Raid tab's signup, the Craft tab and the Settings. The window stays where the player drags it
-- (settings.windows.main) at the size they dragged its corner to (settings.windows.mainScale).
local _, addon = ...
local Core, Loot, L, Style = addon.LootCore, addon.Loot, addon.L, addon.Style
local UI = {}
addon.LootUI = UI

local W, H, LW, RW = Style.W, Style.H, Style.LW, Style.RW
local RAID_ENTRIES = Style.Rows(6, 57)
local AWARD_ROWS, AWARD_H = Style.Rows(15, 22), 22
UI.W, UI.H = W, H
-- The tabs by rank: the guild master and officers have all five; anyone else the Raid tab, the Craft tab and the
-- Settings. A member sees the drops and the rolls in the roll window (RollUI.lua).
local OFFICER_TABS = { "loot", "raid", "craft", "guild", "options" }
local MEMBER_TABS = { "raid", "craft", "options" }
local TAB_LABELS = { loot = L.TAB_LOOT, raid = L.TAB_RAID, craft = L.TAB_CRAFT, guild = L.TAB_GUILD,
	options = L.TAB_OPTIONS }
local TAB_ICONS = { loot = "loot", raid = "raid", craft = "craft", guild = "guild", options = "options" }
local STATUS_COLOR = { open = "good", locked = "warn", done = "muted" }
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

-- RaidChoices are the raids the loot can be for: by itself (by the instance and the time, value 0), then the site's
-- raids, the latest first (at most 15).
function UI.RaidChoices()
	local out = { { value = 0, label = L.RAID_PICK_AUTO, short = L.RAID_PICK_AUTO_SHORT } }
	local raids = addon.LootCore.SortedRaids(Loot.Sync())
	for i = #raids, math.max(1, #raids - 14), -1 do
		local r = raids[i]
		out[#out + 1] = { value = r.id, raid = r, label = r.title or "?", short = r.title or "?",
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

-- Waiting is what waits for a reload, for the pill: raid changes, sign-ups taken here, the loot given out and the
-- guild's data for the site, and craft orders and answers taken here. Only with this computer's CR Sidekick
-- (Loot.OwnSync): it takes them from the SavedVariables, which the game writes at a reload or logout, and brings the
-- site's newest the same way.
function UI.Waiting()
	if not Loot.OwnSync() then return 0, 0, 0, 0 end
	local sync = addon.SyncStatus and addon.SyncStatus.Now().pending or 0
	local orders = addon.Craft and addon.Craft.Pending() or 0
	return Loot.PendingEdits(), Loot.PendingSignups(), sync, orders
end

local function windows()
	return addon.Options.Get().windows
end

-- SetStatus puts a line in the window's bottom strip (the views say there how their data stands); icon and color
-- are a Media/Icons name and a palette colour for the line's mark.
function UI.SetStatus(s, icon, color)
	if not f then return end
	f.status:SetText((icon and Style.Inline(icon, 12, color or "dim") .. " " or "") .. (s or ""))
end

-- The Loot tab ----------------------------------------------------------------------------------------------------------

local function buildLoot(v)
	-- The raid the loot is for, on the left.
	local cap = text(v, "GameFontHighlightSmall", LW - 20, "dim")
	cap:SetPoint("TOPLEFT", 10, -10)
	cap:SetText(L.LOOT_FOR)
	f.raidEntries = {}
	local prev = cap
	for i = 1, RAID_ENTRIES do
		local e = Style.Entry(v, LW - 20, function(self) if self.value then UI.PickRaid(self.value) end end)
		e:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, i == 1 and -6 or -5)
		f.raidEntries[i] = e
		prev = e
	end
	f.popupButton = Style.Button(v, L.POPUP_OPEN, LW - 20, function()
		if addon.LootPopup then addon.LootPopup.Show(true) end
	end, "primary", 26, "loot")
	f.popupButton:SetPoint("BOTTOMLEFT", v, "BOTTOMLEFT", 10, 10)

	-- What the raid got and who it went to, the latest at the bottom; the mouse wheel scrolls.
	f.lootPane = Style.Pane(v, RW, LW + 14, -12)
	f.awardsCount = text(v, "GameFontHighlightSmall", nil, "muted")
	f.awardsCount:SetPoint("TOPRIGHT", v, "TOPRIGHT", -14, -16)
	f.awardsCount:SetJustifyH("RIGHT")
	f.lootInfo = Style.Info(f.lootPane, L.LOOT_HINT, f.awardsCount)
	local card = Style.Box(v, RW, AWARD_ROWS * AWARD_H + 12)
	card:SetPoint("TOPLEFT", f.lootPane, "BOTTOMLEFT", 0, -12)
	f.awardsCard = card
	f.awardsEmpty = text(card, "GameFontHighlightSmall", RW - 24, "dim")
	f.awardsEmpty:SetPoint("TOPLEFT", 12, -12)
	f.awards = {}
	local rw = RW - 16
	for i = 1, AWARD_ROWS do
		local row = CreateFrame("Frame", nil, card)
		row:SetSize(rw, AWARD_H)
		row:SetPoint("TOPLEFT", 6, -6 - (i - 1) * AWARD_H)
		if i % 2 == 0 then Style.Fill(row, Style.C.hover, 0.18) end
		row.icon = row:CreateTexture(nil, "ARTWORK")
		row.icon:SetSize(18, 18)
		row.icon:SetPoint("LEFT", 4, 0)
		row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
		local nameW = rw - 4 - 18 - 8 - 110 - 70 - 40 - 22 - 16
		row.link = CreateFrame("Button", nil, row)
		row.link:SetSize(nameW, 18)
		row.link:SetPoint("LEFT", row.icon, "RIGHT", 8, 0)
		row.link.text = text(row.link, "GameFontHighlightSmall", nameW)
		row.link.text:SetPoint("LEFT")
		row.link.text:SetWordWrap(false)
		linkTooltip(row.link)
		row.over = Style.OverIcon(row.icon, row.link)
		row.who = text(row, "GameFontHighlightSmall", 106)
		row.who:SetPoint("LEFT", row.link, "RIGHT", 4, 0)
		row.who:SetWordWrap(false)
		row.kind = text(row, "GameFontHighlightSmall", 68)
		row.kind:SetPoint("LEFT", row.who, "RIGHT", 4, 0)
		row.kind:SetWordWrap(false)
		row.at = text(row, "GameFontHighlightSmall", 38, "dim")
		row.at:SetPoint("LEFT", row.kind, "RIGHT", 2, 0)
		row.at:SetWordWrap(false)
		row.undo = Style.IconButton(row, "undo", 18, function(self)
			if IsShiftKeyDown() and self.uid then Loot.Undo(self.uid) end
		end, "bad", 12)
		row.undo:SetPoint("RIGHT", -2, 0)
		Style.Tooltip(row.undo, function(_, tt)
			tt:AddLine(L.UNDO_TT)
			tt:AddLine(L.UNDO_TT_SITE, 0.7, 0.7, 0.7)
		end)
		f.awards[i] = row
	end
	f.awardsScroll = Style.Scroll(card, AWARD_ROWS * AWARD_H)
	f.awardsScroll:SetPoint("TOPRIGHT", card, "TOPRIGHT", -3, -6)
	f.awardsMore = text(v, "GameFontHighlightSmall", RW, "dim")
	f.awardsMore:SetPoint("TOPLEFT", card, "BOTTOMLEFT", 2, -6)
	card:EnableMouseWheel(true)
	card:SetScript("OnMouseWheel", function(_, delta)
		f.awardsOffset = (f.awardsOffset or 0) - delta * 3
		f.awardsFollow = false
		UI.Refresh()
	end)
end

-- The window -----------------------------------------------------------------------------------------------------------

local function create()
	f = CreateFrame("Frame", "CRLootFrame", UIParent)
	f:SetSize(W, H)
	Style.Window(f, L.ADDON_NAME, { moved = function(frame) windows().main = Style.Position(frame) end })
	-- The size the player dragged it to (the corner's grip scales the whole window), then where they left it.
	local scale = tonumber(windows().mainScale)
	if scale and scale >= 0.5 and scale <= 2 then f:SetScale(scale) end
	Style.Place(f, windows().main, { "CENTER", 200, 40 })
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
	f.subtitle:SetPoint("RIGHT", f.logButton, "LEFT", -8, 0)
	f.subtitle:SetJustifyH("LEFT")

	-- The tabs, down the left.
	local nav = CreateFrame("Frame", nil, f)
	nav:SetPoint("TOPLEFT", 1, -Style.BAR)
	nav:SetPoint("BOTTOMLEFT", 1, Style.FOOT)
	nav:SetWidth(Style.NAV - 1)
	Style.Fill(nav, Style.C.panel, 0.55, "BACKGROUND")
	local navRule = Style.Rule(f, true)
	navRule:SetPoint("TOPLEFT", nav, "TOPRIGHT", 0, 0)
	navRule:SetPoint("BOTTOMLEFT", nav, "BOTTOMRIGHT", 0, 0)
	f.nav = nav
	f.tabs = {}
	for _, name in ipairs(OFFICER_TABS) do
		f.tabs[name] = Style.Nav(nav, TAB_LABELS[name], Style.NAV - 15, function() UI.SetView(name) end, TAB_ICONS[name])
		f.tabs[name]:Hide()
	end

	-- The bottom strip: the view's status on the left, what waits for a reload on the right.
	local foot = CreateFrame("Frame", nil, f)
	foot:SetPoint("BOTTOMLEFT", 1, 1)
	foot:SetPoint("BOTTOMRIGHT", -1, 1)
	foot:SetHeight(Style.FOOT - 1)
	Style.Fill(foot, Style.C.panel, 1, "BACKGROUND")
	local footRule = Style.Rule(f)
	footRule:SetPoint("BOTTOMLEFT", foot, "TOPLEFT", 0, 0)
	footRule:SetPoint("BOTTOMRIGHT", foot, "TOPRIGHT", 0, 0)
	f.foot = foot
	f.status = text(foot, "GameFontHighlightSmall", nil, "muted")
	f.status:SetPoint("LEFT", 12, 0)
	f.status:SetWordWrap(false)
	f.pill = Style.Button(foot, "", 132, function() Loot.Reload() end, "primary", 22, "sync")
	f.pill:SetPoint("RIGHT", -26, 0) -- clear of the corner's grip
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
	f.synced = text(foot, "GameFontHighlightSmall", nil, "dim")
	f.synced:SetPoint("RIGHT", -28, 0)
	f.synced:SetJustifyH("RIGHT")
	f.synced:SetText(Style.Inline("check", 11, "good") .. " " .. L.FOOT_SYNCED)
	f.status:SetPoint("RIGHT", f.synced, "LEFT", -12, 0)

	-- The body every view fills: right of the tabs, between the title bar and the bottom strip.
	f.body = CreateFrame("Frame", nil, f)
	f.body:SetPoint("TOPLEFT", Style.NAV, -Style.BAR)
	f.body:SetPoint("BOTTOMRIGHT", -1, Style.FOOT)

	-- The corner's grip: the window's size, kept with its place.
	Style.Resizer(f, {
		scaled = function(frame)
			windows().mainScale = frame:GetScale()
			windows().main = Style.Position(frame)
		end,
		tooltip = function(tt)
			tt:AddLine(L.RESIZE_TT)
			tt:AddLine(L.RESIZE_TT_HINT, 0.7, 0.7, 0.7)
		end,
	})

	local v = CreateFrame("Frame", nil, f.body)
	v:SetAllPoints(f.body)
	f.lootView = v
	local rule = Style.Rule(v, true)
	rule:SetPoint("TOPLEFT", v, "TOPLEFT", LW, 0)
	rule:SetPoint("BOTTOMLEFT", v, "BOTTOMLEFT", LW, 0)
	buildLoot(v)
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

local function refreshRaids(sync, raid)
	local choices = UI.RaidChoices()
	local chosen = Loot.DB().ActiveRaid or 0
	for i, e in ipairs(f.raidEntries) do
		local c = choices[i]
		e.value = c and c.value or nil
		if c and c.value == 0 then
			-- Automatic: the raid it found now, or that none fits.
			local auto = chosen == 0
			e:Set(L.RAID_PICK_AUTO_SHORT, "", L.RAID_PICK_AUTO, auto and (raid and string.format(L.RAID_PICK_NOW,
				Style.Color("gold", raid.title or "?")) or L.RAID_PICK_NONE) or "")
			e:SetSelected(auto)
			e:Show()
		elseif c then
			local r = c.raid
			local mine = raid and raid.id == r.id
			-- The place, unless the title says it already: then how many signed up.
			local sub = r.zoneName or ""
			if sub == (r.title or "") then
				local signed = 0
				for _, su in ipairs(type(r.signups) == "table" and r.signups or {}) do
					if su.status == "yes" or su.status == "maybe" then signed = signed + 1 end
				end
				sub = type(r.signups) == "table" and string.format(L.RAIDS_SIGNED_SHORT, signed) or ""
			end
			e:Set(Loot.Date(r.starts or 0), Style.Color(STATUS_COLOR[r.status] or "muted", L.RAID_STATUS[r.status] or r.status or "?"),
				r.title or "?", mine and Style.Color("gold", L.LOOT_IS_FOR .. (Loot.IsMasterLooter() and L.YOU_ML or "")) or
				sub)
			e:SetSelected(chosen == r.id)
			e:Show()
		else
			e:Hide()
		end
	end
	if not sync then
		UI.SetStatus(L.NO_SITE_DATA_UI, "info", "warn")
	else
		UI.SetStatus(sync.generated and string.format(L.SITE_DATA_AT, Loot.Date(sync.generated)) or L.SITE_DATA, "sync")
	end
end

local function refreshLoot()
	local sync, raid = Loot.Sync(), Loot.Raid()
	refreshRaids(sync, raid)
	local pane = f.lootPane
	if raid then
		pane.title:SetText(raid.title or "?")
		pane.info:SetText(string.format("%s · SR %d", Loot.Date(raid.starts or 0), raid.sr or 0))
		pane.badge:Set(STATUS_COLOR[raid.status] or "muted", L.RAID_STATUS[raid.status] or raid.status or "?")
	else
		pane.title:SetText(L.AWARDED_NO_RAID)
		pane.info:SetText(sync and L.NO_RAID_HINT or "")
		pane.badge:Set(nil)
	end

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
	f.awardsCount:SetText(#rows > 0 and string.format(L.AWARDED_COUNT, #rows, people) or "")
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
			row.who:SetText(Style.Color("text", a.name or "?"))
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
	f.awardsScroll:Set(f.awardsOffset, AWARD_ROWS, #rows)
	if #rows > AWARD_ROWS then
		f.awardsMore:SetText(string.format(L.AWARDED_SCROLL, f.awardsOffset + 1, f.awardsOffset + math.min(AWARD_ROWS, #rows), #rows))
	else
		f.awardsMore:SetText(#rows > 0 and L.UNDO_HINT or "")
	end
end

-- RaidText is the site raid's line for the chat and the tooltips: title, start, SR, state, and how old the data is.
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

-- refreshPill shows what waits for a reload in the bottom strip, or that everything is on the site.
local function refreshPill()
	local edits, signups, sync, orders = UI.Waiting()
	local n = edits + signups + sync + orders
	f.pill:SetShown(n > 0)
	if n > 0 then f.pill:SetText(string.format(L.RELOAD_PILL, n)) end
	f.synced:SetShown(n == 0 and Loot.OwnSync() and true or false)
	f.status:SetPoint("RIGHT", n > 0 and f.pill or f.synced, "LEFT", -12, 0)
end

-- layoutTabs lays the column out for the player's tabs, which may change with the rank (the guild's data comes after
-- login).
local function layoutTabs()
	local names = UI.Tabs()
	local key = table.concat(names, ",")
	if f.tabsKey == key then return end
	f.tabsKey = key
	for _, tab in pairs(f.tabs) do tab:Hide() end
	for i, name in ipairs(names) do
		local tab = f.tabs[name]
		tab:ClearAllPoints()
		tab:SetPoint("TOPLEFT", f.nav, "TOPLEFT", 7, -10 - (i - 1) * 32)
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
	UI.SetStatus("")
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

-- Frame is the window, made if needed (the other views build into its body).
function UI.Frame()
	if not f then create() end
	return f
end
