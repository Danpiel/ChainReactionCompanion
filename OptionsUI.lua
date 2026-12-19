-- The Settings tab of the /cr window (/cr config, right-click on the minimap icon), in two columns. Everyone's cards:
-- combat logging with the minimap icon and group invites on the left, the raid (the signup that opens by itself, the
-- roll window) on the right; under it the guild master's and officers' loot card (the loot window they give the loot
-- out in). Each card's hint sits in the tooltip of the "i" in its header. The game's own Options → AddOns list gets a
-- page that opens it. The values live in Options.lua and the loot data (LootGame.lua); LootUI.lua owns the window.
local _, addon = ...
local Options, Invite, L, Style = addon.Options, addon.InviteCore, addon.L, addon.Style
local function Loot() return addon.Loot end
local UI = {}
addon.OptionsUI = UI

local CW, SUB = Style.CW, 24 -- the content's width; how far the checks that depend on another stand to its right
local v
local checks = {}

local function s()
	return Options.Get()
end

-- check adds a checkbox for a setting under anchor, x right of anchor's left edge; after(on) runs once it is stored.
local function check(label, key, anchor, x, y, after)
	local c = Style.Check(v, label, function() return s()[key] end, function(on)
		s()[key] = on
		if after then after(on) end
		UI.Refresh()
	end, CW - SUB)
	c:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", x or 0, y or -6)
	checks[#checks + 1] = c
	return c
end

-- own adds a checkbox whose value lives somewhere else than Options.Get() (or is worked out), on parent (v by
-- default), x right of anchor's left edge.
local function own(label, get, set, anchor, x, y, parent)
	local c = Style.Check(parent or v, label, get, function(on)
		set(on)
		UI.Refresh()
	end, CW - (x or 0))
	c:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", x or 0, y or -8)
	checks[#checks + 1] = c
	return c
end

local function settings()
	return Loot().DB().Settings
end

local function relog()
	if addon.ReconcileLogging then addon.ReconcileLogging() end
end

local function section(icon, label, hint, anchor, dx, parent)
	local h = Style.Section(parent or v, icon, label, anchor, nil, dx)
	if hint then Style.Info(h, hint) end
	return h
end

local function build(f)
	v = CreateFrame("Frame", nil, f.body)
	v:SetAllPoints(f.body)
	v:Hide()
	local left, right = CreateFrame("Frame", nil, v), CreateFrame("Frame", nil, v)
	left:SetSize(CW, 1)
	left:SetPoint("TOPLEFT", Style.M + Style.PAD, -Style.M - Style.PADY)
	right:SetSize(CW, 1)
	right:SetPoint("TOPLEFT", 2 * Style.M + Style.COL + Style.PAD, -Style.M - Style.PADY)

	-- Combat logs: the switch, where it applies, and the minimap icon that shows it.
	v.logHeader = Style.Section(v, "activity", L.OPT_LOG_HEADER, left, 1)
	Style.Info(v.logHeader, L.OPT_LOG_HINT)
	v.autoLog = check(L.OPT_AUTOLOG, "AutoLog", v.logHeader, 0, -8, relog)
	v.logRaid = check(L.OPT_LOG_RAID, "LogRaid", v.autoLog, SUB, -4, relog)
	v.logDungeon = check(L.OPT_LOG_DUNGEON, "LogDungeon", v.logRaid, 0, -2, relog)
	v.logOther = check(L.OPT_LOG_OTHER, "LogOther", v.logDungeon, 0, -2, relog)
	v.icon = own(L.OPT_ICON, function() return addon.Minimap and addon.Minimap.IsShown() end, function(on)
		if addon.Minimap then addon.Minimap.SetShown(on) end
	end, v.logOther, -SUB, -6)
	Style.Card(v, v.logHeader, v.icon)

	-- Group invites: accepting the guild's, and inviting on a keyword (by rank until set: Options.AutoInvite).
	v.invHeader = section("invite", L.OPT_INV_HEADER, L.OPT_INV_HINT, v.icon)
	v.accept = check(L.OPT_ACCEPT, "AcceptGuild", v.invHeader, 0, -8)
	v.autoInvite = own(L.OPT_AUTOINV, function() return Options.AutoInvite(s(), Loot().IsOfficer()) end,
		function(on) s().AutoInvite = on end, v.accept, 0, -6)
	v.keywordsLabel = Style.Text(v, "GameFontHighlightSmall", CW - SUB, "muted")
	v.keywordsLabel:SetPoint("TOPLEFT", v.autoInvite, "BOTTOMLEFT", SUB, -9)
	v.keywordsLabel:SetText(L.OPT_KEYWORDS)
	v.keywords = Style.Edit(v, CW - SUB - 126, function(text)
		s().Keywords = table.concat(Invite.Keywords(text), ", ")
		UI.Refresh()
	end, function() return s().Keywords end)
	v.keywords:SetPoint("TOPLEFT", v.keywordsLabel, "BOTTOMLEFT", 0, -5)
	v.default = Style.Button(v, L.OPT_DEFAULT, 120, function()
		s().Keywords = Options.DEFAULT_KEYWORDS
		v.keywords:ClearFocus()
		UI.Refresh()
	end, nil, 24, "undo")
	v.default:SetPoint("LEFT", v.keywords, "RIGHT", 6, 0)
	v.whisper = check(L.OPT_WHISPER, "InviteWhisper", v.keywords, 0, -8)
	v.guildChat = check(L.OPT_GUILDCHAT, "InviteGuild", v.whisper, 0, -2)
	v.guildOnly = check(L.OPT_GUILDONLY, "InviteGuildOnly", v.guildChat, 0, -2)
	Style.Card(v, v.invHeader, v.guildOnly, SUB)

	-- The raid: the signup that opens by itself (SignupGame.lua) and the roll window (RollUI.lua). Both live in the
	-- loot data.
	v.raidHeader = Style.Section(v, "raid", L.OPT_RAID_HEADER, right, 1)
	Style.Info(v.raidHeader, L.OPT_RAID_HINT)
	v.autoSignup = own(L.OPT_AUTOSIGNUP, function() return settings().AutoSignup ~= false end,
		function(on) settings().AutoSignup = on end, v.raidHeader)
	v.rollWindow = own(L.OPT_ROLLWINDOW, function() return settings().RollWindow ~= false end,
		function(on) settings().RollWindow = on end, v.autoSignup, 0, -6)
	Style.Card(v, v.raidHeader, v.rollWindow)

	-- The loot window the guild master and officers give the loot out in (LootPopup.lua): theirs only, last.
	local g = CreateFrame("Frame", nil, v)
	g:SetAllPoints(v)
	v.lootGroup = g
	v.lootHeader = section("loot", L.OPT_LOOT_HEADER, L.OPT_LOOT_HINT, v.rollWindow, nil, g)
	v.autoOpen = own(L.OPT_AUTOOPEN, function() return settings().AutoOpen ~= false end,
		function(on) settings().AutoOpen = on end, v.lootHeader, 0, -8, g)
	-- The game's own loot window goes see-through while this one gives the loot out.
	v.hideGame = own(L.OPT_HIDEGAMELOOT, function() return settings().HideGameLoot ~= false end, function(on)
		settings().HideGameLoot = on
		if addon.LootPopup then addon.LootPopup.SettingChanged() end
	end, v.autoOpen, 0, -6, g)
	v.secondsRow = CreateFrame("Frame", nil, g)
	v.secondsRow:SetSize(CW, 24)
	v.secondsRow:SetPoint("TOPLEFT", v.hideGame, "BOTTOMLEFT", 0, -8)
	v.secondsLabel = Style.Text(v.secondsRow, "GameFontHighlightSmall", nil, "text")
	v.secondsLabel:SetPoint("LEFT", 0, 0)
	v.secondsLabel:SetText(L.OPT_SECONDS)
	v.seconds = Style.Edit(v.secondsRow, 50, function(text)
		local n = tonumber(text)
		if n and n >= 5 and n <= 60 then settings().Seconds = math.floor(n) end
		UI.Refresh()
	end, function() return tostring(Loot().Seconds()) end)
	v.seconds:SetNumeric(true)
	v.seconds:SetMaxLetters(2)
	v.seconds:SetJustifyH("CENTER")
	v.seconds:SetPoint("LEFT", v.secondsLabel, "RIGHT", 10, 0)
	Style.Card(g, v.lootHeader, v.secondsRow)
end

function UI.Attach(f, shown)
	if shown and not v then build(f) end
	if v then v:SetShown(shown) end
end

function UI.Refresh()
	if not v or not v:IsShown() then return end
	local st, officer = s(), Loot().IsOfficer()
	local invite = Options.AutoInvite(st, officer)
	for _, c in ipairs({ v.logRaid, v.logDungeon, v.logOther }) do c:SetEnabled(st.AutoLog) end
	for _, c in ipairs({ v.whisper, v.guildChat, v.guildOnly }) do c:SetEnabled(invite) end
	v.lootGroup:SetShown(officer)
	for _, c in ipairs(checks) do c:Refresh() end
	local c = Style.C[invite and "muted" or "dim"]
	v.keywordsLabel:SetTextColor(c[1], c[2], c[3])
	if not v.keywords:HasFocus() then v.keywords:SetText(st.Keywords) end
	if not v.seconds:HasFocus() then v.seconds:SetText(tostring(Loot().Seconds())) end
end

-- The game's Options → AddOns gets a page that points here.
local function registerGameOptions()
	if type(Settings) ~= "table" or type(Settings.RegisterCanvasLayoutCategory) ~= "function"
		or type(Settings.RegisterAddOnCategory) ~= "function" then
		return
	end
	local p = CreateFrame("Frame")
	local icon = p:CreateTexture(nil, "ARTWORK")
	icon:SetTexture(Style.ICON)
	icon:SetSize(40, 40)
	icon:SetPoint("TOPLEFT", 16, -16)
	local title = Style.Text(p, "GameFontNormalLarge", nil, "gold")
	title:SetPoint("LEFT", icon, "RIGHT", 10, 6)
	title:SetText("Chain Reaction")
	local sub = Style.Text(p, "GameFontHighlightSmall", 420, "muted")
	sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
	sub:SetText(L.OPT_GAME)
	local open = Style.Button(p, L.OPT_OPEN, 280, function()
		if SettingsPanel then
			if SettingsPanel.Close then pcall(SettingsPanel.Close, SettingsPanel, true) elseif HideUIPanel then pcall(HideUIPanel, SettingsPanel) end
		end
		addon.LootUI.Show("options")
	end, "primary", 28, "options")
	open:SetPoint("TOPLEFT", icon, "BOTTOMLEFT", 0, -16)
	local category = Settings.RegisterCanvasLayoutCategory(p, "Chain Reaction")
	Settings.RegisterAddOnCategory(category)
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_LOGIN")
frame:SetScript("OnEvent", function() pcall(registerGameOptions) end)
