-- The Raid tab of the /cr window: a list of raids on the left, the one picked on the right. Everyone's face of it is
-- the members' signup for the coming raids (SignupUI.lua). The guild master and officers (Loot.IsOfficer, as on the
-- site; Loot.EditRaid refuses anyone else) also manage the site's raids here: a switch over the raid's details picks
-- the face — their own signup, the management, the raid's randoms (GuestUI.lua). They see the management first when
-- their addon has the site's data.
--
-- The management's list: every raid Sidekick brought (from three days back to two weeks ahead), soonest first, with
-- its state, time and sign-ups; with none picked, the first one still to come is shown. The details: the raid's title,
-- start and SR count to change, the gathering and the invites (InviteGame.lua), the raid's state, and who signed up.
-- The game reads the site's data only at login and /reload, and the changes made here reach the site the same way
-- (Sidekick takes them from the SavedVariables): the bottom strip says what waits and drops it on request, the pill
-- there reloads. Until the site has them, a raid shows the changes made here. LootUI.lua owns the window.
local _, addon = ...
local Core, Invite, Options, L, Style = addon.InviteCore, addon.Invite, addon.Options, addon.L, addon.Style
local LootCore = addon.LootCore
local UI = {}
addon.RaidUI = UI

local LW, RW = Style.LW, Style.RW
local X = LW + 14 -- the details' left edge in the body
local LIST_ROWS = Style.Rows(6, 57)
local HALF = math.floor((RW - 8) / 2) -- a card of two side by side
local LABEL_W = 64
local NAME_COLS, NAME_ROWS = 3, Style.Rows(6, 16)
local NAME_W = math.floor((RW - 24) / NAME_COLS)
local STATE_COLOR = { me = "gold", group = "good", online = "text", offline = "dim", unknown = "muted" }
local STATUS_COLOR = { open = "good", locked = "warn", done = "muted" }
local ROLES = { "tank", "healer", "dps" } -- in the order the sign-ups are listed
local ROLE_ICONS = { tank = "tank", healer = "healer", dps = "dps" }
local SR_MIN, SR_MAX, TITLE_MAX = 1, 3, 80 -- as the site takes them
local v
local mode -- "manage" or "signup" once the player chose a face in this session; nil: UI.Mode decides

local function text(parent, font, width, color)
	return Style.Text(parent, font, width, color)
end

local function Loot() return addon.Loot end

-- roles is the legend of the role icons, for the sign-ups' tooltip.
local function roles()
	local out = {}
	for _, role in ipairs(ROLES) do
		out[#out + 1] = Style.Inline(ROLE_ICONS[role], 12, "muted") .. " " .. L.ROLES[role]
	end
	return table.concat(out, "    ")
end

-- when is a time as the edit field shows it and takes it back (LootCore.ParseWhen).
local function when(t)
	return Loot().Safe(date, "%d.%m %H:%M", t) or ""
end

-- pick is the raid of the management to show: the one picked, else the first still to come, else the first.
local function pick(raids, id)
	for _, r in ipairs(raids) do
		if r.id == id then return r end
	end
	for _, r in ipairs(raids) do
		if r.status ~= "done" then return r end
	end
	return raids[1]
end

local function selected()
	if not v then return nil end
	return pick(LootCore.SortedRaids(Loot().Sync()), v.raidID)
end

-- Mode is the tab's face: the management of the site's raids ("manage") or the members' signup ("signup"). Only the
-- guild master and officers manage; until one picks a face, they manage when their addon has the site's data.
function UI.Mode()
	if not Loot().IsOfficer() then return "signup" end
	if mode then return mode end
	return Loot().SiteSync() ~= nil and "manage" or "signup"
end

-- SetMode switches the tab's face for the rest of the session.
function UI.SetMode(m)
	mode = m == "signup" and "signup" or "manage"
	UI.Refresh()
end

-- Top is where the details' content starts below the body's top: lower for an officer, whose face switch stands
-- between the raid's head and its content.
function UI.Top()
	return Loot().IsOfficer() and -94 or -60
end

-- Open shows a raid's details in the management; nil shows the first one still to come.
function UI.Open(id)
	if not v then return end
	-- A field being typed in is taken first, for the raid it belongs to.
	if v.title then v.title:ClearFocus() end
	if v.starts then v.starts:ClearFocus() end
	if addon.GuestUI then addon.GuestUI.Forget() end
	v.raidID = id
	UI.SetMode("manage")
end

-- current is the raid the face switch is about: the one shown in the face that is up.
local function current()
	if UI.Mode() == "signup" then return addon.SignupUI and addon.SignupUI.Current() end
	local raid = selected()
	return raid and raid.id
end

-- The list ---------------------------------------------------------------------------------------------------------------

local function buildList()
	local l = CreateFrame("Frame", nil, v)
	l:SetAllPoints(v)
	v.list = l
	l.cap = Style.Head(l, "raid", L.RAIDS_HEADER, LW - 20)
	l.cap:SetPoint("TOPLEFT", 10, -10)
	l.cap.right:SetPoint("RIGHT", -22, 0)
	Style.Info(l.cap, L.RAIDS_HINT)
	l.count = l.cap.right
	l.entries = {}
	local prev = l.cap
	for i = 1, LIST_ROWS do
		local e = Style.Entry(l, LW - 20, function(self) if self.raid then UI.Open(self.raid.id) end end)
		e:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, i == 1 and -6 or -5)
		l.entries[i] = e
		prev = e
	end
	l.more = text(l, "GameFontHighlightSmall", LW - 20, "dim")
	l.more:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 2, -6)
	l.empty = text(l, "GameFontHighlight", RW, "muted")
	l.empty:SetPoint("TOPLEFT", X, -16)
end

-- The details ------------------------------------------------------------------------------------------------------------

local function label(parent, s, anchor, y)
	local fs = Style.Label(parent, s, LABEL_W - 6)
	fs:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, y)
	return fs
end

local function buildDetail(f)
	local d = CreateFrame("Frame", nil, v)
	d:SetAllPoints(v)
	v.detail = d
	d.pane = Style.Pane(d, RW, X, -12)
	d.content = CreateFrame("Frame", nil, d)
	d.content:SetSize(RW, 1)
	local c = d.content

	-- The raid: title, start, SR per character.
	d.edit = Style.Box(c, HALF, 120)
	d.edit:SetPoint("TOPLEFT", c, "TOPLEFT", 0, 0)
	d.editHead = Style.Head(d.edit, "options", L.RAID_CARD, HALF - 2 * Style.PAD)
	d.editHead:SetPoint("TOPLEFT", Style.PAD, -Style.PADY)
	d.titleLabel = label(d.edit, L.RAID_TITLE, d.editHead, -6)
	v.title = Style.Edit(d.edit, HALF - 2 * Style.PAD - LABEL_W, function(s)
		local raid = selected()
		if not raid then return end
		s = (s or ""):gsub("^%s+", ""):gsub("%s+$", "")
		if s ~= "" and s ~= raid.title then Loot().EditRaid(raid.id, { Title = s:sub(1, TITLE_MAX) }) end
		UI.Refresh()
	end, function() local raid = selected() return raid and raid.title or "" end)
	v.title:SetMaxLetters(TITLE_MAX)
	v.title:SetPoint("LEFT", d.titleLabel, "LEFT", LABEL_W, 0)
	d.startsLabel = label(d.edit, L.RAID_STARTS, d.titleLabel, -4)
	v.starts = Style.Edit(d.edit, HALF - 2 * Style.PAD - LABEL_W, function(s)
		local raid = selected()
		if not raid then return end
		local t = LootCore.ParseWhen(s, Loot().Safe(time) or 0, date, time)
		if not t then
			if s ~= when(raid.starts) then Loot().Print(L.RAID_STARTS_BAD) end
		elseif t ~= raid.starts then
			Loot().EditRaid(raid.id, { Starts = t })
		end
		UI.Refresh()
	end, function() local raid = selected() return raid and when(raid.starts) or "" end)
	v.starts:SetMaxLetters(16)
	v.starts:SetPoint("LEFT", d.startsLabel, "LEFT", LABEL_W, 0)
	-- The forms the start is typed in, in the field's tooltip: beside it they would not fit the card.
	Style.Tooltip(v.starts, function(_, tt)
		tt:AddLine(L.RAID_STARTS)
		tt:AddLine(L.RAID_STARTS_HINT, 1, 1, 1, true)
	end)
	d.srLabel = label(d.edit, L.RAID_SR_SHORT, d.startsLabel, -4)
	local function setSR(delta)
		local raid = selected()
		if not raid then return end
		local n = math.max(SR_MIN, math.min(SR_MAX, (raid.sr or 1) + delta))
		if n ~= raid.sr then Loot().EditRaid(raid.id, { SR = n }) end
	end
	d.srLess = Style.Button(d.edit, "-", 24, function() setSR(-1) end, nil, 22)
	d.srLess:SetPoint("LEFT", d.srLabel, "LEFT", LABEL_W, 0)
	d.srValue = text(d.edit, "GameFontNormal", 26, "gold")
	d.srValue:SetJustifyH("CENTER")
	d.srValue:SetPoint("LEFT", d.srLess, "RIGHT", 2, 0)
	d.srMore = Style.Button(d.edit, "+", 24, function() setSR(1) end, nil, 22)
	d.srMore:SetPoint("LEFT", d.srValue, "RIGHT", 2, 0)
	d.srNote = text(d.edit, "GameFontHighlightSmall", nil, "dim")
	d.srNote:SetPoint("LEFT", d.srMore, "RIGHT", 6, 0)
	d.srNote:SetText(L.RAID_SR_PER)

	-- The gathering: the invites of the sign-ups, the call in guild chat for the minutes set, "maybe" too.
	local bw = HALF - 2 * Style.PAD
	d.gatherCard = Style.Box(c, HALF, 120)
	d.gatherCard:SetPoint("TOPLEFT", d.edit, "TOPRIGHT", 8, 0)
	d.gatherHead = Style.Head(d.gatherCard, "invite", L.GATHER_CARD, bw)
	d.gatherHead:SetPoint("TOPLEFT", Style.PAD, -Style.PADY)
	d.invite = Style.Button(d.gatherCard, L.INV_BUTTON, bw, function() Invite.InviteSignups(selected()) end, "primary", 24,
		"invite")
	d.invite:SetPoint("TOPLEFT", d.gatherHead, "BOTTOMLEFT", 0, -7)
	-- The raid gathering (InviteGame.lua): the call in guild chat, then keyword invites from there for the minutes set.
	d.gather = Style.Button(d.gatherCard, L.GATHER_BUTTON, bw - 78, function() Invite.ToggleGather(selected()) end, nil,
		24, "guild")
	d.gather:SetPoint("TOPLEFT", d.invite, "BOTTOMLEFT", 0, -5)
	d.gatherFor = text(d.gatherCard, "GameFontHighlightSmall", nil, "muted")
	d.gatherFor:SetPoint("LEFT", d.gather, "RIGHT", 6, 0)
	d.minutes = Style.Edit(d.gatherCard, 34, function(t)
		local n = tonumber(t)
		if n and n >= 1 and n <= 120 then Options.Get().GatherMinutes = math.floor(n) end
		UI.Refresh()
	end, function() return tostring(Invite.GatherMinutes()) end)
	d.minutes:SetNumeric(true)
	d.minutes:SetMaxLetters(3)
	d.minutes:SetJustifyH("CENTER")
	d.minutes:SetTextInsets(2, 2, 0, 0)
	d.minutes:SetPoint("LEFT", d.gatherFor, "RIGHT", 4, 0)
	d.minutesLabel = text(d.gatherCard, "GameFontHighlightSmall", nil, "muted")
	d.minutesLabel:SetPoint("LEFT", d.minutes, "RIGHT", 4, 0)
	d.minutesLabel:SetText(L.GATHER_MIN)
	d.gatherLeft = text(d.gatherCard, "GameFontHighlightSmall", nil, "good")
	d.gatherLeft:SetPoint("LEFT", d.gather, "RIGHT", 6, 0)
	d.maybe = Style.Check(d.gatherCard, L.INV_MAYBE, function() return Options.Get().InviteMaybe end,
		function(on) Options.Get().InviteMaybe = on; UI.Refresh() end, bw)
	d.maybe:SetPoint("TOPLEFT", d.gather, "BOTTOMLEFT", 0, -7)

	-- The raid's state: one button each, the current one greyed out.
	local sw = math.floor((RW - 12) / 3)
	d.open = Style.Button(c, L.SR_OPEN, sw, function() Loot().EditRaid(selected().id, { Status = "open" }) end, nil, 26, "undo")
	d.open:SetPoint("TOPLEFT", d.edit, "BOTTOMLEFT", 0, -8)
	d.lock = Style.Button(c, L.SR_CLOSE, sw, function() Loot().EditRaid(selected().id, { Status = "locked" }) end, nil, 26,
		"close")
	d.lock:SetPoint("LEFT", d.open, "RIGHT", 6, 0)
	d.done = Style.Button(c, L.RAID_FINISH, sw, function() Loot().EditRaid(selected().id, { Status = "done" }) end, nil, 26,
		"done")
	d.done:SetPoint("LEFT", d.lock, "RIGHT", 6, 0)

	-- Who signed up, in three columns.
	local nh = NAME_ROWS * 16
	d.signups = Style.Box(c, RW, 18 + 6 + 14 + 8 + nh + 16 + 2 * Style.PADY)
	d.signups:SetPoint("TOPLEFT", d.open, "BOTTOMLEFT", 0, -8)
	d.listHeader = Style.Head(d.signups, "roster", L.INV_HEADER, RW - 2 * Style.PAD)
	d.listHeader:SetPoint("TOPLEFT", Style.PAD, -Style.PADY)
	d.listHeader.right:SetPoint("RIGHT", -22, 0)
	Style.Info(d.listHeader, roles())
	d.summary = text(d.signups, "GameFontHighlightSmall", RW - 2 * Style.PAD, "muted")
	d.summary:SetPoint("TOPLEFT", d.listHeader, "BOTTOMLEFT", 0, -6)
	d.summary:SetWordWrap(false)
	d.names = {}
	for i = 1, NAME_COLS * NAME_ROWS do
		local fs = text(d.signups, "GameFontHighlightSmall", NAME_W - 6)
		local col, row = math.floor((i - 1) / NAME_ROWS), (i - 1) % NAME_ROWS
		fs:SetPoint("TOPLEFT", d.summary, "BOTTOMLEFT", col * NAME_W, -8 - row * 16)
		fs:SetWordWrap(false)
		d.names[i] = fs
	end
	d.more = text(d.signups, "GameFontHighlightSmall", RW - 2 * Style.PAD, "dim")
	d.more:SetPoint("TOPLEFT", d.summary, "BOTTOMLEFT", 0, -8 - nh)

	-- The changes made here that the site does not have yet are told in the bottom strip, with the button that drops
	-- them (the pill there reloads to send them).
	d.discard = Style.Button(d, L.RAID_DISCARD, 120, function()
		local raid = selected()
		if raid and raid.edit then
			local db = Loot().DB()
			for i, rec in ipairs(db.RaidEdits) do
				if rec == raid.edit then table.remove(db.RaidEdits, i) break end
			end
			Loot().Refresh()
		end
	end, nil, 20, "undo")
	d.discard:SetPoint("RIGHT", f.pill, "LEFT", -8, 0)
end

-- The face switch over the raid's details: the officer's own signup, the management, the raid's randoms.
local function buildFaces()
	v.faces = {}
	local function go(face)
		local id = current()
		if face == "signup" then
			if addon.GuestUI then addon.GuestUI.Forget() end
			mode = "signup"
			if addon.SignupUI then addon.SignupUI.Open(id) end
			UI.Refresh()
		elseif face == "manage" then
			UI.Open(id)
		elseif addon.GuestUI and id then
			addon.GuestUI.Open(id)
		end
	end
	local prev
	for _, face in ipairs({ "signup", "manage", "guests" }) do
		local t = Style.Tab(v, "", 128, function() go(face) end, face == "signup" and "invite" or face == "manage"
			and "options" or "roster")
		t:SetHeight(24)
		if prev then t:SetPoint("LEFT", prev, "RIGHT", 4, 0) else t:SetPoint("TOPLEFT", v, "TOPLEFT", X, -58) end
		v.faces[face] = t
		prev = t
	end
end

local function build(f)
	v = CreateFrame("Frame", nil, f.body)
	v:SetAllPoints(f.body)
	v:Hide()
	local rule = Style.Rule(v, true)
	rule:SetPoint("TOPLEFT", v, "TOPLEFT", LW, 0)
	rule:SetPoint("BOTTOMLEFT", v, "BOTTOMLEFT", LW, 0)
	buildList()
	buildDetail(f)
	if addon.SignupUI then addon.SignupUI.Attach(v, f) end
	if addon.GuestUI then addon.GuestUI.Attach(v, f) end
	buildFaces()
end

function UI.Attach(f, shown)
	if shown and not v then build(f) end
	if v then
		v:SetShown(shown)
		if shown then Invite.AskRoster() end
		if shown and UI.Mode() == "signup" and addon.Signup then addon.Signup.Opened() end
	end
end

-- Refresh ----------------------------------------------------------------------------------------------------------------

-- counts are a raid's sign-ups that come or may come, its reserves and the characters who made them.
local function counts(raid)
	local signed, chars = 0, {}
	for _, su in ipairs(type(raid.signups) == "table" and raid.signups or {}) do
		if su.status == "yes" or su.status == "maybe" then signed = signed + 1 end
	end
	for _, r in ipairs(type(raid.reserves) == "table" and raid.reserves or {}) do chars[LootCore.Fold(r.name)] = true end
	local reservers = 0
	for _ in pairs(chars) do reservers = reservers + 1 end
	return signed, type(raid.reserves) == "table" and #raid.reserves or 0, reservers
end

local function refreshList(raids, raid)
	local l, loot = v.list, Loot()
	l.count:SetText(#raids > 0 and tostring(#raids) or "")
	local forLoot = loot.Raid()
	for i, e in ipairs(l.entries) do
		local r = raids[i]
		e.raid = r
		if r then
			local signed, reserves = counts(r)
			local sub = string.format(L.RAIDS_COUNTS_SHORT, signed, reserves)
			if r.edit then
				sub = Style.Color("warn", L.RAIDS_WAITS_SHORT)
			elseif forLoot and forLoot.id == r.id then
				-- Without the reserves: the line has no room for all three.
				sub = string.format(L.RAIDS_SIGNED_SHORT, signed) .. Style.Color("gold", L.RAIDS_FOR_LOOT)
			end
			e:Set(loot.Date(r.starts or 0), Style.Color(STATUS_COLOR[r.status] or "muted", L.RAID_STATUS[r.status] or r.status or "?"),
				r.title or "?", sub)
			e:SetSelected(raid ~= nil and r.id == raid.id)
			e:Show()
		else
			e:Hide()
		end
	end
	l.more:SetText(#raids > LIST_ROWS and string.format(L.INV_MORE, #raids - LIST_ROWS) or "")
end

-- byRole orders the sign-ups shown: tanks, healers, damage; in a role those who come before the maybes, then by name.
local function byRole(a, b)
	local function rank(role)
		for i, r in ipairs(ROLES) do
			if r == role then return i end
		end
		return #ROLES + 1
	end
	local ra, rb = rank(a.su.role), rank(b.su.role)
	if ra ~= rb then return ra < rb end
	if a.su.status ~= b.su.status then return a.su.status == "yes" end
	return LootCore.Fold(a.su.name) < LootCore.Fold(b.su.name)
end

-- roleCounts is how many of the sign-ups shown play each role, the maybes among them.
local function roleCounts(shown)
	local n, out = {}, {}
	for _, x in ipairs(shown) do n[x.su.role or ""] = (n[x.su.role or ""] or 0) + 1 end
	for i, role in ipairs(ROLES) do
		out[i] = Style.Inline(ROLE_ICONS[role], 11, "muted") .. " " .. (n[role] or 0)
	end
	return table.concat(out, "  ")
end

local function refreshDetail(raid)
	local d, loot = v.detail, Loot()
	d.pane.title:SetText(raid.title or "?")
	d.pane.info:SetText(string.format("%s · %s · SR %d", raid.zoneName and raid.zoneName ~= "" and raid.zoneName or "?",
		loot.Date(raid.starts or 0), raid.sr or 0))
	d.pane.badge:Set(STATUS_COLOR[raid.status] or "muted", L.RAID_STATUS[raid.status] or raid.status or "?")
	d.content:ClearAllPoints()
	d.content:SetPoint("TOPLEFT", v, "TOPLEFT", X, UI.Top())
	if not v.title:HasFocus() then v.title:SetText(raid.title or "") end
	if not v.starts:HasFocus() then v.starts:SetText(when(raid.starts)) end
	d.srValue:SetText(tostring(raid.sr or 0))
	d.srLess:SetEnabled((raid.sr or 0) > SR_MIN)
	d.srMore:SetEnabled((raid.sr or 0) < SR_MAX)
	d.open:SetEnabled(raid.status ~= "open")
	d.lock:SetEnabled(raid.status ~= "locked")
	d.done:SetEnabled(raid.status ~= "done")

	-- The changes made here that the site does not have yet, in the bottom strip.
	if raid.edit then
		local fields = {}
		for _, k in ipairs(LootCore.EDIT_FIELDS) do
			if raid.edit[k] ~= nil then fields[#fields + 1] = L.RAID_FIELDS[k] end
		end
		addon.LootUI.SetStatus(Style.Color("warn", string.format(L.RAID_PENDING, table.concat(fields, ", "))), "clock", "warn")
		addon.LootUI.Frame().status:SetPoint("RIGHT", d.discard, "LEFT", -8, 0)
	else
		local sync = loot.Sync()
		addon.LootUI.SetStatus(sync and string.format(L.RAIDS_DATA, sync.generated and loot.Date(sync.generated) or "?")
			or L.NO_SITE_DATA_UI, "sync")
	end
	d.discard:SetShown(raid.edit ~= nil)

	-- Who signed up.
	local s = Options.Get()
	local signups = raid.signups
	local shown, cnt, plan = {}, { group = 0, online = 0, offline = 0, me = 0, unknown = 0 }, nil
	local rosterKnown = false
	if type(signups) == "table" then
		local opts = Invite.Opts(s.InviteMaybe)
		plan = Core.Plan(signups, opts)
		local seen = {}
		for _, su in ipairs(signups) do
			local key = LootCore.Fold(su.name)
			if (su.status == "yes" or su.status == "maybe") and key ~= "" and not seen[key] then
				seen[key] = true
				local state = Core.State(su.name, opts)
				cnt[state] = cnt[state] + 1
				shown[#shown + 1] = { su = su, state = state }
			end
		end
		table.sort(shown, byRole)
		-- Until the game gives the guild's roster nobody is in it: that says nothing of anyone.
		rosterKnown = next(opts.online or {}) ~= nil
	end
	if not plan then
		d.summary:SetText(Style.Color("warn", L.INV_NO_SIGNUPS_DATA))
	elseif #shown == 0 then
		d.summary:SetText(Style.Color("dim", L.INV_NONE))
	else
		d.summary:SetText(string.format(L.INV_SUMMARY, plan.yes, plan.maybe, cnt.group + cnt.me, cnt.online, cnt.offline)
			.. "    " .. roleCounts(shown))
	end
	local _, reserves, reservers = counts(raid)
	local hard = type(raid.hard) == "table" and #raid.hard or 0
	d.listHeader.right:SetText(string.format(L.RAID_RESERVES_LINE, reserves, reservers, hard))
	for i, fs in ipairs(d.names) do
		local x = shown[i]
		if x then
			local su = x.su
			local state = L.INV_STATE[x.state]
			if x.state == "unknown" and (su.guest or not rosterKnown) then state = "" end -- a random has a tag of its own
			-- A signup taken in the game that has not reached the site yet carries a clock.
			fs:SetText(string.format("%s %s%s%s  %s%s", Style.Inline(ROLE_ICONS[su.role] or "dot", 11, "muted"),
				Style.Color(STATE_COLOR[x.state], su.name),
				su.guest and Style.Color("info", L.GUEST_TAG) or "",
				su.status == "maybe" and Style.Color("warn", L.INV_MAYBE_TAG) or "", Style.Color("dim", state),
				su.pending and " " .. Style.Inline("clock", 11, "warn") or ""))
		else
			fs:SetText("")
		end
	end
	d.more:SetText(#shown > #d.names and string.format(L.INV_MORE, #shown - #d.names) or "")
	d.maybe:Refresh()
	local n = plan and #plan.invite or 0
	d.invite:SetText(n > 0 and string.format(L.INV_BUTTON_N, n) or L.INV_BUTTON)
	d.invite:SetEnabled(n > 0 and Invite.CanInvite())
	-- The gathering: while open, the button closes it and counts down; the minutes are set while it is closed.
	local g = Invite.Gathering()
	if g then
		local left = Invite.GatherLeft()
		d.gather:SetText(string.format(L.GATHER_STOP, math.floor(left / 60), left % 60))
		d.gather:SetIcon("stop")
		d.gatherLeft:SetText(string.format(L.GATHER_INVITED, Invite.GatherInvited()))
	else
		d.gather:SetText(L.GATHER_BUTTON)
		d.gather:SetIcon("guild")
		d.gatherFor:SetText(L.GATHER_FOR)
		if not d.minutes:HasFocus() then d.minutes:SetText(tostring(Invite.GatherMinutes())) end
	end
	d.gatherLeft:SetShown(g ~= nil)
	d.gatherFor:SetShown(not g)
	d.minutes:SetShown(not g)
	d.minutesLabel:SetShown(not g)
	d.gather:SetEnabled(g ~= nil or Invite.CanInvite())
end

-- refreshFaces shows the face switch to the guild master and officers while a raid is shown, the face up in gold.
local function refreshFaces(face, id)
	local officer = Loot().IsOfficer() and id ~= nil
	local guests = 0
	local raid = id and LootCore.RaidByID(Loot().Sync(), id)
	if raid and addon.SignupCore then guests = #addon.SignupCore.Guests(raid) end
	for name, t in pairs(v.faces) do
		t:SetShown(officer)
		t:SetActive(name == face)
	end
	v.faces.signup:SetText(L.FACE_SIGNUP)
	v.faces.manage:SetText(L.FACE_MANAGE)
	v.faces.guests:SetText(string.format(L.FACE_GUESTS, guests))
	v.faces.manage:SetEnabled(raid ~= nil)
	v.faces.guests:SetEnabled(raid ~= nil)
end

function UI.Refresh()
	if not v or not v:IsShown() then return end
	local signup = UI.Mode() == "signup" and addon.SignupUI ~= nil
	local Guests = addon.GuestUI
	if addon.SignupUI then addon.SignupUI.SetShown(signup) end
	if signup then
		v.list:Hide()
		v.detail:Hide()
		if Guests then Guests.SetShown(false) end
		addon.SignupUI.Refresh()
		refreshFaces("signup", addon.SignupUI.Current())
		return
	end
	local sync = Loot().Sync()
	local raids = LootCore.SortedRaids(sync)
	local raid = pick(raids, v.raidID)
	if v.raidID and (not raid or raid.id ~= v.raidID) then v.raidID = nil end -- the raid left the site's data
	local guests = raid ~= nil and Guests ~= nil and Guests.IsOpen(raid.id)
	v.list:Show()
	refreshList(raids, raid)
	v.list.empty:SetText(raid and "" or (sync and L.RAIDS_NONE or L.NO_SITE_DATA_UI))
	v.detail:SetShown(raid ~= nil and not guests)
	if Guests then Guests.SetShown(guests) end
	addon.LootUI.Frame().subtitle:SetText(raid and (L.TAB_RAID .. " · " .. (raid.title or "?")) or L.TAB_RAID)
	refreshFaces(guests and "guests" or "manage", raid and raid.id)
	if guests then
		Guests.Refresh(raid)
	elseif raid then
		refreshDetail(raid)
	else
		addon.LootUI.SetStatus(sync and string.format(L.RAIDS_DATA, sync.generated and Loot().Date(sync.generated) or "?")
			or "", "sync")
	end
end
