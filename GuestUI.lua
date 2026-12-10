-- The randoms of a raid, a page of the Raid tab's management (RaidUI.lua: the raid's details → «Randoms' SR»). A random
-- from outside the guild tells the guild master, an officer or the master looter the items it reserves, and they enter
-- them here (SignupCore's randoms, SignupGame.Guest): the random's name typed or taken from the target, or one of the
-- raid's randoms picked from its buttons, then the raid's loot list, boss by boss, ticked as for a member's signup
-- (SignupUI.LootRow). The reserves count in the loot window's rolls at once and reach the site at the next /reload,
-- where the random is the raid's guest. /cr guest does the same from the chat (UI.Command).
local _, addon = ...
local L, Style, Core, LootCore = addon.L, addon.Style, addon.SignupCore, addon.LootCore
local UI = {}
addon.GuestUI = UI

local CW = Style.CW
local LOOT_ROWS = 12
local CHIP_COLS, CHIP_ROWS = 4, 2
local CHIP_W = math.floor((CW - (CHIP_COLS - 1) * 6) / CHIP_COLS)
local LABEL_W = 70
local STATUS_COLOR = { open = "good", locked = "warn", done = "muted" }
local v, f -- the page (made when first shown) and the window
local openID -- the raid whose randoms are shown; nil: the page is closed
local chosenIn, chosen -- the raid of the last page shown and the random chosen there (as SignupCore.GuestName keeps
-- the name; nil: none yet)
local offset = 0 -- the loot list's first row shown
local hint, hintName -- why the last change was not taken (GUEST_CANNOT's key) and for whom, until the next one

local function Signup() return addon.Signup end
local function Loot() return addon.Loot end
local function Rows() return addon.SignupUI end

local function text(parent, font, width, color)
	return Style.Text(parent, font, width, color)
end

local function raid()
	return openID and LootCore.RaidByID(Loot().Sync(), openID)
end

local function refresh()
	if addon.RaidUI then addon.RaidUI.Refresh() end
end

-- choose makes name the random the list ticks for: as GuestName keeps it, or why not.
local function choose(name)
	local kept = Core.GuestName(name)
	if kept then
		chosen, hint = kept, nil
	elseif name and name ~= "" then
		hint, hintName = "name", name
	end
	offset = 0
	refresh()
end

-- change changes the chosen random's reserves in the raid (SignupGame.Guest: fields item or remove).
local function change(fields)
	if not openID then return end
	if not chosen then
		hint, hintName = "pick", nil
		return refresh()
	end
	local kept, why = Signup().Guest(openID, chosen, fields)
	hint, hintName = not kept and why or nil, chosen
	if kept and fields.remove then chosen = nil end
	refresh()
end

local function scroll(delta)
	offset = offset - delta * 3
	refresh()
end

-- The page ----------------------------------------------------------------------------------------------------------------

local function build(parent)
	v = CreateFrame("Frame", nil, parent)
	v:SetAllPoints(parent)
	v:Hide()

	v.header = Style.Section(v, "roster", L.GUESTS_HEADER, f.top, 1)
	v.back = Style.Button(v.header, L.GUESTS_BACK, 96, function() UI.Close() end, nil, 20, "undo")
	v.back:SetPoint("RIGHT", v.header, "RIGHT", 0, 0)
	v.badge = Style.Badge(v.header)
	v.badge:SetPoint("RIGHT", v.back, "LEFT", -8, 0)
	v.header.right:SetPoint("RIGHT", v.badge, "LEFT", -8, 0) -- the randoms past the buttons
	v.info = text(v, "GameFontHighlightSmall", CW)
	v.info:SetPoint("TOPLEFT", v.header, "BOTTOMLEFT", 0, -6)
	v.info:SetSpacing(3)

	-- The random: typed (Enter takes it), from the target, or one of the raid's below.
	v.nameLabel = text(v, "GameFontHighlightSmall", LABEL_W - 8, "muted")
	v.nameLabel:SetPoint("TOPLEFT", v.info, "BOTTOMLEFT", 0, -10)
	v.nameLabel:SetHeight(24)
	v.nameLabel:SetJustifyV("MIDDLE")
	v.nameLabel:SetText(L.GUEST_NAME)
	v.name = Style.Edit(v, 150, choose, function() return chosen or "" end)
	v.name:SetMaxLetters(48)
	v.name:SetPoint("LEFT", v.nameLabel, "LEFT", LABEL_W, 0)
	v.target = Style.Button(v, L.GUEST_TARGET, 96, function()
		local name = Signup().TargetName()
		if name then return choose(name) end
		hint, hintName = "target", nil
		refresh()
	end, nil, 24, "roster")
	v.target:SetPoint("LEFT", v.name, "RIGHT", 6, 0)
	v.remove = Style.Button(v, L.GUEST_REMOVE, 96, function() change({ remove = true }) end, nil, 24, "close")
	v.remove:SetPoint("LEFT", v.target, "RIGHT", 6, 0)

	-- The raid's randoms: a click chooses one.
	v.chips = {}
	for i = 1, CHIP_COLS * CHIP_ROWS do
		local col, row = (i - 1) % CHIP_COLS, math.floor((i - 1) / CHIP_COLS)
		local b = Style.Button(v, "", CHIP_W, function(self) if self.guest then choose(self.guest) end end, nil, 22)
		b:SetPoint("TOPLEFT", v.nameLabel, "BOTTOMLEFT", col * (CHIP_W + 6), -8 - row * 26)
		v.chips[i] = b
	end
	v.none = text(v, "GameFontHighlightSmall", CW, "dim")
	v.none:SetPoint("TOPLEFT", v.nameLabel, "BOTTOMLEFT", 0, -12)
	v.last = CreateFrame("Frame", nil, v)
	v.last:SetSize(CW, 1)
	v.last:SetPoint("TOPLEFT", v.nameLabel, "BOTTOMLEFT", 0, -8 - CHIP_ROWS * 26)
	Style.Card(v, v.header, v.last)

	-- The chosen random's reserves, boss by boss; the mouse wheel scrolls.
	v.lootHeader = Style.Section(v, "loot", L.SIGNUP_RESERVES, v.last)
	Style.Info(v.lootHeader, L.GUESTS_HINT)
	v.lootHeader.right:SetPoint("RIGHT", -22, 0)
	v.note = text(v, "GameFontHighlightSmall", CW, "dim")
	v.note:SetPoint("TOPLEFT", v.lootHeader, "BOTTOMLEFT", 0, -6)
	v.rows = {}
	local prev = v.note
	for i = 1, LOOT_ROWS do
		v.rows[i] = Rows().LootRow(v, prev, i == 1, function(item) change({ item = item }) end, scroll)
		prev = v.rows[i]
	end
	v.more = text(v, "GameFontHighlightSmall", CW, "dim")
	v.more:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, -4)
	v.lootCard = Style.Card(v, v.lootHeader, v.more)
	v.lootCard:EnableMouseWheel(true)
	v.lootCard:SetScript("OnMouseWheel", function(_, delta) scroll(delta) end)
end

-- Attach makes the page in the Raid tab's view (parent) of the window frame, the first time.
function UI.Attach(parent, frame)
	if v then return end
	f = frame
	build(parent)
end

-- SetShown shows or hides the page (RaidUI.Refresh).
function UI.SetShown(shown)
	if v then v:SetShown(shown) end
end

-- IsOpen says the page is open for the raid id.
function UI.IsOpen(id)
	return openID ~= nil and openID == id
end

-- Open opens the page for a raid of the site's data in the Raid tab's management, with the random name chosen when
-- given (else the one chosen last in that raid).
function UI.Open(id, name)
	if addon.RaidUI then addon.RaidUI.Open(id) end
	if chosenIn ~= id then chosen, offset = nil, 0 end
	openID, chosenIn, hint = id, id, nil
	if name then chosen = Core.GuestName(name) or chosen end
	refresh()
end

-- Forget closes the page without showing anything else (RaidUI.Open: another raid, or the list).
function UI.Forget()
	openID, hint = nil, nil
end

-- Show opens the window on the Raid tab with the page of a raid (/cr guest).
function UI.Show(id, name)
	if addon.LootUI then addon.LootUI.Show("raid") end
	UI.Open(id, name)
end

-- Close goes back to the raid's details.
function UI.Close()
	openID, hint = nil, nil
	refresh()
end

-- Refresh ----------------------------------------------------------------------------------------------------------------

-- Refresh shows the page for the raid (RaidUI.Refresh, while the page is open for it).
function UI.Refresh(r)
	if not v then return end
	r = r or raid()
	if not r then return end
	v.badge:Set(STATUS_COLOR[r.status] or "muted", L.RAID_STATUS[r.status] or r.status or "?")
	v.info:SetText(string.format(L.GUESTS_INFO, r.zoneName and r.zoneName ~= "" and r.zoneName or "?",
		Loot().Date(r.starts or 0), r.sr or 0))
	if not v.name:HasFocus() then v.name:SetText(chosen or "") end
	local live = r.status ~= "done"
	v.target:SetEnabled(live)
	local guests = Core.Guests(r)
	local here = false
	for _, g in ipairs(guests) do
		if chosen and LootCore.Fold(g.name) == LootCore.Fold(chosen) then here = true end
	end
	v.remove:SetEnabled(live and here)

	-- The raid's randoms, the one chosen gold; a clock on those the site does not have yet.
	for i, b in ipairs(v.chips) do
		local g = guests[i]
		b.guest = g and g.name or nil
		if g then
			b:SetText(string.format("%s  %d/%d", g.name, #g.reserves, r.sr or 0))
			b:SetIcon(g.pending and "clock" or nil, "warn")
			b:SetLook(chosen and LootCore.Fold(g.name) == LootCore.Fold(chosen) and "primary" or nil)
			b:Show()
		else
			b:Hide()
		end
	end
	local extra = #guests - #v.chips
	v.none:SetText(#guests == 0 and L.GUESTS_NONE or "")
	v.header.right:SetText(extra > 0 and string.format(L.INV_MORE, extra) or "")

	-- The chosen random's reserves.
	local held = chosen and Core.Answer(r, chosen).reserves or {}
	local picked = {}
	for _, id in ipairs(held) do picked[id] = true end
	v.lootHeader.right:SetText(chosen and string.format(L.SIGNUP_PICKED, #held, r.sr or 0) or "")
	local rows, listed = Rows().LootRows(r, held, chosen and string.format(L.GUESTS_MINE, chosen))
	local note
	if hint and L.GUEST_CANNOT[hint] then
		note = Style.Color("warn", string.format(L.GUEST_CANNOT[hint], hintName or chosen or "?"))
	elseif not Signup().IsRelay() then
		note = Style.Color("bad", L.GUEST_CANNOT.sidekick)
	elseif not live then
		note = L.GUEST_CANNOT.done
	elseif not chosen then
		note = L.GUESTS_PICK_NAME
	elseif not listed then
		note = L.GUESTS_NO_LOOT
	else
		local rec = Core.Find(Loot().DB(), r.id, chosen)
		note = string.format(L.GUESTS_PICK, chosen, r.sr or 0) .. "\n" ..
			(rec and Core.Pending(rec, Loot().SiteSync()) and Style.Color("warn", L.GUESTS_PENDING) or "")
	end
	v.note:SetText(note)
	offset = math.max(0, math.min(offset, #rows - LOOT_ROWS))
	for i, row in ipairs(v.rows) do
		local x = rows[offset + i]
		Rows().PaintLootRow(row, r, x, x and x.item and picked[x.item] or false, live and chosen ~= nil)
	end
	if #rows > LOOT_ROWS then
		v.more:SetText(string.format(L.AWARDED_SCROLL, offset + 1, offset + LOOT_ROWS, #rows))
	else
		v.more:SetText("")
	end
end

-- The chat command ---------------------------------------------------------------------------------------------------------

-- Command is /cr guest (rest: what follows it), for the raid the loot is for (Loot.Raid): alone it opens the page;
-- "Name" opens it with the random chosen; "Name [item]" (a shift-clicked link or an item id) takes the item for the
-- random, or gives it back when held; "Name -" takes the random out of the raid. The chat says what came of it.
function UI.Command(rest)
	local loot = Loot()
	local r = loot.Raid()
	if not r then return loot.Print(L.RAID_NONE) end
	local name, arg = (rest or ""):match("^%s*(%S*)%s*(.-)%s*$")
	if name == "" or arg == "" then return UI.Show(r.id, name ~= "" and name or nil) end
	local fields, it
	if arg == "-" then
		fields = { remove = true }
	else
		it = loot.ItemOf(arg)
		local id = it and it.id or tonumber(arg)
		if not id then return loot.Print(L.GUEST_USAGE) end
		fields = { item = id }
	end
	local kept, why = Signup().Guest(r.id, name, fields)
	if not kept then
		return loot.Print(string.format(L.GUEST_CANNOT[why] or tostring(why), Core.GuestName(name) or name))
	end
	if fields.remove then return loot.Print(string.format(L.GUEST_REMOVED, kept)) end
	local after = LootCore.RaidByID(loot.Sync(), r.id) or r
	local held, has = Core.Answer(after, kept).reserves, false
	for _, id in ipairs(held) do
		if id == fields.item then has = true end
	end
	local item = it and it.link or LootCore.ItemName(after, fields.item) or string.format(L.ITEM, fields.item)
	loot.Print(string.format(has and L.GUEST_TAKEN or L.GUEST_GIVEN_BACK, kept, item, #held, after.sr or 0))
end
