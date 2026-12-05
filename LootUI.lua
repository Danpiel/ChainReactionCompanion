-- The Chain Reaction loot window (/crl): the site's raid, the loot in the open loot window with its reserves, the
-- rolls under way and the loot given out in the raid. The button in its header switches to the guild view
-- (GuildUI.lua, /crl guild).
local _, addon = ...
local Core, Loot, L = addon.LootCore, addon.Loot, addon.L
local UI = {}
addon.LootUI = UI

local W, ITEM_ROWS, ROLL_ROWS, AWARD_ROWS = 470, 6, 8, 6
local f -- the window, made when first shown

local function text(parent, font, width)
	local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
	fs:SetJustifyH("LEFT")
	if width then fs:SetWidth(width) end
	return fs
end

local function button(parent, label, width, onClick)
	local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	b:SetSize(width, 22)
	b:SetText(label)
	b:SetScript("OnClick", onClick)
	return b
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
	local h = text(parent, "GameFontNormal")
	h:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, y or -10)
	h:SetText(label)
	return h
end

local function create()
	f = CreateFrame("Frame", "ChronicleLootFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
	f:SetSize(W, 610)
	f:SetPoint("CENTER", UIParent, "CENTER", 260, 40)
	f:SetFrameStrata("HIGH")
	f:SetClampedToScreen(true)
	f:SetMovable(true)
	f:EnableMouse(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", f.StartMoving)
	f:SetScript("OnDragStop", f.StopMovingOrSizing)
	if f.SetBackdrop then
		f:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
			tile = true, tileSize = 16, edgeSize = 16, insets = { left = 4, right = 4, top = 4, bottom = 4 } })
		f:SetBackdropColor(0.04, 0.05, 0.08, 0.94)
	end
	f:Hide()
	if UISpecialFrames then table.insert(UISpecialFrames, "ChronicleLootFrame") end
	f:SetScript("OnShow", UI.Refresh)

	local title = text(f, "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", 14, -12)
	title:SetText(L.TITLE_LOOT)
	f.title = title
	local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", -2, -2)

	-- The views: the loot one below, the guild one from GuildUI.lua; the header's button switches them.
	local v = CreateFrame("Frame", nil, f)
	v:SetAllPoints(f)
	f.lootView = v
	f.viewButton = button(f, L.VIEW_GUILD, 74, function() UI.SetView(f.view == "guild" and "loot" or "guild") end)
	f.viewButton:SetPoint("TOPRIGHT", -108, -10)

	f.raidButton = button(v, L.RAID_BUTTON, 74, function()
		-- cycles: chosen by itself → each raid of the site → by itself
		local sync, db = Loot.Sync(), Loot.DB()
		if not sync or #sync.raids == 0 then return end
		local next
		for i, r in ipairs(sync.raids) do
			if r.id == db.ActiveRaid then next = sync.raids[i + 1] end
		end
		if db.ActiveRaid == nil then next = sync.raids[1] end
		db.ActiveRaid = next and next.id or nil
		UI.Refresh()
	end)
	f.raidButton:SetPoint("TOPRIGHT", -30, -10)
	f.raid = text(v, "GameFontHighlightSmall", W - 28)
	f.raid:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)

	-- The loot window's items.
	f.itemsHeader = header(v, L.LOOT_HEADER, f.raid, -12)
	f.itemsEmpty = text(v, "GameFontDisableSmall", W - 28)
	f.itemsEmpty:SetPoint("TOPLEFT", f.itemsHeader, "BOTTOMLEFT", 0, -6)
	f.items = {}
	local prev = f.itemsHeader
	for i = 1, ITEM_ROWS do
		local row = CreateFrame("Frame", nil, v)
		row:SetSize(W - 28, 24)
		row:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, i == 1 and -4 or 0)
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
		row.roll = button(row, L.ROLL, 56, function(self) Loot.Start(self:GetParent().item) end)
		row.roll:SetPoint("RIGHT")
		f.items[i] = row
		prev = row
	end

	-- The rolls under way.
	f.rollHeader = header(v, L.ROLL, prev, -10)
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
		fs:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, i == 1 and -6 or -2)
		f.rolls[i] = fs
		prev = fs
	end
	f.result = text(v, "GameFontNormal", W - 28)
	f.result:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, -6)
	f.stop = button(v, L.STOP, 64, Loot.Stop)
	f.stop:SetPoint("TOPLEFT", f.result, "BOTTOMLEFT", 0, -6)
	f.reroll = button(v, L.REROLL, 100, Loot.Reroll)
	f.reroll:SetPoint("LEFT", f.stop, "RIGHT", 4, 0)
	f.award = button(v, L.AWARD, 170, function()
		local r = Loot.result
		if r and r.winners and #r.winners == 1 then Loot.Award(r.item, r.winners[1], r.kind, r.roll) end
	end)
	f.award:SetPoint("LEFT", f.reroll, "RIGHT", 4, 0)
	f.cancel = button(v, L.CANCEL, 70, Loot.Cancel)
	f.cancel:SetPoint("LEFT", f.award, "RIGHT", 4, 0)

	-- The loot given out.
	f.awardsHeader = header(v, string.format(L.AWARDED, "", 0), f.stop, -12)
	f.awards = {}
	prev = f.awardsHeader
	for i = 1, AWARD_ROWS do
		local row = CreateFrame("Frame", nil, v)
		row:SetSize(W - 28, 18)
		row:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, i == 1 and -4 or 0)
		row.text = text(row, "GameFontHighlightSmall", W - 60)
		row.text:SetPoint("LEFT")
		row.text:SetWordWrap(false)
		row.undo = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
		row.undo:SetSize(22, 18)
		row.undo:SetText("×")
		row.undo:SetPoint("RIGHT")
		row.undo:SetScript("OnClick", function(self)
			if IsShiftKeyDown() and self.uid then Loot.Undo(self.uid) end
		end)
		row.undo:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:AddLine(L.UNDO_TT)
			GameTooltip:AddLine(L.UNDO_TT_SITE, 0.7, 0.7, 0.7)
			GameTooltip:Show()
		end)
		row.undo:SetScript("OnLeave", function() GameTooltip:Hide() end)
		f.awards[i] = row
		prev = row
	end
	f.hint = text(v, "GameFontDisableSmall", W - 28)
	f.hint:SetPoint("BOTTOMLEFT", 14, 12)
	f.hint:SetText(L.LOOT_HINT)
end

local function itemLabel(raid, item, present)
	local plan = Core.Plan(raid, item.id, present)
	if plan.mode == "hr" then return "|cffff8040HR|r " .. plan.note end
	local s
	if plan.winner then
		s = "|cff4fc3f7SR|r " .. plan.winner
	elseif plan.eligible then
		s = "|cff4fc3f7SR|r " .. Core.List(plan.eligible, 3)
	else
		s = "MS / OS"
	end
	if #plan.absent > 0 then s = s .. string.format(L.ABSENT, Core.List(plan.absent, 2)) end
	return s
end

local function raidText(sync, raid)
	if not sync then return L.NO_SITE_DATA_UI end
	local age = sync.generated and string.format(L.SITE_DATA_AT, Loot.Date(sync.generated)) or L.SITE_DATA
	if not raid then return string.format(L.NO_RAID_CHOSEN, age) end
	local ml = Loot.IsMasterLooter() and L.YOU_ML or ""
	return string.format("|cffffd100%s|r · %s · SR %d · %s%s%s\n%s", raid.title or "?", Loot.Date(raid.starts or 0),
		raid.sr or 0, L.RAID_STATUS[raid.status] or raid.status or "?", Loot.DB().ActiveRaid and L.CHOSEN or "", ml, age)
end

function UI.Refresh()
	if not f or not f:IsShown() then return end
	if f.view == "guild" then
		if addon.GuildUI then addon.GuildUI.Refresh() end
		return
	end
	local sync, raid, present = Loot.Sync(), Loot.Raid(), Loot.Present()
	f.raid:SetText(raidText(sync, raid))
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
			lines[#lines + 1] = string.format("|cff888888%s — %d: %s|r", x.name, x.roll or 0, L.IGNORED[x.why] or x.why)
		end
	end
	for i, fs in ipairs(f.rolls) do
		local line = lines[i]
		if i == 1 and line and r and not r.tie and r.winners and #r.winners == 1 then line = "|cff44ff44" .. line .. "|r" end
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

-- SetView switches the window to the loot view ("loot") or the guild one ("guild").
function UI.SetView(view)
	if not f then create() end
	local guild = view == "guild" and addon.GuildUI ~= nil
	f.view = guild and "guild" or "loot"
	f.lootView:SetShown(not guild)
	if addon.GuildUI then addon.GuildUI.Attach(f, guild) end
	f.title:SetText(guild and L.TITLE_GUILD or L.TITLE_LOOT)
	f.viewButton:SetText(guild and L.VIEW_LOOT or L.VIEW_GUILD)
	f.viewButton:SetShown(addon.GuildUI ~= nil)
	UI.Refresh()
end

-- Show opens the window in a view: the loot one unless view is "guild".
function UI.Show(view)
	if not f then create() end
	UI.SetView(view)
	f:Show()
	UI.Refresh()
end

function UI.Toggle()
	if f and f:IsShown() then f:Hide() else UI.Show() end
end
