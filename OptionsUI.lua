-- The Settings tab of the /crl window (/crl config, right-click on the minimap icon), four cards: combat logging, the
-- minimap icon, group invites, and the loot window with the raid signup that opens by itself; each card's hint sits
-- in the tooltip of the "i" in its header. The game's own Options → AddOns list gets a page that opens it. The values
-- live in Options.lua; LootUI.lua owns the window.
local _, addon = ...
local Options, Invite, L, Style = addon.Options, addon.InviteCore, addon.L, addon.Style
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

-- own adds a checkbox whose value lives somewhere else than Options.Get().
local function own(label, get, set, anchor)
	local c = Style.Check(v, label, get, set, CW)
	c:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -8)
	checks[#checks + 1] = c
	return c
end

local function relog()
	if addon.ReconcileLogging then addon.ReconcileLogging() end
end

local function section(icon, label, hint, anchor, dx)
	local h = Style.Section(v, icon, label, anchor, nil, dx)
	if hint then Style.Info(h, hint) end
	return h
end

local function build(f)
	v = CreateFrame("Frame", nil, f)
	v:SetAllPoints(f)
	v:Hide()

	-- Combat logs: the switch, and where it applies.
	v.logHeader = Style.Section(v, "activity", L.OPT_LOG_HEADER, f.top, 1)
	Style.Info(v.logHeader, L.OPT_LOG_HINT)
	v.autoLog = check(L.OPT_AUTOLOG, "AutoLog", v.logHeader, 0, -8, relog)
	v.logRaid = check(L.OPT_LOG_RAID, "LogRaid", v.autoLog, SUB, -4, relog)
	v.logDungeon = check(L.OPT_LOG_DUNGEON, "LogDungeon", v.logRaid, 0, -2, relog)
	v.logOther = check(L.OPT_LOG_OTHER, "LogOther", v.logDungeon, 0, -2, relog)
	Style.Card(v, v.logHeader, v.logOther, SUB)

	-- The minimap icon.
	v.iconHeader = section("minimap", L.OPT_ICON_HEADER, L.OPT_ICON_HINT, v.logOther, SUB)
	v.icon = own(L.OPT_ICON, function() return addon.Minimap and addon.Minimap.IsShown() end, function(on)
		if addon.Minimap then addon.Minimap.SetShown(on) end
	end, v.iconHeader)
	Style.Card(v, v.iconHeader, v.icon)

	-- Group invites: accepting the guild's, and inviting on a keyword.
	v.invHeader = section("invite", L.OPT_INV_HEADER, L.OPT_INV_HINT, v.icon)
	v.accept = check(L.OPT_ACCEPT, "AcceptGuild", v.invHeader, 0, -8)
	v.autoInvite = check(L.OPT_AUTOINV, "AutoInvite", v.accept, 0, -6)
	v.keywordsLabel = Style.Text(v, "GameFontHighlightSmall", CW - SUB, "muted")
	v.keywordsLabel:SetPoint("TOPLEFT", v.autoInvite, "BOTTOMLEFT", SUB, -9)
	v.keywordsLabel:SetText(L.OPT_KEYWORDS)
	v.keywords = Style.Edit(v, 250, function(text)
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

	-- The loot window.
	v.lootHeader = section("loot", L.OPT_LOOT_HEADER, L.OPT_LOOT_HINT, v.guildOnly, SUB)
	v.autoOpen = own(L.OPT_AUTOOPEN, function() return addon.Loot.DB().Settings.AutoOpen ~= false end, function(on)
		addon.Loot.DB().Settings.AutoOpen = on
		UI.Refresh()
	end, v.lootHeader)
	v.onlyGuild = Style.Check(v, L.OPT_ONLYGUILD, function() return addon.Loot.DB().Settings.OnlyGuildRaid ~= false end,
		function(on) addon.Loot.DB().Settings.OnlyGuildRaid = on end, CW - SUB)
	v.onlyGuild:SetPoint("TOPLEFT", v.autoOpen, "BOTTOMLEFT", SUB, -4)
	checks[#checks + 1] = v.onlyGuild
	v.secondsRow = CreateFrame("Frame", nil, v)
	v.secondsRow:SetSize(CW, 24)
	v.secondsRow:SetPoint("TOPLEFT", v.onlyGuild, "BOTTOMLEFT", -SUB, -8)
	v.secondsLabel = Style.Text(v.secondsRow, "GameFontHighlightSmall", nil, "text")
	v.secondsLabel:SetPoint("LEFT", 0, 0)
	v.secondsLabel:SetText(L.OPT_SECONDS)
	v.seconds = Style.Edit(v.secondsRow, 50, function(text)
		local n = tonumber(text)
		if n and n >= 5 and n <= 60 then addon.Loot.DB().Settings.Seconds = math.floor(n) end
		UI.Refresh()
	end, function() return tostring(addon.Loot.Seconds()) end)
	v.seconds:SetNumeric(true)
	v.seconds:SetMaxLetters(2)
	v.seconds:SetJustifyH("CENTER")
	v.seconds:SetPoint("LEFT", v.secondsLabel, "RIGHT", 10, 0)
	-- The raid signup that opens by itself (SignupGame.lua) sits with the loot settings: both live in the loot data.
	v.autoSignup = own(L.OPT_AUTOSIGNUP, function() return addon.Loot.DB().Settings.AutoSignup ~= false end, function(on)
		addon.Loot.DB().Settings.AutoSignup = on
		UI.Refresh()
	end, v.secondsRow)
	Style.Card(v, v.lootHeader, v.autoSignup)
end

function UI.Attach(f, shown)
	if shown and not v then build(f) end
	if v then v:SetShown(shown) end
end

function UI.Refresh()
	if not v or not v:IsShown() then return end
	local st = s()
	for _, c in ipairs({ v.logRaid, v.logDungeon, v.logOther }) do c:SetEnabled(st.AutoLog) end
	for _, c in ipairs({ v.whisper, v.guildChat, v.guildOnly }) do c:SetEnabled(st.AutoInvite) end
	v.onlyGuild:SetEnabled(addon.Loot.DB().Settings.AutoOpen ~= false)
	for _, c in ipairs(checks) do c:Refresh() end
	local c = Style.C[st.AutoInvite and "muted" or "dim"]
	v.keywordsLabel:SetTextColor(c[1], c[2], c[3])
	if not v.keywords:HasFocus() then v.keywords:SetText(st.Keywords) end
	if not v.seconds:HasFocus() then v.seconds:SetText(tostring(addon.Loot.Seconds())) end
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
