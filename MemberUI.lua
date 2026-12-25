-- The player's own answer to a raid: the four tabs of the window's "mine" face (MainUI.lua). Going or not; the spec
-- among the class's; the soft reserves, picked boss by boss from the raid's loot list, with who else reserved each
-- item; and the outcome: the reserves, who goes, and the next raid not answered yet. Every click is kept at once
-- (SignupGame.Change): it goes to an officer online, or waits for one. A raid answered for the first time is walked
-- through in this order; "can't come" ends the walk at once, and the class's only spec needs no step.
local _, addon = ...
local L, Style, Art, Items = addon.L, addon.Style, addon.Art, addon.Items
local LootCore, Loot, Core, M = addon.LootCore, addon.Loot, addon.SignupCore, addon.Main
local UI = {}
addon.MemberUI = UI

local PW, PH = M.PW, M.PH
local ANSWER, SPEC, RESERVES, OUTCOME = 1, 2, 3, 4
local boss = {} -- raid id → the boss picked in its loot list
local hint -- why the last click changed nothing, { raid, text, wait = bool }, until the next one

local function Signup() return addon.Signup end

local function playerClass()
	local _, class = Loot.Safe(UnitClass, "player")
	return class
end

local function specs()
	return Core.SPECS[playerClass()] or {}
end

local function mmss(sec)
	sec = math.max(0, math.ceil(sec or 0))
	return string.format("%d:%02d", math.floor(sec / 60), sec % 60)
end

-- coming says the answer lets one pick a spec and reserves.
local function coming(c)
	return c.shown.status == "yes" or c.shown.status == "maybe"
end

-- change makes one change of the answer; what stands in its way is told in the bottom strip.
local function change(c, fields)
	local ok, why = Signup().Change(c.raid.id, fields)
	hint = nil
	if not ok then hint = { raid = c.raid.id, text = L.SIGNUP_CANNOT[why] or tostring(why), wait = why == "cooldown" } end
	return ok
end

-- step goes on in the wizard to the tab i after a click, or stays where the player is once the raid is answered.
local function step(c, i)
	if c.wizard then M.Go(i) else M.Refresh() end
end

-- specStep is the step after the answer: the spec, unless the class has one only.
local function afterAnswer()
	return #specs() == 1 and RESERVES or SPEC
end

-- The bottom strip -----------------------------------------------------------------------------------------------------

-- stateLine is how the answer stands, in a sentence for anyone: { text, icon, color, send }.
local function stateLine(c)
	local shown, view = c.shown, c.view
	local state, rec = shown.state, shown.rec
	if not c.can then return { text = L.SIGNUP_CANNOT[c.why], icon = "info", color = "warn" } end
	if hint and hint.raid == c.raid.id then
		local text = hint.text
		if hint.wait then
			local left = Signup().Wait(view.member, c.raid)
			if left <= 0 then
				hint = nil
			else
				text = string.format(L.SIGNUP_COOLDOWN_LEFT, mmss(left))
			end
		end
		if hint then return { text = text, icon = "clock", color = "warn" } end
	end
	if state == "site" then return { text = L.STATE_SITE, icon = "check", color = "mint" } end
	if state == "saved" then return { text = L.STATE_SAVED, icon = "check", color = "mint", send = Loot.OwnSync() ~= nil } end
	if state == "handed" then
		return { text = string.format(L.STATE_HANDED, rec and rec.Officer or shown.officer or "?"), icon = "check", color = "mint" }
	end
	if state == "refused" then
		return { text = string.format(L.STATE_REFUSED, rec.Officer or "?", L.SIGNUP_WHY[rec.Why] or tostring(rec.Why)),
			icon = "close", color = "bad" }
	end
	if state == "pending" then
		if view.officer then
			return { text = string.format(L.STATE_SENDING, view.officer.name or "?"), icon = "clock", color = "muted" }
		end
		return { text = L.STATE_WAITING, icon = "clock", color = "warn" }
	end
	return { text = L.STATE_NONE, icon = "info", color = "warn" }
end

local function foot(c)
	local w = c.wizard
	if not w then
		local spec = stateLine(c)
		spec.plain = { L.CLOSE, M.Hide }
		return spec
	end
	local i = c.page
	local spec = hint and hint.raid == c.raid.id and stateLine(c)
		or { text = i == ANSWER and L.WIZARD_FIRST or string.format(L.WIZARD_STEP, i, OUTCOME), color = "muted" }
	if i > ANSWER then
		spec.back = function() M.Go(i == RESERVES and #specs() == 1 and ANSWER or i - 1) end
	end
	if i == ANSWER and coming(c) then
		spec.gold = { L.NEXT, "chevron", function() M.Go(afterAnswer()) end }
	elseif i == SPEC then
		spec.gold = { L.NEXT, "chevron", function() M.Go(RESERVES) end, off = c.shown.spec == nil }
	elseif i == RESERVES then
		local none = c.raid.status == "open" and (c.raid.sr or 0) > 0 and #c.shown.reserves == 0
		spec.gold = { none and L.NEXT_NO_RESERVES or L.NEXT_DONE, "check", function() M.Go(OUTCOME) end }
	end
	return spec
end

-- 1. The answer ------------------------------------------------------------------------------------------------------------

local ANSWER_LOOK = { yes = { "check", "good" }, maybe = { "clock", "warn" }, no = { "close", "dim" } }

local answer = { icon = "check", title = L.TAB_ANSWER, foot = foot }

function answer.value(c)
	return c.shown.status and L.ANSWERS[c.shown.status] or L.VALUE_NONE
end

local function choose(k)
	local c = M.Context()
	if not c.raid or not change(c, { status = k }) then return M.Refresh() end
	step(c, k == "no" and OUTCOME or afterAnswer())
end

function answer.build(parent)
	local p = CreateFrame("Frame", nil, parent)
	p.title = Style.Text(p, 34, "text", "title", PW, true)
	p.title:SetJustifyH("CENTER")
	p.title:SetPoint("CENTER", 0, 104)
	p.line = Style.Text(p, 16, "soft", nil, PW)
	p.line:SetJustifyH("CENTER")
	p.line:SetPoint("TOP", p.title, "BOTTOM", 0, -10)
	p.buttons = {}
	for i, k in ipairs(Core.ANSWERS) do
		local b = Style.Pick(p, 192, 104, function() choose(k) end, 14)
		b:SetGround("raised", 0.86, 0.16)
		b:SetPoint("TOP", p.line, "BOTTOM", (i - 2) * 204, -28)
		b.icon = Style.Icon(b, ANSWER_LOOK[k][1], 26, ANSWER_LOOK[k][2])
		b.icon:SetPoint("CENTER", 0, 15)
		b.label = Style.Text(b, 18, "text", "bold")
		b.label:SetPoint("CENTER", 0, -21)
		b.label:SetText(L.ANSWERS[k])
		p.buttons[k] = b
	end
	return p
end

function answer.fill(c)
	local p, raid = answer.frame, c.raid
	p.title:SetText(M.Question(raid))
	local line = M.Long(raid.starts)
	if type(raid.team) == "table" then
		local _, _, n = M.People(raid.team)
		if coming(c) then
			-- Those besides the player, when the line-up has them already.
			local me = LootCore.Fold(Loot.Safe(UnitName, "player") or "")
			for _, s in ipairs(raid.team) do
				if LootCore.Fold(s.name) == me and s.status == "yes" then n = n - 1 break end
			end
		end
		local size = Art.Size(raid)
		if size and n > size then size = nil end
		local others = coming(c) and (size and L.OTHERS_BESIDES_OF or L.OTHERS_BESIDES) or size and L.OTHERS_OF or L.OTHERS
		line = line .. ". " .. string.format(others, n, size)
	end
	p.line:SetText(line)
	for k, b in pairs(p.buttons) do
		b:SetPicked(c.shown.status == k)
		b:SetEnabled(c.can)
		b:SetAlpha(c.can and 1 or 0.45)
	end
end

-- 2. The spec ----------------------------------------------------------------------------------------------------------------

local ROLE_ICONS = { tank = "tank", healer = "healer", dps = "dps" }
local CARD_MAX, CARD_H, GAP = 232, 300, 9

local spec = { icon = "tank", title = L.TAB_SPEC, foot = foot }

function spec.value(c)
	if c.shown.status == "no" then return L.SPEC_NOT_NEEDED, true end
	return c.shown.spec and L.SPECS[c.shown.spec] or L.VALUE_NONE
end

function spec.build(parent)
	local p = CreateFrame("Frame", nil, parent)
	p.title = Style.Text(p, 30, "text", "title")
	p.title:SetPoint("TOPLEFT")
	p.title:SetText(L.SPEC_TITLE)
	p.line = Style.Text(p, 15, "muted", nil, PW)
	p.line:SetPoint("TOPLEFT", 0, -40)
	p.cards = {}
	local keys = specs()
	local cw = math.min(CARD_MAX, math.floor((PW - (#keys - 1) * GAP) / math.max(1, #keys)))
	for i, key in ipairs(keys) do
		local b = Style.Pick(p, cw, CARD_H, function()
			local c = M.Context()
			if not c.raid or not change(c, { spec = key }) then return M.Refresh() end
			step(c, RESERVES)
		end, 14, true)
		b:SetGround("raised", 1, 0.16)
		b:SetPoint("TOPLEFT", (i - 1) * (cw + GAP), -78)
		b.art = Style.Cover(b, cw, CARD_H, 13, { { 0, 0.9 }, { 0.5, 0.9 }, { 0.82, 0.12 }, { 1, 0.06 } }, "BACKGROUND", 2)
		-- The card is taller than it is wide: the middle of the picture, where the hero is.
		local cut = (1 - cw / CARD_H) / 2
		local shift = math.min(0.06, cut)
		b.art:SetArt(Art.Spec(key), cut + shift, 1 - cut + shift, 0, 1)
		b.name = Style.Text(b, 17, "text", "bold", cw - 24)
		b.name:SetPoint("BOTTOMLEFT", 13, 34)
		b.name:SetText(L.SPECS[key])
		b.role = Style.Icon(b, ROLE_ICONS[Core.RoleOf(key)] or "dps", 14, "muted")
		b.role:SetPoint("BOTTOMLEFT", 13, 13)
		b.roleName = Style.Text(b, 13, "muted")
		b.roleName:SetPoint("LEFT", b.role, "RIGHT", 6, 0)
		b.roleName:SetText(L.ROLE_NAMES[Core.RoleOf(key)] or "")
		b.key = key
		p.cards[i] = b
	end
	return p
end

function spec.fill(c)
	local p = spec.frame
	local groups, n = M.People(c.raid.team)
	-- What the raid is short of, when there is a line-up to tell by: no tank or no healer yet.
	local short = n > 0 and (#groups.tank == 0 and L.SPEC_NO_TANK or #groups.healer == 0 and L.SPEC_NO_HEALER) or nil
	p.line:SetText(short or L.SPEC_LINE)
	local picked = c.shown.spec or Signup().DefaultSpec()
	for _, b in ipairs(p.cards) do
		b:SetPicked(b.key == picked)
		b.name:SetColor(b.key == picked and "pale" or "text")
		b:SetEnabled(c.can)
	end
end

-- 3. The soft reserves ---------------------------------------------------------------------------------------------------

local reserves = { icon = "bag", title = L.TAB_RESERVES, foot = foot }
local FACE, CELL_H = 46, 50

local function highlight()
	return addon.Options.Get().HighlightMine ~= false
end

function reserves.value(c)
	if c.shown.status == "no" then return L.RESERVES_NOT_NEEDED, true end
	local n = #c.shown.reserves
	if c.raid.status ~= "open" and n == 0 then return L.RESERVES_CLOSED_SHORT end
	if (c.raid.sr or 0) == 0 then return L.RESERVES_NONE_SHORT end
	return string.format(L.OF, n, c.raid.sr)
end

-- wants are those who reserved an item in the raid, but the player.
local function wants(raid, item)
	local out, me = {}, LootCore.Fold(Loot.Safe(UnitName, "player") or "")
	for _, p in ipairs(type(raid.picks) == "table" and raid.picks or {}) do
		if p.item == item and LootCore.Fold(p.name) ~= me then out[#out + 1] = p.name end
	end
	return out
end

-- take picks an item or gives it back. A raid with one reserve a character swaps it in one click.
local function take(id)
	local c = M.Context()
	if not c.raid then return end
	local held = c.shown.reserves
	local on
	for _, x in ipairs(held) do on = on or x == id end
	if not on and c.raid.sr == 1 and #held == 1 and not LootCore.Hard(c.raid, id) then
		if not change(c, { item = held[1] }) then return M.Refresh() end
	end
	change(c, { item = id })
	M.Refresh()
end

-- face is a boss of the list: the picture, or the name's first letter where there is none.
local function face(parent, size, onClick)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(size, size)
	b.panel = Style.Panel(b, b, "raised", 1, "white", 0.16, 10, 0, true)
	b.pic = b:CreateTexture(nil, "ARTWORK")
	b.pic:SetPoint("TOPLEFT", 2, -2)
	b.pic:SetPoint("BOTTOMRIGHT", -2, 2)
	Style.Mask(b, b.pic)
	b.letter = Style.Text(b, 20, "muted", "bold")
	b.letter:SetPoint("CENTER")
	b.badge = CreateFrame("Frame", nil, b)
	b.badge:SetSize(18, 18)
	b.badge:SetPoint("CENTER", b, "TOPRIGHT", -4, -4)
	Style.Round(b.badge, b.badge, "gold", 1, 9, "ARTWORK")
	b.check = Style.Icon(b.badge, "check", 11, "ink", "OVERLAY")
	b.check:SetPoint("CENTER")
	b.cross = Style.Icon(b, "close", math.floor(size * 0.62), "warn", "OVERLAY")
	b.cross:SetPoint("CENTER")
	function b:Set(name, picked, mine, dead)
		local file, l, r, t, bt = Art.Boss(name)
		self.pic:SetShown(file ~= nil)
		self.letter:SetShown(file == nil)
		if file then
			self.pic:SetTexture(file)
			self.pic:SetTexCoord(l, r, t, bt)
			self.pic:SetAlpha(dead and 0.3 or picked and 1 or 0.72)
			self.pic:SetDesaturated(dead or false)
		else
			-- The first letter, whole: a Cyrillic one is two bytes.
			self.letter:SetText((name or "?"):match("^[%z\1-\127\194-\244][\128-\191]*") or "?")
		end
		self.panel.ring:SetColor(picked and "gold" or "white", picked and 1 or 0.16)
		self.badge:SetShown(mine)
		self.letter:SetAlpha(dead and 0.3 or 1)
		self.cross:SetShown(dead or false)
		self.name = name
	end
	if onClick then
		b:SetScript("OnClick", onClick)
		Style.Hint(b, function() return b.name end)
	end
	return b
end
UI.Face = face

-- cell is an item of a loot list: a click calls take(item id).
local function cell(parent, w, take_)
	local b = Style.Pick(parent, w, CELL_H, function(self)
		if self:ModifiedClick() or not self.live then return end
		take_(self.id)
	end)
	b:SetGround("raised", 0.82, 0.1)
	b.icon = Style.ItemIcon(b, 34)
	b.icon:SetPoint("LEFT", 8, 0)
	b.name = Style.Text(b, 14, "epic", "bold", w - 84)
	b.name:SetPoint("TOPLEFT", 52, -8)
	b.meta = Style.Text(b, 12, "dim", nil, w - 84)
	b.meta:SetPoint("BOTTOMLEFT", 52, 8)
	b.check = Style.Icon(b, "check", 18, "gold")
	b.check:SetPoint("RIGHT", -10, 0)
	Style.ItemHover(b, function() return b.id and { id = b.id, link = b.link } end)
	return b
end

-- Picker is a raid's loot list to pick reserves from, w by h on parent: the bosses' faces in a row, a gold mark on
-- those with a reserve held, and under them the items of the boss picked, in two columns. A click on one calls
-- take(item id); again() is called when another boss is picked. Set(raid, held, o) fills it: held is a set of item ids;
-- o.live lets the items be picked, o.class dims what that class cannot wear, o.wants(item) gives the names of others
-- who reserved it, o.note and o.color stand at the right over the list. o.dead is a set of the bosses the player killed
-- already this week (their places in the list), o.till when they come back: crossed out, their items dimmed, and the
-- first one alive is shown first.
function UI.Picker(parent, w, h, take_, again)
	local q = CreateFrame("Frame", nil, parent)
	q:SetSize(w, h)
	local cw = (w - 8 - 8) / 2
	q.faces = Style.Pool(function()
		return face(q, FACE, function(self)
			boss[self.raid] = self.index
			q.scroll:Go(0)
			again()
		end)
	end)
	q.boss = Style.Text(q, 15, "text", "bold")
	q.boss:SetPoint("TOPLEFT", 0, -60)
	q.dead = Style.Text(q, 13, "warn")
	q.dead:SetPoint("LEFT", q.boss, "RIGHT", 12, 0)
	q.note = Style.Text(q, 13, "warn")
	q.note:SetPoint("TOPRIGHT", 0, -61)
	q.scroll = Style.Scroll(q, w, h - 86)
	q.scroll:SetPoint("TOPLEFT", 0, -86)
	q.cells = Style.Pool(function() return cell(q.scroll.child, cw, take_) end)
	function q:Set(raid, held, o)
		local list, dead = raid.loot, o.dead or {}
		local first = 1
		while dead[first] do first = first + 1 end
		if first > #list then first = 1 end
		local index = math.max(1, math.min(boss[raid.id] or first, #list))
		local gap = #list > 1 and math.min(FACE + 34, (w - FACE - 6) / (#list - 1)) or 0
		for i, x in ipairs(list) do
			local b = self.faces:Get(i)
			local mine = false
			for _, id in ipairs(x.items or {}) do mine = mine or held[id] or false end
			b.raid, b.index = raid.id, i
			b:Set(x.boss, i == index, mine, dead[i])
			b:ClearAllPoints()
			b:SetPoint("TOPLEFT", (i - 1) * gap, -4)
		end
		self.faces:Rest(#list)
		self.boss:SetText(list[index] and list[index].boss or "")
		self.dead:SetText(dead[index] and string.format(L.BOSS_DEAD, M.When(o.till)) or "")
		self.note:SetText(o.note or "")
		self.note:SetColor(o.color or "dim")
		local items = list[index] and list[index].items or {}
		for i, id in ipairs(items) do
			local b = self.cells:Get(i)
			local name, quality, link = Items.Of(raid, id)
			local hard, others = LootCore.Hard(raid, id), o.wants and o.wants(id) or {}
			b.id, b.link, b.live = id, link, o.live and not hard
			b.icon:Set(id)
			b.name:SetText(name)
			b.name:SetColor(Style.QualityColor(quality))
			local meta = Items.Kind(id)
			local more = hard and Style.Color("warn", L.HARD_SHORT)
				or #others > 0 and Style.Color("sr", string.format(L.ALSO, table.concat(others, ", "))) or nil
			b.meta:SetText(more and (meta ~= "" and meta .. " · " or "") .. more or meta)
			b.check:SetShown(held[id] or false)
			b:SetPicked(held[id])
			b:SetAlpha((hard or not held[id] and (dead[index] or o.class and not Items.Fits(id, o.class))) and 0.4 or 1)
			b:ClearAllPoints()
			b:SetPoint("TOPLEFT", (i - 1) % 2 * (cw + 8), -math.floor((i - 1) / 2) * (CELL_H + 6))
		end
		self.cells:Rest(#items)
		self.scroll:SetContent(math.ceil(#items / 2) * (CELL_H + 6))
	end
	return q
end

function reserves.build(parent)
	local p = CreateFrame("Frame", nil, parent)
	local q = CreateFrame("Frame", nil, p)
	q:SetAllPoints()
	p.list = q
	q.title = Style.Text(q, 27, "text", "title")
	q.title:SetPoint("TOPLEFT", 0, 2)
	q.count = Style.Text(q, 27, "muted", "title")
	q.count:SetPoint("LEFT", q.title, "RIGHT", 10, 0)
	q.dead = Style.Text(q, 14, "warn")
	q.dead:SetPoint("LEFT", q.count, "RIGHT", 18, -1)
	q.fit = Style.Switch(q, highlight, function(on)
		addon.Options.Get().HighlightMine = on
		M.Refresh()
	end, true, L.HIGHLIGHT_MINE)
	q.fit:SetPoint("TOPRIGHT", 0, -6)
	q.picker = UI.Picker(q, PW, PH - 40, take, M.Refresh)
	q.picker:SetPoint("TOPLEFT", 0, -40)
	-- Without a list to pick from: why.
	local e = CreateFrame("Frame", nil, p)
	e:SetAllPoints()
	p.empty = e
	e.icon = Style.Icon(e, "lock", 34, "muted")
	e.icon:SetPoint("CENTER", 0, 56)
	e.title = Style.Text(e, 28, "text", "title")
	e.title:SetPoint("CENTER", 0, 12)
	e.text = Style.Text(e, 15, "muted", nil, 440, true)
	e.text:SetJustifyH("CENTER")
	e.text:SetPoint("TOP", e.title, "BOTTOM", 0, -10)
	-- The wait before a reserve is given back is counted down in the bottom strip.
	p:SetScript("OnUpdate", function(self, elapsed)
		if not (hint and hint.wait) then return end
		self.tick = (self.tick or 0) + elapsed
		if self.tick < 1 then return end
		self.tick = 0
		M.Refresh()
	end)
	return p
end

-- why is the reason there is nothing to pick from: a title and a sentence; nil when the list is there. A list closed
-- with reserves of the player's stays in sight.
local function nothing(c)
	local raid = c.raid
	if (raid.sr or 0) == 0 then return L.RESERVES_OFF, L.RESERVES_OFF_TEXT end
	if #(raid.loot or {}) == 0 then return L.RESERVES_NO_LIST, L.RESERVES_NO_LIST_TEXT end
	if raid.status ~= "open" and #c.shown.reserves == 0 and (raid.starts or 0) > time() + 12 * 3600 then
		return L.RESERVES_NOT_YET, L.RESERVES_NOT_YET_TEXT
	end
end

function reserves.fill(c)
	local p, raid = reserves.frame, c.raid
	local title, text = nothing(c)
	p.list:SetShown(title == nil)
	p.empty:SetShown(title ~= nil)
	if title then
		p.empty.title:SetText(title)
		p.empty.text:SetText(text)
		return
	end
	local q, held = p.list, {}
	for _, id in ipairs(c.shown.reserves) do held[id] = true end
	q.title:SetText(L.RESERVES_TITLE)
	q.count:SetText(string.format(L.OF, #c.shown.reserves, raid.sr or 0))
	q.fit:Refresh()
	-- The bosses killed already this week, and whether a reserve is on one of them: its item drops for others only.
	local dead, n, till
	if addon.Kill then dead, n, till = addon.Kill.Dead(raid) end
	q.dead:SetText(dead and string.format(L.BOSSES_DEAD, n, #raid.loot) or "")
	local lost, live = false, {}
	for i, x in ipairs(raid.loot) do
		for _, id in ipairs(x.items or {}) do live[id] = live[id] or not (dead and dead[i]) end
	end
	for id in pairs(held) do lost = lost or live[id] == false end
	local closed = raid.status ~= "open" and L.RESERVES_LATE or not coming(c) and L.RESERVES_ANSWER_FIRST or nil
	q.picker:Set(raid, held, {
		live = raid.status == "open" and c.can and coming(c), class = highlight() and playerClass() or nil,
		wants = function(id) return wants(raid, id) end,
		dead = dead, till = till,
		note = closed or lost and L.RESERVE_LOST or (raid.locks or 0) > 0 and string.format(L.RESERVES_UNTIL, M.When(raid.locks)) or nil,
		color = (closed or lost) and "warn" or "dim",
	})
end

-- 4. The outcome --------------------------------------------------------------------------------------------------------------

local outcome = { icon = "raid", title = L.TAB_OUTCOME, foot = foot }

function outcome.value(c)
	if c.wizard then return L.OUTCOME_LAST end
	return c.shown.status and L.OUTCOME_VALUES[c.shown.status] or L.VALUE_NONE
end

local MINE_W, NEXT_H = 268, 56

function outcome.build(parent)
	local p = CreateFrame("Frame", nil, parent)
	p.mark = CreateFrame("Frame", nil, p)
	p.mark:SetSize(42, 42)
	p.mark:SetPoint("TOPLEFT")
	p.disc = Style.Round(p.mark, p.mark, "good", 1, 21, "BACKGROUND")
	p.icon = Style.Icon(p.mark, "check", 24, "bg", "OVERLAY")
	p.icon:SetPoint("CENTER")
	p.title = Style.Text(p, 28, "text", "title", PW - 60)
	p.title:SetPoint("TOPLEFT", 56, 4)
	p.line = Style.Text(p, 14, "muted", nil, PW - 60)
	p.line:SetPoint("TOPLEFT", 56, -33)

	local mine = Style.Card(p, MINE_W, 100)
	mine:SetPoint("TOPLEFT", 0, -58)
	p.mine = mine
	mine.title = Style.Text(mine, 14, "text", "bold")
	mine.title:SetPoint("TOPLEFT", 14, -12)
	mine.title:SetText(L.MY_RESERVES)
	mine.slots = Style.Pool(function()
		local b = CreateFrame("Button", nil, mine)
		b:SetSize(MINE_W - 28, 48)
		b.icon = Style.ItemIcon(b, 38)
		b.icon:SetPoint("LEFT")
		b.name = Style.Text(b, 14, "epic", "bold", MINE_W - 80)
		b.name:SetPoint("TOPLEFT", 49, -6)
		b.who = Style.Text(b, 12, "muted", nil, MINE_W - 80)
		b.who:SetPoint("BOTTOMLEFT", 49, 6)
		Style.ItemHover(b, function() return b.id and { id = b.id, link = b.link } end)
		b:SetScript("OnClick", function(self) self:ModifiedClick() end)
		return b
	end)
	mine.more = Style.Button(mine, L.PICK_MORE, MINE_W - 28, 42, function() M.Go(RESERVES) end, "line", "plus")
	mine.none = Style.Text(mine, 13, "muted", nil, MINE_W - 28, true)

	local team = Style.Card(p, PW - MINE_W - 10, 100)
	team:SetPoint("TOPLEFT", MINE_W + 10, -58)
	p.team = team
	team.title = Style.Text(team, 14, "text", "bold")
	team.title:SetPoint("TOPLEFT", 14, -12)
	team.title:SetText(L.WHO_GOES)
	team.count = Style.Text(team, 14, "text", "bold")
	team.count:SetPoint("TOPRIGHT", -14, -12)
	local w = (PW - MINE_W - 10 - 28 - 14) / 2
	team.left = M.RoleList(team, w, 100)
	team.left:SetPoint("TOPLEFT", 14, -36)
	team.right = M.RoleList(team, w, 100)
	team.right:SetPoint("TOPLEFT", 14 + w + 14, -36)
	team.none = Style.Text(team, 13, "muted", nil, PW - MINE_W - 40, true)
	team.none:SetPoint("TOPLEFT", 14, -40)
	team.none:SetText(L.TEAM_UNKNOWN)

	p.back = Style.Button(p, L.COME_AFTER_ALL, nil, 40, function() choose("yes") end, "plain")
	p.back:SetPoint("TOPLEFT", 0, -66)

	local nx = Style.Card(p, PW, NEXT_H, 0.86)
	nx:SetPoint("BOTTOMLEFT")
	p.next = nx
	nx.thumb = nx:CreateTexture(nil, "ARTWORK")
	nx.thumb:SetSize(68, 40)
	nx.thumb:SetPoint("LEFT", 8, 0)
	Style.Mask(nx, nx.thumb)
	nx.name = Style.Text(nx, 14, "text", "bold", PW - 240)
	nx.name:SetPoint("TOPLEFT", 89, -11)
	nx.when = Style.Text(nx, 13, "warn", nil, PW - 240)
	nx.when:SetPoint("BOTTOMLEFT", 89, 10)
	nx.go = Style.Button(nx, L.ANSWER_NEXT, nil, 38, function() M.PickRaid(nx.id) end, "line")
	nx.go:SetPoint("RIGHT", -9, 0)
	return p
end

-- nextRaid is the soonest other raid the player has not answered.
local function nextRaid(c)
	for _, r in ipairs(c.raids) do
		if r.id ~= c.raid.id and (r.starts or 0) > time() and Core.Shown(c.view.member, r).status == nil then return r end
	end
end

function outcome.fill(c)
	local p, raid, shown = outcome.frame, c.raid, c.shown
	local status = shown.status or "none"
	local goes = coming(c)
	p.disc:SetColor(status == "yes" and "good" or goes and "warn" or "dim", 1)
	p.icon:SetTexture(Style.IconPath(goes and "check" or status == "no" and "close" or "clock"))
	p.title:SetText(L.OUTCOME_TITLES[status])
	p.line:SetText(status == "no" and L.OUTCOME_NO_TEXT or M.Long(raid.starts)
		.. (shown.spec and ", " .. L.SPECS[shown.spec] or ""))
	p.back:SetShown(status == "no" and c.can)
	p.mine:SetShown(goes)
	p.team:SetShown(status ~= "no")
	p.team:ClearAllPoints()
	p.team:SetPoint("TOPLEFT", goes and MINE_W + 10 or 0, -58)

	local nx = c.can and nextRaid(c) or nil
	p.next:SetShown(nx ~= nil)
	if nx then
		p.next.id = nx.id
		p.next.thumb:SetTexture(Art.Thumb(nx))
		p.next.thumb:SetShown(Art.Thumb(nx) ~= nil)
		p.next.name:SetText(M.Titled(M.Name(nx), nx))
		p.next.when:SetText(string.format(L.NEXT_RAID, M.When(nx.starts)))
	end
	local room = PH - 58 - (nx and NEXT_H + 10 or 0)

	if goes then
		local m, y, n = p.mine, 38, #shown.reserves
		for i, id in ipairs(shown.reserves) do
			local b = m.slots:Get(i)
			local name, quality, link = Items.Of(raid, id)
			local others = wants(raid, id)
			b.id, b.link = id, link
			b.icon:Set(id)
			b.name:SetText(name)
			b.name:SetColor(Style.QualityColor(quality))
			b.who:SetText(#others > 0 and string.format(L.ALSO_WANTS, table.concat(others, ", ")) or L.NOBODY_ELSE)
			b:ClearAllPoints()
			b:SetPoint("TOPLEFT", 14, -y)
			y = y + 52
		end
		m.slots:Rest(n)
		local free = raid.status == "open" and n < (raid.sr or 0) and nothing(c) == nil
		m.more:SetShown(free)
		if free then
			m.more:SetText(n == 0 and L.PICK_FIRST or L.PICK_MORE)
			m.more:ClearAllPoints()
			m.more:SetPoint("TOPLEFT", 14, -(y + 2))
			y = y + 50
		end
		m.none:SetText(n == 0 and not free and (nothing(c) or L.RESERVES_LATE) or "")
		if n == 0 and not free then
			m.none:ClearAllPoints()
			m.none:SetPoint("TOPLEFT", 14, -y)
			y = y + 34
		end
		m:SetHeight(y + 8)
	end

	if status ~= "no" then
		local t = p.team
		local known = type(raid.team) == "table"
		local groups, n = M.People(raid.team)
		t.count:SetText(known and M.Of(n, Art.Size(raid)) or "")
		t.none:SetShown(not known)
		t.left:SetShown(known)
		t.right:SetShown(known)
		if known then
			local rows = math.max(#groups.tank + #groups.healer + 2, #groups.dps + 1)
			local h = math.min(room - 46, rows * 27 + 12)
			t.left:Resize(t.left:GetWidth(), h)
			t.right:Resize(t.right:GetWidth(), h)
			t.left:Set({ { icon = "tank", title = L.ROLE_GROUPS.tank, people = groups.tank },
				{ icon = "healer", title = L.ROLE_GROUPS.healer, people = groups.healer } })
			t.right:Set({ { icon = "dps", title = L.ROLE_GROUPS.dps, people = groups.dps } })
			t:SetHeight(h + 46)
		else
			t:SetHeight(84)
		end
	end
end

M.Pages("mine", { answer, spec, reserves, outcome })
