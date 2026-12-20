-- The randoms of a raid, a face of the Raid tab for the guild master and officers (RaidUI.lua: the switch over the
-- raid's details → «Randoms»). A random from outside the guild tells the guild master, an officer or the master
-- looter the items it reserves, and they enter them here (SignupCore's randoms, SignupGame.Guest): the random's name
-- typed or taken from the target, or one of the raid's randoms picked from its buttons, then the raid's loot list,
-- boss by boss, picked as in a member's signup (SignupUI.PickBox). The reserves count in the loot window's rolls at once and reach the site at the next /reload,
-- where the random is the raid's guest. /cr guest does the same from the chat (UI.Command).
local _, addon = ...
local L, Style, Core, LootCore = addon.L, addon.Style, addon.SignupCore, addon.LootCore
local UI = {}
addon.GuestUI = UI

local LW, RW = Style.LW, Style.RW
local X = LW + 14
local PICK_ROWS = Style.Rows(8, 24)
local CHIP_COLS, CHIP_ROWS = 4, 2
local LABEL_W = 64
local CHIP_W = math.floor((RW - LABEL_W - (CHIP_COLS - 1) * 6) / CHIP_COLS)
local STATUS_COLOR = { open = "good", locked = "warn", done = "muted" }
local v, f -- the page (made when first shown) and the window
local openID -- the raid whose randoms are shown; nil: the page is closed
local chosenIn, chosen -- the raid of the last page shown and the random chosen there (as SignupCore.GuestName keeps
-- the name; nil: none yet)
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

-- The page ----------------------------------------------------------------------------------------------------------------

local function build(parent)
	v = CreateFrame("Frame", nil, parent)
	v:SetAllPoints(parent)
	v:Hide()
	v.pane = Style.Pane(v, RW, X, -12)
	v.content = CreateFrame("Frame", nil, v)
	v.content:SetSize(RW, 1)
	local c = v.content
	v.info = Style.Info(v.pane, L.GUESTS_HINT)
	v.info:ClearAllPoints()
	v.info:SetPoint("TOPRIGHT", v.pane, "TOPRIGHT", 0, 0)

	-- The random: typed (Enter takes it), from the target, or one of the raid's below.
	v.nameLabel = Style.Label(c, L.GUEST_NAME, LABEL_W - 6)
	v.nameLabel:SetPoint("TOPLEFT", 0, 0)
	v.name = Style.Edit(c, 150, choose, function() return chosen or "" end)
	v.name:SetMaxLetters(48)
	v.name:SetPoint("LEFT", v.nameLabel, "LEFT", LABEL_W, 0)
	v.target = Style.Button(c, L.GUEST_TARGET, 104, function()
		local name = Signup().TargetName()
		if name then return choose(name) end
		hint, hintName = "target", nil
		refresh()
	end, nil, 24, "roster")
	v.target:SetPoint("LEFT", v.name, "RIGHT", 6, 0)
	v.remove = Style.Button(c, L.GUEST_REMOVE, 140, function() change({ remove = true }) end, nil, 24, "close")
	v.remove:SetPoint("LEFT", v.target, "RIGHT", 6, 0)

	-- The raid's randoms: a click chooses one.
	v.chipsLabel = Style.Label(c, L.GUESTS_IN_RAID, LABEL_W - 6, 22)
	v.chipsLabel:SetPoint("TOPLEFT", v.nameLabel, "BOTTOMLEFT", 0, -6)
	v.chips = {}
	for i = 1, CHIP_COLS * CHIP_ROWS do
		local col, row = (i - 1) % CHIP_COLS, math.floor((i - 1) / CHIP_COLS)
		local b = Style.Button(c, "", CHIP_W, function(self) if self.guest then choose(self.guest) end end, nil, 22)
		b:SetPoint("TOPLEFT", v.chipsLabel, "TOPLEFT", LABEL_W + col * (CHIP_W + 6), -row * 26)
		v.chips[i] = b
	end
	v.none = text(c, "GameFontHighlightSmall", RW - LABEL_W, "dim")
	v.none:SetPoint("LEFT", v.chipsLabel, "LEFT", LABEL_W, 0)

	-- The chosen random's reserves: a click on one gives it back.
	v.srLabel = Style.Label(c, L.SIGNUP_RESERVE, LABEL_W - 6)
	v.srLabel:SetPoint("TOPLEFT", v.chipsLabel, "BOTTOMLEFT", 0, -4 - (CHIP_ROWS - 1) * 26)
	v.reserves = Rows().Chips(c, v.srLabel, 150, function(item) change({ item = item }) end)
	v.note = text(c, "GameFontHighlightSmall", RW, "dim")
	v.note:SetPoint("TOPLEFT", v.srLabel, "BOTTOMLEFT", 0, -6)
	v.note:SetWordWrap(false)

	-- The raid's loot list, boss by boss.
	v.box = Rows().PickBox(c, RW, PICK_ROWS * 24 + 10, function(item) change({ item = item }) end, refresh, PICK_ROWS)
	v.box:SetPoint("TOPLEFT", v.note, "BOTTOMLEFT", 0, -8)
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
	if chosenIn ~= id then chosen = nil end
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

-- Close goes back to the raid's management.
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
	v.pane.title:SetText(r.title or "?")
	v.pane.info:SetText(string.format(L.GUESTS_INFO, r.zoneName and r.zoneName ~= "" and r.zoneName or "?",
		Loot().Date(r.starts or 0), r.sr or 0))
	v.pane.badge:Set(STATUS_COLOR[r.status] or "muted", L.RAID_STATUS[r.status] or r.status or "?")
	v.content:ClearAllPoints()
	v.content:SetPoint("TOPLEFT", v:GetParent(), "TOPLEFT", X, addon.RaidUI.Top())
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
	if extra > 0 then v.none:SetText(string.format(L.INV_MORE, extra)) end

	-- The chosen random's reserves.
	local held = chosen and Core.Answer(r, chosen).reserves or {}
	local picked = {}
	for _, id in ipairs(held) do picked[id] = true end
	v.reserves:Set(r, held, r.sr or 0, live and chosen ~= nil, chosen and string.format(L.GUESTS_MINE, chosen) or nil)
	local listed = v.box:Show(r, picked, function() return live and chosen ~= nil end)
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
		note = string.format(L.GUESTS_PICK, chosen, r.sr or 0)
	end
	v.note:SetText(note)
	local rec = chosen and Core.Find(Loot().DB(), r.id, chosen)
	if rec and Core.Pending(rec, Loot().SiteSync()) then
		addon.LootUI.SetStatus(Style.Color("warn", L.GUESTS_PENDING), "clock", "warn")
	else
		addon.LootUI.SetStatus(L.GUESTS_STATUS, "roster")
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
