-- The rolls, for everyone in the raid (RollGame.lua): the item rolled for on a gold-edged card, whether it is the
-- player's reserve, how long is left, one big button to roll and one to pass, who rolled what, and how it ended; under
-- it what else the boss dropped and how each item goes. The window opens when the master looter's addon tells of
-- something for the player, unless switched off in the settings, and goes by itself a while after the last rolls ended,
-- unless the mouse is on it. /cr rolls shows or hides it; it stays where it is dragged (settings.windows.rolls).
local _, addon = ...
local Core, R, L, Style, Items = addon.LootCore, addon.Roll, addon.L, addon.Style, addon.Items
local UI = {}
addon.RollUI = UI

local W, H, PAD, FOOT = 380, 560, 12, 30
local CW = W - 2 * PAD - 8 -- the list less the scroll bar's place
local IN = CW - 24
local BUTTON_H, ROW_H = 50, 46
local LINGER = 25 -- seconds the window stays after the last rolls ended
-- The buttons of the rolls in order, and how wide each is against the others.
local CHOICES = { "ms", "sr", "reroll", "os", "pass" }
local LOOK = { ms = "gold", sr = "gold", reroll = "gold", os = "line", pass = "plain" }
local SHARE = { ms = 3, sr = 2, reroll = 2, os = 3, pass = 2 }
local f

local function windows() return addon.Options.Get().windows end

local function now()
	return addon.Loot.Safe(time) or 0
end

local function myKey()
	return Core.Fold(addon.Loot.Safe(UnitName, "player") or "")
end

local function classOf(name)
	local e = addon.Signup.RosterEntry(name)
	return e and e.class or addon.Signup.GuestClass(name)
end

-- others are the names but the player's; nil when the player is not among them.
local function others(names)
	local me, out, here = myKey(), {}, false
	for _, n in ipairs(names or {}) do
		if Core.Fold(n) == me then here = true else out[#out + 1] = n end
	end
	return here and out or nil
end

local function eligible(r)
	return r.session.eligible and Core.SortedNames(r.session.eligible) or {}
end

-- What the window says --------------------------------------------------------------------------------------------------

-- whose is the line under the item: whose rolls these are; its colour.
local function whose(r)
	if r.mode == "hr" then return L.LOOT_HARD, "warn" end
	if r.mode == "open" then return L.ROLL_ALL, "muted" end
	local list = eligible(r)
	local rest = others(list)
	if r.mode == "sr" then
		if not rest then return #list > 0 and string.format(L.LOOT_RESERVE, Core.List(list, 4)) or L.ROLL_SR_ONLY, "sr" end
		return L.RW_YOUR_SR .. (#rest > 0 and string.format(L.RW_ALSO, Core.List(rest, 3)) or ""), "pale"
	end
	return string.format(L.RW_REROLL, Core.List(list, 4)), "pale"
end

-- outcome is how the rolls ended, as the master looter's addon told it: a sentence and its colour.
local function outcome(r)
	local o = r.outcome
	if r.given then
		return string.format(L.RW_GIVEN, r.given.name, L.AWARD_KINDS[r.given.kind] or ""), "mint"
	end
	if not o or o.outcome == "hr" then return nil end
	if o.outcome == "win" then
		local winner = o.winners[1] or "?"
		if Core.Fold(winner) == myKey() then return L.RW_YOU_WON, "mint" end
		return string.format(L.RW_WINNER, winner), "text"
	end
	if o.outcome == "tie" then return string.format(L.ROLL_TIED, Core.List(o.winners, 5), o.value or 0), "warn" end
	if o.outcome == "none" then return L.NOBODY_ROLLED, "muted" end
	if o.outcome == "cancel" then return L.RW_CANCELLED, "muted" end
	return L.RW_LOST, "muted"
end

-- how is the line of an item of the drop: how it goes, or how it went.
local function how(e)
	local s = e.state
	if s == "roll" then return L.RW_ROLLING, "pale" end
	if s == "given" then return string.format(L.RW_GIVEN, e.winner or "?", L.AWARD_KINDS[e.kind] or ""), "mint" end
	if s == "win" then return string.format(L.RW_WINNER, (e.winners or {})[1] or "?"), "text" end
	if s == "tie" then return L.RW_TIE, "warn" end
	if s == "none" then return L.NOBODY_ROLLED, "dim" end
	if s == "cancel" then return L.RW_CANCELLED, "dim" end
	if e.mode == "hr" then return L.LOOT_HARD, "warn" end
	if e.mode == "sr" then
		local rest = others(e.names)
		if rest then return L.RW_YOUR_SR .. (#rest > 0 and string.format(L.RW_ALSO, Core.List(rest, 3)) or ""), "pale" end
		return string.format(L.LOOT_RESERVE, Core.List(e.names or {}, 3)), "sr"
	end
	return L.ROLL_ALL, "dim"
end

-- mineLine is the player's part once they answered: a sentence and its colour; nil while they have not.
local function mineLine(r)
	local mine = R.Mine()
	if mine.choice == "pass" then return L.RW_PASSED, "soft" end
	if mine.roll then
		local top = r.session:Sorted()[1]
		local first = top and Core.Fold(top.name) == myKey()
		local s = string.format(L.RW_MY_ROLL, mine.roll)
		if r.session.closed then return s, "soft" end
		return s .. (first and L.RW_AHEAD or string.format(L.RW_BEHIND, top.name)), first and "mint" or "soft"
	end
	if mine.choice then return L.RW_ROLLED_WAIT, "soft" end
	if not r.session.closed and not mine.eligible then return L.RW_NOT_YOURS, "dim" end
end

-- Building ---------------------------------------------------------------------------------------------------------------

local function itemRow(parent, w, h, size)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(w, h)
	b.icon = Style.ItemIcon(b, size)
	b.icon:SetPoint("LEFT")
	b.name = Style.Text(b, size > 40 and 16 or 14, "epic", "bold", w - size - 11)
	b.name:SetPoint("LEFT", size + 11, 9)
	b.line = Style.Text(b, size > 40 and 13 or 12, "dim", nil, w - size - 11)
	b.line:SetPoint("LEFT", size + 11, -9)
	Style.ItemHover(b, function() return b.item end)
	b:SetScript("OnClick", function(self) self:ModifiedClick() end)
	function b:Set(item, line, color)
		self.item = item
		local name, quality = Items.Of(nil, item.id)
		self.icon:Set(item.id)
		self.name:SetText(item.name or name)
		self.name:SetColor(Style.QualityColor(quality))
		self.line:SetText(line)
		self.line:SetColor(color)
	end
	return b
end

local function create()
	f = CreateFrame("Frame", "CRRollWindow", UIParent)
	f:SetSize(W, H)
	Style.Window(f, L.RW_TITLE, { moved = function(frame) windows().rolls = Style.Position(frame) end })
	Style.Place(f, windows().rolls, { "TOPRIGHT", -260, -160 })
	f:Hide()
	f:SetScript("OnShow", function() UI.Refresh() end)
	local acc = 0
	f:SetScript("OnUpdate", function(_, dt)
		acc = acc + dt
		if acc < 0.25 then return end
		acc = 0
		UI.Tick()
	end)
	f.scroll = Style.Scroll(f, W - 2 * PAD, H - Style.BAR - PAD - FOOT)
	f.scroll:SetPoint("TOPLEFT", PAD, -(Style.BAR + PAD))
	local box = f.scroll.child
	f.empty = Style.Text(box, 14, "muted", nil, CW - 20, true)
	f.empty:SetJustifyH("CENTER")
	f.empty:SetPoint("TOP", 0, -40)
	f.empty:SetText(L.RW_EMPTY)
	f.by = Style.Text(f, 12, "dim", nil, W - 2 * PAD)
	f.by:SetJustifyH("CENTER")
	f.by:SetPoint("BOTTOM", 0, 11)

	local c = Style.Card(box, CW, 100, 1)
	c:SetPoint("TOPLEFT")
	c.panel:SetColors("card", 1, "gold", 0.6)
	f.card = c
	c.item = itemRow(c, IN, 48, 48)
	c.item:SetPoint("TOPLEFT", 12, -12)
	c.track = Style.Fill(c, "white", 0.12, "ARTWORK", 0, false)
	c.track:SetSize(IN - 48, 6)
	c.track:SetPoint("TOPLEFT", 12, -74)
	c.time = Style.Fill(c, "gold", 1, "ARTWORK", 1, false)
	c.time:SetHeight(6)
	c.time:SetPoint("LEFT", c.track, "LEFT")
	c.left = Style.Text(c, 13, "text", "bold")
	c.left:SetPoint("RIGHT", c, "TOPRIGHT", -12, -77)
	c.buttons = {}
	for _, choice in ipairs(CHOICES) do
		local b = Style.Button(c, L.RW_BUTTONS[choice], 96, BUTTON_H, function() R.Choose(choice) end, LOOK[choice],
			LOOK[choice] == "gold" and "roll" or nil)
		b.choice = choice
		c.buttons[choice] = b
	end
	-- What the player answered, in the buttons' place, so nothing moves.
	c.mine = CreateFrame("Frame", nil, c)
	c.mine:SetSize(IN, BUTTON_H)
	c.mine.panel = Style.Panel(c.mine, c.mine, "white", 0.07, nil, 0, 10)
	c.mine.text = Style.Text(c.mine, 14, "text", "bold", IN - 28)
	c.mine.text:SetPoint("LEFT", 14, 0)
	c.mine.back = Style.Button(c.mine, L.RW_BACK, nil, 34, function() R.Back() end, "plain")
	c.mine.back:SetPoint("RIGHT", -8, 0)
	c.rolls = Style.Pool(function()
		local r = Style.Person(c, IN, 26, 40)
		r.value = Style.Text(r, 14, "text", "bold")
		r.value:SetPoint("RIGHT", 0, 0)
		return r
	end)
	c.none = Style.Text(c, 13, "dim")
	c.none:SetText(L.POPUP_NO_ROLLS)
	c.result = Style.Text(c, 14, "text", "bold", IN, true)

	f.next = Style.Text(box, 13, "muted", "bold")
	f.rows = Style.Pool(function()
		local r = itemRow(box, CW, ROW_H, 32)
		r.rule = Style.Rule(r)
		r.rule:SetPoint("TOPLEFT")
		r.rule:SetPoint("TOPRIGHT")
		return r
	end)
end

-- fillCard writes the rolls r into the card and gives its height.
local function fillCard(r)
	local c = f.card
	c.item:Set(r.item, whose(r))
	local open = not r.session.closed and r.mode ~= "hr"
	c.track:SetShown(open)
	c.time:SetShown(open)
	c.left:SetShown(open)
	local y = 70
	if open then
		local left = math.max(0, (r.ends or 0) - now())
		c.time:SetWidth(math.max(1, (IN - 48) * math.min(1, left / math.max(1, r.seconds or 1))))
		c.left:SetText(string.format(L.SECONDS, left))
		y = 92
	end
	local opts, total, n = R.Options(), 0, 0
	for _, choice in ipairs(CHOICES) do
		if opts[choice] then total, n = total + SHARE[choice], n + 1 end
	end
	local x, room = 12, IN - 7 * math.max(0, n - 1)
	for _, choice in ipairs(CHOICES) do
		local b = c.buttons[choice]
		b:SetShown(opts[choice] ~= nil)
		if opts[choice] then
			local w = math.floor(room * SHARE[choice] / total)
			b:SetWidth(w)
			b:Layout()
			b:ClearAllPoints()
			b:SetPoint("TOPLEFT", x, -y)
			x = x + w + 7
		end
	end
	local text, color
	if n == 0 then text, color = mineLine(r) end
	c.mine:SetShown(text ~= nil)
	if text then
		c.mine:ClearAllPoints()
		c.mine:SetPoint("TOPLEFT", 12, -y)
		c.mine.text:SetText(text)
		c.mine.text:SetColor(color)
		c.mine.panel:SetColors(color == "mint" and "good" or "white", color == "mint" and 0.14 or 0.07, "white", 0)
		c.mine.back:SetShown(open and r.choice == "pass")
	end
	if n > 0 or text then y = y + BUTTON_H + 10 end

	-- Who rolled, best first.
	local list = r.session:Sorted()
	for i, roll in ipairs(list) do
		local row = c.rolls:Get(i)
		local note = r.mode == "open" and L.AWARD_KINDS[roll.kind] or ""
		if roll.kind == "ms" and not r.session.free and (roll.plus or 0) > 0 then
			note = note .. string.format(L.PLUS, roll.plus)
		end
		row:Set({ name = roll.name, class = classOf(roll.name), note = note })
		row.value:SetText(tostring(roll.roll))
		row.value:SetColor(i == 1 and "gold" or "text")
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", 12, -y)
		y = y + 27
	end
	c.rolls:Rest(#list)
	c.none:SetShown(#list == 0 and open)
	if #list == 0 and open then
		c.none:ClearAllPoints()
		c.none:SetPoint("TOPLEFT", 12, -(y + 4))
		y = y + 27
	end
	local res, tone = outcome(r)
	c.result:SetShown(res ~= nil)
	if res then
		c.result:SetText(res)
		c.result:SetColor(tone)
		c.result:ClearAllPoints()
		c.result:SetPoint("TOPLEFT", 12, -(y + 4))
		y = y + 8 + math.max(16, math.ceil(c.result:GetStringHeight() or 16))
	end
	c:SetHeight(y + 8)
	return y + 8
end

function UI.Refresh()
	if not f or not f:IsShown() then return end
	R.Expire()
	local list, r = R.list, R.roll
	local items = list and list.items or {}
	f.empty:SetShown(#items == 0 and not r)
	f.by:SetText((list or r) and string.format(L.RW_BY, (r or list).by or "?") or "")
	local y = 0
	f.card:SetShown(r ~= nil)
	if r then y = fillCard(r) + 10 end
	-- What else the boss dropped: the item on the card is not told twice (another of the same still to come is).
	local shown = 0
	f.next:ClearAllPoints()
	f.next:SetPoint("TOPLEFT", 2, -(y + 4))
	for _, e in ipairs(items) do
		if not (r and e.state and e.id == r.item.id) then
			shown = shown + 1
			local row = f.rows:Get(shown)
			row:Set(e.item, how(e))
			row:ClearAllPoints()
			row:SetPoint("TOPLEFT", 0, -(y + 26 + (shown - 1) * ROW_H))
		end
	end
	f.rows:Rest(shown)
	f.next:SetShown(shown > 0)
	f.next:SetText(r and L.RW_NEXT or L.RW_LOOT)
	f.scroll:SetContent(y + (shown > 0 and 26 + shown * ROW_H or 0))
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
