-- The Raid tab of the /cr window. Everyone's face of it is the members' signup for the coming raids (SignupUI.lua).
-- The guild master and officers (Loot.IsOfficer, as on the site; Loot.EditRaid refuses anyone else) also have the
-- management of the site's raids here: they see it first when their addon has the site's data, and switch between
-- the two faces with a button in the list's head.
--
-- The management's list: every raid Sidekick brought (from three days back to two weeks ahead), soonest first, with
-- its state, time, zone, reserves and sign-ups; a raid starting within a few hours has a button that invites its
-- sign-ups. A click on a raid opens its details. The game reads the site's data only at login and /reload, and the
-- changes made here reach the site the same way (Sidekick takes them from the SavedVariables): the list's head says
-- how old the data is, the window's title bar how much waits for a reload (LootUI.lua). Until the site has them, a
-- raid shows the changes made here.
--
-- The details: the raid's title, start and SR count to change, its state (SR open, SR closed, raid done); under them
-- who signed up for it, and the invites (InviteGame.lua). The sign-ups' head opens the raid's randoms (GuestUI.lua):
-- the soft reserves of characters from outside the guild, entered by hand. LootUI.lua owns the window.
local _, addon = ...
local Core, Invite, Options, L, Style = addon.InviteCore, addon.Invite, addon.Options, addon.L, addon.Style
local LootCore = addon.LootCore
local UI = {}
addon.RaidUI = UI

local CW = Style.CW
local LIST_ROWS, ROW_H = 7, 50
local ROWS = 7 -- two columns of sign-ups
local COLW = CW / 2
local LABEL_W = 118
local STATE_COLOR = { me = "gold", group = "good", online = "text", offline = "dim", unknown = "muted" }
local STATUS_COLOR = { open = "good", locked = "warn", done = "muted" }
local ROLE_ICONS = { tank = "tank", healer = "healer", dps = "dps" }
local SR_MIN, SR_MAX, TITLE_MAX = 1, 3, 80 -- as the site takes them
local INVITE_BEFORE, INVITE_AFTER = 3 * 3600, 4 * 3600 -- the list's invite button: from 3 h before the start to 4 h on
local v
local mode -- "manage" or "signup" once the player chose a face in this session; nil: UI.Mode decides

local function text(parent, font, width, color)
	return Style.Text(parent, font, width, color)
end

local function Loot() return addon.Loot end

-- roles is the legend of the role icons, for the sign-ups' tooltip.
local function roles()
	local out = {}
	for _, role in ipairs({ "tank", "healer", "dps" }) do
		out[#out + 1] = Style.Inline(ROLE_ICONS[role], 12, "muted") .. " " .. L.ROLES[role]
	end
	return table.concat(out, "    ")
end

-- when is a time as the edit field shows it and takes it back (LootCore.ParseWhen).
local function when(t)
	return Loot().Safe(date, "%d.%m %H:%M", t) or ""
end

local function selected()
	return v and v.raidID and LootCore.RaidByID(Loot().Sync(), v.raidID)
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

-- Open shows a raid's details in the management; nil goes back to its list.
function UI.Open(id)
	if not v then return end
	-- A field being typed in is taken first, for the raid it belongs to.
	if v.title then v.title:ClearFocus() end
	if v.starts then v.starts:ClearFocus() end
	if addon.GuestUI then addon.GuestUI.Forget() end
	v.raidID = id
	UI.SetMode("manage")
end

-- The list ---------------------------------------------------------------------------------------------------------------

local function buildList(f)
	local l = CreateFrame("Frame", nil, v)
	l:SetAllPoints(v)
	v.list = l

	l.header = Style.Section(l, "raid", L.RAIDS_HEADER, f.top, 1)
	Style.Info(l.header, L.RAIDS_HINT)
	l.header.right:SetPoint("RIGHT", -22, 0)
	l.data = text(l, "GameFontHighlightSmall", CW, "muted")
	l.data:SetPoint("TOPLEFT", l.header, "BOTTOMLEFT", 0, -6)

	l.rows = {}
	for i = 1, LIST_ROWS do
		local row = CreateFrame("Button", nil, l)
		row:SetSize(CW + 8, ROW_H - 4)
		row:SetPoint("TOPLEFT", l.data, "BOTTOMLEFT", -4, -12 - (i - 1) * ROW_H)
		row.hover = Style.Round(row, row, Style.C.hover, 0.55, 8, "BACKGROUND", 2)
		row.hover:SetShown(false)
		row.title = text(row, "GameFontNormal", CW - 136)
		row.title:SetPoint("TOPLEFT", 6, -4)
		row.title:SetWordWrap(false)
		row.when = text(row, "GameFontHighlightSmall", CW - 136)
		row.when:SetPoint("TOPLEFT", row.title, "BOTTOMLEFT", 0, -3)
		row.when:SetWordWrap(false)
		row.counts = text(row, "GameFontHighlightSmall", CW - 136, "dim")
		row.counts:SetPoint("TOPLEFT", row.when, "BOTTOMLEFT", 0, -2)
		row.counts:SetWordWrap(false)
		-- A raid starting soon invites its sign-ups from here (InviteGame.lua), as its details' button does.
		row.invite = Style.Button(row, "", 124, function(self) Invite.InviteSignups(self:GetParent().raid) end, "primary",
			24, "invite")
		row.invite:SetPoint("RIGHT", -6, 0)
		row:SetScript("OnEnter", function(self) self.hover:SetShown(true) end)
		row:SetScript("OnLeave", function(self) self.hover:SetShown(false) end)
		row:SetScript("OnClick", function(self) if self.raid then UI.Open(self.raid.id) end end)
		l.rows[i] = row
	end
	l.empty = text(l, "GameFontHighlightSmall", CW, "dim")
	l.empty:SetPoint("TOPLEFT", l.data, "BOTTOMLEFT", 0, -12)
	l.last = CreateFrame("Frame", nil, l)
	l.last:SetSize(CW, 1)
	Style.Card(l, l.header, l.last)
end

-- The details ------------------------------------------------------------------------------------------------------------

local function label(parent, s, anchor, y)
	local fs = text(parent, "GameFontHighlightSmall", LABEL_W - 8, "muted")
	fs:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, y)
	fs:SetHeight(24)
	fs:SetJustifyV("MIDDLE")
	fs:SetText(s)
	return fs
end

local function buildDetail(f)
	local d = CreateFrame("Frame", nil, v)
	d:SetAllPoints(v)
	v.detail = d

	d.header = Style.Section(d, "raid", "", f.top, 1)
	d.back = Style.Button(d.header, L.RAIDS_BACK, 96, function() UI.Open(nil) end, nil, 20, "undo")
	d.back:SetPoint("RIGHT", d.header, "RIGHT", 0, 0)
	d.badge = Style.Badge(d.header)
	d.badge:SetPoint("RIGHT", d.back, "LEFT", -8, 0)
	d.info = text(d, "GameFontHighlightSmall", CW)
	d.info:SetPoint("TOPLEFT", d.header, "BOTTOMLEFT", 0, -6)
	d.info:SetSpacing(3)

	d.titleLabel = label(d, L.RAID_TITLE, d.info, -10)
	v.title = Style.Edit(d, CW - LABEL_W, function(s)
		local raid = selected()
		if not raid then return end
		s = (s or ""):gsub("^%s+", ""):gsub("%s+$", "")
		if s ~= "" and s ~= raid.title then Loot().EditRaid(raid.id, { Title = s:sub(1, TITLE_MAX) }) end
		UI.Refresh()
	end, function() local raid = selected() return raid and raid.title or "" end)
	v.title:SetMaxLetters(TITLE_MAX)
	v.title:SetPoint("LEFT", d.titleLabel, "LEFT", LABEL_W, 0)

	d.startsLabel = label(d, L.RAID_STARTS, d.titleLabel, -6)
	v.starts = Style.Edit(d, 130, function(s)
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
	d.startsHint = text(d, "GameFontHighlightSmall", CW - LABEL_W - 140, "dim")
	d.startsHint:SetPoint("LEFT", v.starts, "RIGHT", 10, 0)
	d.startsHint:SetText(L.RAID_STARTS_HINT)

	d.srLabel = label(d, L.RAID_SR, d.startsLabel, -6)
	local function setSR(delta)
		local raid = selected()
		if not raid then return end
		local n = math.max(SR_MIN, math.min(SR_MAX, (raid.sr or 1) + delta))
		if n ~= raid.sr then Loot().EditRaid(raid.id, { SR = n }) end
	end
	d.srLess = Style.Button(d, "-", 26, function() setSR(-1) end, nil, 24)
	d.srLess:SetPoint("LEFT", d.srLabel, "LEFT", LABEL_W, 0)
	d.srValue = text(d, "GameFontNormal", 30, "gold")
	d.srValue:SetJustifyH("CENTER")
	d.srValue:SetPoint("LEFT", d.srLess, "RIGHT", 2, 0)
	d.srMore = Style.Button(d, "+", 26, function() setSR(1) end, nil, 24)
	d.srMore:SetPoint("LEFT", d.srValue, "RIGHT", 2, 0)

	-- The raid's state: one button for each, the current one greyed out.
	local bw = math.floor((CW - 12) / 3)
	d.open = Style.Button(d, L.SR_OPEN, bw, function() Loot().EditRaid(v.raidID, { Status = "open" }) end, nil, 26, "undo")
	d.open:SetPoint("TOPLEFT", d.srLabel, "BOTTOMLEFT", 0, -10)
	d.lock = Style.Button(d, L.SR_CLOSE, bw, function() Loot().EditRaid(v.raidID, { Status = "locked" }) end, "primary",
		26, "close")
	d.lock:SetPoint("LEFT", d.open, "RIGHT", 6, 0)
	d.done = Style.Button(d, L.RAID_FINISH, bw, function() Loot().EditRaid(v.raidID, { Status = "done" }) end, nil, 26,
		"done")
	d.done:SetPoint("LEFT", d.lock, "RIGHT", 6, 0)

	-- The changes made here that the site does not have yet, and the button that drops them (the window's title bar
	-- reloads to send them).
	d.pending = text(d, "GameFontHighlightSmall", CW - 106, "warn")
	d.pending:SetPoint("TOPLEFT", d.open, "BOTTOMLEFT", 0, -14)
	d.discard = Style.Button(d, L.RAID_DISCARD, 96, function()
		local raid = selected()
		if raid and raid.edit then
			local db = Loot().DB()
			for i, rec in ipairs(db.RaidEdits) do
				if rec == raid.edit then table.remove(db.RaidEdits, i) break end
			end
			Loot().Refresh()
		end
	end, nil, 22, "close")
	d.discard:SetPoint("TOPRIGHT", d.open, "BOTTOMLEFT", CW, -8)
	d.last = CreateFrame("Frame", nil, d)
	d.last:SetSize(CW, 1)
	Style.Card(d, d.header, d.last)

	-- Who signed up, and the invites.
	d.listHeader = Style.Section(d, "invite", L.INV_HEADER, d.last)
	Style.Info(d.listHeader, roles())
	-- The raid's randoms (GuestUI.lua), left of the sign-ups' count.
	d.guests = Style.Button(d.listHeader, L.GUESTS_OPEN, 112, function()
		if addon.GuestUI and v.raidID then addon.GuestUI.Open(v.raidID) end
	end, nil, 20, "roster")
	d.guests:SetPoint("RIGHT", d.listHeader, "RIGHT", -22, 0)
	d.listHeader.right:SetPoint("RIGHT", d.guests, "LEFT", -8, 0)
	d.summary = text(d, "GameFontHighlightSmall", CW)
	d.summary:SetPoint("TOPLEFT", d.listHeader, "BOTTOMLEFT", 0, -6)
	d.invite = Style.Button(d, L.INV_BUTTON, 236, function() Invite.InviteSignups(selected()) end, "primary", 26, "invite")
	d.invite:SetPoint("TOPLEFT", d.summary, "BOTTOMLEFT", 0, -8)
	-- The raid gathering (InviteGame.lua): the call in guild chat, then keyword invites from there for the minutes set.
	d.gather = Style.Button(d, L.GATHER_BUTTON, 236, function() Invite.ToggleGather(selected()) end, nil, 26, "guild")
	d.gather:SetPoint("TOPLEFT", d.invite, "BOTTOMLEFT", 0, -6)
	d.gatherFor = text(d, "GameFontHighlightSmall", nil, "muted")
	d.gatherFor:SetPoint("LEFT", d.gather, "RIGHT", 10, 0)
	d.minutes = Style.Edit(d, 40, function(t)
		local n = tonumber(t)
		if n and n >= 1 and n <= 120 then Options.Get().GatherMinutes = math.floor(n) end
		UI.Refresh()
	end, function() return tostring(Invite.GatherMinutes()) end)
	d.minutes:SetNumeric(true)
	d.minutes:SetMaxLetters(3)
	d.minutes:SetJustifyH("CENTER")
	d.minutes:SetPoint("LEFT", d.gatherFor, "RIGHT", 6, 0)
	d.minutesLabel = text(d, "GameFontHighlightSmall", nil, "muted")
	d.minutesLabel:SetPoint("LEFT", d.minutes, "RIGHT", 6, 0)
	d.minutesLabel:SetText(L.GATHER_MIN)
	d.maybe = Style.Check(d, L.INV_MAYBE, function() return Options.Get().InviteMaybe end,
		function(on) Options.Get().InviteMaybe = on; UI.Refresh() end, 260)
	d.maybe:SetPoint("TOPLEFT", d.gather, "BOTTOMLEFT", 0, -8)
	d.names = {}
	for i = 1, ROWS * 2 do
		local fs = text(d, "GameFontHighlightSmall", COLW - 8)
		local col, row = math.floor((i - 1) / ROWS), (i - 1) % ROWS
		fs:SetPoint("TOPLEFT", d.maybe, "BOTTOMLEFT", col * COLW, -10 - row * 15)
		fs:SetWordWrap(false)
		d.names[i] = fs
	end
	d.more = text(d, "GameFontHighlightSmall", CW, "dim")
	d.more:SetPoint("TOPLEFT", d.maybe, "BOTTOMLEFT", 0, -10 - ROWS * 15)
	Style.Card(d, d.listHeader, d.more)
end

local function build(f)
	v = CreateFrame("Frame", nil, f)
	v:SetAllPoints(f)
	v:Hide()
	buildList(f)
	buildDetail(f)
	-- The switch to the officer's own signup sits in the list's head, left of the raids' count. It is made after the
	-- management's own buttons, and the signup's view after it.
	local l = v.list
	l.signup = Style.Button(l.header, L.SIGNUP_OPEN, 112, function() UI.SetMode("signup") end, nil, 20, "invite")
	l.signup:SetPoint("RIGHT", l.header, "RIGHT", -22, 0)
	l.header.right:SetPoint("RIGHT", l.signup, "LEFT", -8, 0)
	if addon.SignupUI then addon.SignupUI.Attach(v, f) end
	if addon.GuestUI then addon.GuestUI.Attach(v, f) end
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

-- dataText is the list head's line: how old the site's data is (what waits for a reload, the title bar says).
local function dataText(sync)
	if not sync then return L.NO_SITE_DATA_UI end
	return string.format(L.RAIDS_DATA, sync.generated and Loot().Date(sync.generated) or "?")
end

-- inviteButton offers a raid's invites in its list row while it starts within a few hours and someone is left to
-- invite: online and not in the group (InviteCore.Plan, "maybe" too when the setting says so).
local function inviteButton(b, raid, t)
	local starts = tonumber(raid.starts) or 0
	local soon = raid.status ~= "done" and starts - t <= INVITE_BEFORE and t - starts <= INVITE_AFTER
	local n = soon and type(raid.signups) == "table"
		and #Core.Plan(raid.signups, Invite.Opts(Options.Get().InviteMaybe)).invite or 0
	if n == 0 then
		b:Hide()
		return
	end
	b:SetText(string.format(L.INV_ROW, n))
	b:SetEnabled(Invite.CanInvite())
	b:Show()
end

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

local function refreshList(sync)
	local l, loot = v.list, Loot()
	l.data:SetText(dataText(sync))
	local raids = LootCore.SortedRaids(sync)
	l.header.right:SetText(#raids > 0 and tostring(#raids) or "")
	local forLoot, t = loot.Raid(), loot.Safe(time) or 0
	local prev = l.data
	for i, row in ipairs(l.rows) do
		local raid = raids[i]
		row.raid = raid
		if raid then
			local signed, reserves, reservers = counts(raid)
			row.title:SetText(Style.Color("gold", raid.title or "?") .. "  " ..
				Style.Color(STATUS_COLOR[raid.status] or "muted", L.RAID_STATUS[raid.status] or raid.status or "?"))
			row.when:SetText(loot.Date(raid.starts or 0) .. (raid.zoneName and raid.zoneName ~= "" and
				Style.Color("dim", " · " .. raid.zoneName) or "") .. (forLoot and forLoot.id == raid.id and
				Style.Color("gold", L.RAIDS_FOR_LOOT) or ""))
			row.counts:SetText(string.format(L.RAIDS_COUNTS, raid.sr or 0, reserves, reservers, signed)
				.. (raid.edit and Style.Color("warn", L.RAIDS_WAITS) or ""))
			inviteButton(row.invite, raid, t)
			row:Show()
			prev = row
		else
			row:Hide()
		end
	end
	local more = #raids > LIST_ROWS and string.format(L.INV_MORE, #raids - LIST_ROWS) or ""
	l.empty:SetText(#raids == 0 and (sync and L.RAIDS_NONE or "") or more)
	l.empty:ClearAllPoints()
	if #raids == 0 then
		l.empty:SetPoint("TOPLEFT", l.data, "BOTTOMLEFT", 0, -12)
	else
		l.empty:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 4, -2)
	end
	l.last:ClearAllPoints()
	l.last:SetPoint("TOPLEFT", l.empty, "BOTTOMLEFT", 0, -4)
end

local function refreshDetail(raid)
	local d, loot = v.detail, Loot()
	d.header:SetText(raid.title or "?")
	d.badge:Set(STATUS_COLOR[raid.status] or "muted", L.RAID_STATUS[raid.status] or raid.status or "?")
	local signed, reserves, reservers = counts(raid)
	local hard = type(raid.hard) == "table" and #raid.hard or 0
	d.info:SetText(string.format(L.RAID_INFO, raid.zoneName and raid.zoneName ~= "" and raid.zoneName or "?",
		loot.Date(raid.starts or 0), reserves, reservers, hard, signed))
	if not v.title:HasFocus() then v.title:SetText(raid.title or "") end
	if not v.starts:HasFocus() then v.starts:SetText(when(raid.starts)) end
	d.srValue:SetText(tostring(raid.sr or 0))
	d.srLess:SetEnabled((raid.sr or 0) > SR_MIN)
	d.srMore:SetEnabled((raid.sr or 0) < SR_MAX)
	d.open:SetEnabled(raid.status ~= "open")
	d.lock:SetEnabled(raid.status ~= "locked")
	d.done:SetEnabled(raid.status ~= "done")

	-- The changes made here that the site does not have yet; without any, the card ends under the state's buttons.
	d.last:ClearAllPoints()
	if raid.edit then
		local fields = {}
		for _, k in ipairs(LootCore.EDIT_FIELDS) do
			if raid.edit[k] ~= nil then fields[#fields + 1] = L.RAID_FIELDS[k] end
		end
		d.pending:SetText(string.format(L.RAID_PENDING, table.concat(fields, ", ")))
		d.last:SetPoint("TOPLEFT", d.open, "BOTTOMLEFT", 0, -34)
	else
		d.pending:SetText("")
		d.last:SetPoint("TOPLEFT", d.open, "BOTTOMLEFT", 0, -2)
	end
	d.discard:SetShown(raid.edit ~= nil)

	-- Who signed up.
	local s = Options.Get()
	local signups = raid.signups
	local shown, cnt, plan = {}, { group = 0, online = 0, offline = 0, me = 0, unknown = 0 }, nil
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
	end
	if not plan then
		d.summary:SetText(Style.Color("warn", L.INV_NO_SIGNUPS_DATA))
	elseif #shown == 0 then
		d.summary:SetText(Style.Color("dim", L.INV_NONE))
	else
		d.summary:SetText(string.format(L.INV_SUMMARY, plan.yes, plan.maybe, cnt.group + cnt.me, cnt.online, cnt.offline))
	end
	d.listHeader.right:SetText(#shown > 0 and tostring(#shown) or "")
	for i, fs in ipairs(d.names) do
		local x = shown[i]
		if x then
			local su = x.su
			-- A signup taken in the game that has not reached the site yet carries a clock.
			fs:SetText(string.format("%s %s  %s%s%s%s", Style.Inline(ROLE_ICONS[su.role] or "dot", 11, "muted"),
				Style.Color(STATE_COLOR[x.state], su.name), Style.Color("dim", L.INV_STATE[x.state]),
				su.guest and Style.Color("info", L.GUEST_TAG) or "",
				su.status == "maybe" and Style.Color("warn", L.INV_MAYBE_TAG) or "",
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
		d.gatherFor:SetText(string.format(L.GATHER_INVITED, Invite.GatherInvited()))
	else
		d.gather:SetText(L.GATHER_BUTTON)
		d.gather:SetIcon("guild")
		d.gatherFor:SetText(L.GATHER_FOR)
		if not d.minutes:HasFocus() then d.minutes:SetText(tostring(Invite.GatherMinutes())) end
	end
	d.minutes:SetShown(not g)
	d.minutesLabel:SetShown(not g)
	d.gather:SetEnabled(g ~= nil or Invite.CanInvite())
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
		return
	end
	local sync = Loot().Sync()
	local raid = selected()
	if v.raidID and not raid then v.raidID = nil end -- the raid left the site's data
	local guests = raid ~= nil and Guests ~= nil and Guests.IsOpen(raid.id)
	v.list:SetShown(raid == nil)
	v.detail:SetShown(raid ~= nil and not guests)
	if Guests then Guests.SetShown(guests) end
	addon.LootUI.Frame().subtitle:SetText(raid and (L.TAB_RAID .. " · " .. (raid.title or "?")) or L.TAB_RAID)
	if guests then
		Guests.Refresh(raid)
	elseif raid then
		refreshDetail(raid)
	else
		refreshList(sync)
	end
end
