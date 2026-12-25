-- The craft orders window (/cr craft, the hammer in the main window's title bar), everyone's, in three columns: the
-- search of the guild's crafts catalog, which searches as the player types; the recipe picked, with what it needs, who
-- makes it, a note and the button that orders it; and the orders made to the player, with their answers, over the
-- player's own. CraftGame.lua does the work (through an officer's addon with CR Sidekick for a member).
local _, addon = ...
local Core, L, Style, Items = addon.CraftCore, addon.L, addon.Style, addon.Items
local UI = {}
addon.CraftUI = UI

local W, H, PAD = 960, 640, 14
local LW, RW = 296, 280 -- the side columns; the middle has the rest
local LIN, RIN = LW - 2 * PAD, RW - 2 * PAD
local MPAD = 18
local MW = W - LW - RW - 2 * MPAD
local BODY = H - Style.BAR
local REAGENTS = 7 -- rows of what a recipe needs at most
-- The search as the player types: once the typing pauses (longer for a member, whose search goes to an officer as an
-- addon message), from two letters or an item id.
local LIVE_WAIT, LIVE_WAIT_MEMBER, LIVE_MIN = 0.25, 0.7, 2
local STATUS_COLORS = { open = "warn", accepted = "sr", done = "mint", declined = "rose", cancelled = "dim" }
local f -- the window, made when first shown
-- picked: the result whose order is being made, crafter its crafter chosen; notice: what came of the last order, {
-- text, good }, until the next search or pick.
local picked, crafter, notice

local function Craft() return addon.Craft end
local function windows() return addon.Options.Get().windows end

local function classOf(name)
	local e = addon.Signup.RosterEntry(name)
	return e and e.class
end

-- itemInfo is what the client knows of an item: { name, link, quality, level }; an item it does not know yet is asked
-- for, and GET_ITEM_INFO_RECEIVED refreshes the window.
local function itemInfo(id)
	if type(id) ~= "number" or id <= 0 then return {} end
	local safe = addon.Loot.Safe
	local name, link, quality, level = safe((C_Item and C_Item.GetItemInfo) or GetItemInfo, id)
	if not name and C_Item and C_Item.RequestLoadItemDataByID then safe(C_Item.RequestLoadItemDataByID, id) end
	return { name = name, link = link, quality = quality, level = level }
end

-- recipeName is a recipe's name as the client has its item, else the site's; its colour.
local function recipeName(r, info)
	local name = info.name or r.name ~= "" and r.name or r.nameEn or "?"
	return name, info.quality and Style.QualityColor(info.quality) or "text"
end

local function profession(item)
	local name = item.professionName
	if not name or name == "" then name = Craft().ProfessionName(item.profession) end
	return name or ""
end

-- makers are a recipe's crafters but the player: { name, slug, skill }.
local function makers(r)
	local out, me = {}, Craft().View().me
	for _, c in ipairs(r.crafters or {}) do
		if not Core.Same(c.name, me) then out[#out + 1] = c end
	end
	return out
end

local function crafterName(r, slug)
	for _, c in ipairs(r.crafters or {}) do
		if c.slug == slug then return c.name end
	end
end

-- Orders in words --------------------------------------------------------------------------------------------------------

-- status is where an order stands: a word and its colour. What did not get to the site yet is told as the player's
-- answer all the same: the way there is the officers' business.
local function status(item)
	if item.state == "refused" then return L.CRAFT_STATE.refused, "rose" end
	if item.id == 0 then return item.state == "pending" and L.CRAFT_STATE.pending or L.CRAFT_STATUS.open, "warn" end
	local st = item.move and item.move.state ~= "refused" and item.move.Status or item.status
	return L.CRAFT_STATUS[st] or st or "?", STATUS_COLORS[st] or "muted"
end

-- detail is an order's second line: where it stands, with whom, the note, and why it was refused.
local function detail(item, who, prefix)
	local word, color = status(item)
	local parts = { prefix .. Style.ClassText(who or "?", classOf(who)) }
	if (item.note or "") ~= "" then parts[#parts + 1] = string.format(L.QUOTED, item.note) end
	local why = item.state == "refused" and item.why or item.move and item.move.state == "refused" and item.move.why
	if why then parts[#parts + 1] = Style.Color("rose", L.CRAFT_WHY[why] or tostring(why)) end
	return Style.Color(color, word) .. ", " .. table.concat(parts, ", ")
end

-- mineActions are the buttons of one of the player's orders: cancel one on the site while its status allows it (and
-- no cancel is on its way), take back one off the site that no officer keeps.
local function mineActions(item, view)
	if item.id > 0 then
		if Core.Allowed(item.order, "cancelled", view.me) and not (item.move and item.move.Status == "cancelled") then
			return { { L.CRAFT_CANCEL, "ghost", function() Craft().Move(item.id, "cancelled") end } }
		end
		return {}
	end
	if item.key and (item.state == "pending" or item.state == "refused" or item.state == "saved") then
		return { { item.state == "refused" and L.CRAFT_REMOVE or L.CRAFT_CANCEL, "ghost",
			function() Craft().Withdraw(item.key) end } }
	end
	return {}
end

-- toMeActions are the answers an order made to the player allows: take it, mark it done, decline it; not the one on
-- its way already. «Сделано» comes once the order is taken, on the site or by a «Взять» on its way (the site takes
-- done from open too, so the two merged in one record still land), so an order has two buttons at most.
local function toMeActions(item, view)
	local out = {}
	if item.id == 0 then return out end
	local taken = (item.order and item.order.status == "accepted") or (item.move and item.move.Status == "accepted")
	for _, a in ipairs({ { "accepted", L.CRAFT_ACCEPT, "gold" }, { "done", L.CRAFT_DONE, "gold" },
		{ "declined", L.CRAFT_DECLINE, "plain" } }) do
		local st = a[1]
		if (st ~= "done" or taken) and Core.Allowed(item.order, st, view.me) and not (item.move and item.move.Status == st) then
			out[#out + 1] = { a[2], a[3], function() Craft().Move(item.id, st) end }
		end
	end
	return out
end

-- Building ---------------------------------------------------------------------------------------------------------------

local function heading(parent, s, size)
	local fs = Style.Text(parent, size or 17, "text", "bold")
	fs:SetText(s)
	return fs
end

local function buildSearch()
	local p = CreateFrame("Frame", nil, f)
	p:SetSize(LIN, BODY - 2 * PAD)
	p:SetPoint("TOPLEFT", PAD, -(Style.BAR + PAD))
	f.search = p
	heading(p, L.CRAFT_SEARCH_HEADER):SetPoint("TOPLEFT")
	f.box = Style.Edit(p, LIN, 38, nil, nil, L.CRAFT_SEARCH_GHOST)
	f.box:SetMaxLetters(Core.QUERY_MAX)
	f.box:SetPoint("TOPLEFT", 0, -26)
	f.box:SetScript("OnEnterPressed", function(self)
		self:ClearFocus()
		UI.Search(self:GetText())
	end)
	f.box:SetScript("OnTextChanged", function(_, user)
		if user then UI.Typed() end
	end)
	f.status = Style.Text(p, 12, "dim", nil, LIN, true)
	f.status:SetPoint("TOPLEFT", 0, -72)
	f.results = Style.Scroll(p, LIN, BODY - 2 * PAD - 110)
	f.results:SetPoint("TOPLEFT", 0, -110)
	local w = LIN - 8
	f.rows = Style.Pool(function()
		-- A click picks the recipe; a shift-click puts the item's link in the chat.
		local b = Style.Pick(f.results.child, w, 50, function(self)
			if self:ModifiedClick() then return end
			UI.Pick(self.result)
		end)
		b:SetGround("raised", 0.82, 0.1)
		b.icon = Style.ItemIcon(b, 34)
		b.icon:SetPoint("LEFT", 8, 0)
		b.name = Style.Text(b, 14, "text", "bold", w - 62)
		b.name:SetPoint("TOPLEFT", 52, -8)
		b.who = Style.Text(b, 12, "dim", nil, w - 62)
		b.who:SetPoint("BOTTOMLEFT", 52, 8)
		-- The game's own tooltip of the item, and what the recipe is (CraftRecipes.lua).
		Style.Tooltip(b, function(self, tt)
			local r = self.result
			if (r.item or 0) <= 0 or not pcall(tt.SetHyperlink, tt, "item:" .. r.item) then
				tt:AddLine(r.name ~= "" and r.name or r.nameEn or "?")
			end
			addon.CraftRecipes.AddTooltip(tt, r)
		end)
		function b:ModifiedClick()
			local link = self.result and itemInfo(self.result.item).link
			if not link or not IsModifiedClick or not IsModifiedClick() then return false end
			f.box:ClearFocus()
			if HandleModifiedItemClick then HandleModifiedItemClick(link) end
			return true
		end
		return b
	end)
end

local function buildOrder()
	local p = CreateFrame("Frame", nil, f)
	p:SetSize(MW, BODY - 2 * MPAD)
	p:SetPoint("TOPLEFT", LW + MPAD, -(Style.BAR + MPAD))
	f.order = p
	p.icon = Style.ItemIcon(p, 56)
	p.icon:SetPoint("TOPLEFT")
	p.name = Style.Text(p, 20, "text", "bold", MW - 70)
	p.name:SetPoint("TOPLEFT", 70, -8)
	p.about = Style.Text(p, 13, "muted", nil, MW - 70)
	p.about:SetPoint("TOPLEFT", 70, -34)
	local over = CreateFrame("Button", nil, p)
	over:SetPoint("TOPLEFT")
	over:SetSize(MW, 56)
	Style.ItemHover(over, function()
		return picked and (picked.item or 0) > 0 and { id = picked.item, link = itemInfo(picked.item).link } or nil
	end)
	over:SetScript("OnClick", function(self) self:ModifiedClick() end)
	p.needs = Style.Text(p, 13, "muted", "bold")
	p.needs:SetText(L.CRAFT_NEEDS)
	p.reagents = Style.Pool(function()
		local r = CreateFrame("Frame", nil, p)
		r:SetSize(MW, 34)
		r.rule = Style.Rule(r)
		r.rule:SetPoint("TOPLEFT")
		r.rule:SetPoint("TOPRIGHT")
		r.icon = Style.ItemIcon(r, 24)
		r.icon:SetPoint("LEFT")
		r.name = Style.Text(r, 14, "text", nil, MW - 90)
		r.name:SetPoint("LEFT", 34, 0)
		r.count = Style.Text(r, 14, "text", "bold")
		r.count:SetPoint("RIGHT")
		Style.ItemHover(r, function() return r.id and { id = r.id } end)
		return r
	end)
	p.whoHead = Style.Text(p, 13, "muted", "bold")
	p.whoHead:SetText(L.CRAFT_WHO)
	p.makers = Style.Scroll(p, MW + 8, 104)
	local cw = (MW - 14) / 3
	p.cards = Style.Pool(function()
		local b = Style.Pick(p.makers.child, cw, 48, function(self)
			crafter = self.slug
			UI.Refresh()
		end)
		b.name = Style.Text(b, 14, "text", "bold", cw - 20)
		b.name:SetPoint("TOPLEFT", 11, -8)
		b.skill = Style.Text(b, 12, "muted", nil, cw - 20)
		b.skill:SetPoint("BOTTOMLEFT", 11, 7)
		return b
	end)
	p.alone = Style.Text(p, 14, "warn", nil, MW, true)
	p.alone:SetText(L.CRAFT_NO_CRAFTER)
	p.noteHead = Style.Text(p, 13, "muted", "bold")
	p.noteHead:SetText(L.CRAFT_NOTE)
	p.note = Style.Edit(p, MW, 38, nil, nil, L.CRAFT_NOTE_GHOST)
	p.note:SetMaxLetters(Core.NOTE_MAX)
	p.go = Style.Button(p, L.CRAFT_ORDER, MW, 44, function() UI.Order() end, "gold")
	p.go:SetPoint("BOTTOMLEFT")
	-- What came of the order, or the way in: find a recipe first.
	local e = CreateFrame("Frame", nil, f)
	e:SetSize(MW, BODY - 2 * MPAD)
	e:SetPoint("TOPLEFT", LW + MPAD, -(Style.BAR + MPAD))
	f.none = e
	e.icon = Style.Icon(e, "craft", 36, "dim")
	e.icon:SetPoint("CENTER", 0, 64)
	e.title = Style.Text(e, 17, "text", "bold", MW - 20, true)
	e.title:SetJustifyH("CENTER")
	e.title:SetPoint("TOP", e, "CENTER", 0, 30)
	e.text = Style.Text(e, 14, "muted", nil, MW - 40, true)
	e.text:SetJustifyH("CENTER")
	e.text:SetPoint("TOP", e.title, "BOTTOM", 0, -8)
end

-- orderCard is an order in the right column: the item, where it stands, and its buttons.
local function orderCard(parent)
	local w = RIN - 8
	local c = Style.Card(parent, w, 60, 1, 10)
	c.icon = Style.ItemIcon(c, 34)
	c.icon:SetPoint("TOPLEFT", 11, -10)
	c.name = Style.Text(c, 14, "text", "bold", w - 66)
	c.name:SetPoint("TOPLEFT", 55, -9)
	c.line = Style.Text(c, 12, "soft", nil, w - 66, true)
	c.line:SetPoint("TOPLEFT", 55, -28)
	c.a = Style.Button(c, "", 60, 32, function() c.acts[1][3]() end)
	c.b = Style.Button(c, "", 60, 32, function() c.acts[2][3]() end)
	function c:Set(item, line, acts)
		-- An order names no item: its profession's icon stands for it.
		self.icon:SetTexture(addon.CraftRecipes.ProfessionIcon(item.profession))
		self.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
		self.name:SetText(item.name ~= "" and item.name or "?")
		self.line:SetText(line)
		local y = 34 + math.max(16, math.ceil(self.line:GetStringHeight() or 16))
		y = math.max(54, y)
		self.acts = acts
		local bw = #acts > 1 and (w - 28) / 2 or w - 22
		for i, b in ipairs({ self.a, self.b }) do
			local a = acts[i]
			b:SetShown(a ~= nil)
			if a then
				b:SetWidth(bw)
				b:SetLook(a[2])
				b:SetText(a[1])
				b:ClearAllPoints()
				b:SetPoint("TOPLEFT", 11 + (i - 1) * (bw + 6), -y)
			end
		end
		if #acts > 0 then y = y + 40 end
		self:SetHeight(y + 2)
		return y + 2
	end
	return c
end

local function buildLists()
	local s = Style.Scroll(f, RIN, BODY - 2 * PAD)
	s:SetPoint("TOPRIGHT", -PAD, -(Style.BAR + PAD))
	f.lists = s
	s.toMe = heading(s.child, L.CRAFT_TOME_HEADER)
	s.mine = heading(s.child, L.CRAFT_MINE_HEADER)
	s.toMeNone = Style.Text(s.child, 13, "dim", nil, RIN - 10, true)
	s.mineNone = Style.Text(s.child, 13, "dim", nil, RIN - 10, true)
	s.toMeCards = Style.Pool(function() return orderCard(s.child) end)
	s.mineCards = Style.Pool(function() return orderCard(s.child) end)
end

local function create()
	f = CreateFrame("Frame", "CRCraftWindow", UIParent)
	f:SetSize(W, H)
	Style.Window(f, L.TAB_CRAFT, { moved = function(frame) windows().craft = Style.Position(frame) end })
	Style.Place(f, windows().craft, { "CENTER", 0, 20 })
	f:Hide()
	for _, x in ipairs({ LW, W - RW }) do
		local line = Style.Fill(f, "white", 0.09, "BORDER", 0, false)
		line:SetWidth(1)
		line:SetPoint("TOPLEFT", x, -Style.BAR)
		line:SetPoint("BOTTOMLEFT", x, 1)
	end
	buildSearch()
	buildOrder()
	buildLists()
	-- Each showing asks for the player's orders.
	f:SetScript("OnShow", function()
		UI.Refresh()
		Craft().Opened()
	end)
end

-- A shift-click on an item while the search field is active searches by that item.
if type(hooksecurefunc) == "function" and type(ChatEdit_InsertLink) == "function" then
	hooksecurefunc("ChatEdit_InsertLink", function(link)
		if not f or not f:IsShown() or not f.box:HasFocus() then return end
		if type(link) ~= "string" or not link:find("item:%d") then return end
		f.box:SetText(link:match("%[(.-)%]") or "")
		f.box:ClearFocus()
		UI.Search(link)
	end)
end

-- The window's calls -----------------------------------------------------------------------------------------------------

function UI.Shown()
	return f ~= nil and f:IsShown() and true or false
end

function UI.Show()
	if not f then create() end
	if f:IsShown() then UI.Refresh() else f:Show() end
	f:Raise()
end

function UI.Toggle()
	if UI.Shown() then f:Hide() else UI.Show() end
end

function UI.Frame()
	return f
end

-- ToAnswer is how many orders made to the player wait for their answer (the main window's badge).
function UI.ToAnswer()
	return Craft() and Core.Waiting(Craft().View()) or 0
end

-- letters counts a text's characters, not its bytes (Cyrillic takes two).
local function letters(s)
	return #(s:gsub("[\128-\191]", ""))
end

local typed = 0 -- the keystrokes so far: only the last one's timer searches

-- Typed follows the search field as the player types: once the typing pauses, it searches what is there (from two
-- letters or an item id), and an emptied field drops the results.
function UI.Typed()
	typed = typed + 1
	local mine = typed
	local function go()
		if mine ~= typed or not UI.Shown() then return end
		local s = f.box:GetText() or ""
		local text, item = Core.Query(s)
		local cur = Craft().View().search
		if text == "" and item <= 0 then
			if cur then UI.Search("") end
			return
		end
		if item <= 0 and letters(text) < LIVE_MIN then return end
		if cur and cur.text == text and cur.item == item and cur.state ~= "timeout" then return end
		UI.Search(s)
	end
	local wait = Craft().View().relay and LIVE_WAIT or LIVE_WAIT_MEMBER
	if C_Timer and type(C_Timer.After) == "function" then C_Timer.After(wait, go) else go() end
end

-- Search searches the catalog (CraftGame.Search) for what the player typed or a link, showing it in the field.
function UI.Search(s)
	typed = typed + 1 -- a search now: the one waiting for the typing to pause is not needed
	notice = nil
	if f and not f.box:HasFocus() and type(s) == "string" and not s:find("item:%d") then f.box:SetText(s) end
	if f then f.results:Go(0) end
	Craft().Search(s)
end

-- Pick starts the order of a result: its first crafter other than the player is chosen.
function UI.Pick(r)
	picked, notice = r, nil
	local first = makers(r)[1]
	crafter = first and first.slug or nil
	if f then
		f.order.note:SetText("")
		f.order.makers:Go(0)
	end
	UI.Refresh()
end

-- Order orders the recipe picked from the crafter chosen, with the note typed.
function UI.Order()
	if not picked then return end
	local r = picked
	f.order.note:ClearFocus()
	local ok, why = Craft().Order(r, crafter, f.order.note:GetText())
	if ok then
		picked = nil
		notice = { good = true, text = string.format(L.CRAFT_ORDERED, recipeName(r, itemInfo(r.item)),
			crafterName(r, crafter) or crafter or "?") }
	else
		notice = { text = L.CRAFT_WHY[why] or tostring(why) }
	end
	UI.Refresh()
end

-- Refresh ------------------------------------------------------------------------------------------------------------------

-- searchStatus is the line under the search field.
local function searchStatus(view)
	local s = view.search
	if view.relay and view.recipes == 0 then return L.CRAFT_NO_CATALOG, "warn" end
	if not s then
		if view.relay or view.officer then return L.CRAFT_SEARCH_HINT end
		return L.CRAFT_NO_OFFICER, "warn"
	end
	if s.state == "none" then return L.CRAFT_NO_OFFICER, "warn" end
	if s.state == "asking" then return L.CRAFT_ASKING end
	if s.state == "timeout" then return L.CRAFT_TIMEOUT, "warn" end
	if s.total == 0 then return L.CRAFT_NOTHING, "warn" end
	if s.total > #s.results then return string.format(L.CRAFT_FOUND_MORE, #s.results, s.total) end
	return string.format(L.CRAFT_FOUND, s.total)
end

local function refreshSearch(view)
	local text, color = searchStatus(view)
	f.status:SetText(text)
	f.status:SetColor(color or "dim")
	local s = view.search
	local list = s and s.state == "done" and s.results or {}
	for i, r in ipairs(list) do
		local b = f.rows:Get(i)
		local info = itemInfo(r.item)
		local name, tone = recipeName(r, info)
		b.result = r
		b.icon:Set(r.item)
		b.name:SetText(name)
		b.name:SetColor(tone)
		local who = {}
		for _, c in ipairs(r.crafters or {}) do who[#who + 1] = c.name end
		b.who:SetText(table.concat(who, ", "))
		b:SetPicked(picked ~= nil and (r == picked or r.id ~= nil and r.id == picked.id))
		b:ClearAllPoints()
		b:SetPoint("TOPLEFT", 0, -(i - 1) * 55)
	end
	f.rows:Rest(#list)
	f.results:SetContent(#list * 55)
end

local function refreshOrder(view)
	local p = f.order
	p:SetShown(picked ~= nil)
	f.none:SetShown(picked == nil)
	if not picked then
		local good = notice and notice.good
		f.none.icon:SetTexture(Style.IconPath(good and "check" or "craft"))
		f.none.icon:SetVertexColor(Style.RGB(good and "mint" or "dim"))
		f.none.title:SetText(good and notice.text or L.CRAFT_PICK_TITLE)
		f.none.title:SetColor(good and "mint" or "text")
		f.none.text:SetText(good and L.CRAFT_ORDERED_HINT or L.CRAFT_PICK_HINT)
		return
	end
	local s = view.search
	local info = itemInfo(picked.item)
	local name, tone = recipeName(picked, info)
	p.icon:Set(picked.item)
	p.name:SetText(name)
	p.name:SetColor(tone)
	local about = { profession({ profession = picked.profession,
		professionName = s and s.professions[picked.profession] }) }
	local kind = (picked.item or 0) > 0 and Items.Kind(picked.item) or ""
	if kind ~= "" then about[#about + 1] = kind end
	if (info.level or 0) > 1 then about[#about + 1] = string.format(L.CRAFT_ILVL, info.level) end
	p.about:SetText(table.concat(about, " · "))

	local y = 74
	local needs = addon.CraftRecipes.Reagents(picked)
	p.needs:SetShown(#needs > 0)
	if #needs > 0 then
		p.needs:ClearAllPoints()
		p.needs:SetPoint("TOPLEFT", 0, -y)
		y = y + 20
	end
	local n = math.min(#needs, REAGENTS)
	for i = 1, n do
		local r, it = p.reagents:Get(i), needs[i]
		r.id = it.id
		r.icon:Set(it.id)
		r.name:SetText(itemInfo(it.id).name or string.format(L.ITEM, it.id))
		r.count:SetText(tostring(it.count))
		r:ClearAllPoints()
		r:SetPoint("TOPLEFT", 0, -y)
		y = y + 34
	end
	p.reagents:Rest(n)
	if n > 0 then y = y + 14 end

	p.whoHead:ClearAllPoints()
	p.whoHead:SetPoint("TOPLEFT", 0, -y)
	y = y + 22
	local list, cw = makers(picked), (MW - 14) / 3
	for i, c in ipairs(list) do
		local b = p.cards:Get(i)
		b.slug = c.slug
		b.name:SetText(c.name)
		b.name:SetTextColor(Style.RGB(Style.ClassColor(classOf(c.name))))
		b.skill:SetText((c.skill or 0) > 0 and string.format(L.CRAFT_SKILL, c.skill) or "")
		b:SetPicked(c.slug == crafter)
		b:ClearAllPoints()
		b:SetPoint("TOPLEFT", (i - 1) % 3 * (cw + 7), -math.floor((i - 1) / 3) * 55)
	end
	p.cards:Rest(#list)
	p.makers:SetShown(#list > 0)
	p.alone:SetShown(#list == 0)
	p.makers:ClearAllPoints()
	p.makers:SetPoint("TOPLEFT", 0, -y)
	p.alone:ClearAllPoints()
	p.alone:SetPoint("TOPLEFT", 0, -y)
	local rows = math.ceil(#list / 3)
	p.makers:Resize(MW + 8, math.max(1, math.min(2, rows)) * 55 - 7)
	p.makers:SetContent(rows * 55 - 7)
	y = y + math.max(1, math.min(2, rows)) * 55 + 8

	p.noteHead:SetShown(#list > 0)
	p.note:SetShown(#list > 0)
	p.noteHead:ClearAllPoints()
	p.noteHead:SetPoint("TOPLEFT", 0, -y)
	p.note:ClearAllPoints()
	p.note:SetPoint("TOPLEFT", 0, -(y + 21))
	if notice then
		p.alone:SetShown(true)
		p.alone:SetText(notice.text)
		p.alone:ClearAllPoints()
		p.alone:SetPoint("BOTTOMLEFT", p.go, "TOPLEFT", 0, 10)
	else
		p.alone:SetText(L.CRAFT_NO_CRAFTER)
	end
	local who = crafterName(picked, crafter)
	p.go:SetText(who and string.format(L.CRAFT_ORDER_FROM, who) or L.CRAFT_ORDER)
	p.go:SetEnabled(who ~= nil)
end

local function refreshLists(view)
	local s, y = f.lists, 0
	local known = view.relay or view.at ~= nil
	local function put(w, h)
		w:ClearAllPoints()
		w:SetPoint("TOPLEFT", 0, -y)
		y = y + h
	end
	local function part(head, items, cards, none, empty, line, actions)
		put(head, 28)
		none:SetShown(#items == 0)
		if #items == 0 then
			none:SetText(known and empty or L.CRAFT_UNKNOWN)
			put(none, math.max(18, math.ceil(none:GetStringHeight() or 18)) + 8)
		end
		for i, item in ipairs(items) do
			local c = cards:Get(i)
			put(c, c:Set(item, line(item), actions(item, view)) + 8)
		end
		cards:Rest(#items)
		y = y + 10
	end
	part(s.toMe, view.toMe, s.toMeCards, s.toMeNone, L.CRAFT_TOME_EMPTY,
		function(item) return detail(item, item.forName, L.CRAFT_FOR) end, toMeActions)
	part(s.mine, view.mine, s.mineCards, s.mineNone, L.CRAFT_MINE_EMPTY,
		function(item) return detail(item, item.crafterName, L.CRAFT_FROM) end, mineActions)
	s:SetContent(y)
end

function UI.Refresh()
	if not UI.Shown() then return end
	local view = Craft().View()
	refreshSearch(view)
	refreshOrder(view)
	refreshLists(view)
end

-- An item's data arrived from the server: the window shows it (once for a burst).
local itemRefresh = false
local events = CreateFrame("Frame")
events:RegisterEvent("GET_ITEM_INFO_RECEIVED")
events:SetScript("OnEvent", function()
	if itemRefresh or not UI.Shown() then return end
	itemRefresh = true
	local function go()
		itemRefresh = false
		UI.Refresh()
	end
	if C_Timer and type(C_Timer.After) == "function" then C_Timer.After(0.3, go) else go() end
end)
