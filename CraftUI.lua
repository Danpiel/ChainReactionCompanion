-- The Craft tab of the Chain Reaction window (/cr craft), everyone's: on the left the search of the guild's crafts
-- catalog, which searches as the player types, and the recipes found, each with the item it makes (icon, name in its
-- quality's colour, slot or kind, item level, the game's tooltip); on the right the order of the recipe picked (the
-- crafter, a note), the player's orders, and the orders made to them with the answers their status allows.
-- CraftGame.lua does the work (through an officer's addon with CR Sidekick for a member); LootUI.lua owns the window
-- and its tabs; the texts are Locale.lua's.
local _, addon = ...
local Core, L, Style = addon.CraftCore, addon.L, addon.Style
local UI = {}
addon.CraftUI = UI

local CL = 270 -- the search's column
local RX, RCW = CL + 14, Style.BW - CL - 28 -- the right side's left edge and width
local CW = RCW - 2 * Style.PAD -- a card's content
local RESULT_ROWS, RESULT_H, ORDER_ROWS, ROW_H = Style.Rows(6, 60), 56, Style.Rows(3, 60), 30
local ICON = 34 -- a result's item icon
-- The search as the player types: once the typing pauses (longer for a member, whose search goes to an officer as an
-- addon message), from two letters or an item id.
local LIVE_WAIT, LIVE_WAIT_MEMBER, LIVE_MIN = 0.25, 0.7, 2
local CRAFTERS, CRAFTER_W, LABEL_W = 4, 92, 64
local ACT_W = 72
local STATUS_COLORS = { open = "warn", accepted = "info", done = "good", declined = "bad", cancelled = "dim" }
local v -- the view, made when first shown
-- picked: the result whose order is being made, crafter its crafter chosen; notice: a line for the search card until
-- the next search or pick; offsets: how far each list is scrolled.
local picked, crafter, notice
local offsets = { results = 0, mine = 0, toMe = 0 }

local function Craft()
	return addon.Craft
end

local function text(parent, font, width, color)
	return Style.Text(parent, font, width, color)
end

-- itemInfo is what the client knows of an item: { name, link, quality, level, slot, kind, icon }; an item it does not
-- know yet is asked for, and GET_ITEM_INFO_RECEIVED refreshes the view.
local function itemInfo(id)
	if type(id) ~= "number" or id <= 0 then return {} end
	local safe = addon.Loot.Safe
	local name, link, quality, level, _, kind, sub, _, equip, icon = safe((C_Item and C_Item.GetItemInfo) or GetItemInfo, id)
	if not name and C_Item and C_Item.RequestLoadItemDataByID then safe(C_Item.RequestLoadItemDataByID, id) end
	local slot = type(equip) == "string" and equip ~= "" and _G[equip] or nil
	return { name = name, link = link, quality = quality, level = level, slot = type(slot) == "string" and slot or nil,
		kind = sub or kind, icon = icon or (C_Item and C_Item.GetItemIconByID and safe(C_Item.GetItemIconByID, id)) }
end

-- itemName is a recipe's item name in its quality's colour: the client's name, else the site's.
local function itemName(r, info)
	local name = info.name or (r.name ~= "" and r.name) or r.nameEn or "?"
	local c = type(ITEM_QUALITY_COLORS) == "table" and info.quality and ITEM_QUALITY_COLORS[info.quality]
	if type(c) == "table" and type(c.hex) == "string" then return c.hex .. name .. "|r" end
	return Style.Color("gold", name)
end

-- kindLine is what a recipe's item is: the slot (and the kind, cloth or leather), the item level, the profession.
local function kindLine(info, prof)
	local parts = {}
	if info.slot then
		parts[1] = info.kind and info.kind ~= info.slot and (info.slot .. ", " .. info.kind) or info.slot
	elseif info.kind then
		parts[1] = info.kind
	end
	if (info.level or 0) > 1 then parts[#parts + 1] = string.format(L.CRAFT_ILVL, info.level) end
	if prof ~= "" then parts[#parts + 1] = prof end
	return table.concat(parts, " · ")
end

local function profession(item)
	local name = item.professionName
	if not name or name == "" then name = Craft().ProfessionName(item.profession) end
	return name or ""
end

-- stateText is where an order or answer off the site stands: waiting to go, with an officer, waiting for this
-- computer's /reload, refused.
local function stateText(state, officer)
	if state == "pending" then return Style.Color("warn", L.CRAFT_STATE.pending) end
	if state == "saved" then return Style.Color("info", L.CRAFT_STATE.saved) end
	if state == "refused" then return Style.Color("bad", L.CRAFT_STATE.refused) end
	return Style.Color("info", officer and string.format(L.CRAFT_STATE_AT, officer) or L.CRAFT_STATE.handed)
end

-- statusText is an order's status: the site's (and the player's answer on its way), or where it stands off the site.
local function statusText(item)
	if item.id == 0 then return stateText(item.state, item.officer) end
	local s = Style.Color(STATUS_COLORS[item.status] or "muted", L.CRAFT_STATUS[item.status] or item.status or "?")
	if item.move then
		s = s .. " · " .. string.format(L.CRAFT_MOVE, L.CRAFT_STATUS[item.move.Status] or item.move.Status,
			stateText(item.move.state, item.move.officer))
	end
	return s
end

local function crafterLine(r)
	local out = {}
	for _, c in ipairs(r.crafters or {}) do
		out[#out + 1] = addon.CraftRecipes.SkillText(r, c)
	end
	return table.concat(out, " · ")
end

-- Lists ----------------------------------------------------------------------------------------------------------------

local function scroller(list)
	return function(_, delta)
		offsets[list] = math.max(0, (offsets[list] or 0) - delta)
		UI.Refresh()
	end
end

-- orderRow is a row of the player's orders or of those made to them: two lines, and up to two buttons on the right.
local function orderRow(parent, prev, first, list)
	local row = CreateFrame("Frame", nil, parent)
	row:SetSize(CW, ROW_H)
	row:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, first and -6 or 0)
	row.name = text(row, "GameFontHighlightSmall", CW - ACT_W - 8)
	row.name:SetPoint("TOPLEFT", 0, -2)
	row.name:SetWordWrap(false)
	row.detail = text(row, "GameFontHighlightSmall", CW - ACT_W - 8, "dim")
	row.detail:SetPoint("BOTTOMLEFT", 0, 3)
	row.detail:SetWordWrap(false)
	local function act(self)
		if self.action then self.action() end
	end
	row.a = Style.Button(row, "", ACT_W, act, nil, 20)
	row.a:SetPoint("RIGHT", 0, 0)
	row.b = Style.Button(row, "", ACT_W, act, nil, 20)
	row.b:SetPoint("RIGHT", row.a, "LEFT", -4, 0)
	row:EnableMouseWheel(true)
	row:SetScript("OnMouseWheel", scroller(list))
	return row
end

-- setActions shows a row's buttons ({ { label, kind, action } }, at most two, the first rightmost) and fits its text
-- to them.
local function setActions(row, actions)
	for i, b in ipairs({ row.a, row.b }) do
		local a = actions[i]
		b.action = a and a.action or nil
		if a then
			b:SetText(a.label)
			b:SetLook(a.kind)
		end
		b:SetShown(a ~= nil)
	end
	local w = CW - #actions * (ACT_W + 4) - 4
	row.name:SetWidth(w)
	row.detail:SetWidth(w)
end

-- Building ---------------------------------------------------------------------------------------------------------------

-- card is a card on the right, h high under anchor (the side's top when nil), with a header.
local function card(icon, label, h, anchor)
	local c = Style.Box(v, RCW, h)
	if anchor then c:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -Style.GAP) else c:SetPoint("TOPLEFT", v, "TOPLEFT", RX, -12) end
	c.head = Style.Head(c, icon, label, CW)
	c.head:SetPoint("TOPLEFT", Style.PAD, -Style.PADY)
	return c
end

local function build(f)
	v = CreateFrame("Frame", nil, f.body)
	v:SetAllPoints(f.body)
	v:Hide()
	local rule = Style.Rule(v, true)
	rule:SetPoint("TOPLEFT", v, "TOPLEFT", CL, 0)
	rule:SetPoint("BOTTOMLEFT", v, "BOTTOMLEFT", CL, 0)

	-- The search, on the left: a field and its button, a status line, the recipes found.
	v.searchHeader = Style.Head(v, "craft", L.CRAFT_SEARCH_HEADER, CL - 20)
	v.searchHeader:SetPoint("TOPLEFT", 10, -10)
	Style.Info(v.searchHeader, L.CRAFT_HINT)
	v.searchHeader.right:SetPoint("RIGHT", -22, 0)
	v.box = Style.Edit(v, CL - 20, function() end)
	v.box:SetMaxLetters(Core.QUERY_MAX)
	v.box:SetPoint("TOPLEFT", v.searchHeader, "BOTTOMLEFT", 0, -8)
	v.box:SetScript("OnEnterPressed", function(self)
		self:ClearFocus()
		UI.Search(self:GetText())
	end)
	v.box:SetScript("OnTextChanged", function(self, user)
		if user then UI.Typed(self:GetText()) end
	end)
	v.status = text(v, "GameFontHighlightSmall", CL - 20, "dim")
	v.status:SetPoint("TOPLEFT", v.box, "BOTTOMLEFT", 0, -6)
	v.status:SetHeight(28)
	v.status:SetJustifyV("TOP")
	v.results = {}
	local prev = v.status
	for i = 1, RESULT_ROWS do
		-- A click picks the recipe; a shift-click puts the item's link in the chat.
		local row = Style.Item(v, CL - 20, RESULT_H - 4, function(self)
			local r = self.result
			if not r then return end
			local link = itemInfo(r.item).link
			if link and IsModifiedClick and IsModifiedClick("CHATLINK") and ChatEdit_InsertLink then
				v.box:ClearFocus()
				ChatEdit_InsertLink(link)
				return
			end
			UI.Pick(r)
		end)
		row:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, -4)
		row.icon = row:CreateTexture(nil, "ARTWORK")
		row.icon:SetSize(ICON, ICON)
		row.icon:SetPoint("LEFT", 8, 0)
		row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
		Style.Round(row, row.icon, Style.C.edge, 1, 4, "BORDER", 0, -1)
		local tw = CL - 20 - 8 - ICON - 8 - 8
		row.name = text(row, "GameFontHighlightSmall", tw)
		row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 8, 4)
		row.name:SetWordWrap(false)
		row.about = text(row, "GameFontHighlightSmall", tw, "muted")
		row.about:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -2)
		row.about:SetWordWrap(false)
		row.who = text(row, "GameFontHighlightSmall", tw, "dim")
		row.who:SetPoint("TOPLEFT", row.about, "BOTTOMLEFT", 0, -2)
		row.who:SetWordWrap(false)
		-- The game's own tooltip of the item, and who crafts it.
		Style.Tooltip(row, function(self, tt)
			local r = self.result
			if not r then return end
			if (r.item or 0) <= 0 or not pcall(tt.SetHyperlink, tt, "item:" .. r.item) then
				tt:AddLine(r.name ~= "" and r.name or r.nameEn or "?")
			end
			local who = crafterLine(r)
			if who ~= "" then
				tt:AddLine(" ")
				tt:AddLine(string.format(L.CRAFT_TT_CRAFTERS, who), 1, 1, 1, true)
			end
			addon.CraftRecipes.AddTooltip(tt, r)
		end)
		row:EnableMouseWheel(true)
		row:SetScript("OnMouseWheel", scroller("results"))
		v.results[i] = row
		prev = row
	end

	-- The order of the recipe picked: whom from, a note, the order itself; a hint until one is picked.
	local p = card("craft", "", 26 + 3 * 30 + 16 + 2 * Style.PADY)
	v.pick = p
	p.hint = text(p, "GameFontHighlightSmall", CW, "dim")
	p.hint:SetPoint("TOPLEFT", p.head, "BOTTOMLEFT", 0, -8)
	p.form = CreateFrame("Frame", nil, p)
	p.form:SetAllPoints(p)
	p.crafterLabel = Style.Label(p.form, L.CRAFT_CRAFTER, LABEL_W - 6)
	p.crafterLabel:SetPoint("TOPLEFT", p.head, "BOTTOMLEFT", 0, -6)
	p.crafters = {}
	for i = 1, CRAFTERS do
		local b = Style.Button(p.form, "", CRAFTER_W, function(self)
			crafter = self.slug
			UI.Refresh()
		end, nil, 24)
		b:SetPoint("LEFT", p.crafterLabel, "LEFT", LABEL_W + (i - 1) * (CRAFTER_W + 4), 0)
		p.crafters[i] = b
	end
	p.none = text(p.form, "GameFontHighlightSmall", CW - LABEL_W, "dim")
	p.none:SetPoint("LEFT", p.crafterLabel, "LEFT", LABEL_W, 0)
	p.noteLabel = Style.Label(p.form, L.CRAFT_NOTE, LABEL_W - 6)
	p.noteLabel:SetPoint("TOPLEFT", p.crafterLabel, "BOTTOMLEFT", 0, -6)
	p.note = Style.Edit(p.form, CW - LABEL_W, function() end)
	p.note:SetMaxLetters(Core.NOTE_MAX)
	p.note:SetPoint("LEFT", p.noteLabel, "LEFT", LABEL_W, 0)
	p.order = Style.Button(p.form, L.CRAFT_ORDER, 120, function() UI.Order() end, "primary", 24, "check")
	p.order:SetPoint("TOPLEFT", p.noteLabel, "BOTTOMLEFT", LABEL_W, -6)
	p.back = Style.Button(p.form, L.CRAFT_BACK, 90, function()
		picked = nil
		UI.Refresh()
	end, nil, 24, "undo")
	p.back:SetPoint("LEFT", p.order, "RIGHT", 6, 0)
	p.how = text(p.form, "GameFontHighlightSmall", CW - LABEL_W, "dim")
	p.how:SetPoint("TOPLEFT", p.order, "BOTTOMLEFT", 0, -5)
	p.how:SetWordWrap(false)

	-- The player's orders, newest first.
	local listH = 18 + 6 + ORDER_ROWS * ROW_H + 2 * Style.PADY
	local mine = card("awards", L.CRAFT_MINE_HEADER, listH, p)
	v.mineHeader = mine.head
	v.mineEmpty = text(mine, "GameFontHighlightSmall", CW, "dim")
	v.mineEmpty:SetPoint("TOPLEFT", v.mineHeader, "BOTTOMLEFT", 0, -8)
	v.mine = {}
	prev = v.mineHeader
	for i = 1, ORDER_ROWS do
		v.mine[i] = orderRow(mine, prev, i == 1, "mine")
		prev = v.mine[i]
	end

	-- The orders made to the player, newest first.
	local toMe = card("done", L.CRAFT_TOME_HEADER, listH, mine)
	v.toMeHeader = toMe.head
	v.toMeEmpty = text(toMe, "GameFontHighlightSmall", CW, "dim")
	v.toMeEmpty:SetPoint("TOPLEFT", v.toMeHeader, "BOTTOMLEFT", 0, -8)
	v.toMe = {}
	prev = v.toMeHeader
	for i = 1, ORDER_ROWS do
		v.toMe[i] = orderRow(toMe, prev, i == 1, "toMe")
		prev = v.toMe[i]
	end
end

-- A shift-click on an item while the search field is active searches by that item.
if type(hooksecurefunc) == "function" and type(ChatEdit_InsertLink) == "function" then
	hooksecurefunc("ChatEdit_InsertLink", function(link)
		if not v or not v:IsShown() or not v.box:HasFocus() then return end
		if type(link) ~= "string" or not link:find("item:%d") then return end
		v.box:SetText(link:match("%[(.-)%]") or "")
		v.box:ClearFocus()
		UI.Search(link)
	end)
end

-- The view's calls -------------------------------------------------------------------------------------------------------

-- Attach shows or hides the view in the window f, making it the first time; each showing asks for the player's orders.
function UI.Attach(f, shown)
	if shown and not v then build(f) end
	if not v then return end
	v:SetShown(shown)
	if shown and Craft() then Craft().Opened() end
end

function UI.Shown()
	return v ~= nil and v:IsShown()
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
		if mine ~= typed or not v or not v:IsShown() then return end
		local s = v.box:GetText() or ""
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
	picked, notice, offsets.results = nil, nil, 0
	if v and not v.box:HasFocus() and type(s) == "string" and not s:find("item:%d") then v.box:SetText(s) end
	Craft().Search(s)
end

-- Pick starts the order of a result: its first crafter other than the player is chosen.
function UI.Pick(r)
	picked, notice, crafter = r, nil, nil
	local me = Craft().View().me
	for _, c in ipairs(r.crafters or {}) do
		if not crafter and not Core.Same(c.name, me) then crafter = c.slug end
	end
	if v then v.pick.note:SetText("") end
	UI.Refresh()
end

-- Order orders the recipe picked from the crafter chosen, with the note typed.
function UI.Order()
	if not picked then return end
	local r = picked
	local ok, why = Craft().Order(r, crafter, v.pick.note:GetText())
	if ok then
		local name = crafter
		for _, c in ipairs(r.crafters or {}) do
			if c.slug == crafter then name = c.name end
		end
		picked, notice = nil, Style.Color("good", string.format(L.CRAFT_ORDERED, r.name or "?", name or "?"))
	else
		notice = Style.Color("bad", L.CRAFT_WHY[why] or tostring(why))
	end
	UI.Refresh()
end

-- Refresh ------------------------------------------------------------------------------------------------------------------

-- searchStatus is the search card's line.
local function searchStatus(view)
	local s = view.search
	if notice then return notice end
	if view.relay and view.recipes == 0 then return L.CRAFT_NO_CATALOG end
	if not s then return (view.relay or view.officer) and L.CRAFT_SEARCH_HINT or L.CRAFT_NO_OFFICER end
	if s.state == "none" then return L.CRAFT_NO_OFFICER end
	if s.state == "asking" then return string.format(L.CRAFT_ASKING, s.from or "?") end
	if s.state == "timeout" then return string.format(L.CRAFT_TIMEOUT, s.from or "?") end
	if s.total == 0 then return L.CRAFT_NOTHING end
	if s.total > #s.results then return string.format(L.CRAFT_FOUND_MORE, s.total, #s.results) end
	return string.format(L.CRAFT_FOUND, s.total)
end

local function refreshSearch(view)
	v.status:SetText(searchStatus(view))
	local s = view.search
	local list = s and s.state == "done" and s.results or {}
	v.status:SetHeight(#list > 0 and 28 or 0) -- with no results the hint may take the lines it needs
	v.pick.form:SetShown(picked ~= nil)
	v.pick.hint:SetShown(picked == nil)
	v.pick.head:SetText(picked and L.CRAFT_ORDER_HEADER or L.CRAFT_ORDER_HEADER_NONE)
	v.pick.hint:SetText(L.CRAFT_PICK_HINT)
	local most = math.max(0, #list - RESULT_ROWS)
	offsets.results = math.min(offsets.results, most)
	v.searchHeader.right:SetText(#list > RESULT_ROWS
		and string.format(L.CRAFT_SCROLL, offsets.results + 1, offsets.results + RESULT_ROWS, #list) or "")
	for i, row in ipairs(v.results) do
		local r = list[offsets.results + i]
		row.result = r or nil
		row:SetSelected(r ~= nil and picked ~= nil and (r == picked or (r.id ~= nil and r.id == picked.id)))
		if r then
			local prof = profession({ profession = r.profession, professionName = s.professions[r.profession] })
			local info = itemInfo(r.item)
			row.icon:SetTexture(info.icon or 134400)
			row.name:SetText(itemName(r, info))
			row.about:SetText(kindLine(info, prof))
			row.who:SetText(crafterLine(r))
			row:Show()
		else
			row:Hide()
		end
	end
	if not picked then return end
	local p, me = v.pick, view.me
	local prof = profession({ profession = picked.profession, professionName = s and s.professions[picked.profession] })
	p.head:SetText(string.format(L.CRAFT_ORDER_OF, itemName(picked, itemInfo(picked.item)))
		.. (prof ~= "" and Style.Color("dim", " · " .. prof) or ""))
	p.how:SetText(view.relay and L.CRAFT_PICK_RELAY or L.CRAFT_PICK_MEMBER)
	local shown = 0
	for _, c in ipairs(picked.crafters or {}) do
		if shown < CRAFTERS and not Core.Same(c.name, me) then
			shown = shown + 1
			local b = p.crafters[shown]
			b.slug = c.slug
			b:SetText(addon.CraftRecipes.SkillText(picked, c))
			b:SetLook(c.slug == crafter and "primary" or nil)
			b:Show()
		end
	end
	for i = shown + 1, CRAFTERS do p.crafters[i]:Hide() end
	p.none:SetText(shown == 0 and L.CRAFT_NO_CRAFTER or "")
	p.order:SetEnabled(shown > 0 and crafter ~= nil)
end

-- mineActions are the buttons of one of the player's orders: cancel one on the site while its status allows it (and
-- no cancel is on its way), take back one off the site that no officer keeps.
local function mineActions(item, view)
	if item.id > 0 then
		if Core.Allowed(item.order, "cancelled", view.me) and not (item.move and item.move.Status == "cancelled") then
			return { { label = L.CRAFT_CANCEL, kind = nil, action = function() Craft().Move(item.id, "cancelled") end } }
		end
		return {}
	end
	if item.key and (item.state == "pending" or item.state == "refused" or item.state == "saved") then
		return { { label = item.state == "refused" and L.CRAFT_REMOVE or L.CRAFT_CANCEL,
			action = function() Craft().Withdraw(item.key) end } }
	end
	return {}
end

-- toMeActions are the answers an order made to the player allows: take it, mark it done, decline it; not the one on
-- its way already. «Сделано» comes once the order is taken, on the site or by a «Взять» on its way (the site takes
-- done from open too, so the two merged in one record still land), so a row has two buttons at most.
local function toMeActions(item, view)
	local out = {}
	if item.id == 0 then return out end
	local taken = (item.order and item.order.status == "accepted") or (item.move and item.move.Status == "accepted")
	for _, a in ipairs({
		{ status = "accepted", label = L.CRAFT_ACCEPT, kind = "primary" },
		{ status = "done", label = L.CRAFT_DONE, kind = "primary" },
		{ status = "declined", label = L.CRAFT_DECLINE },
	}) do
		if (a.status ~= "done" or taken) and Core.Allowed(item.order, a.status, view.me)
			and not (item.move and item.move.Status == a.status) then
			local status = a.status
			out[#out + 1] = { label = a.label, kind = a.kind, action = function() Craft().Move(item.id, status) end }
		end
	end
	return out
end

local function detailLine(item, who)
	local parts = { statusText(item) }
	if who and who ~= "" then parts[#parts + 1] = who end
	if item.state == "refused" and item.why then parts[#parts + 1] = L.CRAFT_WHY[item.why] or item.why end
	if (item.note or "") ~= "" then parts[#parts + 1] = item.note end
	return table.concat(parts, Style.Color("dim", " · "))
end

local function refreshList(rows, items, list, actions, who, emptyText, empty, header, view)
	local most = math.max(0, #items - ORDER_ROWS)
	offsets[list] = math.min(offsets[list], most)
	header.right:SetText(#items > ORDER_ROWS
		and string.format(L.CRAFT_SCROLL, offsets[list] + 1, offsets[list] + ORDER_ROWS, #items)
		or (#items > 0 and tostring(#items) or ""))
	empty:SetText(#items == 0 and emptyText or "")
	for i, row in ipairs(rows) do
		local item = items[offsets[list] + i]
		if item then
			local prof = profession(item)
			row.name:SetText(Style.Color("text", item.name ~= "" and item.name or "?")
				.. (prof ~= "" and Style.Color("dim", " · " .. prof) or ""))
			row.detail:SetText(detailLine(item, who(item)))
			setActions(row, actions(item, view))
			row:Show()
		else
			row:Hide()
		end
	end
end

function UI.Refresh()
	if not v or not v:IsShown() then return end
	local view = Craft().View()
	refreshSearch(view)
	local known = view.relay or view.at ~= nil
	refreshList(v.mine, view.mine, "mine", mineActions,
		function(item) return string.format(L.CRAFT_FROM, item.crafterName or "?") end,
		known and L.CRAFT_MINE_EMPTY or L.CRAFT_UNKNOWN, v.mineEmpty, v.mineHeader, view)
	refreshList(v.toMe, view.toMe, "toMe", toMeActions,
		function(item) return string.format(L.CRAFT_FOR, item.forName or "?") end,
		known and L.CRAFT_TOME_EMPTY or L.CRAFT_UNKNOWN, v.toMeEmpty, v.toMeHeader, view)
	local waiting = 0
	for _, item in ipairs(view.toMe) do
		if item.status == "open" and not item.move then waiting = waiting + 1 end
	end
	if waiting > 0 then
		addon.LootUI.SetStatus(Style.Color("warn", string.format(L.CRAFT_WAITING_FOOT, waiting)), "clock", "warn")
	else
		addon.LootUI.SetStatus(known and L.CRAFT_FOOT or L.CRAFT_UNKNOWN, "craft")
	end
end

-- An item's data arrived from the server: the results show it (once for a burst).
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
	if C_Timer and type(C_Timer.After) == "function" then C_Timer.After(0.2, go) else go() end
end)
