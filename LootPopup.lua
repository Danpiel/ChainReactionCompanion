-- The master looter's loot window: small and plain. It opens by itself when the master looter opens a boss's loot in
-- a guild raid (LootGame.lua, Loot.AutoOpens), and with every roll. One row per item worth a roll: its icon and link,
-- its reserves (SR, HR) under the name and a Roll button. Under the items, while a roll runs or its result waits:
-- who rolled, the result, and one button for what comes next (Stop, Award, Reroll) beside Cancel. It closes with the
-- game's loot window unless a roll or a result waits. /cr loot shows or hides it; it stays where it is dragged
-- (settings.windows.loot). The main window's Loot tab shows what the raid got. The window, its rolls and awards are
-- the guild master's and the officers' (Loot.IsOfficer, guild rank 0 or 1, as on the site).
local _, addon = ...
local Core, Loot, L, Style = addon.LootCore, addon.Loot, addon.L, addon.Style
local P = {}
addon.LootPopup = P

local W, PAD = 340, 14
local ITEMS, ROLLS = 8, 5
local ROW_H, LINE_H = 36, 15
local f

local function windows()
	return addon.Options.Get().windows
end

local function text(parent, font, width, color)
	return Style.Text(parent, font, width, color)
end

local function linkButton(parent, width, font)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(width, 16)
	b.text = text(b, font or "GameFontHighlight", width)
	b.text:SetPoint("LEFT")
	b.text:SetWordWrap(false)
	b:SetScript("OnEnter", function(self)
		if not self.link then return end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		pcall(GameTooltip.SetHyperlink, GameTooltip, self.link)
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	b:SetScript("OnClick", function(self)
		if self.link and IsModifiedClick and IsModifiedClick("CHATLINK") and ChatEdit_InsertLink then
			ChatEdit_InsertLink(self.link)
		end
	end)
	return b
end

-- The button under the rolls does what comes next: stop the rolls, award the winner or reroll a tie.
local function onNext()
	local s, r = Loot.session, Loot.result
	if s and not s.closed then
		Loot.Stop()
	elseif r and r.tie then
		Loot.Reroll()
	elseif r and r.winners and #r.winners == 1 then
		Loot.Award(r.item, r.winners[1], r.kind, r.roll)
	end
end

local function create()
	f = CreateFrame("Frame", "ChronicleLootPopup", UIParent)
	f:SetSize(W, 160)
	Style.Window(f, L.POPUP_TITLE, { moved = function(frame) windows().loot = Style.Position(frame) end })
	Style.Place(f, windows().loot, { "TOPLEFT", 380, -170 })
	f:Hide()
	f:SetScript("OnShow", function() P.Refresh() end)

	f.empty = text(f, "GameFontHighlightSmall", W - 2 * PAD, "dim")
	f.empty:SetPoint("TOPLEFT", PAD, -54)

	f.rows = {}
	for i = 1, ITEMS do
		local row = CreateFrame("Frame", nil, f)
		row:SetSize(W - 2 * PAD, ROW_H - 4)
		row:SetPoint("TOPLEFT", PAD, -52 - (i - 1) * ROW_H)
		row.icon = row:CreateTexture(nil, "ARTWORK")
		row.icon:SetSize(30, 30)
		row.icon:SetPoint("LEFT", 0, 0)
		row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
		Style.Round(row, row.icon, Style.C.edge, 1, 4, "BORDER", 0, -1)
		local tw = W - 2 * PAD - 30 - 10 - 70
		row.link = linkButton(row, tw)
		row.link:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 10, 0)
		row.info = text(row, "GameFontHighlightSmall", tw)
		row.info:SetPoint("BOTTOMLEFT", row.icon, "BOTTOMRIGHT", 10, 1)
		row.info:SetWordWrap(false)
		row.roll = Style.Button(row, L.ROLL, 64, function(self) Loot.Start(self:GetParent().item) end, "primary", 24,
			"roll")
		row.roll:SetPoint("RIGHT", 0, 0)
		f.rows[i] = row
	end

	-- The roll under way, on a card of its own.
	local p = CreateFrame("Frame", nil, f)
	p:SetSize(W - 2 * PAD, 10)
	f.panel = p
	p.ground = Style.Panel(p, p, Style.C.panel, Style.C.line, 8, "BACKGROUND", 1) -- goes with the card
	p.item = linkButton(p, W - 2 * PAD - 20, "GameFontNormal")
	p.item:SetPoint("TOPLEFT", 10, -9)
	p.state = text(p, "GameFontHighlightSmall", W - 2 * PAD - 20, "muted")
	p.state:SetPoint("TOPLEFT", p.item, "BOTTOMLEFT", 0, -3)
	p.lines = {}
	for i = 1, ROLLS do
		local fs = text(p, "GameFontHighlightSmall", W - 2 * PAD - 20)
		fs:SetPoint("TOPLEFT", p.state, "BOTTOMLEFT", 0, -6 - (i - 1) * LINE_H)
		fs:SetWordWrap(false)
		p.lines[i] = fs
	end
	p.result = text(p, "GameFontNormal", W - 2 * PAD - 20, "gold")
	p.next = Style.Button(p, L.STOP, 196, onNext, "primary", 26)
	p.cancel = Style.Button(p, L.CANCEL, 96, Loot.Cancel, nil, 26, "close")
	p.cancel:SetPoint("LEFT", p.next, "RIGHT", 6, 0)
end

-- Label is what the item's row says under its name: the hard reserve, the reservers in the group (and those absent),
-- or that anyone rolls main and off spec.
function P.Label(raid, item, present)
	local plan = Core.Plan(raid, item.id, present)
	if plan.mode == "hr" then return Style.Color("warn", "HR") .. (plan.note ~= "" and " " .. plan.note or "") end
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

local function icon(id)
	return (C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(id)) or (GetItemIcon and GetItemIcon(id)) or 134400
end

function P.Refresh()
	if not f or not f:IsShown() then return end
	local raid, present = Loot.Raid(), Loot.Present()
	f.subtitle:SetText(raid and raid.title or "")
	local items = Loot.items or {}
	local s, r = Loot.session, Loot.result
	local busy = s and not s.closed
	f.empty:SetText(#items == 0 and L.POPUP_EMPTY or "")
	local y = #items == 0 and -54 - 22 or -52
	for i, row in ipairs(f.rows) do
		local it = items[i]
		row.item = it
		if it then
			row.icon:SetTexture(icon(it.id))
			row.link.link = it.link
			row.link.text:SetText(it.link)
			row.info:SetText(P.Label(raid, it, present))
			row.roll:SetEnabled(not busy)
			row:Show()
			y = y - ROW_H
		else
			row:Hide()
		end
	end

	local p = f.panel
	local item = (s and s.item) or (r and r.item)
	if not item and #items == 0 and not f.manual then
		f:Hide() -- the loot is given out or gone and no roll waits
		return
	end
	if not item then
		p:Hide()
		f:SetHeight(-y + PAD - 4)
		return
	end
	p:ClearAllPoints()
	p:SetPoint("TOPLEFT", PAD, y - 4)
	p.item.link = item.link
	p.item.text:SetText(item.link)
	if busy then
		p.state:SetText(string.format(L.POPUP_ROLLING, s.mode == "sr" and L.MODE_SR or s.mode == "reroll" and L.MODE_REROLL
			or "MS / OS", math.max(0, (s.ends or 0) - (Loot.Safe(time) or 0))))
	else
		p.state:SetText(L.POPUP_DONE)
	end
	local lines = {}
	if s then
		for _, roll in ipairs(s:Sorted()) do
			lines[#lines + 1] = string.format("%s  %s %s%s", Style.Color("gold", roll.roll), roll.name,
				Style.Color("dim", Core.KIND_NAMES[roll.kind]), roll.kind == "ms" and Style.Color("dim", " +" .. roll.plus) or "")
		end
	end
	if #lines == 0 then lines[1] = Style.Color("dim", busy and L.POPUP_NO_ROLLS or "") end
	local shown = 0
	for i, fs in ipairs(p.lines) do
		local line = lines[i]
		if i == ROLLS and #lines > ROLLS then line = Style.Color("dim", string.format(L.INV_MORE, #lines - ROLLS + 1)) end
		fs:SetText(line or "")
		if line and line ~= "" then shown = i end
	end
	shown = math.max(shown, 1)
	p.result:ClearAllPoints()
	p.result:SetPoint("TOPLEFT", p.lines[shown], "BOTTOMLEFT", 0, -8)
	local one = r and not r.tie and r.winners and #r.winners == 1
	if r then
		if #(r.winners or {}) == 0 then
			p.result:SetText(L.NOBODY_ROLLED)
		elseif r.tie then
			p.result:SetText(string.format(L.TIE, Core.KIND_NAMES[r.kind], r.roll, Core.List(r.winners)))
		else
			p.result:SetText(string.format(L.WINS, r.winners[1], Core.KIND_NAMES[r.kind], (r.roll or 0) > 0 and (" " .. r.roll) or ""))
		end
	else
		p.result:SetText("")
	end
	local resultH = (r and 18 or 0)
	p.next:ClearAllPoints()
	p.next:SetPoint("TOPLEFT", p.lines[shown], "BOTTOMLEFT", 0, -10 - resultH)
	if busy then
		p.next:SetText(L.STOP)
		p.next:SetIcon("stop")
		p.next:Show()
	elseif one then
		p.next:SetText(string.format(L.AWARD_TO, r.winners[1], Core.KIND_NAMES[r.kind]))
		p.next:SetIcon("check")
		p.next:Show()
	elseif r and r.tie then
		p.next:SetText(L.REROLL)
		p.next:SetIcon("roll")
		p.next:Show()
	else
		p.next:Hide()
	end
	p.cancel:ClearAllPoints()
	if p.next:IsShown() then
		p.cancel:SetPoint("LEFT", p.next, "RIGHT", 6, 0)
	else
		p.cancel:SetPoint("TOPLEFT", p.lines[shown], "BOTTOMLEFT", 0, -10 - resultH)
	end
	local ph = 9 + 18 + 3 + 14 + 6 + shown * LINE_H + resultH + 10 + 26 + 10
	p:SetHeight(ph)
	p:Show()
	f:SetHeight(-y + 4 + ph + PAD)
end

-- Show opens the window (made the first time). One opened by hand (manual: /cr loot, a button) stays without loot;
-- one opened by the loot or a roll goes when they are done. Only for the guild master and officers (Loot.Allowed):
-- anyone else gets a line in the chat instead.
function P.Show(manual)
	if not Loot.Allowed() then return end
	if not f then create() end
	if not f:IsShown() then f.manual = manual and true or false end
	if manual then f.manual = true end
	f:Show()
	P.Refresh()
end

function P.Hide()
	if f then f:Hide() end
end

function P.Toggle()
	if f and f:IsShown() then f:Hide() else P.Show(true) end
end

-- LootClosed follows the game's loot window closing: the window goes too, unless a roll or its result waits.
function P.LootClosed()
	if f and f:IsShown() and not Loot.session and not Loot.result then f:Hide() end
end

-- Frame is the window, nil before it is first shown.
function P.Frame()
	return f
end
