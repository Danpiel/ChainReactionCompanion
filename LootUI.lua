-- The Chain Reaction loot window (/crl): the site's raid, the loot in the open loot window with its reserves, the
-- rolls under way and the loot given out in the raid.
local _, addon = ...
local Core, Loot = addon.LootCore, addon.Loot
local UI = {}
addon.LootUI = UI

local W, ITEM_ROWS, ROLL_ROWS, AWARD_ROWS = 470, 6, 8, 6
local STATUS = { open = "SR открыт", locked = "SR закрыт", done = "рейд завершён" }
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
	title:SetText("Chain Reaction · лут")
	local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", -2, -2)

	f.raidButton = button(f, "Рейд ▸", 74, function()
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
	f.raid = text(f, "GameFontHighlightSmall", W - 28)
	f.raid:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)

	-- The loot window's items.
	f.itemsHeader = header(f, "Добыча", f.raid, -12)
	f.itemsEmpty = text(f, "GameFontDisableSmall", W - 28)
	f.itemsEmpty:SetPoint("TOPLEFT", f.itemsHeader, "BOTTOMLEFT", 0, -6)
	f.items = {}
	local prev = f.itemsHeader
	for i = 1, ITEM_ROWS do
		local row = CreateFrame("Frame", nil, f)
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
		row.roll = button(row, "Ролл", 56, function(self) Loot.Start(self:GetParent().item) end)
		row.roll:SetPoint("RIGHT")
		f.items[i] = row
		prev = row
	end

	-- The rolls under way.
	f.rollHeader = header(f, "Ролл", prev, -10)
	f.rollItem = CreateFrame("Button", nil, f)
	f.rollItem:SetSize(W - 120, 16)
	f.rollItem:SetPoint("LEFT", f.rollHeader, "RIGHT", 8, 0)
	f.rollItem.text = text(f.rollItem, "GameFontHighlight", W - 120)
	f.rollItem.text:SetPoint("LEFT")
	f.rollItem.text:SetWordWrap(false)
	linkTooltip(f.rollItem)
	f.rolls = {}
	prev = f.rollHeader
	for i = 1, ROLL_ROWS do
		local fs = text(f, "GameFontHighlightSmall", W - 28)
		fs:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, i == 1 and -6 or -2)
		f.rolls[i] = fs
		prev = fs
	end
	f.result = text(f, "GameFontNormal", W - 28)
	f.result:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, -6)
	f.stop = button(f, "Стоп", 64, Loot.Stop)
	f.stop:SetPoint("TOPLEFT", f.result, "BOTTOMLEFT", 0, -6)
	f.reroll = button(f, "Перебросить", 100, Loot.Reroll)
	f.reroll:SetPoint("LEFT", f.stop, "RIGHT", 4, 0)
	f.award = button(f, "Выдать", 170, function()
		local r = Loot.result
		if r and r.winners and #r.winners == 1 then Loot.Award(r.item, r.winners[1], r.kind, r.roll) end
	end)
	f.award:SetPoint("LEFT", f.reroll, "RIGHT", 4, 0)
	f.cancel = button(f, "Отмена", 70, Loot.Cancel)
	f.cancel:SetPoint("LEFT", f.award, "RIGHT", 4, 0)

	-- The loot given out.
	f.awardsHeader = header(f, "Выдано", f.stop, -12)
	f.awards = {}
	prev = f.awardsHeader
	for i = 1, AWARD_ROWS do
		local row = CreateFrame("Frame", nil, f)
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
			GameTooltip:AddLine("Shift-клик: отменить выдачу")
			GameTooltip:AddLine("Sidekick снимет её и с сайта.", 0.7, 0.7, 0.7)
			GameTooltip:Show()
		end)
		row.undo:SetScript("OnLeave", function() GameTooltip:Hide() end)
		f.awards[i] = row
		prev = row
	end
	f.hint = text(f, "GameFontDisableSmall", W - 28)
	f.hint:SetPoint("BOTTOMLEFT", 14, 12)
	f.hint:SetText("/crl help — команды. Выданное уходит на сайт после /reload или выхода (Chronicle Sidekick).")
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
	if #plan.absent > 0 then s = s .. " |cff888888(нет: " .. Core.List(plan.absent, 2) .. ")|r" end
	return s
end

local function raidText(sync, raid)
	if not sync then
		return "|cffff8040Нет данных сайта.|r Chronicle Sidekick → «Лут Chain Reaction» → подключить cr.danpiel.net, затем /reload."
	end
	local age = sync.generated and ("данные сайта от " .. Loot.Date(sync.generated)) or "данные сайта"
	if not raid then
		return "Рейд сайта не выбран: выдача запишется без рейда, сайт найдёт его по зоне и времени. " .. age
	end
	local ml = Loot.IsMasterLooter() and " · вы мастер-лутер" or ""
	return string.format("|cffffd100%s|r · %s · SR %d · %s%s%s\n%s", raid.title or "?", Loot.Date(raid.starts or 0),
		raid.sr or 0, STATUS[raid.status] or raid.status or "?", Loot.DB().ActiveRaid and " (выбран)" or "", ml, age)
end

function UI.Refresh()
	if not f or not f:IsShown() then return end
	local sync, raid, present = Loot.Sync(), Loot.Raid(), Loot.Present()
	f.raid:SetText(raidText(sync, raid))
	f.raidButton:SetShown(sync ~= nil and #sync.raids > 0)

	local items = Loot.items or {}
	f.itemsEmpty:SetText(#items == 0 and "Откройте добычу босса или /crl roll [предмет]." or "")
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
		f.rollItem.text:SetText(item.link .. string.format("  |cffaaaaaa%s · %d с|r", s.mode == "sr" and "только SR" or s.mode == "reroll" and "переброс" or "MS / OS",
			math.max(0, (s.ends or 0) - (Loot.Safe(time) or 0))))
	else
		f.rollItem.text:SetText(item and item.link or "|cff888888нет|r")
	end
	local lines = {}
	if s then
		for _, roll in ipairs(s:Sorted()) do
			lines[#lines + 1] = string.format("%s — %d %s%s", roll.name, roll.roll, Core.KIND_NAMES[roll.kind],
				roll.kind == "ms" and (" (+" .. roll.plus .. ")") or "")
		end
		local why = { eligible = "не в SR / не в перебросе", again = "второй ролл", range = "не тот ролл" }
		for k = #s.ignored, math.max(1, #s.ignored - 1), -1 do
			local x = s.ignored[k]
			lines[#lines + 1] = string.format("|cff888888%s — %d: %s|r", x.name, x.roll or 0, why[x.why] or x.why)
		end
	end
	for i, fs in ipairs(f.rolls) do
		local line = lines[i]
		if i == 1 and line and r and not r.tie and r.winners and #r.winners == 1 then line = "|cff44ff44" .. line .. "|r" end
		fs:SetText(line or "")
	end
	if r then
		if #(r.winners or {}) == 0 then
			f.result:SetText("Никто не роллил: /crl award Имя ms|os|sr")
		elseif r.tie then
			f.result:SetText(string.format("Ничья (%s %d): %s", Core.KIND_NAMES[r.kind], r.roll, Core.List(r.winners)))
		else
			f.result:SetText(string.format("Выигрывает %s — %s%s", r.winners[1], Core.KIND_NAMES[r.kind],
				(r.roll or 0) > 0 and (" " .. r.roll) or ""))
		end
	else
		f.result:SetText(busy and "Идёт ролл…" or "")
	end
	f.stop:SetEnabled(busy and true or false)
	f.reroll:SetEnabled(r and r.tie and true or false)
	local one = r and not r.tie and r.winners and #r.winners == 1
	f.award:SetEnabled(one and true or false)
	f.award:SetText(one and ("Выдать: " .. r.winners[1] .. " (" .. Core.KIND_NAMES[r.kind] .. ")") or "Выдать")
	f.cancel:SetEnabled((s or r) and true or false)

	local awards = Loot.Awards()
	f.awardsHeader:SetText(string.format("Выдано%s: %d", raid and " в рейде" or "", #awards))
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
			local name = (a.itemName and a.itemName ~= "" and a.itemName) or Core.ItemName(raid, a.item) or ("item " .. a.item)
			row.text:SetText(string.format("%s  %s → %s  %s%s%s", Loot.Date(a.at or 0):sub(-5), name, a.name, Core.KIND_NAMES[a.kind] or a.kind,
				x.plus and (" +" .. x.plus) or "", a.site and " |cff888888(сайт)|r" or ""))
			row.undo.uid = a.uid
			row:Show()
		else
			row:Hide()
		end
	end
end

function UI.Show()
	if not f then create() end
	f:Show()
	UI.Refresh()
end

function UI.Toggle()
	if f and f:IsShown() then f:Hide() else UI.Show() end
end
