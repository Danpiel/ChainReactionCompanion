-- The Settings tab of the /crl window (/crl config, right-click on the minimap icon): combat logging, the minimap
-- icon, group invites and the loot window. The game's own Options → AddOns list gets a page that opens it. The values
-- live in Options.lua.
local _, addon = ...
local Options, Invite, L, Style = addon.Options, addon.InviteCore, addon.L, addon.Style
local UI = {}
addon.OptionsUI = UI

local W = 470
local v
local checks = {}

local function s()
	return Options.Get()
end

local function header(parent, label, anchor, y)
	return Style.Header(parent, label, anchor, y, W - 28)
end

local function hint(parent, label, anchor, x, y)
	local fs = Style.Text(parent, "GameFontHighlightSmall", W - 28 - (x or 0), "dim")
	fs:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", x or 0, y or -4)
	fs:SetText(label)
	return fs
end

-- check adds a checkbox for a setting under anchor; indented ones depend on parent being on.
local function check(label, key, anchor, x, y, after)
	local c = Style.Check(v, label, function() return s()[key] end, function(on)
		s()[key] = on
		if after then after(on) end
		UI.Refresh()
	end, W - 28 - (x or 0))
	c:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", x or 0, y or -6)
	checks[#checks + 1] = c
	return c
end

local function relog()
	if addon.ReconcileLogging then addon.ReconcileLogging() end
end

local function build(f)
	v = CreateFrame("Frame", nil, f)
	v:SetAllPoints(f)
	v:Hide()

	-- Combat logs.
	local h = header(v, L.OPT_LOG_HEADER, f.top, 1)
	v.autoLog = check(L.OPT_AUTOLOG, "AutoLog", h, 0, -8, relog)
	v.logRaid = check(L.OPT_LOG_RAID, "LogRaid", v.autoLog, 20, -4, relog)
	v.logDungeon = check(L.OPT_LOG_DUNGEON, "LogDungeon", v.logRaid, 0, -2, relog)
	v.logOther = check(L.OPT_LOG_OTHER, "LogOther", v.logDungeon, 0, -2, relog)
	local hl = hint(v, L.OPT_LOG_HINT, v.logOther, -20, -6)

	-- The minimap icon.
	h = header(v, L.OPT_ICON_HEADER, hl, -14)
	v.icon = Style.Check(v, L.OPT_ICON, function() return addon.Minimap and addon.Minimap.IsShown() end, function(on)
		if addon.Minimap then addon.Minimap.SetShown(on) end
	end, W - 28)
	v.icon:SetPoint("TOPLEFT", h, "BOTTOMLEFT", 0, -8)
	checks[#checks + 1] = v.icon
	hl = hint(v, L.OPT_ICON_HINT, v.icon, 0, -4)

	-- Group invites.
	h = header(v, L.OPT_INV_HEADER, hl, -14)
	v.accept = check(L.OPT_ACCEPT, "AcceptGuild", h, 0, -8)
	v.autoInvite = check(L.OPT_AUTOINV, "AutoInvite", v.accept, 0, -4)
	v.keywordsLabel = Style.Text(v, "GameFontHighlightSmall", nil, "muted")
	v.keywordsLabel:SetPoint("TOPLEFT", v.autoInvite, "BOTTOMLEFT", 20, -8)
	v.keywordsLabel:SetText(L.OPT_KEYWORDS)
	v.keywords = Style.Edit(v, 250, function(text)
		s().Keywords = table.concat(Invite.Keywords(text), ", ")
		UI.Refresh()
	end, function() return s().Keywords end)
	v.keywords:SetPoint("TOPLEFT", v.keywordsLabel, "BOTTOMLEFT", 0, -4)
	v.default = Style.Button(v, L.OPT_DEFAULT, 110, function()
		s().Keywords = Options.DEFAULT_KEYWORDS
		v.keywords:ClearFocus()
		UI.Refresh()
	end)
	v.default:SetPoint("LEFT", v.keywords, "RIGHT", 6, 0)
	v.whisper = check(L.OPT_WHISPER, "InviteWhisper", v.keywords, 0, -6)
	v.guildChat = check(L.OPT_GUILDCHAT, "InviteGuild", v.whisper, 0, -2)
	v.guildOnly = check(L.OPT_GUILDONLY, "InviteGuildOnly", v.guildChat, 0, -2)
	hl = hint(v, L.OPT_INV_HINT, v.guildOnly, -20, -6)

	-- The loot window.
	h = header(v, L.OPT_LOOT_HEADER, hl, -14)
	v.autoOpen = Style.Check(v, L.OPT_AUTOOPEN, function() return addon.Loot.DB().Settings.AutoOpen ~= false end,
		function(on) addon.Loot.DB().Settings.AutoOpen = on end, W - 28)
	v.autoOpen:SetPoint("TOPLEFT", h, "BOTTOMLEFT", 0, -8)
	checks[#checks + 1] = v.autoOpen
	v.secondsLabel = Style.Text(v, "GameFontHighlightSmall", nil, "text")
	v.secondsLabel:SetPoint("TOPLEFT", v.autoOpen, "BOTTOMLEFT", 0, -10)
	v.secondsLabel:SetText(L.OPT_SECONDS)
	v.seconds = Style.Edit(v, 50, function(text)
		local n = tonumber(text)
		if n and n >= 5 and n <= 60 then addon.Loot.DB().Settings.Seconds = math.floor(n) end
		UI.Refresh()
	end, function() return tostring(addon.Loot.Seconds()) end)
	v.seconds:SetNumeric(true)
	v.seconds:SetMaxLetters(2)
	v.seconds:SetPoint("LEFT", v.secondsLabel, "RIGHT", 8, 0)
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
	for _, c in ipairs(checks) do c:Refresh() end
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
	local open = Style.Button(p, L.OPT_OPEN, 260, function()
		if SettingsPanel then
			if SettingsPanel.Close then pcall(SettingsPanel.Close, SettingsPanel, true) elseif HideUIPanel then pcall(HideUIPanel, SettingsPanel) end
		end
		addon.LootUI.Show("options")
	end, "primary", 26)
	open:SetPoint("TOPLEFT", icon, "BOTTOMLEFT", 0, -16)
	local category = Settings.RegisterCanvasLayoutCategory(p, "Chain Reaction")
	Settings.RegisterAddOnCategory(category)
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_LOGIN")
frame:SetScript("OnEvent", function() pcall(registerGameOptions) end)
