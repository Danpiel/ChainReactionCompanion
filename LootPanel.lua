-- The loot, as the one who gives it out has it: a narrow panel at the edge of the screen, so the game stays in sight,
-- with the same four tabs as the window it stands in for (MainUI.lua). It opens by itself when the master looter opens
-- a boss's loot in a guild raid (LootGame.lua, Loot.AutoOpens) and with every roll. Each item worth a roll has a card:
-- who reserved it, and its buttons. "Roll" opens the guild's rolls and the card shows them as they come, then who won
-- and the button that gives the item; those tied roll again by themselves. "Give..." asks what for (main spec, off
-- spec, disenchant) and to whom, or takes a random of the whole group. "Take it" gives the item to the master looter at
-- a second click. Below the cards is what the raid got so far.
--
-- An item won that is not in the open loot waits under the cards until it is handed over (Loot.Waiting): a trade with
-- its winner logs it, or the row's button; until then it adds no +1.
--
-- An item given from the game's own loot window waits on top for its reason (Loot.asks). While the panel is open with
-- the loot, the game's loot window goes see-through for the master looter (Settings.HideGameLoot), and a line under the
-- cards brings it back. The panel closes with the loot unless something waits, or it was opened by hand (/cr loot). It
-- stays where it is dragged (settings.windows.panel). It is the guild master's and the officers' (Loot.IsOfficer).
local _, addon = ...
local Core, Loot, L, Style = addon.LootCore, addon.Loot, addon.L, addon.Style
local Art, Items, M = addon.Art, addon.Items, addon.Main
local P = {}
addon.LootPanel = P

local W, H, HEAD, TABS, PAD = 400, 660, 46, 50, 12
local CW = W - 2 * PAD - 8 -- a card's width: the list less the scroll bar's place
local IN = CW - 24 -- and what is inside it
local KINDS = { "ms", "os", "de" }
local f
local giving -- { item, kind }: the item "Give..." was clicked for, and the reason picked (nil until one is)

local function windows() return addon.Options.Get().windows end

-- The game's loot window -------------------------------------------------------------------------------------------

-- While the master looter gives the loot out here, the game's own loot window only gets in the way. Hiding it would
-- close the loot (its OnHide calls CloseLoot, and GiveMasterLoot needs the loot open), so it goes see-through and lets
-- the mouse pass, it and every child, and comes back as it was when the loot closes, when the panel goes, by the
-- panel's button, or with the setting (Settings.HideGameLoot) off. Another addon's loot window is left be.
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

-- ToggleGameLoot brings the game's loot window back, or makes it see-through again.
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

-- "Assign Loot" of the game's own menu lists the group in a child of its loot window: out of sight with it, so the
-- window comes back for it.
if type(hooksecurefunc) == "function" and type(MasterLooterFrame_Show) == "function" then
	hooksecurefunc("MasterLooterFrame_Show", function()
		if veiled then P.ToggleGameLoot() end
	end)
end

-- What stands ----------------------------------------------------------------------------------------------------------

-- same says whether two loot entries are the same item of the loot.
local function same(a, b)
	return a == b or (a and b and a.link ~= nil and a.link == b.link and a.slot == b.slot)
end

-- active is the item rolled for, drawn at random or waiting for its result; nil when none is.
local function active()
	local s, r, rr = Loot.session, Loot.result, Loot.random
	return s and s.item or r and r.item or rr and rr.item or nil
end

-- cards are the items to show: the loot's, and the active one when it is no longer among them.
local function cards()
	local out, now = {}, active()
	local here = now == nil
	for _, it in ipairs(Loot.items or {}) do
		out[#out + 1] = it
		here = here or same(it, now)
	end
	if not here then out[#out + 1] = now end
	return out
end

-- Value is the loot tab's second line: how many items wait to be given out, as the boss's line counts them; with none,
-- the questions about those given and what is to be handed over.
function P.Value()
	if Loot.Busy() then return L.LOOT_ROLLING end
	local n = #cards()
	if n == 0 then n = #Loot.asks + #Loot.Waiting() end
	return n > 0 and string.format(L.LOOT_LEFT, n) or L.LOOT_WAITS
end

-- bossOf is the boss whose loot this is, by the raid's loot list; nil when it does not say.
local function bossOf(raid, items)
	for _, it in ipairs(items) do
		for _, x in ipairs(raid and type(raid.loot) == "table" and raid.loot or {}) do
			for _, id in ipairs(x.items or {}) do
				if id == it.id then return x.boss end
			end
		end
	end
end

-- reserveLine is what a card says under the item's name: the officers' own, the reservers in the group (and those not
-- there), or that all may roll.
function P.ReserveLine(raid, item, present)
	local plan = Core.Plan(raid, item.id, present)
	if plan.mode == "hr" then return plan.note ~= "" and L.LOOT_HARD .. ": " .. plan.note or L.LOOT_HARD, "warn", plan end
	local s, color = L.LOOT_FREE, "dim"
	if plan.winner then
		s, color = string.format(L.LOOT_RESERVE, plan.winner), "sr"
	elseif plan.eligible then
		s, color = string.format(L.LOOT_RESERVE, Core.List(plan.eligible, 3)), "sr"
	end
	if #plan.absent > 0 then s = s .. string.format(L.LOOT_ABSENT, Core.List(plan.absent, 2)) end
	return s, color, plan
end

local function give(item)
	if not (giving and same(giving.item, item)) then giving = { item = item } end
	P.Refresh()
end

-- reason is what the item being given goes for: the one picked, main spec until then. After rolls called off it is
-- nil until picked: main spec by itself would add the +1 of a roll made by mistake.
local function reason()
	if not giving then return nil end
	return giving.kind or not Loot.calledOff[giving.item.id] and "ms" or nil
end

-- receivers are whom an item can go to: the group, its reservers first, then by name.
local function receivers(item)
	local out = {}
	for _, name in pairs(Loot.Present()) do out[#out + 1] = { name = name, sr = Loot.IsReserver(item, name) } end
	table.sort(out, function(a, b)
		if a.sr ~= b.sr then return a.sr end
		return a.name < b.name
	end)
	return out
end

-- A card ----------------------------------------------------------------------------------------------------------------

local function card(parent)
	local c = Style.Card(parent, CW, 60, 1)
	c.panel:SetColors("panel", 1, "white", 0.12)
	c.icon = Style.ItemIcon(c, 36)
	c.icon:SetPoint("TOPLEFT", 12, -11)
	c.over = CreateFrame("Button", nil, c)
	c.over:SetPoint("TOPLEFT", 12, -11)
	c.over:SetSize(IN, 36)
	Style.ItemHover(c.over, function() return c.item end)
	c.over:SetScript("OnClick", function(self) self:ModifiedClick() end)
	c.name = Style.Text(c, 14, "epic", "bold", IN - 46)
	c.name:SetPoint("TOPLEFT", 58, -13)
	c.line = Style.Text(c, 12, "dim", nil, IN - 46)
	c.line:SetPoint("TOPLEFT", 58, -31)
	-- The time left of the rolls.
	c.track = Style.Fill(c, "white", 0.12, "ARTWORK", 0, false)
	c.track:SetSize(IN, 4)
	c.time = Style.Fill(c, "gold", 1, "ARTWORK", 1, false)
	c.time:SetHeight(4)
	c.time:SetPoint("LEFT", c.track, "LEFT")
	c.rolls = Style.Pool(function()
		local r = CreateFrame("Frame", nil, c)
		r:SetSize(IN, 22)
		r.value = Style.Text(r, 14, "text", "bold", 34)
		r.value:SetPoint("LEFT", 2, 0)
		r.name = Style.Text(r, 14, "text", "bold", 150)
		r.name:SetPoint("LEFT", 40, 0)
		r.kind = Style.Text(r, 12, "dim")
		r.kind:SetPoint("RIGHT", -2, 0)
		return r
	end)
	c.note = Style.Text(c, 13, "muted", nil, IN, true)
	c.main = Style.Button(c, "", 100, 36, function() c.act() end, "gold")
	c.side = Style.Button(c, "", 100, 36, function() c.sideAct() end, "plain")
	c.take = Style.Confirm(Style.Button(c, L.TAKE, 100, 36, nil, "plain"), L.UNDO_SURE, function() Loot.Take(c.item) end)
	-- "Give...": what for, to whom.
	c.why = Style.Text(c, 12, "dim", "bold")
	c.kinds = {}
	for i, kind in ipairs(KINDS) do
		local w = (IN - 12) / 3
		local b = Style.Button(c, L.ASK_KINDS[kind], w, 32, function()
			giving.kind = kind
			P.Refresh()
		end, "plain")
		c.kinds[i] = b
		b.x = (i - 1) * (w + 6)
	end
	c.whom = Style.Text(c, 12, "dim", "bold")
	c.whom:SetText(L.GIVE_WHOM)
	c.people = Style.Pool(function()
		local w = (IN - 6) / 2
		local b = Style.Pick(c, w, 30, function(self)
			local item, kind = c.item, self.sr and "sr" or reason()
			if not kind then return end
			giving = nil
			Loot.Award(item, self.name, kind, 0)
			P.Refresh()
		end, 6)
		b.label = Style.Text(b, 13, "text", "bold", w - 66)
		b.label:SetPoint("LEFT", 10, 0)
		b.tag = Style.Text(b, 12, "sr")
		b.tag:SetPoint("RIGHT", -9, 0)
		return b
	end)
	return c
end

-- place puts a card's element at the height y and gives the height under it.
local function place(c, w, y, h, x)
	w:Show()
	w:ClearAllPoints()
	w:SetPoint("TOPLEFT", 12 + (x or 0), -y)
	return y + h
end

-- buttons is a card's last line, its buttons as wide as each other: main and side ({ text, act, look, icon, off }), and
-- "Take it" with take.
local function buttons(c, y, main, side, take)
	local n = (main and 1 or 0) + (side and 1 or 0) + (take and 1 or 0)
	local w, x = (IN - 8 * (n - 1)) / n, 0
	local function put(b)
		b:SetWidth(w)
		place(c, b, y, 0, x)
		x = x + w + 8
	end
	c.main:SetShown(main ~= nil)
	c.side:SetShown(side ~= nil)
	c.take:SetShown(take == true)
	if main then
		put(c.main)
		c.main:SetLook(main.look or "gold")
		c.main:SetIcon(main.icon)
		c.main:SetText(main.text)
		c.main:SetEnabled(not main.off)
		c.act = main.act
	end
	if side then
		put(c.side)
		c.side:SetText(side.text)
		c.side:SetEnabled(not side.off)
		c.sideAct = side.act
	end
	if take then
		put(c.take)
		c.take:Layout()
	end
	return y + 36
end

local KIND_WORD = L.AWARD_KINDS

-- fillRolls shows the rolls of the item, the random or their result; it returns the height it ends at.
local function fillRolls(c, y)
	local s, r, rr = Loot.session, Loot.result, Loot.random
	local rolling = s and not s.closed
	if rolling then
		local left = math.max(0, (s.ends or 0) - time())
		place(c, c.track, y, 0)
		c.time:Show()
		c.time:SetWidth(math.max(1, IN * math.min(1, left / math.max(1, Loot.Seconds()))))
		c.line:SetText((s.mode == "sr" and L.ROLL_SR_ONLY or s.mode == "reroll" and L.ROLL_TIE_ONLY or L.ROLL_ALL)
			.. " · " .. string.format(L.SECONDS, left))
		c.line:SetColor("pale")
		y = y + 12
	end
	local n = 0
	if s then
		local won = {}
		for _, name in ipairs(r and r.winners or {}) do won[name] = true end
		for _, roll in ipairs(s:Sorted()) do
			n = n + 1
			local row = c.rolls:Get(n)
			local e = addon.Signup.RosterEntry(roll.name)
			row.value:SetText(tostring(roll.roll))
			row.value:SetColor(won[roll.name] and "gold" or "text")
			row.name:SetText(roll.name)
			row.name:SetTextColor(Style.RGB(Style.ClassColor(e and e.class)))
			row.kind:SetText(KIND_WORD[roll.kind] .. (roll.kind == "ms" and not s.free and (roll.plus or 0) > 0
				and string.format(L.PLUS, roll.plus) or ""))
			y = place(c, row, y, 22)
		end
	end
	c.rolls:Rest(n)
	local note
	if rr then
		note = string.format(L.RANDOM_WAIT, #rr.names)
	elseif rolling and n == 0 then
		note = L.POPUP_NO_ROLLS
	elseif r and #(r.winners or {}) == 0 then
		note = L.NOBODY_ROLLED
	elseif r and r.random then
		note = string.format(L.RANDOM_PICKED, r.roll or 0, r.winners[1])
	elseif r and r.kind == "sr" and n == 0 then
		note = string.format(L.ONE_RESERVER, r.winners[1])
	end
	-- Who passed with their addon's button (RollGame.lua): they will not roll.
	local passed = s and s:Passed() or {}
	if #passed > 0 then note = (note and note .. " " or "") .. string.format(L.POPUP_PASSED, Core.List(passed, 6)) end
	c.note:SetText(note or "")
	if note then
		place(c, c.note, y + 2, 0)
		y = y + 4 + math.max(16, math.ceil(c.note:GetStringHeight() or 16))
	else
		c.note:Hide()
	end
	y = y + 8
	local cancel = { text = L.CANCEL, act = Loot.Cancel }
	if rolling then return buttons(c, y, { text = L.ROLL_STOP, act = Loot.Stop, look = "line" }, cancel) end
	if rr then return buttons(c, y, nil, cancel) end
	if r and #(r.winners or {}) == 1 then
		return buttons(c, y, { text = string.format(L.GIVE_WINNER, r.winners[1]), icon = "check",
			act = function() Loot.Award(r.item, r.winners[1], r.kind, r.roll) end }, cancel)
	end
	return buttons(c, y, { text = L.GIVE, look = "line", act = function() give(c.item) end }, cancel)
end

local function fillGiving(c, y)
	local why = reason()
	c.why:SetText(why and L.GIVE_WHY or L.GIVE_WHY_OFF)
	c.why:SetColor(why and "dim" or "warn")
	y = place(c, c.why, y, 18)
	for i, b in ipairs(c.kinds) do
		place(c, b, y, 0, b.x)
		b:SetLook(why == KINDS[i] and "gold" or "plain")
	end
	y = place(c, c.whom, y + 42, 18)
	local list = receivers(c.item)
	for i, p in ipairs(list) do
		local b = c.people:Get(i)
		local e = addon.Signup.RosterEntry(p.name)
		b.name, b.sr = p.name, p.sr
		b.label:SetText(p.name)
		b.label:SetTextColor(Style.RGB(Style.ClassColor(e and e.class or addon.Signup.GuestClass(p.name))))
		b.tag:SetText(p.sr and L.RESERVE_TAG or "")
		b:SetEnabled(p.sr or why ~= nil)
		b:SetAlpha((p.sr or why) and 1 or 0.4)
		place(c, b, y + math.floor((i - 1) / 2) * 34, 0, (i - 1) % 2 * ((IN - 6) / 2 + 6))
	end
	c.people:Rest(#list)
	y = y + math.ceil(#list / 2) * 34 + 6
	return buttons(c, y, { text = L.GIVE_RANDOM, icon = "roll", look = "plain", off = Loot.Busy() ~= nil, act = function()
		local item = c.item
		giving = nil
		Loot.Random(item)
	end }, { text = L.CANCEL, act = function()
		giving = nil
		P.Refresh()
	end })
end

local function fillCard(c, raid, item, present)
	local now, busy = active(), Loot.Busy() ~= nil
	local name, quality = Items.Of(raid, item.id)
	-- "Take it" clicked once waits for its second click on this item alone.
	if not same(c.item, item) then c.take:Hide() end
	c.item = item
	c.icon:Set(item.id)
	c.name:SetText(item.name or name)
	c.name:SetColor(Style.QualityColor(item.quality and item.quality > 0 and item.quality or quality))
	local line, color, plan = P.ReserveLine(raid, item, present)
	c.line:SetText(line)
	c.line:SetColor(color)
	for _, w in ipairs({ c.track, c.time, c.note, c.why, c.whom, c.main, c.side }) do w:Hide() end
	for _, b in ipairs(c.kinds) do b:Hide() end
	c.rolls:Rest(0)
	c.people:Rest(0)
	local y = 58
	local mine = now ~= nil and same(now, item)
	local gives = giving ~= nil and same(giving.item, item)
	if gives and not (mine and busy) then
		y = fillGiving(c, y)
	elseif mine then
		y = fillRolls(c, y)
	else
		local other = busy or now ~= nil
		y = buttons(c, y, plan.mode ~= "hr" and { text = L.ROLL, icon = "roll", off = other,
			act = function() Loot.Start(item) end } or nil, { text = L.GIVE, act = function() give(item) end },
			Loot.CanTake(item))
	end
	c.panel.ring:SetColor(mine and "gold" or "white", mine and 0.7 or 0.12)
	c:SetHeight(y + 12)
	return y + 12
end

-- askCard is the question about an item the master looter gave from the game's own window: what was it for?
local function askCard(parent)
	local c = Style.Card(parent, CW, 100, 1)
	c.panel:SetColors("panel", 1, "gold", 0.7)
	c.title = Style.Text(c, 12, "pale", "bold")
	c.title:SetPoint("TOPLEFT", 12, -11)
	c.icon = Style.ItemIcon(c, 32)
	c.icon:SetPoint("TOPLEFT", 12, -32)
	c.name = Style.Text(c, 14, "epic", "bold", IN - 44)
	c.name:SetPoint("TOPLEFT", 54, -33)
	c.who = Style.Text(c, 13, "soft", nil, IN - 44)
	c.who:SetPoint("TOPLEFT", 54, -50)
	c.kinds = {}
	for i, kind in ipairs(KINDS) do
		local w = (IN - 12) / 3
		local b = Style.Button(c, L.ASK_KINDS[kind], w, 34, function() Loot.Answer(kind) end, "plain")
		b:SetPoint("TOPLEFT", 12 + (i - 1) * (w + 6), -76)
		c.kinds[kind] = b
	end
	c.drop = Style.Button(c, L.ASK_DROP, IN, 28, function() Loot.DropAsk() end, "ghost")
	c.drop:SetPoint("TOPLEFT", 12, -114)
	c:SetHeight(148)
	return c
end

-- waitCard lists the items to hand over: the item, its winner and what it goes for, and whether it is given.
local function waitCard(parent)
	local c = Style.Card(parent, CW, 60, 1)
	c.panel:SetColors("panel", 1, "gold", 0.4)
	c.title = Style.Text(c, 14, "text", "bold")
	c.title:SetPoint("TOPLEFT", 12, -11)
	local rowH, textW = 46, IN - 42 - 122
	c.rows = Style.Pool(function()
		local r = CreateFrame("Frame", nil, c)
		r:SetSize(IN, rowH)
		r.icon = Style.ItemIcon(r, 32)
		r.icon:SetPoint("LEFT")
		r.name = Style.Text(r, 14, "epic", "bold", textW)
		r.name:SetPoint("TOPLEFT", 42, -6)
		r.who = Style.Text(r, 13, "soft", nil, textW)
		r.who:SetPoint("BOTTOMLEFT", 42, 6)
		r.done = Style.Button(r, L.WAIT_DONE, 82, 28, function() Loot.HandedOver(r.entry) end, "line")
		r.done:SetPoint("RIGHT", -34, 0)
		r.drop = Style.IconButton(r, "close", 28, function() Loot.NotHandedOver(r.entry) end)
		r.drop:SetPoint("RIGHT", 0, 0)
		Style.Hint(r.drop, function() return L.WAIT_DROP, L.WAIT_DROP_HINT end)
		return r
	end)
	-- Fill shows the list and gives the card's height.
	function c.Fill(raid, list)
		c.title:SetText(string.format(L.WAIT_TITLE, #list))
		for i, w in ipairs(list) do
			local r = c.rows:Get(i)
			local name, quality = Items.Of(raid, w.Item)
			local e = addon.Signup.RosterEntry(w.Name)
			r.entry = w
			r.icon:Set(w.Item)
			r.name:SetText(w.ItemName or name)
			r.name:SetColor(Style.QualityColor(w.Quality or quality))
			r.who:SetText(Style.ClassText(w.Name, e and e.class) .. Style.Color("dim", ", " .. (KIND_WORD[w.Kind] or w.Kind)))
			r:ClearAllPoints()
			r:SetPoint("TOPLEFT", 12, -(32 + (i - 1) * rowH))
		end
		c.rows:Rest(#list)
		local h = 32 + #list * rowH + 6
		c:SetHeight(h)
		return h
	end
	return c
end

-- The frame ------------------------------------------------------------------------------------------------------------

-- RaidChoices are the raids the loot can be for: by itself (by the instance and the time, value 0), then the site's
-- raids, the latest first (at most 15).
function P.RaidChoices()
	local out = { { value = 0, label = L.RAID_AUTO, sub = L.RAID_AUTO_HINT } }
	local raids = Core.SortedRaids(Loot.Sync())
	for i = #raids, math.max(1, #raids - 14), -1 do
		local r = raids[i]
		local title = r.title and r.title ~= "" and r.title ~= M.Name(r) and " · " .. r.title or ""
		out[#out + 1] = { value = r.id, label = M.Name(r), sub = M.When(r.starts) .. title }
	end
	return out
end

-- PickRaid sets the raid the loot is for (0: by itself).
function P.PickRaid(id)
	Loot.DB().ActiveRaid = id ~= 0 and id or nil
	Loot.Refresh()
end

local function create()
	f = CreateFrame("Frame", "CRLootPopup", UIParent)
	f:SetSize(W, H)
	-- Escape does not close it: it closes the loot, and a roll under way would go with it.
	Style.Frame(f, HEAD, { escape = false, moved = function(frame) windows().panel = Style.Position(frame) end })
	Style.Place(f, windows().panel, { "RIGHT", -30, 20 })
	f:Hide()
	f:SetScript("OnShow", function() if lootOpen and not byHand and hideGameLoot() then veil() end end)
	f:SetScript("OnHide", function()
		unveil()
		giving = nil
	end)
	local bar = f.bar
	local icon = bar:CreateTexture(nil, "ARTWORK")
	icon:SetTexture(Style.ICON)
	icon:SetSize(26, 26)
	icon:SetPoint("LEFT", 13, 0)
	-- The raid the loot is for, and the list to pick another.
	f.raid = CreateFrame("Button", nil, bar)
	f.raid:SetSize(230, 34)
	f.raid:SetPoint("LEFT", 46, 0)
	f.raid.name = Style.Text(f.raid, 18, "text", "title")
	f.raid.name:SetPoint("LEFT")
	f.raid.arrow = Style.Icon(f.raid, "down", 13, "muted")
	f.menu = Style.Menu(f, 330)
	f.raid:SetScript("OnClick", function(self)
		f.menu:Open(self, P.RaidChoices(), Loot.DB().ActiveRaid or 0, P.PickRaid)
	end)
	Style.Hint(f.raid, function() return L.LOOT_FOR, L.LOOT_FOR_HINT end)
	f.close = Style.IconButton(bar, "close", 30, function() f:Hide() end, L.CLOSE)
	f.close:SetPoint("RIGHT", -8, 0)
	f.options = Style.IconButton(bar, "options", 30, function() addon.OptionsUI.Toggle() end, L.TAB_OPTIONS)
	f.options:SetPoint("RIGHT", f.close, "LEFT", -2, 0)
	-- The combat log's switch: the click itself switches it, so it works where the game refused the addon's own call.
	f.log = Style.IconButton(bar, "record", 30, function()
		if addon.Logging then addon.Logging.Toggle() end
	end)
	f.log:SetPoint("RIGHT", f.options, "LEFT", -2, 0)
	Style.Hint(f.log, function()
		local on = addon.Logging and addon.Logging.IsLogging()
		return on and L.LOG_ON_TT or L.LOG_OFF_TT, on and L.LOG_STOP or L.LOG_START
	end)

	f.tabs = {}
	local w = (W - 16) / 4
	local titles = { L.TAB_SIGNED, L.TAB_GATHER, L.TAB_LOOT, L.TAB_GIVEN }
	for i = 1, 4 do
		local here = i == 3
		local b = CreateFrame("Button", nil, f)
		b:SetSize(w, TABS)
		b:SetPoint("TOPLEFT", 8 + (i - 1) * w, -HEAD)
		b.ground = Style.Fill(b, here and "gold" or "white", here and 0.12 or 0, "BACKGROUND", 1)
		if here then
			local line = Style.Fill(b, "gold", 1, "ARTWORK", 0, false)
			line:SetHeight(3)
			line:SetPoint("BOTTOMLEFT")
			line:SetPoint("BOTTOMRIGHT")
		else
			b:SetScript("OnEnter", function() b.ground:SetVertexColor(Style.RGB("white", 0.06)) end)
			b:SetScript("OnLeave", function() b.ground:SetVertexColor(Style.RGB("white", 0)) end)
			b:SetScript("OnClick", function()
				local raid = Loot.Raid()
				M.Show("lead", i, raid and raid.id)
			end)
		end
		b.name = Style.Text(b, 13, here and "pale" or "soft", "bold")
		b.name:SetPoint("CENTER", 0, 8)
		b.name:SetText(titles[i])
		b.value = Style.Text(b, 12, "dim", nil, w - 6)
		b.value:SetJustifyH("CENTER")
		b.value:SetPoint("CENTER", 0, -9)
		f.tabs[i] = b
	end
	local rule = Style.Rule(f, 0.12)
	rule:SetPoint("TOPLEFT", 1, -(HEAD + TABS))
	rule:SetPoint("TOPRIGHT", -1, -(HEAD + TABS))

	local s = Style.Scroll(f, W - 2 * PAD, H - HEAD - TABS - 2 * PAD)
	s:SetPoint("TOPLEFT", PAD, -(HEAD + TABS + PAD))
	f.scroll = s
	local box = s.child
	f.boss = CreateFrame("Frame", nil, box)
	f.boss:SetSize(CW, 42)
	f.boss.face = addon.MemberUI.Face(f.boss, 40)
	f.boss.face:SetPoint("LEFT")
	f.boss.name = Style.Text(f.boss, 16, "text", "bold", CW - 56)
	f.boss.name:SetPoint("TOPLEFT", 52, -3)
	f.boss.left = Style.Text(f.boss, 13, "muted")
	f.boss.left:SetPoint("BOTTOMLEFT", 52, 3)
	f.empty = CreateFrame("Frame", nil, box)
	f.empty:SetSize(CW, 84)
	local head = Style.Text(f.empty, 16, "text", "bold")
	head:SetPoint("TOP", 0, -18)
	head:SetText(L.LOOT_EMPTY)
	local text = Style.Text(f.empty, 13, "muted", nil, CW - 40, true)
	text:SetJustifyH("CENTER")
	text:SetPoint("TOP", 0, -42)
	text:SetText(L.LOOT_EMPTY_TEXT)
	f.noRaid = Style.Text(box, 13, "warn", nil, CW, true)
	f.noRaid:SetText(L.LOOT_NO_RAID)
	f.ask = askCard(box)
	f.cards = Style.Pool(function() return card(box) end)
	f.wait = waitCard(box)
	f.game = Style.Button(box, "", CW, 30, P.ToggleGameLoot, "ghost")
	f.given = Style.Card(box, CW, 60, 1)
	f.given.panel:SetColors("panel", 1, "white", 0.12)
	f.given.title = Style.Text(f.given, 14, "text", "bold")
	f.given.title:SetPoint("TOPLEFT", 12, -11)
	f.given.log = addon.LeadUI.LogRows((function()
		local inner = CreateFrame("Frame", nil, f.given)
		inner:SetPoint("TOPLEFT", 12, -34)
		inner:SetSize(IN, 1)
		return inner
	end)(), IN)
end

-- Refreshing --------------------------------------------------------------------------------------------------------------

local told -- the newest question the panel opened for

function P.Refresh()
	-- An item given from the game's own window has a question: the panel comes up for it, once. Closed, it keeps it.
	local newest = Loot.asks[#Loot.asks]
	if newest and newest ~= told then
		told = newest
		if not P.IsShown() then return P.Show() end
	end
	if not f or not f:IsShown() then return end
	local raid, present = Loot.Raid(), Loot.Present()
	local list, ask, waiting = cards(), Loot.asks[1], Loot.Waiting()
	if #list == 0 and not ask and #waiting == 0 and not f.manual then
		f:Hide() -- the loot is given out or gone, and nothing waits
		return
	end
	if giving then
		local here = false
		for _, it in ipairs(list) do here = here or same(it, giving.item) end
		if not here then giving = nil end
	end
	f.raid.name:SetText(raid and M.Name(raid) or L.LOOT_NO_RAID_SHORT)
	local nw = math.min(200, math.ceil(Style.Width(f.raid.name)) + 2)
	f.raid.name:SetWidth(nw)
	f.raid.arrow:ClearAllPoints()
	f.raid.arrow:SetPoint("LEFT", f.raid, "LEFT", nw + 6, -1)
	f.log:SetTint(addon.Logging and addon.Logging.IsLogging() and "rose" or "dim")
	local pages = M.PagesOf("lead")
	for i, b in ipairs(f.tabs) do
		b.value:SetText(raid and pages[i].value({ raid = raid }) or i == 3 and P.Value() or "")
	end

	local y = 0
	local function put(w, h, shown)
		w:SetShown(shown)
		if not shown then return end
		w:ClearAllPoints()
		w:SetPoint("TOPLEFT", 0, -y)
		y = y + h
	end
	put(f.noRaid, 40, raid == nil)
	local boss = bossOf(raid, list)
	if boss then
		f.boss.face:Set(boss, true, false)
		f.boss.name:SetText(boss)
		f.boss.left:SetText(string.format(L.LOOT_LEFT_LONG, #list))
	end
	put(f.boss, 52, boss ~= nil)
	if ask then
		local name, quality = Items.Of(raid, ask.item.id)
		local e = addon.Signup.RosterEntry(ask.name)
		local more = #Loot.asks - 1
		f.ask.title:SetText(L.ASK_TITLE .. (more > 0 and string.format(L.ASK_MORE, more) or ""))
		f.ask.icon:Set(ask.item.id)
		f.ask.name:SetText(ask.item.name or name)
		f.ask.name:SetColor(Style.QualityColor(quality))
		f.ask.who:SetText(string.format(L.ASK_WHO, Style.ClassText(ask.name, e and e.class)))
	end
	put(f.ask, 158, ask ~= nil)
	put(f.empty, 94, #list == 0 and not ask and #waiting == 0)
	for i, it in ipairs(list) do
		local c = f.cards:Get(i)
		put(c, fillCard(c, raid, it, present) + 9, true)
	end
	f.cards:Rest(#list)
	put(f.wait, f.wait.Fill(raid, waiting) + 9, #waiting > 0)
	local rest = lootOpen and veiled and math.max(0, (Loot.Safe(GetNumLootItems) or 0) - #(Loot.items or {})) or 0
	f.game:SetText(veiled and (rest > 0 and string.format(L.GAME_LOOT_REST, rest) or L.GAME_LOOT_SHOW) or L.GAME_LOOT_HIDE)
	put(f.game, 38, lootOpen and gameLoot() ~= nil and Loot.IsMasterLooter())
	local h, n = 0, 0
	if raid then h, n = f.given.log(raid, 0) end
	f.given.title:SetText(string.format(L.LOOT_GIVEN, n))
	f.given:SetHeight(h + 40)
	put(f.given, h + 40, n > 0)
	f.scroll:SetContent(y)
end

-- Show opens the panel (made the first time). One opened by hand (manual: /cr loot, a tab) stays without loot; one
-- opened by the loot or a roll goes when they are done. Only for the guild master and officers (Loot.Allowed): anyone
-- else gets a line in the chat instead.
function P.Show(manual)
	if not Loot.Allowed() then return end
	if not f then create() end
	if not f:IsShown() then f.manual = manual and true or false end
	if manual then f.manual = true end
	-- It stands in for the window's officers' face.
	if M.IsShown() and M.Mode() == "lead" then M.Hide() end
	f:Show()
	P.Refresh()
end

function P.Hide()
	if f then f:Hide() end
end

function P.IsShown()
	return f ~= nil and f:IsShown() and true or false
end

function P.Toggle()
	if P.IsShown() then f:Hide() else P.Show(true) end
end

-- LootOpened follows the master looter opening the loot with the panel shown: the game's loot window goes see-through,
-- now and once more on the next frame (the game fills its slots in its own handler of the event).
function P.LootOpened()
	lootOpen, byHand = true, false
	if P.IsShown() and hideGameLoot() then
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

-- LootClosed follows the game's loot window closing: the game's window is itself again, and the panel goes too, unless
-- a roll, its result, a question or an item to hand over waits, or the player opened it.
function P.LootClosed()
	lootOpen = false
	unveil()
	if P.IsShown() and not f.manual and not active() and #Loot.asks == 0 and #Loot.Waiting() == 0 then f:Hide() end
end

-- SettingChanged follows the setting: off, the game's window comes back at once.
function P.SettingChanged()
	if not hideGameLoot() then unveil() elseif lootOpen and not byHand and P.IsShown() then veil() end
	P.Refresh()
end

-- Frame is the panel, nil before it is first shown.
function P.Frame()
	return f
end
