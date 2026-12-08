-- The Raid tab of the /cr window: the site's raids, then one raid's details.
--
-- The list: every raid Sidekick brought (from three days back to two weeks ahead), soonest first, with its state, time,
-- zone, reserves and sign-ups, and a button that closes its soft reserves (or opens them again). A click on a raid
-- opens its details. The game reads the site's data only at login and /reload, and the changes made here reach the
-- site the same way (Sidekick takes them from the SavedVariables), so the list's head says how old the data is and how
-- many changes wait, with a button that reloads. Until the site has them, a raid shows the changes made here.
--
-- The details: the raid's title, start and SR count to change, its state (SR open, SR closed, raid done), whether the
-- loot is for it; under them who signed up for it, and the invites (InviteGame.lua). LootUI.lua owns the window.
--
-- Only the guild master and officers change raids (Loot.IsOfficer, as on the site): for anyone else the list has no
-- SR buttons and the details cannot be edited; Loot.EditRaid refuses them too.
--
-- The tab has a second face, the members' signup for the coming raids (SignupUI.lua), which any rank uses: an officer
-- with the site's data sees the management first and switches with a button, anyone else sees the signup first.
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

-- Mode is the tab's face: the management of the site's raids ("manage") or the members' signup ("signup"). Until the
-- player picks one, an officer with the site's data manages and anyone else signs up.
function UI.Mode()
	if mode then return mode end
	return Loot().IsOfficer() and Loot().SiteSync() ~= nil and "manage" or "signup"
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
	v.raidID = id
	UI.SetMode("manage")
end

-- toggleSR closes a raid's soft reserves, or opens them again.
local function toggleSR(raid)
	if not raid then return end
	Loot().EditRaid(raid.id, { Status = raid.status == "open" and "locked" or "open" })
end

-- The list ---------------------------------------------------------------------------------------------------------------

local function buildList(f)
	local l = CreateFrame("Frame", nil, v)
	l:SetAllPoints(v)
	v.list = l

	l.header = Style.Section(l, "raid", L.RAIDS_HEADER, f.top, 1)
	Style.Info(l.header, L.RAIDS_HINT)
	l.header.right:SetPoint("RIGHT", -22, 0)
	l.data = text(l, "GameFontHighlightSmall", CW - 140, "muted")
	l.data:SetPoint("TOPLEFT", l.header, "BOTTOMLEFT", 0, -6)
	l.data:SetSpacing(2)
	l.reload = Style.Button(l, L.RELOAD, 132, function() Loot().Reload() end, nil, 24, "sync")
	l.reload:SetPoint("TOPRIGHT", l.header, "BOTTOMRIGHT", 0, -6)

	l.rows = {}
	for i = 1, LIST_ROWS do
		local row = CreateFrame("Button", nil, l)
		row:SetSize(CW + 8, ROW_H - 4)
		row:SetPoint("TOPLEFT", l.data, "BOTTOMLEFT", -4, -12 - (i - 1) * ROW_H)
		row.hover = Style.Round(row, row, Style.C.hover, 0.55, 8, "BACKGROUND", 2)
		row.hover:SetShown(false)
		row.title = text(row, "GameFontNormal", CW - 120)
		row.title:SetPoint("TOPLEFT", 6, -4)
		row.title:SetWordWrap(false)
		row.when = text(row, "GameFontHighlightSmall", CW - 120)
		row.when:SetPoint("TOPLEFT", row.title, "BOTTOMLEFT", 0, -3)
		row.when:SetWordWrap(false)
		row.counts = text(row, "GameFontHighlightSmall", CW - 120, "dim")
		row.counts:SetPoint("TOPLEFT", row.when, "BOTTOMLEFT", 0, -2)
		row.counts:SetWordWrap(false)
		row.sr = Style.Button(row, L.SR_CLOSE, 108, function(self) toggleSR(self:GetParent().raid) end, nil, 24)
		row.sr:SetPoint("RIGHT", -6, 0)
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

	l.autoHeader = Style.Section(l, "bolt", L.AUTO_HEADER, l.last)
	l.options = Style.Button(l.autoHeader, L.OPEN_OPTIONS, 108, function() addon.LootUI.SetView("options") end, nil, 20,
		"options")
	l.options:SetPoint("RIGHT", l.autoHeader, "RIGHT", 0, 0)
	l.auto = text(l, "GameFontHighlightSmall", CW)
	l.auto:SetPoint("TOPLEFT", l.autoHeader, "BOTTOMLEFT", 0, -6)
	l.auto:SetSpacing(3)
	Style.Card(l, l.autoHeader, l.auto)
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

	d.loot = Style.Button(d, L.RAID_LOOT_FOR, 196, function()
		local db = Loot().DB()
		db.ActiveRaid = db.ActiveRaid ~= v.raidID and v.raidID or nil
		Loot().Refresh()
	end, nil, 24, "loot")
	d.loot:SetPoint("TOPLEFT", d.open, "BOTTOMLEFT", 0, -8)
	d.lootNote = text(d, "GameFontHighlightSmall", CW - 206, "dim")
	d.lootNote:SetPoint("LEFT", d.loot, "RIGHT", 10, 0)

	-- The changes made here and the reload that sends them (and brings the site's newest data).
	d.pending = text(d, "GameFontHighlightSmall", CW, "warn")
	d.pending:SetPoint("TOPLEFT", d.loot, "BOTTOMLEFT", 0, -10)
	d.reload = Style.Button(d, L.RELOAD, 132, function() Loot().Reload() end, "primary", 22, "sync")
	d.reload:SetPoint("TOPRIGHT", d.pending, "BOTTOMLEFT", CW, -6)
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
	d.discard:SetPoint("RIGHT", d.reload, "LEFT", -6, 0)
	d.last = CreateFrame("Frame", nil, d)
	d.last:SetSize(CW, 1)
	d.last:SetPoint("TOPLEFT", d.pending, "BOTTOMLEFT", 0, -32)
	Style.Card(d, d.header, d.last)

	-- Who signed up, and the invites.
	d.listHeader = Style.Section(d, "invite", L.INV_HEADER, d.last)
	Style.Info(d.listHeader, roles())
	d.listHeader.right:SetPoint("RIGHT", -22, 0)
	d.summary = text(d, "GameFontHighlightSmall", CW)
	d.summary:SetPoint("TOPLEFT", d.listHeader, "BOTTOMLEFT", 0, -6)
	d.invite = Style.Button(d, L.INV_BUTTON, 236, function() Invite.InviteSignups(selected()) end, "primary", 26, "invite")
	d.invite:SetPoint("TOPLEFT", d.summary, "BOTTOMLEFT", 0, -8)
	d.convert = Style.Button(d, L.INV_CONVERT, 140, function() Invite.ConvertToRaid() end, nil, 26, "raid")
	d.convert:SetPoint("LEFT", d.invite, "RIGHT", 6, 0)
	d.maybe = Style.Check(d, L.INV_MAYBE, function() return Options.Get().InviteMaybe end,
		function(on) Options.Get().InviteMaybe = on; UI.Refresh() end, 260)
	d.maybe:SetPoint("TOPLEFT", d.invite, "BOTTOMLEFT", 0, -8)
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
	-- The switch to the members' signup sits in the list's head, left of the raids' count. It is made after the
	-- management's own buttons, and the signup's view after it.
	local l = v.list
	l.signup = Style.Button(l.header, L.SIGNUP_OPEN, 112, function() UI.SetMode("signup") end, nil, 20, "invite")
	l.signup:SetPoint("RIGHT", l.header, "RIGHT", -22, 0)
	l.header.right:SetPoint("RIGHT", l.signup, "LEFT", -8, 0)
	if addon.SignupUI then addon.SignupUI.Attach(v, f) end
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

local function autoText(s)
	local lines = {}
	if s.AutoInvite and (s.InviteWhisper or s.InviteGuild) then
		local where = {}
		if s.InviteWhisper then where[#where + 1] = L.CHANNELS.whisper end
		if s.InviteGuild then where[#where + 1] = L.CHANNELS.guild end
		local words = Core.Keywords(s.Keywords)
		lines[1] = Style.Inline("check", 12, "good") .. " " .. string.format(L.AUTO_INVITE_ON,
			#words > 0 and Style.Color("gold", table.concat(words, ", ")) or "—", table.concat(where, ", "),
			s.InviteGuildOnly and L.GUILD_ONLY or "")
	else
		lines[1] = Style.Inline("close", 12, "dim") .. " " .. Style.Color("muted", L.AUTO_INVITE_OFF)
	end
	lines[2] = s.AcceptGuild and (Style.Inline("check", 12, "good") .. " " .. L.AUTO_ACCEPT_ON)
		or (Style.Inline("close", 12, "dim") .. " " .. Style.Color("muted", L.AUTO_ACCEPT_OFF))
	return table.concat(lines, "\n")
end

-- dataText is the list head's line: how old the site's data is, and the changes that wait for a reload.
local function dataText(sync)
	local loot = Loot()
	if not sync then return L.NO_SITE_DATA_UI end
	local s = string.format(L.RAIDS_DATA, sync.generated and loot.Date(sync.generated) or "?")
	local n, signups = loot.PendingEdits(), loot.PendingSignups()
	if n > 0 then s = s .. "\n" .. Style.Color("warn", string.format(L.RAIDS_PENDING, n)) end
	if signups > 0 then s = s .. "\n" .. Style.Color("warn", string.format(L.RAIDS_SIGNUPS_PENDING, signups)) end
	return s
end

local function srButton(b, raid, officer)
	if raid.status == "done" or not officer then
		b:Hide()
		return
	end
	b:SetText(raid.status == "open" and L.SR_CLOSE or L.SR_OPEN)
	b:SetIcon(raid.status == "open" and "close" or "undo")
	b:SetLook(raid.status == "open" and "primary" or nil)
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
	local forLoot, officer = loot.Raid(), loot.IsOfficer()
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
			srButton(row.sr, raid, officer)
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
	l.auto:SetText(autoText(Options.Get()))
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
	-- The guild master and officers change the raid; the others see it as it is.
	local officer = loot.IsOfficer()
	v.title:EnableMouse(officer)
	v.starts:EnableMouse(officer)
	d.srValue:SetText(tostring(raid.sr or 0))
	d.srLess:SetEnabled(officer and (raid.sr or 0) > SR_MIN)
	d.srMore:SetEnabled(officer and (raid.sr or 0) < SR_MAX)
	d.open:SetEnabled(officer and raid.status ~= "open")
	d.lock:SetEnabled(officer and raid.status ~= "locked")
	d.done:SetEnabled(officer and raid.status ~= "done")

	local db, forLoot = loot.DB(), loot.Raid()
	d.loot:SetText(db.ActiveRaid == raid.id and L.RAID_LOOT_AUTO or L.RAID_LOOT_FOR)
	if forLoot and forLoot.id == raid.id then
		d.lootNote:SetText(Style.Color("good", db.ActiveRaid == raid.id and L.RAID_LOOT_CHOSEN or L.RAID_LOOT_BYTIME))
	else
		d.lootNote:SetText(forLoot and string.format(L.RAID_LOOT_OTHER, forLoot.title or "?") or L.RAID_LOOT_NONE)
	end
	if raid.edit then
		local fields = {}
		for _, k in ipairs(LootCore.EDIT_FIELDS) do
			if raid.edit[k] ~= nil then fields[#fields + 1] = L.RAID_FIELDS[k] end
		end
		d.pending:SetText(string.format(L.RAID_PENDING, table.concat(fields, ", ")))
	else
		d.pending:SetText(Style.Color("dim", officer and L.RAID_SAVED or L.RAID_EDIT_OFFICERS))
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
			fs:SetText(string.format("%s %s  %s%s%s", Style.Inline(ROLE_ICONS[su.role] or "dot", 11, "muted"),
				Style.Color(STATE_COLOR[x.state], su.name), Style.Color("dim", L.INV_STATE[x.state]),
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
	local party = loot.Safe(IsInGroup) and not loot.Safe(IsInRaid) and loot.Safe(UnitIsGroupLeader, "player")
	d.convert:SetEnabled(party and true or false)
end

function UI.Refresh()
	if not v or not v:IsShown() then return end
	local signup = UI.Mode() == "signup" and addon.SignupUI ~= nil
	if addon.SignupUI then addon.SignupUI.SetShown(signup) end
	if signup then
		v.list:Hide()
		v.detail:Hide()
		addon.SignupUI.Refresh()
		return
	end
	local sync = Loot().Sync()
	local raid = selected()
	if v.raidID and not raid then v.raidID = nil end -- the raid left the site's data
	v.list:SetShown(raid == nil)
	v.detail:SetShown(raid ~= nil)
	addon.LootUI.Frame().subtitle:SetText(raid and (L.TAB_RAID .. " · " .. (raid.title or "?")) or L.TAB_RAID)
	if raid then refreshDetail(raid) else refreshList(sync) end
end
