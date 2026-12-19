-- The master looter's loot window. It opens by itself when the master looter opens a boss's loot in a guild raid
-- (LootGame.lua, Loot.AutoOpens), and with every roll. Each item worth a roll has a card: its icon and link, its
-- reserves (SR, HR) under the name and three buttons: Roll (the guild's rolls), Random (the group numbered in the raid
-- chat, the master looter's /roll 1-N picks one: Loot.Random) and No roll (a list of the group: the item goes to the
-- one picked at once, and unless they reserved it LootAsk.lua asks what for). While a roll or a random runs or its result waits, it opens under its item's card (or under the
-- cards, once the item left the loot): the time left, who rolled, the result, and one big button for what comes next
-- (Stop, Award, Reroll; when nobody rolled, a list of the group to give the item to) beside Cancel. It closes with the
-- game's loot window unless a roll or a result waits. While it is open with the loot, the game's own loot window goes
-- see-through for the master looter (Settings.HideGameLoot; the eye in the title brings it back). /cr loot shows or
-- hides it; it stays where it is dragged (settings.windows.loot). The main window's Loot tab shows what the raid got.
-- The window, its rolls and awards are the guild master's and the officers' (Loot.IsOfficer, guild rank 0 or 1, as on
-- the site).
local _, addon = ...
local Core, Loot, L, Style = addon.LootCore, addon.Loot, addon.L, addon.Style
local P = {}
addon.LootPopup = P

local W, PAD, TOP = 500, 14, Style.BAR + 10
local ROLL_W, RANDOM_W, GIVE_W, GAP = 62, 74, 100, 4 -- a card's buttons
local ITEMS, ROLLS = 8, 5
local CARD_H, CARD_GAP, LINE_H = 46, 6, 15
local CW = W - 2 * PAD -- a card's width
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
P.LinkButton = linkButton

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

-- choices are whom an item can go to without a roll: the group, its reservers first (SR), then everyone else.
local function choices(item)
	if not item then return {} end
	local first, rest = {}, {}
	for _, name in pairs(Loot.Present()) do
		local sr = Loot.IsReserver(item, name)
		local list = sr and first or rest
		list[#list + 1] = { value = name, label = name, sub = sr and Core.KIND_NAMES.sr or nil }
	end
	local function byName(a, b) return a.label < b.label end
	table.sort(first, byName)
	table.sort(rest, byName)
	for _, c in ipairs(rest) do first[#first + 1] = c end
	return first
end

-- giveChoices are whom the item of the rolls can go to when nobody rolled.
local function giveChoices()
	return choices(Loot.result and Loot.result.item)
end

local function give(name)
	Loot.Give(Loot.result and Loot.result.item, name)
end

-- The game's loot window -------------------------------------------------------------------------------------------

-- While the master looter gives the loot out here, the game's own loot window only gets in the way. Hiding it would
-- close the loot (its OnHide calls CloseLoot, and GiveMasterLoot needs the loot open), so it goes see-through and lets
-- the mouse pass, it and every child, and comes back as it was when the loot closes, when this window goes, with the
-- eye in this window's title, or with the setting (Settings.HideGameLoot) off. Another addon's loot window is left be.
local veiled -- { alpha, mouse = { frame → true } } while the game's window is see-through
local lootOpen, byHand = false, false -- byHand: the player brought the game's window back for this loot

local function gameLoot()
	local lf = LootFrame
	if type(lf) == "table" and type(lf.SetAlpha) == "function" then return lf end
end

local function each(frame, fn)
	fn(frame)
	if type(frame.GetChildren) ~= "function" then return end
	for _, child in ipairs({ frame:GetChildren() }) do each(child, fn) end
end

-- veil makes the game's window see-through; again, it catches the children made since (its list of slots refills).
local function veil()
	local lf = gameLoot()
	if not lf then return end
	if not veiled then
		veiled = { alpha = lf.GetAlpha and lf:GetAlpha() or 1, mouse = {} }
		lf:SetAlpha(0)
	end
	local mouse = veiled.mouse
	each(lf, function(fr)
		if type(fr.IsMouseEnabled) == "function" and fr:IsMouseEnabled() then
			mouse[fr] = true
			fr:EnableMouse(false)
		end
	end)
end

local function unveil()
	local lf, v = gameLoot(), veiled
	veiled = nil
	if not lf or not v then return end
	lf:SetAlpha(v.alpha or 1)
	for fr in pairs(v.mouse) do fr:EnableMouse(true) end
end

local function hideGameLoot()
	return Loot.DB().Settings.HideGameLoot ~= false and Loot.IsMasterLooter()
end

-- GameLootVeiled says whether the game's loot window is see-through now.
function P.GameLootVeiled()
	return veiled ~= nil
end

-- ToggleGameLoot brings the game's loot window back, or makes it see-through again (the eye in the title).
function P.ToggleGameLoot()
	if veiled then
		byHand = true
		unveil()
	elseif lootOpen then
		byHand = false
		veil()
	end
	P.Refresh()
end

local function create()
	f = CreateFrame("Frame", "ChronicleLootPopup", UIParent)
	f:SetSize(W, 160)
	Style.Window(f, L.POPUP_TITLE, { moved = function(frame) windows().loot = Style.Position(frame) end })
	Style.Place(f, windows().loot, { "TOPLEFT", 380, -170 })
	f:Hide()
	f:SetScript("OnShow", function() P.Refresh() end)
	-- Without this window the game's loot window is the only way to the loot: it comes back.
	f:SetScript("OnHide", function() unveil() end)
	f.eye = Style.IconButton(f.bar, "loot", 24, function() P.ToggleGameLoot() end, "gold", 13)
	f.eye:SetPoint("RIGHT", f.close, "LEFT", -2, 0)
	Style.Tooltip(f.eye, function(_, tip)
		tip:SetText(veiled and L.POPUP_GAME_SHOW or L.POPUP_GAME_HIDE)
	end)
	-- What the loot holds beyond the rows (money, the items not worth a roll) is in the game's window.
	f.rest = Style.Button(f, "", CW, function() P.ToggleGameLoot() end, nil, 22, "loot")

	f.empty = text(f, "GameFontHighlightSmall", CW, "dim")
	f.empty:SetPoint("TOPLEFT", PAD, -TOP - 2)

	f.rows = {}
	for i = 1, ITEMS do
		local row = CreateFrame("Frame", nil, f)
		row:SetSize(CW, CARD_H)
		row.card = Style.Panel(row, row, Style.C.panel, Style.C.line, 8, "BACKGROUND", 1)
		row.icon = row:CreateTexture(nil, "ARTWORK")
		row.icon:SetSize(30, 30)
		row.icon:SetPoint("LEFT", 8, 0)
		row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
		Style.Round(row, row.icon, Style.C.edge, 1, 4, "BORDER", 0, -1)
		local tw = CW - 16 - 30 - 10 - (ROLL_W + RANDOM_W + GIVE_W + 2 * GAP) - 8
		row.link = linkButton(row, tw)
		row.link:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 10, 0)
		row.over = Style.OverIcon(row.icon, row.link)
		row.info = text(row, "GameFontHighlightSmall", tw)
		row.info:SetPoint("BOTTOMLEFT", row.icon, "BOTTOMRIGHT", 10, 1)
		row.info:SetWordWrap(false)
		-- No roll: the group to pick from; the item goes at once (Loot.Give).
		row.give = Style.Dropdown(row, GIVE_W, function() return choices(row.item) end, function() return nil end,
			function(name) Loot.Give(row.item, name) end, 24)
		function row.give:Refresh() self:SetText(L.NO_ROLL) end
		row.give:Refresh()
		row.give:SetPoint("RIGHT", -8, 0)
		Style.Tooltip(row.give, function(_, tt)
			tt:AddLine(L.NO_ROLL_TT_HEAD)
			tt:AddLine(L.NO_ROLL_TT, 1, 1, 1, true)
		end)
		row.random = Style.Button(row, L.RANDOM, RANDOM_W, function(self) Loot.Random(self:GetParent().item) end, nil, 24)
		row.random:SetPoint("RIGHT", row.give, "LEFT", -GAP, 0)
		Style.Tooltip(row.random, function(_, tt)
			tt:AddLine(L.RANDOM_TT_HEAD)
			tt:AddLine(L.RANDOM_TT, 1, 1, 1, true)
		end)
		row.roll = Style.Button(row, L.ROLL, ROLL_W, function(self) Loot.Start(self:GetParent().item) end, "primary", 24,
			"roll")
		row.roll:SetPoint("RIGHT", row.random, "LEFT", -GAP, 0)
		f.rows[i] = row
	end

	-- The roll under way, opened under its item's card, gold edged.
	local p = CreateFrame("Frame", nil, f)
	p:SetSize(CW, 10)
	f.panel = p
	p.ground = Style.Panel(p, p, Style.C.bg, Style.C.gold, 8, "BACKGROUND", 1, nil, 0.55)
	p.item = linkButton(p, CW - 24, "GameFontNormal")
	p.item:SetPoint("TOPLEFT", 12, -10)
	p.state = text(p, "GameFontHighlightSmall", CW - 24, "muted")
	p.state:SetPoint("TOPLEFT", p.item, "BOTTOMLEFT", 0, -3)
	-- The time left of the rolls: a gold bar that runs down.
	p.track = CreateFrame("Frame", nil, p)
	p.track:SetSize(CW - 24, 4)
	p.track:SetPoint("TOPLEFT", p.state, "BOTTOMLEFT", 0, -6)
	Style.Round(p.track, p.track, Style.C.line, 1, 2, "ARTWORK", 0)
	p.fill = CreateFrame("Frame", nil, p.track)
	p.fill:SetSize(CW - 24, 4)
	p.fill:SetPoint("LEFT", 0, 0)
	Style.Round(p.fill, p.fill, Style.C.gold, 1, 2, "ARTWORK", 1)
	p.lines = {}
	for i = 1, ROLLS do
		local fs = text(p, "GameFontHighlightSmall", CW - 24)
		fs:SetPoint("TOPLEFT", p.track, "BOTTOMLEFT", 0, -8 - (i - 1) * LINE_H)
		fs:SetWordWrap(false)
		p.lines[i] = fs
	end
	p.result = text(p, "GameFontNormal", CW - 24, "gold")
	p.next = Style.Button(p, L.STOP, CW - 24 - 110, onNext, "primary", 30)
	-- Nobody rolled: the item goes to whom the master looter picks from the group. The button keeps its label.
	p.give = Style.Dropdown(p, CW - 24 - 110, giveChoices, function() return nil end, give, 30)
	function p.give:Refresh() self:SetText(L.GIVE_TO) end
	p.give:Refresh()
	p.cancel = Style.Button(p, L.CANCEL, 104, Loot.Cancel, nil, 30, "close")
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
P.Icon = icon

-- same says whether two loot entries are the same item of the loot.
local function same(a, b)
	return a == b or (a and b and a.link ~= nil and a.link == b.link and a.slot == b.slot)
end

-- fillPanel writes the roll under way, a random or their result into the panel and gives its height, or nil when
-- nothing runs or waits.
local function fillPanel(p, s, r, rr, rolling, busy)
	local item = (s and s.item) or (r and r.item) or (rr and rr.item)
	if not item then return nil end
	p.item.link = item.link
	p.item.text:SetText(item.link)
	local left = rolling and math.max(0, (s.ends or 0) - (Loot.Safe(time) or 0)) or 0
	if rr then
		p.state:SetText(string.format(L.POPUP_RANDOM, #rr.names))
	elseif rolling then
		p.state:SetText(string.format(L.POPUP_ROLLING, s.mode == "sr" and L.MODE_SR or s.mode == "reroll" and L.MODE_REROLL
			or "MS / OS", left))
	else
		p.state:SetText(L.POPUP_DONE)
	end
	local full = math.max(1, Loot.Seconds and Loot.Seconds() or 20)
	p.fill:SetWidth(math.max(1, (CW - 24) * math.min(1, left / full)))
	p.track:SetShown(rolling and true or false)
	local lines = {}
	if s then
		for _, roll in ipairs(s:Sorted()) do
			lines[#lines + 1] = string.format("%s  %s %s%s", Style.Color("gold", roll.roll), roll.name,
				Style.Color("dim", Core.KIND_NAMES[roll.kind]),
				roll.kind == "ms" and not s.free and Style.Color("dim", " +" .. roll.plus) or "")
		end
	end
	if #lines == 0 then
		lines[1] = Style.Color("dim", rr and L.POPUP_RANDOM_WAIT or rolling and L.POPUP_NO_ROLLS or "")
	end
	-- Who passed with their addon's button (RollGame.lua): they will not roll.
	local passed = s and s:Passed() or {}
	if #passed > 0 then lines[#lines + 1] = Style.Color("dim", string.format(L.POPUP_PASSED, Core.List(passed, 6))) end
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
	local nobody = r and #(r.winners or {}) == 0
	if r then
		if r.random and r.winners and r.winners[1] then
			p.result:SetText(string.format(L.RANDOM_WINS, r.roll or 0, r.winners[1]))
		elseif #(r.winners or {}) == 0 then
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
	local function under(b)
		b:ClearAllPoints()
		b:SetPoint("TOPLEFT", p.lines[shown], "BOTTOMLEFT", 0, -10 - resultH)
	end
	under(p.next)
	if rolling then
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
	under(p.give)
	p.give:SetShown(nobody and not busy and true or false)
	p.cancel:ClearAllPoints()
	if p.next:IsShown() then
		p.cancel:SetPoint("LEFT", p.next, "RIGHT", 6, 0)
	elseif p.give:IsShown() then
		p.cancel:SetPoint("LEFT", p.give, "RIGHT", 6, 0)
	else
		under(p.cancel)
	end
	return item, 10 + 18 + 3 + 14 + 10 + shown * LINE_H + resultH + 10 + 30 + 12
end

function P.Refresh()
	if not f or not f:IsShown() then return end
	local raid, present = Loot.Raid(), Loot.Present()
	f.subtitle:SetText(raid and raid.title or "")
	local items = Loot.items or {}
	local s, r, rr = Loot.session, Loot.result, Loot.random
	local rolling = s and not s.closed
	local busy = rolling or rr ~= nil
	local p = f.panel
	local item, ph = fillPanel(p, s, r, rr, rolling, busy)
	if not item and #items == 0 and not f.manual then
		f:Hide() -- the loot is given out or gone and no roll waits
		return
	end
	f.empty:SetText(#items == 0 and L.POPUP_EMPTY or "")
	local y = #items == 0 and -TOP - 22 or -TOP
	local placed = false
	p:ClearAllPoints()
	local function panelHere()
		p:SetPoint("TOPLEFT", PAD, y + CARD_GAP - 2)
		y = y - ph - CARD_GAP + 2
		placed = true
	end
	for i, row in ipairs(f.rows) do
		local it = items[i]
		row.item = it
		row:ClearAllPoints()
		if it then
			row:SetPoint("TOPLEFT", PAD, y)
			row.icon:SetTexture(icon(it.id))
			row.link.link = it.link
			row.link.text:SetText(it.link)
			row.info:SetText(P.Label(raid, it, present))
			row.roll:SetEnabled(not busy)
			row.random:SetEnabled(not busy)
			row.give:SetEnabled(not busy)
			row:Show()
			y = y - CARD_H - CARD_GAP
			if item and not placed and same(it, item) then panelHere() end
		else
			row:Hide()
		end
	end

	f.eye:SetShown(lootOpen and gameLoot() ~= nil)
	local rest = lootOpen and veiled and math.max(0, (Loot.Safe(GetNumLootItems) or 0) - #items) or 0
	f.rest:ClearAllPoints()
	if rest > 0 then
		f.rest:SetPoint("TOPLEFT", PAD, y)
		f.rest:SetText(string.format(L.POPUP_GAME_REST, rest))
		f.rest:Show()
		y = y - 22 - CARD_GAP
	else
		f.rest:Hide()
	end

	if item and not placed then
		p:SetPoint("TOPLEFT", PAD, y)
		y = y - ph - CARD_GAP
		placed = true
	end
	if item then
		p:SetHeight(ph)
		p:Show()
	else
		p:Hide()
	end
	f:SetHeight(-y + PAD - CARD_GAP)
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

-- LootOpened follows the master looter opening the loot with this window shown: the game's loot window goes
-- see-through, now and once more on the next frame (the game fills its slots in its own handler of the event).
function P.LootOpened()
	lootOpen, byHand = true, false
	if f and f:IsShown() and hideGameLoot() then
		veil()
		if C_Timer and type(C_Timer.After) == "function" then
			C_Timer.After(0, function()
				if lootOpen and veiled then veil() end
			end)
		end
	end
	P.Refresh()
end

-- LootChanged follows a slot of the loot emptied: the game's window may have made new children to veil.
function P.LootChanged()
	if lootOpen and veiled then veil() end
end

-- LootClosed follows the game's loot window closing: the game's window is itself again, and this one goes too, unless
-- a roll or its result waits.
function P.LootClosed()
	lootOpen = false
	unveil()
	if f and f:IsShown() and not Loot.session and not Loot.result and not Loot.random then f:Hide() end
end

-- SettingChanged follows the setting: off, the game's window comes back at once.
function P.SettingChanged()
	if not hideGameLoot() then unveil() elseif lootOpen and not byHand and f and f:IsShown() then veil() end
	P.Refresh()
end

-- Frame is the window, nil before it is first shown.
function P.Frame()
	return f
end
