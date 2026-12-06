-- The Raid tab of the /crl window, three cards: the site raid of the Loot tab; who signed up for it on
-- cr.danpiel.net, with their role's icon and how each stands (in the group, online, offline), and a button that
-- invites them all; what the invite settings do. The invites are InviteGame.lua's; LootUI.lua owns the window.
local _, addon = ...
local Core, Invite, Options, L, Style = addon.InviteCore, addon.Invite, addon.Options, addon.L, addon.Style
local UI = {}
addon.RaidUI = UI

local CW, ROWS = Style.CW, 15 -- two columns of ROWS names
local COLW = CW / 2
local STATE_COLOR = { me = "gold", group = "good", online = "text", offline = "dim", unknown = "muted" }
local ROLE_ICONS = { tank = "tank", healer = "healer", dps = "dps" }
local v

local function text(parent, font, width, color)
	return Style.Text(parent, font, width, color)
end

-- roles is the legend of the role icons, for the sign-ups' tooltip.
local function roles()
	local out = {}
	for _, role in ipairs({ "tank", "healer", "dps" }) do
		out[#out + 1] = Style.Inline(ROLE_ICONS[role], 12, "muted") .. " " .. L.ROLES[role]
	end
	return table.concat(out, "    ")
end

local function build(f)
	local LootUI = addon.LootUI
	v = CreateFrame("Frame", nil, f)
	v:SetAllPoints(f)
	v:Hide()

	v.raidHeader = Style.Section(v, "raid", L.SITE_RAID, f.top, 1)
	v.raidButton = Style.Button(v.raidHeader, L.RAID_BUTTON, 76, LootUI.NextRaid, nil, 20, "chevron", true)
	v.raidButton:SetPoint("RIGHT", v.raidHeader, "RIGHT", 0, 0)
	v.raid = text(v, "GameFontHighlightSmall", CW)
	v.raid:SetPoint("TOPLEFT", v.raidHeader, "BOTTOMLEFT", 0, -6)
	v.raid:SetSpacing(3)
	Style.Card(v, v.raidHeader, v.raid)

	v.listHeader = Style.Section(v, "invite", L.INV_HEADER, v.raid)
	Style.Info(v.listHeader, roles())
	v.listHeader.right:SetPoint("RIGHT", -22, 0)
	v.summary = text(v, "GameFontHighlightSmall", CW)
	v.summary:SetPoint("TOPLEFT", v.listHeader, "BOTTOMLEFT", 0, -6)

	v.invite = Style.Button(v, L.INV_BUTTON, 236, function() Invite.InviteSignups() end, "primary", 26, "invite")
	v.invite:SetPoint("TOPLEFT", v.summary, "BOTTOMLEFT", 0, -8)
	v.convert = Style.Button(v, L.INV_CONVERT, 140, function() Invite.ConvertToRaid() end, nil, 26, "raid")
	v.convert:SetPoint("LEFT", v.invite, "RIGHT", 6, 0)
	v.maybe = Style.Check(v, L.INV_MAYBE, function() return Options.Get().InviteMaybe end,
		function(on) Options.Get().InviteMaybe = on; UI.Refresh() end, 260)
	v.maybe:SetPoint("TOPLEFT", v.invite, "BOTTOMLEFT", 0, -8)

	v.names = {}
	for i = 1, ROWS * 2 do
		local fs = text(v, "GameFontHighlightSmall", COLW - 8)
		local col, row = math.floor((i - 1) / ROWS), (i - 1) % ROWS
		fs:SetPoint("TOPLEFT", v.maybe, "BOTTOMLEFT", col * COLW, -10 - row * 15)
		fs:SetWordWrap(false)
		v.names[i] = fs
	end
	v.more = text(v, "GameFontHighlightSmall", CW, "dim")
	v.more:SetPoint("TOPLEFT", v.maybe, "BOTTOMLEFT", 0, -10 - ROWS * 15)
	Style.Card(v, v.listHeader, v.more)

	v.autoHeader = Style.Section(v, "bolt", L.AUTO_HEADER, v.more)
	v.options = Style.Button(v.autoHeader, L.OPEN_OPTIONS, 108, function() LootUI.SetView("options") end, nil, 20,
		"options")
	v.options:SetPoint("RIGHT", v.autoHeader, "RIGHT", 0, 0)
	v.auto = text(v, "GameFontHighlightSmall", CW)
	v.auto:SetPoint("TOPLEFT", v.autoHeader, "BOTTOMLEFT", 0, -6)
	v.auto:SetSpacing(3)
	Style.Card(v, v.autoHeader, v.auto)
end

function UI.Attach(f, shown)
	if shown and not v then build(f) end
	if v then
		v:SetShown(shown)
		if shown then Invite.AskRoster() end
	end
end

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

function UI.Refresh()
	if not v or not v:IsShown() then return end
	local Loot = addon.Loot
	local sync, raid, s = Loot.Sync(), Loot.Raid(), Options.Get()
	v.raid:SetText(addon.LootUI.RaidText(sync, raid))
	v.raidButton:SetShown(sync ~= nil and #sync.raids > 0)
	v.maybe:Refresh()
	v.auto:SetText(autoText(s))

	local signups = raid and raid.signups
	local shown, counts, plan = {}, { group = 0, online = 0, offline = 0, me = 0, unknown = 0 }, nil
	if type(signups) == "table" then
		local opts = Invite.Opts(s.InviteMaybe)
		plan = Core.Plan(signups, opts)
		local seen = {}
		for _, su in ipairs(signups) do
			local key = addon.LootCore.Fold(su.name)
			if (su.status == "yes" or su.status == "maybe") and key ~= "" and not seen[key] then
				seen[key] = true
				local state = Core.State(su.name, opts)
				counts[state] = counts[state] + 1
				shown[#shown + 1] = { su = su, state = state }
			end
		end
	end
	if not raid then
		v.summary:SetText("")
	elseif not plan then
		v.summary:SetText(Style.Color("warn", L.INV_NO_SIGNUPS_DATA))
	elseif #shown == 0 then
		v.summary:SetText(Style.Color("dim", L.INV_NONE))
	else
		v.summary:SetText(string.format(L.INV_SUMMARY, plan.yes, plan.maybe, counts.group + counts.me, counts.online,
			counts.offline))
	end
	v.listHeader.right:SetText(#shown > 0 and tostring(#shown) or "")
	for i, fs in ipairs(v.names) do
		local x = shown[i]
		if x then
			local su = x.su
			fs:SetText(string.format("%s %s  %s%s", Style.Inline(ROLE_ICONS[su.role] or "dot", 11, "muted"),
				Style.Color(STATE_COLOR[x.state], su.name), Style.Color("dim", L.INV_STATE[x.state]),
				su.status == "maybe" and Style.Color("warn", L.INV_MAYBE_TAG) or ""))
		else
			fs:SetText("")
		end
	end
	v.more:SetText(#shown > #v.names and string.format(L.INV_MORE, #shown - #v.names) or "")

	local n = plan and #plan.invite or 0
	v.invite:SetText(n > 0 and string.format(L.INV_BUTTON_N, n) or L.INV_BUTTON)
	v.invite:SetEnabled(n > 0 and Invite.CanInvite())
	local party = Loot.Safe(IsInGroup) and not Loot.Safe(IsInRaid) and Loot.Safe(UnitIsGroupLeader, "player")
	v.convert:SetEnabled(party and true or false)
end
