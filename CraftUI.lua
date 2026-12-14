-- The Craft tab of the Chain Reaction window (/cr craft), everyone's, three cards: the search of the guild's crafts
-- catalog and the order of a recipe found (the crafter, a note), the player's orders, and the orders made to them with
-- the answers their status allows. CraftGame.lua does the work (through an officer's addon with CR Sidekick for a
-- member); LootUI.lua owns the window and its tabs; the texts are Locale.lua's.
local _, addon = ...
local Core, L, Style = addon.CraftCore, addon.L, addon.Style
local UI = {}
addon.CraftUI = UI

local CW = Style.CW
local RESULT_ROWS, ORDER_ROWS, ROW_H = 4, 3, 32
local CRAFTERS, CRAFTER_W, LABEL_W = 4, 88, 52
local ACT_W = 76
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

-- Lists ----------------------------------------------------------------------------------------------------------------

local function scroller(list)
	return function(_, delta)
		offsets[list] = math.max(0, (offsets[list] or 0) - delta)
		UI.Refresh()
	end
end

local function hover(row)
	row.hover = Style.Round(row, row, Style.C.hover, 0.7, 6, "BACKGROUND", 2)
	row.hover:SetShown(false)
	row:SetScript("OnEnter", function(self) self.hover:SetShown(true) end)
	row:SetScript("OnLeave", function(self) self.hover:SetShown(false) end)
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

local function build(f)
	v = CreateFrame("Frame", nil, f)
	v:SetAllPoints(f)
	v:Hide()

	-- The search: a field and its button, a status line, the results or the order of the one picked.
	v.searchHeader = Style.Section(v, "craft", L.CRAFT_SEARCH_HEADER, f.top, 1)
	Style.Info(v.searchHeader, L.CRAFT_HINT)
	v.searchHeader.right:SetPoint("RIGHT", -22, 0)
	v.box = Style.Edit(v, CW - 96, function() end)
	v.box:SetMaxLetters(Core.QUERY_MAX)
	v.box:SetPoint("TOPLEFT", v.searchHeader, "BOTTOMLEFT", 0, -8)
	v.box:SetScript("OnEnterPressed", function(self)
		self:ClearFocus()
		UI.Search(self:GetText())
	end)
	v.find = Style.Button(v, L.CRAFT_FIND, 88, function()
		v.box:ClearFocus()
		UI.Search(v.box:GetText())
	end, "primary", 24, "craft")
	v.find:SetPoint("LEFT", v.box, "RIGHT", 8, 0)
	v.status = text(v, "GameFontHighlightSmall", CW, "dim")
	v.status:SetPoint("TOPLEFT", v.box, "BOTTOMLEFT", 0, -6)
	v.status:SetHeight(26)
	v.status:SetJustifyV("TOP")
	v.area = CreateFrame("Frame", nil, v)
	v.area:SetSize(CW, RESULT_ROWS * ROW_H)
	v.area:SetPoint("TOPLEFT", v.status, "BOTTOMLEFT", 0, -4)
	v.results = {}
	local prev
	for i = 1, RESULT_ROWS do
		local row = CreateFrame("Button", nil, v.area)
		row:SetSize(CW, ROW_H)
		row:SetPoint("TOPLEFT", v.area, "TOPLEFT", 0, -(i - 1) * ROW_H)
		hover(row)
		row.name = text(row, "GameFontHighlightSmall", CW - 12)
		row.name:SetPoint("TOPLEFT", 6, -3)
		row.name:SetWordWrap(false)
		row.who = text(row, "GameFontHighlightSmall", CW - 12, "dim")
		row.who:SetPoint("BOTTOMLEFT", 6, 3)
		row.who:SetWordWrap(false)
		-- The game's own tooltip of the item, and the recipe (CraftRecipes.lua).
		Style.Tooltip(row, function(self, tt)
			local r = self.result
			if not r then return end
			if (r.item or 0) <= 0 or not pcall(tt.SetHyperlink, tt, "item:" .. r.item) then
				tt:AddLine(r.name ~= "" and r.name or r.nameEn or "?")
			end
			addon.CraftRecipes.AddTooltip(tt, r)
		end)
		row:SetScript("OnClick", function(self)
			if self.result then UI.Pick(self.result) end
		end)
		row:EnableMouseWheel(true)
		row:SetScript("OnMouseWheel", scroller("results"))
		v.results[i] = row
		prev = row
	end

	-- The order of the recipe picked: whom from, a note, the order itself.
	local p = CreateFrame("Frame", nil, v.area)
	p:SetAllPoints(v.area)
	v.pick = p
	p.title = text(p, "GameFontHighlightSmall", CW)
	p.title:SetPoint("TOPLEFT", 0, -2)
	p.title:SetWordWrap(false)
	p.crafterLabel = text(p, "GameFontHighlightSmall", LABEL_W, "muted")
	p.crafterLabel:SetPoint("LEFT", p, "TOPLEFT", 0, -31)
	p.crafterLabel:SetText(L.CRAFT_CRAFTER)
	p.crafters = {}
	for i = 1, CRAFTERS do
		local b = Style.Button(p, "", CRAFTER_W, function(self)
			crafter = self.slug
			UI.Refresh()
		end, nil, 22)
		b:SetPoint("LEFT", p, "TOPLEFT", LABEL_W + 6 + (i - 1) * (CRAFTER_W + 4), -31)
		p.crafters[i] = b
	end
	p.none = text(p, "GameFontHighlightSmall", CW - LABEL_W - 6, "dim")
	p.none:SetPoint("LEFT", p, "TOPLEFT", LABEL_W + 6, -31)
	p.noteLabel = text(p, "GameFontHighlightSmall", LABEL_W, "muted")
	p.noteLabel:SetPoint("LEFT", p, "TOPLEFT", 0, -63)
	p.noteLabel:SetText(L.CRAFT_NOTE)
	p.note = Style.Edit(p, CW - LABEL_W - 6, function() end)
	p.note:SetMaxLetters(Core.NOTE_MAX)
	p.note:SetPoint("LEFT", p, "TOPLEFT", LABEL_W + 6, -63)
	p.order = Style.Button(p, L.CRAFT_ORDER, 120, function() UI.Order() end, "primary", 22, "craft")
	p.order:SetPoint("LEFT", p, "TOPLEFT", 0, -96)
	p.back = Style.Button(p, L.CRAFT_BACK, 90, function()
		picked = nil
		UI.Refresh()
	end, nil, 22, "undo")
	p.back:SetPoint("LEFT", p.order, "RIGHT", 6, 0)
	Style.Card(v, v.searchHeader, v.area)

	-- The player's orders, newest first.
	v.mineHeader = Style.Section(v, "awards", L.CRAFT_MINE_HEADER, v.area)
	v.mineEmpty = text(v, "GameFontHighlightSmall", CW, "dim")
	v.mineEmpty:SetPoint("TOPLEFT", v.mineHeader, "BOTTOMLEFT", 0, -8)
	v.mine = {}
	prev = v.mineHeader
	for i = 1, ORDER_ROWS do
		v.mine[i] = orderRow(v, prev, i == 1, "mine")
		prev = v.mine[i]
	end
	Style.Card(v, v.mineHeader, prev)

	-- The orders made to the player, newest first.
	v.toMeHeader = Style.Section(v, "done", L.CRAFT_TOME_HEADER, prev)
	v.toMeEmpty = text(v, "GameFontHighlightSmall", CW, "dim")
	v.toMeEmpty:SetPoint("TOPLEFT", v.toMeHeader, "BOTTOMLEFT", 0, -8)
	v.toMe = {}
	prev = v.toMeHeader
	for i = 1, ORDER_ROWS do
		v.toMe[i] = orderRow(v, prev, i == 1, "toMe")
		prev = v.toMe[i]
	end
	Style.Card(v, v.toMeHeader, prev)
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

-- Search searches the catalog (CraftGame.Search) for what the player typed or a link, showing it in the field.
function UI.Search(s)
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
	if picked then return view.relay and L.CRAFT_PICK_RELAY or L.CRAFT_PICK_MEMBER end
	if view.relay and view.recipes == 0 then return L.CRAFT_NO_CATALOG end
	if not s then return (view.relay or view.officer) and L.CRAFT_SEARCH_HINT or L.CRAFT_NO_OFFICER end
	if s.state == "none" then return L.CRAFT_NO_OFFICER end
	if s.state == "asking" then return string.format(L.CRAFT_ASKING, s.from or "?") end
	if s.state == "timeout" then return string.format(L.CRAFT_TIMEOUT, s.from or "?") end
	if s.total == 0 then return L.CRAFT_NOTHING end
	if s.total > #s.results then return string.format(L.CRAFT_FOUND_MORE, s.total, #s.results) end
	return string.format(L.CRAFT_FOUND, s.total)
end

local function crafterLine(r)
	local out = {}
	for _, c in ipairs(r.crafters or {}) do
		out[#out + 1] = addon.CraftRecipes.SkillText(r, c)
	end
	return table.concat(out, " · ")
end

local function refreshSearch(view)
	v.status:SetText(searchStatus(view))
	local s = view.search
	local list = s and s.state == "done" and s.results or {}
	v.pick:SetShown(picked ~= nil)
	local most = math.max(0, #list - RESULT_ROWS)
	offsets.results = math.min(offsets.results, most)
	v.searchHeader.right:SetText(not picked and #list > RESULT_ROWS
		and string.format(L.CRAFT_SCROLL, offsets.results + 1, offsets.results + RESULT_ROWS, #list) or "")
	for i, row in ipairs(v.results) do
		local r = not picked and list[offsets.results + i]
		row.result = r or nil
		if r then
			local prof = profession({ profession = r.profession, professionName = s.professions[r.profession] })
			row.name:SetText(Style.Color("gold", r.name ~= "" and r.name or r.nameEn)
				.. (prof ~= "" and Style.Color("dim", " · " .. prof) or ""))
			row.who:SetText(crafterLine(r))
			row:Show()
		else
			row:Hide()
		end
	end
	if not picked then return end
	local p, me = v.pick, view.me
	local prof = profession({ profession = picked.profession, professionName = s and s.professions[picked.profession] })
	p.title:SetText(Style.Color("gold", picked.name ~= "" and picked.name or picked.nameEn or "?")
		.. (prof ~= "" and Style.Color("dim", " · " .. prof) or ""))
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
end
