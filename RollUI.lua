-- The loot window of everyone in the raid (RollGame.lua). On top, the rolls for an item on a gold-edged card: how long
-- they last, big buttons for main spec, off spec and pass (or SR, or the reroll), who rolled what, best first, and how
-- it ended; under it what the boss dropped ("Next in the loot"), row by row with how each item goes (HR, SR and who
-- reserved it, MS / OS) and how it went. It
-- opens when the master looter's addon tells what dropped or opens the rolls, unless switched off in the Settings tab,
-- and goes by itself a while after the last rolls ended, unless the mouse is on it. /cr rolls shows or hides it; it
-- stays where it is dragged (settings.windows.rolls).
local _, addon = ...
local Core, R, L, Style = addon.LootCore, addon.Roll, addon.L, addon.Style
local UI = {}
addon.RollUI = UI

local W, PAD, TOP = 380, 14, Style.BAR + 10
local ITEMS, ROLLS = 8, 6
local ROW_H, LINE_H, BUTTON_H = 34, 15, 34
local LINGER = 25 -- seconds the window stays after the last rolls ended
local f

local function windows()
	return addon.Options.Get().windows
end

local function now()
	return addon.Loot.Safe(time) or 0
end

local function text(parent, font, width, color)
	return Style.Text(parent, font, width, color)
end

local function icon(id)
	return (C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(id)) or (GetItemIcon and GetItemIcon(id)) or 134400
end

-- linkButton is an item's name with its tooltip; shift-click puts its link in the chat.
local function linkButton(parent, width, font)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(width, 16)
	b.text = text(b, font or "GameFontHighlight", width)
	b.text:SetPoint("LEFT")
	b.text:SetWordWrap(false)
	b:SetScript("OnEnter", function(self)
		if not self.item then return end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		if self.item.link then
			pcall(GameTooltip.SetHyperlink, GameTooltip, self.item.link)
		else
			pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. self.item.id)
		end
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	b:SetScript("OnClick", function(self)
		local link = self.item and self.item.link
		if link and IsModifiedClick and IsModifiedClick("CHATLINK") and ChatEdit_InsertLink then ChatEdit_InsertLink(link) end
	end)
	return b
end

local function setItem(b, item)
	b.item = item
	b.text:SetText(item and (item.link or "[" .. item.name .. "]") or "")
end

local function names(list, max)
	return Core.List(list or {}, max or 3)
end

-- rowInfo is what an item's row says under its name: HR, its reservers here (the player's own reserve in gold), or
-- that anyone rolls main and off spec.
local function rowInfo(e, me)
	if e.mode == "hr" then return Style.Color("warn", "HR") end
	if e.mode == "sr" then
		for _, n in ipairs(e.names or {}) do
			if Core.Fold(n) == me then
				return Style.Color("gold", L.RW_YOUR_SR) .. (#e.names > 1 and Style.Color("dim", " · " .. names(e.names)) or "")
			end
		end
		return Style.Color("info", "SR") .. " " .. names(e.names)
	end
	return Style.Color("muted", "MS / OS")
end

-- rowState is how an item went, on the right of its row.
local function rowState(e)
	local s = e.state
	if s == "roll" then return Style.Color("gold", L.RW_ROLLING) end
	if s == "given" then
		return Style.Color("good", "→ " .. (e.winner or "?")) .. Style.Color("dim", " " .. (Core.KIND_NAMES[e.kind] or ""))
	end
	if s == "win" then return Style.Color("text", "→ " .. ((e.winners or {})[1] or "?")) end
	if s == "tie" then return Style.Color("warn", L.RW_TIE) end
	if s == "none" then return Style.Color("dim", L.RW_NONE) end
	if s == "cancel" then return Style.Color("dim", L.RW_CANCELLED_SHORT) end
	return ""
end

-- The buttons of the rolls: the choices in order, and how each looks.
local CHOICES = { "ms", "sr", "reroll", "os", "pass" }
local LOOK = { ms = "primary", sr = "primary", reroll = "primary" }
local ICON = { ms = "roll", sr = "roll", reroll = "roll", os = "roll", pass = "close" }

local function create()
	f = CreateFrame("Frame", "ChronicleRollWindow", UIParent)
	f:SetSize(W, 160)
	Style.Window(f, L.RW_TITLE, { moved = function(frame) windows().rolls = Style.Position(frame) end })
	Style.Place(f, windows().rolls, { "TOPRIGHT", -260, -200 })
	f:Hide()
	f:SetScript("OnShow", function() UI.Refresh() end)
	local acc = 0
	f:SetScript("OnUpdate", function(_, dt)
		acc = acc + dt
		if acc < 0.25 then return end
		acc = 0
		UI.Tick()
	end)

	f.empty = text(f, "GameFontHighlightSmall", W - 2 * PAD, "dim")
	f.empty:SetPoint("TOPLEFT", PAD, -TOP - 2)
	f.lootHead = Style.Head(f, "loot", L.RW_NEXT, W - 2 * PAD)

	f.rows = {}
	for i = 1, ITEMS do
		local row = CreateFrame("Frame", nil, f)
		row:SetSize(W - 2 * PAD, ROW_H - 4)
		row.icon = row:CreateTexture(nil, "ARTWORK")
		row.icon:SetSize(28, 28)
		row.icon:SetPoint("LEFT", 0, 0)
		row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
		Style.Round(row, row.icon, Style.C.edge, 1, 4, "BORDER", 0, -1)
		local tw = W - 2 * PAD - 28 - 10 - 96
		row.link = linkButton(row, tw)
		row.link:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 10, 0)
		row.over = Style.OverIcon(row.icon, row.link)
		row.info = text(row, "GameFontHighlightSmall", tw)
		row.info:SetPoint("BOTTOMLEFT", row.icon, "BOTTOMRIGHT", 10, 1)
		row.info:SetWordWrap(false)
		row.state = text(row, "GameFontHighlightSmall", 92)
		row.state:SetPoint("RIGHT", 0, 0)
		row.state:SetJustifyH("RIGHT")
		row.state:SetWordWrap(false)
		f.rows[i] = row
	end

	-- The rolls, on a card of their own.
	local c = CreateFrame("Frame", nil, f)
	c:SetSize(W - 2 * PAD, 10)
	f.card = c
	c.ground = Style.Panel(c, c, Style.C.panel, Style.C.gold, 8, "BACKGROUND", 1, nil, 0.55)
	local iw = W - 2 * PAD - 20
	c.icon = c:CreateTexture(nil, "ARTWORK")
	c.icon:SetSize(34, 34)
	c.icon:SetPoint("TOPLEFT", 10, -10)
	c.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	Style.Round(c, c.icon, Style.C.gold, 0.6, 4, "BORDER", 0, -1)
	c.item = linkButton(c, iw - 44, "GameFontNormal")
	c.item:SetPoint("TOPLEFT", c.icon, "TOPRIGHT", 10, -1)
	c.over = Style.OverIcon(c.icon, c.item)
	c.state = text(c, "GameFontHighlightSmall", iw - 44, "muted")
	c.state:SetPoint("BOTTOMLEFT", c.icon, "BOTTOMRIGHT", 10, 2)
	c.state:SetWordWrap(false)
	c.bar = CreateFrame("Frame", nil, c)
	c.bar:SetSize(iw, 4)
	c.bar:SetPoint("TOPLEFT", c.icon, "BOTTOMLEFT", 0, -8)
	c.bar.ground = Style.Fill(c.bar, Style.C.chip, 1, "BACKGROUND")
	c.bar.fill = c.bar:CreateTexture(nil, "ARTWORK")
	c.bar.fill:SetTexture("Interface\\Buttons\\WHITE8X8")
	c.bar.fill:SetVertexColor(Style.C.gold[1], Style.C.gold[2], Style.C.gold[3], 0.9)
	c.bar.fill:SetPoint("TOPLEFT")
	c.bar.fill:SetPoint("BOTTOMLEFT")
	c.bar.fill:SetWidth(iw)
	c.buttons = {}
	for _, choice in ipairs(CHOICES) do
		local b = Style.Button(c, L.RW_BUTTONS[choice], 96, function() R.Choose(choice) end, LOOK[choice], BUTTON_H, ICON[choice])
		b.choice = choice
		c.buttons[choice] = b
	end
	c.mine = text(c, "GameFontHighlight", iw, "gold")
	c.lines = {}
	for i = 1, ROLLS do
		local fs = text(c, "GameFontHighlightSmall", iw)
		fs:SetWordWrap(false)
		c.lines[i] = fs
	end
	c.result = text(c, "GameFontNormal", iw, "gold")
end

-- modeLine is the rolls' line under the item: who rolls and the seconds left, or that they are over.
local function modeLine(r, left)
	if r.mode == "hr" then return Style.Color("warn", L.RW_HR) end
	if r.session.closed then return L.POPUP_DONE end
	local who
	if r.mode == "open" then
		who = "MS / OS"
	elseif r.mode == "sr" then
		who = string.format(L.RW_SR_ONLY, names(r.session.eligible and Core.SortedNames(r.session.eligible) or {}, 4))
	else
		who = string.format(L.RW_REROLL, names(r.session.eligible and Core.SortedNames(r.session.eligible) or {}, 4))
	end
	return string.format("%s · %s", who, Style.Color("gold", string.format(L.RW_SECONDS, left)))
end

-- resultLine is how the rolls ended, as the master looter's addon told it.
local function resultLine(r)
	local o = r.outcome
	if r.given then
		return string.format(L.RW_GIVEN, r.given.name, Core.KIND_NAMES[r.given.kind] or "")
	end
	if not o then return "" end
	if o.outcome == "win" then
		local winner = o.winners[1] or "?"
		local mine = Core.Fold(winner) == Core.Fold(addon.Loot.Safe(UnitName, "player") or "")
		local s = string.format(L.WINS, winner, Core.KIND_NAMES[o.kind] or "", (o.value or 0) > 0 and (" " .. o.value) or "")
		return mine and Style.Color("good", L.RW_YOU_WON .. " ") .. s or s
	elseif o.outcome == "tie" then
		return string.format(L.TIE, Core.KIND_NAMES[o.kind] or "", o.value or 0, names(o.winners, 5))
	elseif o.outcome == "none" then
		return Style.Color("dim", L.RW_NOBODY)
	elseif o.outcome == "cancel" then
		return Style.Color("dim", L.RW_CANCELLED)
	elseif o.outcome == "hr" then
		return ""
	end
	return Style.Color("dim", L.RW_LOST)
end

function UI.Refresh()
	if not f or not f:IsShown() then return end
	R.Expire()
	local list, r = R.list, R.roll
	local me = Core.Fold(addon.Loot.Safe(UnitName, "player") or "")
	f.subtitle:SetText((list or r) and string.format(L.RW_BY, (r or list).by or "?") or "")
	local items = list and list.items or {}
	f.empty:SetText(#items == 0 and not r and L.RW_EMPTY or "")
	local y = (#items == 0 and not r) and -TOP - 22 or -TOP
	local c = f.card
	c:ClearAllPoints()
	if r then
		c:SetPoint("TOPLEFT", PAD, y)
		y = y - UI.FillCard(c, r) - 12
		c:Show()
	else
		c:Hide()
	end

	-- What the boss dropped, under the rolls.
	f.lootHead:ClearAllPoints()
	f.lootHead:SetShown(#items > 0)
	if #items > 0 then
		f.lootHead:SetPoint("TOPLEFT", PAD, y)
		y = y - 18 - 6
	end
	for i, row in ipairs(f.rows) do
		local e = items[i]
		row:ClearAllPoints()
		if e then
			row:SetPoint("TOPLEFT", PAD, y)
			row.icon:SetTexture(icon(e.id))
			setItem(row.link, e.item)
			row.info:SetText(rowInfo(e, me))
			row.state:SetText(rowState(e))
			row:Show()
			y = y - ROW_H
		else
			row:Hide()
		end
	end
	f:SetHeight(-y + PAD - 4)
end

-- FillCard writes the rolls r into the card c and gives its height.
function UI.FillCard(c, r)
	c.icon:SetTexture(icon(r.item.id))
	setItem(c.item, r.item)
	local left = math.max(0, (r.ends or 0) - now())
	c.state:SetText(modeLine(r, left))
	local iw = W - 2 * PAD - 20
	local open = not r.session.closed and r.mode ~= "hr"
	c.bar:SetShown(open)
	if open then c.bar.fill:SetWidth(math.max(1, iw * left / math.max(1, r.seconds or 1))) end
	local cy = -10 - 34 - (open and 16 or 8)

	-- The buttons the player has; else what they chose, or that the rolls are not theirs.
	local opts, shown = R.Options(), {}
	for _, choice in ipairs(CHOICES) do
		if opts[choice] then shown[#shown + 1] = c.buttons[choice] else c.buttons[choice]:Hide() end
	end
	if #shown > 0 then
		local bw = math.floor((iw - 6 * (#shown - 1)) / #shown)
		for i, b in ipairs(shown) do
			b:SetWidth(bw)
			b:ClearAllPoints()
			b:SetPoint("TOPLEFT", 10 + (i - 1) * (bw + 6), cy)
			b:Show()
		end
		c.mine:SetText("")
		cy = cy - BUTTON_H - 8
	else
		local mine = R.Mine()
		local s = ""
		if mine.choice then
			s = string.format(L.RW_MINE, L.RW_CHOICES[mine.choice] or mine.choice) .. (mine.roll and (" · " .. mine.roll) or "")
		elseif open and not mine.eligible then
			s = Style.Color("dim", L.RW_NOT_YOURS)
		end
		c.mine:SetText(s)
		c.mine:ClearAllPoints()
		c.mine:SetPoint("TOPLEFT", 10, cy)
		if s ~= "" then cy = cy - 18 end
	end

	-- Who rolled, best first.
	local lines = {}
	for _, roll in ipairs(r.session:Sorted()) do
		lines[#lines + 1] = string.format("%s  %s %s%s", Style.Color("gold", roll.roll), roll.name,
			Style.Color("dim", Core.KIND_NAMES[roll.kind]),
			roll.kind == "ms" and not r.session.free and Style.Color("dim", " +" .. roll.plus) or "")
	end
	if #lines == 0 and open then lines[1] = Style.Color("dim", L.POPUP_NO_ROLLS) end
	local n = 0
	for i, fs in ipairs(c.lines) do
		local line = lines[i]
		if i == ROLLS and #lines > ROLLS then line = Style.Color("dim", string.format(L.INV_MORE, #lines - ROLLS + 1)) end
		fs:ClearAllPoints()
		fs:SetPoint("TOPLEFT", 10, cy - (i - 1) * LINE_H)
		fs:SetText(line or "")
		if line then n = i end
	end
	cy = cy - n * LINE_H
	local res = resultLine(r)
	c.result:ClearAllPoints()
	c.result:SetPoint("TOPLEFT", 10, cy - 6)
	c.result:SetText(res)
	if res ~= "" then cy = cy - 6 - 16 end
	local ch = -cy + 10
	c:SetHeight(ch)
	return ch
end

-- Tick keeps the seconds and the bar going, and lets the window go LINGER seconds after the last rolls ended (not
-- while the mouse is on it).
function UI.Tick()
	if not f or not f:IsShown() then return end
	local r = R.roll
	if r and not r.session.closed then return UI.Refresh() end
	R.Expire()
	-- A drop list with no rolls yet waits longer: the master looter may look at the loot first.
	local last = r and r.ended or R.list and R.list.at or 0
	local wait = r and LINGER or 4 * LINGER
	if not f.manual and now() - last > wait and not (f.IsMouseOver and f:IsMouseOver()) then
		f:Hide()
	elseif r and r.ended and now() - r.ended < 2 then
		UI.Refresh()
	end
end

-- Show opens the window (made the first time); one opened by hand (manual) stays until closed.
function UI.Show(manual)
	if not f then create() end
	if not f:IsShown() then f.manual = manual and true or false end
	f:Show()
	UI.Refresh()
end

function UI.Toggle()
	if f and f:IsShown() then f:Hide() else UI.Show(true) end
end

function UI.Shown()
	return f ~= nil and f:IsShown()
end

function UI.Frame()
	return f
end
