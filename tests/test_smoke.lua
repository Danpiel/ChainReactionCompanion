-- The whole addon in the TOC's order against a loose mock of the client: it loads, logs in, opens every tab of the
-- window, clicks every button and checkbox there, and handles the invite events. Widgets take any method (the
-- client's widget API is large); the game's globals are mocked one by one, so a call to a missing one still fails.
-- Runs in English, then again as a Russian client.
local LOCALE = ... or "enUS"
function GetLocale() return LOCALE end
local clock = 1000000
function time() return clock end
function date(fmt, t) return os.date("!" .. (fmt or "%c"), t or clock) end
function GetTime() return clock end
-- The client's string and table shorthands, for the libraries.
strmatch, strfind, strsub, strlower, strupper, strlen, format, gsub =
	string.match, string.find, string.sub, string.lower, string.upper, string.len, string.format, string.gsub
tinsert, tremove = table.insert, table.remove
function wipe(t) for k in pairs(t) do t[k] = nil end return t end
function geterrorhandler() return function(e) error(e, 0) end end
function securecallfunction(fn, ...) return fn(...) end
function securecall(fn, ...) return fn(...) end

-- Widgets --------------------------------------------------------------------------------------------------------------

local widgets, methods = {}, {}
local function widget(kind, name, parent)
	local w = { kind = kind, name = name, parent = parent, shown = true, scripts = {}, events = {}, text = "" }
	setmetatable(w, { __index = function(_, k) 
		-- (a field the addon has not set is nothing: the client's methods start with a capital)
		return methods[k] or type(k) == "string" and k:find("^%u") and function() end or nil
	end })
	widgets[#widgets + 1] = w
	if name then _G[name] = w end
	return w
end
function methods:CreateTexture() return widget("Texture", nil, self) end
function methods:CreateFontString() return widget("FontString", nil, self) end
function methods:SetScript(k, fn) self.scripts[k] = fn end
function methods:GetScript(k) return self.scripts[k] end
function methods:HasScript() return true end
function methods:HookScript(k, fn)
	local old = self.scripts[k]
	self.scripts[k] = function(...) if old then old(...) end fn(...) end
end
function methods:RegisterEvent(e) self.events[e] = true end
function methods:UnregisterEvent(e) self.events[e] = nil end
function methods:IsEventRegistered(e) return self.events[e] == true end
function methods:Show()
	local was = self.shown
	self.shown = true
	if not was and self.scripts.OnShow then self.scripts.OnShow(self) end
end
function methods:Hide()
	local was = self.shown
	self.shown = false
	if was and self.scripts.OnHide then self.scripts.OnHide(self) end
end
function methods:SetShown(v) if v then self:Show() else self:Hide() end end
function methods:IsShown() return self.shown end
function methods:IsVisible()
	local w = self
	while w do
		if not w.shown then return false end
		w = rawget(w, "parent")
	end
	return true
end
function methods:SetText(t) self.text = t end
function methods:GetText() return self.text end
function methods:SetFormattedText(fmt, ...) self.text = string.format(fmt, ...) end
function methods:GetName() return self.name end
function methods:GetParent() return self.parent end
function methods:SetParent(p) self.parent = p end
function methods:GetWidth() return 100 end
function methods:GetHeight() return 20 end
function methods:GetSize() return 100, 20 end
function methods:GetStringWidth() return 50 end
function methods:GetStringHeight() return 12 end
function methods:GetNumPoints() return 1 end
function methods:GetLeft() return 0 end
function methods:GetTop() return 0 end
function methods:GetCenter() return 50, 10 end
function methods:GetEffectiveScale() return 1 end
function methods:GetScale() return 1 end
function methods:GetFrameLevel() return 1 end
function methods:GetFrameStrata() return "MEDIUM" end
function methods:HasFocus() return false end
function methods:IsEnabled() return self.enabled ~= false end
function methods:SetEnabled(v) self.enabled = v and true or false end
function methods:Enable() self.enabled = true end
function methods:Disable() self.enabled = false end
function methods:GetChecked() return self.checked end
function methods:SetChecked(v) self.checked = v end
function methods:IsMouseOver() return false end
function methods:GetFontString() return self.fontString end
function methods:SetFontString(fs) self.fontString = fs end
function methods:GetFont() return "Fonts\\FRIZQT__.TTF", 12, "" end
function methods:GetTextColor() return 1, 1, 1, 1 end
function methods:GetNumber() return tonumber(self.text) or 0 end
function methods:GetObjectType() return self.kind end
function methods:IsObjectType(t) return self.kind == t end
function methods:GetRegions() end
function methods:GetChildren() end

function CreateFrame(kind, name, parent) return widget(kind or "Frame", name, parent) end
UIParent = widget("Frame", "UIParent")
Minimap = widget("Frame", "Minimap")
GameTooltip = widget("GameTooltip", "GameTooltip")
function GameTooltip:IsOwned(o) return self.owner == o end
function GameTooltip:SetOwner(o) self.owner = o end
UISpecialFrames = {}
GameFontNormal, GameFontHighlight, GameFontHighlightSmall, GameFontNormalLarge, GameFontNormalSmall =
	{}, {}, {}, {}, {}

local function fire(event, ...)
	for _, w in ipairs(widgets) do
		if w.events[event] and w.scripts.OnEvent then w.scripts.OnEvent(w, event, ...) end
	end
end

-- The client's globals ---------------------------------------------------------------------------------------------------

local timers = {}
C_Timer = {
	After = function(_, fn) timers[#timers + 1] = fn end,
	NewTicker = function(_, fn)
		local t = { fn = fn }
		function t:Cancel() self.cancelled = true end
		timers[#timers + 1] = fn
		return t
	end,
	NewTimer = function(_, fn)
		local t = { fn = fn }
		function t:Cancel() self.cancelled = true end
		timers[#timers + 1] = fn
		return t
	end,
}
local function runTimers()
	local due = timers
	timers = {}
	for _, fn in ipairs(due) do fn() end
end

local printed, sent = {}, {}
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) printed[#printed + 1] = m end }
SendChatMessage = function(msg, channel) sent[#sent + 1] = { msg = msg, channel = channel } end
SlashCmdList = {}
LibDanpielUI_1, LibForeverUI_1 = nil, nil -- the shared settings window of the run before
RANDOM_ROLL_RESULT = "%s rolls %d (%d-%d)"

local logging, refuse, cvars = false, false, {}
-- refuse: the game ignores the switch, as it did once in Upper Blackrock Spire.
function LoggingCombat(...)
	if select("#", ...) > 0 and not refuse then logging = (...) == true end
	return logging
end
function hooksecurefunc(name, hook)
	local original = _G[name]
	_G[name] = function(...)
		local result = original(...)
		hook(...)
		return result
	end
end
function GetCVar(k) return cvars[k] end
function SetCVar(k, v) cvars[k] = tostring(v) end
local where = { true, "raid" }
function IsInInstance() return where[1], where[2] end
function GetInstanceInfo() return "Molten Core", where[2], 9, "", 40, 0, false, 409 end
function issecretvalue() return false end
-- A WoW Forever client, so the game data (GameDataGame.lua) records through the whole run.
function GetBuildInfo() return "1.60.1", "71542", "Dec 1 2026", 16001 end
function GetRealmName() return "Thunderstrike" end

-- The group: the player leads a party of two until it becomes a raid.
local group = { inGroup = false, raid = false, members = { "Данпиэль" } }
function IsInGroup() return group.inGroup end
function IsInRaid() return group.raid end
function GetNumGroupMembers() return group.inGroup and #group.members or 0 end
function UnitIsGroupLeader() return true end
function UnitIsGroupAssistant() return false end
function UnitName(unit)
	if unit == "player" then return "Данпиэль" end
	local i = tonumber((unit or ""):match("%d+$"))
	return i and group.members[i]
end
function UnitGUID() return "Player-1-ABC" end
function UnitClass() return "Mage", "MAGE", 8 end
function UnitLevel() return 60 end
function UnitExists(unit) return UnitName(unit) ~= nil end
function UnitIsConnected() return true end
function GetRaidRosterInfo(i) return group.members[i] end
local invited, converted, accepted = {}, 0, 0
C_PartyInfo = {
	InviteUnit = function(name) invited[#invited + 1] = name end,
	ConvertToRaid = function() converted = converted + 1; group.raid = true end,
	GetLootMethod = function() return 2, 0, 1 end,
}
function AcceptGroup() accepted = accepted + 1 end
function StaticPopup_Hide() end

-- The guild.
local roster = {
	{ "Данпиэль-Forever", true }, { "Тошка-Forever", true }, { "Вася-Forever", false }, { "Коля-Forever", true },
}
function IsInGuild() return true end
function GetGuildInfo() return "Chain Reaction", "Officer", 1 end
function GetNumGuildMembers() return #roster, #roster end
function GetGuildRosterInfo(i)
	local r = roster[i]
	if not r then return end
	return r[1], "Member", 2, 60, "Mage", "", "", "", r[2], 0, "MAGE", 0, 0, false, false, 0, "Player-1-" .. i
end
C_GuildInfo = { GuildRoster = function() end, MemberExistsByName = function(name)
	for _, r in ipairs(roster) do if r[1]:match("^[^-]+") == name:match("^[^-]+") then return true end end
	return false
end }
function IsGuildMember(guid) return type(guid) == "string" and guid:find("^Player%-1%-") ~= nil end
function CanEditGuildEvent() return true end
function GetGuildBankMoney() return 0 end
function GetNumGuildBankTabs() return 0 end
C_Calendar = setmetatable({}, { __index = function() return function() end end })
function GetServerTime() return clock end
C_DateAndTime = { GetCurrentCalendarTime = function()
	local d = os.date("!*t", clock)
	return { year = d.year, month = d.month, monthDay = d.day, hour = d.hour, minute = d.min, weekday = d.wday }
end }

-- Loot.
function GetNumLootItems() return 0 end
function IsShiftKeyDown() return false end
function IsModifiedClick() return false end
-- The game's link into the chat: a shift-click on an item calls it (the Craft tab's search hooks it).
local linked = {}
function ChatEdit_InsertLink(link) linked[#linked + 1] = link return false end
function GetItemInfo() end
function GetItemIcon() end
C_Item = { GetItemIconByID = function() end, GetItemInfo = function() end, GetItemNameByID = function() end }

-- Settings → AddOns.
local categories = {}
Settings = {
	RegisterCanvasLayoutCategory = function(frame, name) return { frame = frame, name = name } end,
	RegisterAddOnCategory = function(c) categories[#categories + 1] = c end,
}

-- The addon ------------------------------------------------------------------------------------------------------------

local addon = {}
local fh = assert(io.open("ChainReactionCompanion.toc", "rb"))
for line in fh:lines() do
	line = line:gsub("\r$", "")
	if line ~= "" and not line:find("^#") then
		local file = line:gsub("\\", "/")
		if file == "Libs/LibDBIcon-1.0/LibDBIcon-1.0.lua" then
			-- LibDBIcon wants the real minimap; a stand-in records what the addon asks of it.
			local icon = LibStub:NewLibrary("LibDBIcon-1.0", 1)
			icon.objects = {}
			function icon:Register(name, obj, db) self.objects[name] = { obj = obj, db = db } end
			function icon:IsRegistered(name) return self.objects[name] ~= nil end
			function icon:Show(name) self.objects[name].db.hide = false end
			function icon:Hide(name) self.objects[name].db.hide = true end
		elseif file:find("%.xml$") then
			-- A library's XML (LibForeverProfessions, which CI checks out and a local copy junctions in): its scripts.
			local dir, xh = file:match("^(.*/)") or "", assert(io.open(file, "rb"))
			for script in xh:read("*a"):gmatch('<Script%s+file="([^"]+)"') do
				assert(loadfile(dir .. (script:gsub("\\", "/"))))("ChainReactionCompanion", addon)
			end
			xh:close()
		else
			assert(loadfile(file))("ChainReactionCompanion", addon)
		end
	end
end
assert(addon.Locale == LOCALE)
local L = addon.L

-- SavedVariables and Sidekick's data come in before ADDON_LOADED.
ChronicleCompanionForeverDB = { minimapHidden = false }
ChronicleLootSync = {
	version = 1, generated = clock - 600, site = "https://cr.danpiel.net", guild = "Chain Reaction",
	features = { loot = true, roster = true, bank = true, calendar = true },
	uploaded = { awards = clock - 3600, roster = 0, bank = 0, calendar = 0, orders = clock - 3600 },
	-- The crafts catalog and the orders: the player asked Тошка for a cloak, Коля asked the player for one.
	crafts = {
		professions = { { id = 197, name = "Портняжное дело" } },
		crafters = {
			{ slug = "данпиэль-а", name = "Данпиэль", skills = { { profession = 197, skill = 300, max = 300 } } },
			{ slug = "тошка-а", name = "Тошка", skills = { { profession = 197, skill = 260, max = 300 } } },
		},
		recipes = { { id = 99903, profession = 197, name = "Плащ из рунной ткани", nameEn = "Runecloth Cloak",
			item = 13860, search = "плащ из рунной ткани runecloth cloak", crafters = { "данпиэль-а", "тошка-а" } } },
	},
	orders = {
		{ id = 8, recipe = 99903, name = "Плащ из рунной ткани", profession = 197, crafter = "данпиэль-а",
			crafterName = "Данпиэль", forSlug = "коля-в", forName = "Коля", note = "", status = "open", at = clock - 3600,
			updated = clock - 3600 },
		{ id = 7, recipe = 99903, name = "Плащ из рунной ткани", profession = 197, crafter = "тошка-а",
			crafterName = "Тошка", forSlug = "данпиэль-а", forName = "Данпиэль", note = "к пятнице", status = "open",
			at = clock - 7200, updated = clock - 7200 },
	},
	raids = { {
		id = 42, title = "MC", zone = 2717, instance = 409, starts = clock + 1800, status = "open", sr = 1,
		reserves = { { item = 18814, name = "Тошка", slug = "тошка-а" } }, hard = { { item = 17076, note = "" } },
		items = { [18814] = { name = "Choker of the Fire Lord", quality = 4 } }, awards = {},
		loot = { { boss = "Ragnaros", items = { 18814, 17076, 17204 } } }, locks = clock + 1200,
		signups = {
			{ name = "Тошка", slug = "тошка-а", status = "yes", role = "tank", group = 1 },
			{ name = "Вася", slug = "вася-б", status = "yes", role = "healer", group = 0 },
			{ name = "Коля", slug = "коля-в", status = "maybe", role = "dps", group = 0 },
			{ name = "Петя", slug = "петя-г", status = "yes", role = "dps", group = 0 },
		},
	} },
	events = { {
		id = 7, title = "MC", starts = clock + 86400, ends = clock + 86400 + 10800, kind = "raid",
		description = "SR on the site", url = "https://cr.danpiel.net/raids/7",
	} },
}
fire("ADDON_LOADED", "ChainReactionCompanion")
fire("PLAYER_LOGIN")
fire("PLAYER_ENTERING_WORLD", true, false)
runTimers()
assert(logging, "a raid logs by default")
local announced = 0
for _, m in ipairs(printed) do
	if m == string.format(L.LOG_AUTO_STARTED, "Molten Core") then announced = announced + 1 end
end
assert(announced == 1, "one chat line for the instance, not one per retry")
assert(#categories == 1 and categories[1].name == (LOCALE == "ruRU" and "CR Компаньон" or "Chain Reaction"), "a page in Options → AddOns")
local icon = LibStub("LibDBIcon-1.0").objects["Chain Reaction"]
assert(icon and icon.db == ChronicleCompanionForeverDB.settings.minimap and not icon.db.hide)
fire("GUILD_ROSTER_UPDATE")

-- Every tab, then every button and checkbox in it.
local UI = addon.LootUI
local function visible(kind)
	local out = {}
	for i = 1, #widgets do
		local w = widgets[i]
		if w.kind == kind and w:IsVisible() then out[#out + 1] = w end
	end
	return out
end
-- clickAll clicks each button of view that the client would let be clicked (shown and enabled), with the view
-- back in front before each click: a tab or the close button takes it away. The title bar's logging button has a
-- test of its own.
local function clickAll(view)
	UI.Show(view)
	local n = 0
	for _, w in ipairs(visible("Button")) do
		UI.Show(view)
		if w ~= UI.Frame().logButton and w.scripts.OnClick and w:IsVisible() and w:IsEnabled() then
			w.scripts.OnClick(w, "LeftButton")
			n = n + 1
		end
	end
	return n
end

-- The signup opens by itself on MC, which the officer has not answered: not in the instance, not in a fight, a few
-- quiet seconds after either, then on the raid's page of the Raid tab's signup face; once a session.
do
	local Signup = addon.Signup
	assert(not UI.IsShown(), "not in an instance")
	where = { false, "none" }
	fire("PLAYER_ENTERING_WORLD", false, false)
	runTimers()
	assert(not UI.IsShown(), "a few quiet seconds first")
	function InCombatLockdown() return true end
	clock = clock + 6
	Signup.Tick()
	assert(not UI.IsShown(), "not in a fight")
	function InCombatLockdown() return false end
	fire("PLAYER_REGEN_ENABLED")
	runTimers()
	clock = clock + 4
	Signup.Tick()
	assert(not UI.IsShown(), "a few quiet seconds after the fight")
	clock = clock + 2
	Signup.Tick()
	assert(UI.IsShown() and addon.RaidUI.Mode() == "signup" and addon.SignupUI.Shown())
	assert(UI.Frame().subtitle:GetText():find("MC", 1, true), "the raid's page")
	local answers = 0
	for _, w in ipairs(visible("Button")) do
		if w:GetText() == L.ANSWERS.yes or w:GetText() == L.ANSWERS.no then answers = answers + 1 end
	end
	assert(answers == 2, "the answers to pick")
	assert(printed[#printed] == L.SIGNUP_PREFIX .. string.format(L.SIGNUP_AUTO, "MC"))
	assert(Signup.Member().Prompted[42])
	UI.Toggle()
	clock = clock + 60
	Signup.Tick()
	assert(not UI.IsShown(), "once a session")
	-- Back in the instance, the management and the list, as the tests below expect.
	addon.SignupUI.Open(nil)
	addon.RaidUI.SetMode("manage")
	where = { true, "raid" }
	fire("PLAYER_ENTERING_WORLD", false, false)
	runTimers()
	assert(logging)
end

for _, view in ipairs({ "loot", "raid", "craft", "guild", "options" }) do
	UI.Show(view)
	UI.Refresh()
	assert(UI.Frame():IsShown(), view)
	runTimers()
end

-- The page in the settings window Danpiel's addons share (/daddons): every switch of every tab goes over and back,
-- the text boxes store what the Settings tab would, and the loot part is the officers' only.
do
	local shared = LibDanpielUI_1
	UI.Show("options")
	SlashCmdList.LIBFOREVERUI()
	assert(shared.active == "ChainReactionCompanion" and shared.frame:IsShown())
	local host = shared.frame.hosts.ChainReactionCompanion
	local function under(w, p)
		while w do
			if w == p then return true end
			w = rawget(w, "parent")
		end
	end
	local s, n = addon.Options.Get(), 0
	for _, tab in ipairs(host.tabs.buttons) do
		tab.scripts.OnClick(tab)
		assert(host.pages[tab.key]:IsShown())
		for _, w in ipairs(visible("CheckButton")) do
			if under(w, host) then
				local was = w:GetChecked()
				w.scripts.OnClick(w)
				assert(w:GetChecked() ~= was, "switch " .. n .. " of " .. tab.key)
				w.scripts.OnClick(w)
				assert(w:GetChecked() == was)
				n = n + 1
			end
		end
	end
	assert(n == 14, "every switch: " .. n)
	local boxes = {}
	for _, w in ipairs(widgets) do
		if w.kind == "EditBox" and under(w, host) then boxes[#boxes + 1] = w end
	end
	local function type_(box, text)
		box:SetText(text)
		box.scripts.OnEditFocusLost(box)
	end
	local kept, seconds = s.Keywords, addon.Loot.Seconds()
	type_(boxes[1], "raid ,  +")
	assert(s.Keywords == "raid, +" and boxes[1]:GetText() == "raid, +")
	type_(boxes[1], kept)
	type_(boxes[2], "99")
	assert(addon.Loot.Seconds() == seconds and boxes[2]:GetText() == tostring(seconds), "out of range: not taken")
	type_(boxes[2], "12")
	assert(addon.Loot.Seconds() == 12)
	type_(boxes[2], tostring(seconds))
	assert(host.pages.raid.officers:IsShown())
	local officer = addon.Loot.IsOfficer
	addon.Loot.IsOfficer = function() return false end
	shared:Menu("ChainReactionCompanion")
	assert(not host.pages.raid.officers:IsShown(), "the loot part is the officers'")
	addon.Loot.IsOfficer = officer
	UI.Toggle()
	host.open.scripts.OnClick(host.open)
	assert(not shared.frame:IsShown() and UI.Frame():IsShown(), "the button opens the addon's own settings")
	runTimers()
end

-- The title bar's icon switches combat logging in the click and shows whether it runs; a stop there
-- holds in the instance.
local logButton = UI.Frame().logButton
UI.Show("loot")

-- The corner's grip scales the window: a drag right and down grows it, kept with its place, up to 1.6 or the screen;
-- a double-click resets it. The auto pick of the loot's raid says what it is.
do
	local win, scale = UI.Frame(), 1
	win.SetScale = function(_, x) scale = x end
	win.GetScale = function() return scale end
	win.GetWidth = function() return 960 end
	win.GetHeight = function() return 620 end
	UIParent.GetWidth = function() return 1920 end
	UIParent.GetHeight = function() return 1080 end
	local cx, cy = 500, 500
	GetCursorPosition = function() return cx, cy end
	local g = win.resizer
	g.scripts.OnMouseDown(g)
	cx, cy = 500 + 192, 500 - 124 -- a fifth of the window right and down
	g.scripts.OnUpdate(g)
	g.scripts.OnMouseUp(g)
	local w = addon.Options.Get().windows
	assert(math.abs(scale - 1.2) < 0.01 and math.abs(w.mainScale - 1.2) < 0.01, 'the grip scales the window: ' .. tostring(scale) .. ' ' .. tostring(w.mainScale))
	g.scripts.OnMouseDown(g)
	cx, cy = 5000, -5000
	g.scripts.OnUpdate(g)
	g.scripts.OnMouseUp(g)
	assert(math.abs(scale - 1.6) < 0.01, 'at most 1.6')
	g.scripts.OnDoubleClick(g)
	assert(scale == 1 and w.mainScale == 1, 'a double-click resets')
	UIParent.GetWidth, UIParent.GetHeight, GetCursorPosition = nil, nil, nil
	assert(win.raidEntries[1].top.text == L.RAID_PICK_AUTO_SHORT and win.raidEntries[1].title.text == L.RAID_PICK_AUTO)
end
assert(logging and logButton:IsVisible() and logButton.logging)
logButton.scripts.OnClick(logButton, "LeftButton")
assert(not logging and not logButton.logging)
assert(printed[#printed] == string.format(L.LOG_HELD, "Molten Core"))
fire("PLAYER_REGEN_DISABLED")
fire("ZONE_CHANGED_NEW_AREA")
runTimers()
assert(not logging, "a stop by the button holds in the instance")
logButton.scripts.OnClick(logButton, "LeftButton")
assert(logging and logButton.logging and printed[#printed] == L.LOG_STARTED)

-- The Raid tab invites the sign-ups: online and not in the roster, never offline ones.
UI.Show("raid")
addon.Invite.InviteSignups()
assert(table.concat(invited, ",") == "Тошка,Петя", table.concat(invited, ","))
assert(printed[#printed - 1]:find("Вася", 1, true), "offline sign-ups are named")

-- A party that cannot take everyone becomes a raid first.
invited = {}
group.inGroup, group.members = true, { "Данпиэль", "A", "B", "C" }
addon.Options.Get().InviteMaybe = true
addon.Invite.InviteSignups()
assert(converted == 1 and #invited == 0, "converted before inviting")
fire("GROUP_ROSTER_UPDATE")
assert(table.concat(invited, ",") == "Тошка,Коля,Петя", table.concat(invited, ","))

-- Keywords in whispers: the whole message, once per 10 seconds; guild chat only when switched on.
invited = {}
fire("CHAT_MSG_WHISPER", "инв", "Гость-Realm", "", "", "", "", 0, 0, "", 0, 1, "Player-2-X")
assert(invited[1] == "Гость-Realm")
fire("CHAT_MSG_WHISPER", "инв", "Гость-Realm", "", "", "", "", 0, 0, "", 0, 2, "Player-2-X")
fire("CHAT_MSG_WHISPER", "inv please", "Другой-Realm", "", "", "", "", 0, 0, "", 0, 3, "Player-2-Y")
fire("CHAT_MSG_GUILD", "+", "Коля-Forever", "", "", "", "", 0, 0, "", 0, 4, "Player-1-4")
assert(#invited == 1)
addon.Options.Get().InviteGuild = true
fire("CHAT_MSG_GUILD", "+", "Коля-Forever", "", "", "", "", 0, 0, "", 0, 5, "Player-1-4")
assert(invited[2] == "Коля-Forever")
addon.Options.Get().InviteGuildOnly = true
clock = clock + 30
fire("CHAT_MSG_WHISPER", "inv", "Чужой-Realm", "", "", "", "", 0, 0, "", 0, 6, "Player-2-Z")
assert(#invited == 2, "guild members only")

-- Invites from guild members are accepted when alone.
group.inGroup, group.raid, group.members = false, false, { "Данпиэль" }
fire("PARTY_INVITE_REQUEST", "Чужой", false, false, false, true, false, "Player-2-Z")
assert(accepted == 0)
fire("PARTY_INVITE_REQUEST", "Тошка", false, false, false, true, false, "Player-1-2")
runTimers()
assert(accepted == 1)
addon.Options.Get().AcceptGuild = false
fire("PARTY_INVITE_REQUEST", "Тошка", false, false, false, true, false, "Player-1-2")
assert(accepted == 1)

-- Click everything in every tab (the Settings tab twice, so its switches come back).
local least = { loot = 5, raid = 4, craft = 9, guild = 3, options = 12 }
for _, view in ipairs({ "loot", "raid", "craft", "guild", "options", "options" }) do
	local n = clickAll(view)
	assert(n >= least[view], view .. ": " .. n .. " clicks")
	runTimers()
	UI.Show(view)
	UI.Refresh()
end
-- The Craft tab's clicks answered the orders: those answers wait for a reload no more.
assert(#ChronicleCompanionForeverDB.loot.Orders > 0, "the Craft tab's answers are kept")
ChronicleCompanionForeverDB.loot.Orders = {}
local s = addon.Options.Get()
for k, v in pairs(addon.Options.DEFAULTS) do assert(type(s[k]) == type(v), k) end
-- With automatic logging off, the kinds of instance are greyed out (a disabled button takes no clicks).
s.AutoLog = false
UI.Show("options")
UI.Refresh()
local greyed = 0
for _, w in ipairs(visible("Button")) do
	if not w:IsEnabled() then greyed = greyed + 1 end
end
assert(greyed == 3, greyed)
s.AutoLog = true
-- The signup that opens by itself has its switch with the loot settings, on by default.
local autoSignup
for _, w in ipairs(visible("Button")) do
	if rawget(w, "label") and w.label:GetText() == L.OPT_AUTOSIGNUP then autoSignup = w end
end
assert(autoSignup and addon.Loot.DB().Settings.AutoSignup ~= false)
autoSignup.scripts.OnClick(autoSignup, "LeftButton")
assert(addon.Loot.DB().Settings.AutoSignup == false)
autoSignup.scripts.OnClick(autoSignup, "LeftButton")
assert(addon.Loot.DB().Settings.AutoSignup == true)

-- The Settings tab's fields: the keywords are tidied, the roll length kept in 5…60 s.
UI.Show("options")
local edits = visible("EditBox")
assert(#edits == 2)
edits[1]:SetText(" ИНВ ; inv ;; ")
edits[1].scripts.OnEnterPressed(edits[1])
edits[1].scripts.OnEditFocusLost(edits[1])
assert(s.Keywords == "инв, inv", s.Keywords)
edits[2]:SetText("25")
edits[2].scripts.OnEditFocusLost(edits[2])
assert(addon.Loot.Seconds() == 25)
edits[2]:SetText("500")
edits[2].scripts.OnEditFocusLost(edits[2])
assert(addon.Loot.Seconds() == 25)

-- A member's Settings: everyone's cards, keyword invites off until set, no loot card.
local function checksShown()
	local out = {}
	for _, w in ipairs(visible("Button")) do
		if rawget(w, "label") then out[w.label:GetText()] = w end
	end
	return out
end
s.AutoInvite = nil
function GetGuildInfo() return "Chain Reaction", "Member", 2 end
UI.Refresh()
local shownChecks = checksShown()
assert(#visible("EditBox") == 1 and shownChecks[L.OPT_AUTOSIGNUP] and shownChecks[L.OPT_ROLLWINDOW]
	and shownChecks[L.OPT_ICON] and not shownChecks[L.OPT_AUTOOPEN], "the keywords; the raid card; no loot card")
assert(not shownChecks[L.OPT_WHISPER]:IsEnabled(), "keyword invites are an officer's by default")
function GetGuildInfo() return "Chain Reaction", "Officer", 1 end
UI.Refresh()
assert(#visible("EditBox") == 2 and checksShown()[L.OPT_AUTOOPEN] and shownChecks[L.OPT_WHISPER]:IsEnabled())

-- /cr and /clog.
assert(SLASH_CRLOOT1 == "/cr" and SLASH_CRLOOT2 == "/crl")
for _, cmd in ipairs({ "", "help", "guild", "invite", "config", "raid", "raids", "awards", "log", "auto", "auto",
	"gamedata" }) do
	SlashCmdList.CRLOOT(cmd)
end
SlashCmdList.CRCLOG("minimap")
SlashCmdList.CRCLOG("minimap")
UI.Toggle()
UI.Toggle()

-- Leaving the raid stops the addon's logging; the minimap icon follows.
where = { false, "none" }
fire("PLAYER_ENTERING_WORLD", false, false)
runTimers()
assert(not logging)

-- A raid where the game ignores the addon's switch-on: ten seconds on, the prompt offers the button, whose click
-- starts logging and takes the prompt away. Its close button hides it for the rest of the visit.
s.AutoLog, s.LogRaid = true, true
refuse = true
where = { true, "raid" }
fire("PLAYER_ENTERING_WORLD", false, false)
runTimers()
assert(not logging and addon.LogPrompt.Frame() == nil, "no prompt before ten seconds")
clock = clock + 10
addon.Logging.Refresh()
local prompt = addon.LogPrompt.Frame()
assert(prompt and prompt:IsShown() and prompt.text:GetText() == string.format(L.LOG_PROMPT, "Molten Core"))
refuse = false
prompt.start.scripts.OnClick(prompt.start, "LeftButton")
assert(logging and not prompt:IsShown() and printed[#printed] == L.LOG_STARTED)
where = { false, "none" }
fire("PLAYER_ENTERING_WORLD", false, false)
assert(not logging, "the prompt's start ends with the instance")
refuse = true
where = { true, "raid" }
fire("PLAYER_ENTERING_WORLD", false, false)
clock = clock + 10
addon.Logging.Refresh()
assert(prompt:IsShown())
prompt.close.scripts.OnClick(prompt.close, "LeftButton")
clock = clock + 60
addon.Logging.Refresh()
assert(not prompt:IsShown() and not logging, "closed for the rest of the visit")
refuse = false
runTimers()
assert(logging, "the tries go on behind a closed prompt")

-- The Raid tab: the site's raids on the left, the first still to come shown on the right with its invites, and the
-- changes made there. The changes wait in the SavedVariables for a reload, which the bottom strip's pill counts and
-- does; Undo drops them.
local function button(label)
	for _, w in ipairs(visible("Button")) do
		if w:GetText() == label then return w end
	end
end
local function click(w, what)
	assert(w, "no button: " .. tostring(what))
	w.scripts.OnClick(w, "LeftButton")
end
local loot = ChronicleCompanionForeverDB.loot
-- The clicks through every tab changed the raid shown and opened its gathering: both go.
for i = #loot.RaidEdits, 1, -1 do table.remove(loot.RaidEdits, i) end
if addon.Invite.Gathering() then SlashCmdList.CRLOOT("gather") end
UI.Show("raid")
addon.RaidUI.Open(nil)
assert(#loot.RaidEdits == 0 and button(L.SR_CLOSE) and UI.Frame().subtitle:GetText():find("MC", 1, true),
	"with none picked, the raid still to come")
local soon = #addon.InviteCore.Plan(ChronicleLootSync.raids[1].signups, addon.Invite.Opts(false)).invite
assert(soon > 0)
local before = #invited
click(button(string.format(L.INV_BUTTON_N, soon)), "the details' invites: the raid starts in half an hour")
assert(#invited > before)
addon.RaidUI.Open(42)
assert(button(L.FACE_MANAGE) and button(L.FACE_SIGNUP), "an officer's face switch")
assert(not UI.Frame().pill:IsShown() and not button(L.RAID_DISCARD), "nothing waits")
click(button(L.SR_CLOSE), "close SR")
assert(#loot.RaidEdits == 1 and loot.RaidEdits[1].Raid == 42 and loot.RaidEdits[1].Status == "locked")
assert(not button(L.SR_CLOSE):IsEnabled() and button(L.SR_OPEN):IsEnabled(), "the state's buttons follow")
assert(UI.Frame().pill:IsShown() and UI.Frame().pill:GetText() == string.format(L.RELOAD_PILL, 1), "the pill counts it")
click(button("+"), "SR +")
assert(loot.RaidEdits[1].SR == 2)
local fields = visible("EditBox")
assert(#fields == 3 and fields[1]:GetText() == "MC" and fields[3]:GetText() == "15", "the title, the start, the gathering's minutes")
fields[1]:SetText("MC: Ragnaros")
fields[1].scripts.OnEditFocusLost(fields[1])
assert(loot.RaidEdits[1].Title == "MC: Ragnaros" and #loot.RaidEdits == 1)
assert(addon.Loot.Raid().title == "MC: Ragnaros" and ChronicleLootSync.raids[1].title == "MC")
click(button(L.RAID_DISCARD), "undo")
assert(#loot.RaidEdits == 0 and addon.Loot.Raid().title == "MC")

-- The raid gathering: the call in guild chat, then invites for a keyword there ("+ хил" too, whatever the settings
-- say: guild chat invites are off) until its minutes are up; the ticker closes it on time.
local Invite = addon.Invite
assert(not ChronicleCompanionForeverDB.settings.InviteGuild)
ChronicleCompanionForeverDB.settings.Keywords = addon.Options.DEFAULT_KEYWORDS
fields[3]:SetText("20")
fields[3].scripts.OnEditFocusLost(fields[3])
assert(ChronicleCompanionForeverDB.settings.GatherMinutes == 20)
local said = #sent
before = #invited
click(button(L.GATHER_BUTTON), "gather")
assert(#sent == said + 1 and sent[#sent].channel == "GUILD", "the call")
assert(sent[#sent].msg == string.format(L.GATHER_MSG, "MC", "inv / инв / +"), sent[#sent].msg)
assert(Invite.Gathering() and Invite.GatherLeft() == 1200)
local function gatherButton()
	for _, w in ipairs(visible("Button")) do
		if w:GetText():find("20:00", 1, true) then return w end
	end
end
assert(gatherButton() and #visible("EditBox") == 2, "the button counts down; the minutes hide")
fire("CHAT_MSG_GUILD", "+ хил", "Тошка-Forever")
assert(#invited == before + 1 and invited[#invited] == "Тошка-Forever", "a keyword leading the line")
fire("CHAT_MSG_GUILD", "+1", "Коля-Forever")
fire("CHAT_MSG_GUILD", "инв", "Данпиэль-Forever")
assert(#invited == before + 1, "not a keyword; not the player")
assert(Invite.GatherInvited() == 1)
clock = clock + 1200
runTimers()
assert(not Invite.Gathering() and printed[#printed]:find(string.format(L.GATHER_CLOSED, 1), 1, true), "closed on time")
assert(button(L.GATHER_BUTTON), "the button opens it again")
fire("CHAT_MSG_GUILD", "+", "Коля-Forever")
assert(#invited == before + 1, "no guild chat invites after the gathering")
SlashCmdList.CRLOOT("gather 5")
assert(Invite.GatherLeft() == 300 and #sent == said + 2)
SlashCmdList.CRLOOT("gather")
assert(not Invite.Gathering(), "/cr gather closes the open one")

-- Only the guild master and officers manage raids: a member's Raid tab is the signup, even one the management was
-- open in, with no switch to it; a change that gets through anyway is refused with a line in the chat.
function GetGuildInfo() return "Chain Reaction", "Member", 2 end
addon.RaidUI.Open(42)
assert(addon.RaidUI.Mode() == "signup" and addon.SignupUI.Shown() and not button(L.FACE_MANAGE), "a member signs up")
assert(not button(L.SR_CLOSE) and #visible("EditBox") == 0)
addon.Loot.EditRaid(42, { Title = "Onyxia" })
assert(#loot.RaidEdits == 0 and printed[#printed]:find(L.RAID_OFFICERS_ONLY, 1, true))
function GetGuildInfo() return "Chain Reaction", "Officer", 1 end
addon.RaidUI.SetMode("manage")
addon.RaidUI.Open(nil)
assert(button(L.SR_CLOSE) and button(L.FACE_SIGNUP), "an officer manages again")

-- The tab's other face, the members' signup. An officer's addon with Sidekick's data keeps the player's own signup for
-- Sidekick at once; the management's head counts it and the raid's sign-ups mark it until the site has it.
local Signups = addon.SignupCore
local function texts()
	local out = {}
	for _, fs in ipairs(visible("FontString")) do out[#out + 1] = fs:GetText() end
	return table.concat(out, "\n")
end
local function itemRow(id)
	for _, w in ipairs(visible("Button")) do
		if rawget(w, "item") == id then return w end
	end
end
loot.Signups = {}
assert(addon.RaidUI.Mode() == "manage")
click(button(L.FACE_SIGNUP), "sign up")
assert(addon.RaidUI.Mode() == "signup" and addon.SignupUI.Shown() and not button(L.SR_CLOSE))
assert(not button(L.SIGNUP_ASK) and button(L.FACE_MANAGE), "an officer's addon has the raids; the management is a click away")
assert(texts():find(string.format(L.SIGNUP_FROM_SITE, addon.Loot.Date(ChronicleLootSync.generated)), 1, true))
addon.SignupUI.Open(42)
assert(addon.SignupUI.Current() == 42 and UI.Frame().subtitle:GetText():find("MC", 1, true))
assert(texts():find(L.SIGNUP_CANNOT.answer, 1, true), "no reserves before an answer")
click(button(L.ANSWERS.maybe), "maybe")
local own = Signups.Find(loot, 42, "Данпиэль")
assert(own and own.Status == "maybe" and own.By == "Данпиэль" and own.Uid == "42:Данпиэль" and own.Spec == "mage_dps",
	"a mage's answer takes the class's only spec")
click(button(L.SPECS.mage_dps), "spec")
assert(Signups.Find(loot, 42, "Данпиэль").Spec == "mage_dps")
click(itemRow(18814), "reserve")
own = Signups.Find(loot, 42, "Данпиэль")
assert(own.Reserves and #own.Reserves == 1 and own.Reserves[1] == 18814)
click(itemRow(17076), "a hard reserve")
assert(#Signups.Find(loot, 42, "Данпиэль").Reserves == 1 and texts():find(L.SIGNUP_CANNOT.hard, 1, true))
click(itemRow(17204), "past the SR")
assert(#Signups.Find(loot, 42, "Данпиэль").Reserves == 1 and texts():find(L.SIGNUP_CANNOT.full, 1, true))
assert(texts():find(L.SIGNUP_STATE.saved, 1, true) and texts():find("Choker of the Fire Lord", 1, true))
assert(texts():find(string.format(L.ITEM, 17204), 1, true), "an item without a name yet")
assert(texts():find(L.ANSWERS.maybe, 1, true) and texts():find(L.SIGNUP_STATES.saved, 1, true), "the list tells the answer")
click(button(L.FACE_MANAGE), "the management")
assert(addon.RaidUI.Mode() == "manage" and button(L.SR_CLOSE))
assert(UI.Frame().pill:IsShown() and UI.Frame().pill:GetText() == string.format(L.RELOAD_PILL, 1), "the pill counts it")
addon.RaidUI.Open(42)
local marked = false
for _, fs in ipairs(visible("FontString")) do
	local s = fs:GetText()
	if s:find("Данпиэль", 1, true) and s:find(addon.Style.IconPath("clock"), 1, true) then marked = true end
end
assert(marked, "the signup taken here carries a clock")
-- /cr signup and /cr raids switch the faces.
SlashCmdList.CRLOOT("signup")
assert(addon.RaidUI.Mode() == "signup" and addon.SignupUI.Shown())
SlashCmdList.CRLOOT("raids")
assert(addon.RaidUI.Mode() == "manage" and not addon.SignupUI.Shown())
-- The raid's randoms: the face switch opens their page; the random's name typed, taken from the target or picked
-- among the raid's randoms, then its reserves ticked in the loot list (within the SR, no hard reserves); a guild
-- member is refused. The reserve counts in the rolls at once; /cr guest does the same from the chat.
do
	local had = #loot.Signups
	addon.RaidUI.Open(42)
	local function guestsFace()
		for n = 0, 9 do
			local b = button(addon.Style.Glyphs(string.format(L.FACE_GUESTS, n)))
			if b then return b end
		end
	end
	click(guestsFace(), "the randoms")
	assert(addon.GuestUI.IsOpen(42) and button(L.FACE_MANAGE) and not button(L.SR_CLOSE))
	assert(texts():find(L.GUESTS_NONE, 1, true) and texts():find(L.GUESTS_PICK_NAME, 1, true))
	click(itemRow(17204), "an item before a name")
	assert(#loot.Signups == had and texts():find(L.GUEST_CANNOT.pick, 1, true))
	local box = visible("EditBox")[1]
	box:SetText("тошка")
	box.scripts.OnEditFocusLost(box)
	click(itemRow(17204), "a member's name")
	assert(#loot.Signups == had and texts():find(string.format(L.GUEST_CANNOT.guild, "Тошка"), 1, true))
	box:SetText("рандом-Forever")
	box.scripts.OnEditFocusLost(box)
	assert(box:GetText() == "Рандом", "the name as the site keeps it")
	click(itemRow(17204), "reserve")
	local g = Signups.Find(loot, 42, "Рандом")
	assert(g and g.Guest and g.Status == "yes" and #g.Reserves == 1 and g.Reserves[1] == 17204 and g.By == "Данпиэль")
	assert(#addon.LootCore.Reserves(addon.Loot.Raid(), 17204) == 1, "the rolls count it at once")
	click(itemRow(17076), "a hard reserve")
	assert(texts():find(L.GUEST_CANNOT.hard, 1, true))
	click(itemRow(18814), "past the SR")
	assert(texts():find(L.GUEST_CANNOT.full, 1, true) and #Signups.Find(loot, 42, "Рандом").Reserves == 1)
	-- From the target, with its class.
	local unitName = UnitName
	function UnitName(unit) if unit == "target" then return "Пуг-Forever" end return unitName(unit) end
	function UnitIsPlayer() return true end
	click(button(L.GUEST_TARGET), "from the target")
	assert(box:GetText() == "Пуг")
	click(itemRow(18814), "the target's reserve")
	assert(Signups.Find(loot, 42, "Пуг").Class == "MAGE" and Signups.Find(loot, 42, "Пуг").Reserves[1] == 18814)
	UnitName, UnitIsPlayer = unitName, nil
	-- The raid's randoms choose one; Remove takes back one the site does not have yet.
	click(button("Рандом  1/1"), "a random of the raid")
	assert(box:GetText() == "Рандом")
	click(button(L.GUEST_REMOVE), "remove")
	assert(not Signups.Find(loot, 42, "Рандом") and Signups.Find(loot, 42, "Пуг"))
	-- The chat command, for the raid the loot is for.
	SlashCmdList.CRLOOT("guest рандом 17204")
	assert(Signups.Find(loot, 42, "Рандом").Reserves[1] == 17204)
	assert(printed[#printed]:find(string.format(L.GUEST_TAKEN, "Рандом", string.format(L.ITEM, 17204), 1, 1), 1, true))
	SlashCmdList.CRLOOT("guest Рандом 17204")
	assert(#Signups.Find(loot, 42, "Рандом").Reserves == 0 and printed[#printed]:find("17204", 1, true), "given back")
	SlashCmdList.CRLOOT("guest Коля 17204")
	assert(printed[#printed]:find(string.format(L.GUEST_CANNOT.guild, "Коля"), 1, true))
	SlashCmdList.CRLOOT("guest Рандом -")
	assert(printed[#printed]:find(string.format(L.GUEST_REMOVED, "Рандом"), 1, true) and not Signups.Find(loot, 42, "Рандом"))
	click(button(L.FACE_MANAGE), "back to the raid")
	assert(button(L.SR_CLOSE) and not addon.GuestUI.IsOpen(42))
	assert(guestsFace():GetText() == addon.Style.Glyphs(string.format(L.FACE_GUESTS, 1)), "the switch counts the randoms")
	SlashCmdList.CRLOOT("guest Пуг")
	assert(addon.GuestUI.IsOpen(42) and visible("EditBox")[1]:GetText() == "Пуг", "/cr guest Name opens the page")
	click(button(L.FACE_MANAGE), "back to the raid")
end
-- A member's addon does not keep signups, even with the site's data: the raids come from an officer online (none in
-- this test), and below level 60 the view says the character cannot sign up.
function GetGuildInfo() return "Chain Reaction", "Member", 2 end
function UnitLevel() return 58 end
addon.RaidUI.SetMode("signup")
local said = texts()
assert(said:find(L.SIGNUP_CANNOT.level, 1, true) and said:find(L.SIGNUP_OFFICER_OFF, 1, true))
assert(said:find(addon.Style.Glyphs(L.SIGNUP_ASKING), 1, true) or said:find(L.SIGNUP_NO_DATA, 1, true))
addon.SignupUI.Open(42)
assert(not button(L.ANSWERS.yes) and button(L.SIGNUP_ASK), "no such raid here: the list")
function UnitLevel() return 60 end
function GetGuildInfo() return "Chain Reaction", "Officer", 1 end
loot.Signups = {}
addon.RaidUI.SetMode("manage")

-- The Craft tab: the search of the catalog (as the player types, Enter, a shift-clicked item while the field is
-- active, /cr craft), a
-- recipe picked and ordered from the crafter chosen (not the player), the order in "My orders" until taken back, an
-- order made to the player taken. An officer's addon with Sidekick keeps both at once; the pill counts them. A member
-- with no officer online is told the orders go through one.
do
	local CraftCore = addon.CraftCore
	assert(#loot.Orders == 0)
	UI.Show("craft")
	assert(UI.Frame().view == "craft" and UI.Frame().tabs.craft:IsShown() and not UI.Frame().pill:IsShown())
	local shown = texts()
	assert(shown:find(L.CRAFT_SEARCH_HINT, 1, true) and shown:find(string.format(L.CRAFT_FROM, "Тошка"), 1, true)
		and shown:find(string.format(L.CRAFT_FOR, "Коля"), 1, true), "the hint, the player's order, the one to them")
	local box = visible("EditBox")[1]
	-- As the player types: one letter waits for more; two search once the typing pauses; an emptied field drops it.
	box:SetText("р")
	box.scripts.OnTextChanged(box, true)
	runTimers()
	assert(not addon.Craft.View().search, "one letter is not a search")
	box:SetText("ру")
	box.scripts.OnTextChanged(box, true)
	box:SetText("рун")
	box.scripts.OnTextChanged(box, true)
	runTimers()
	assert(addon.Craft.View().search.text == "рун" and texts():find(string.format(L.CRAFT_FOUND, 1), 1, true),
		"the last text once the typing paused")
	box:SetText("")
	box.scripts.OnTextChanged(box, true)
	runTimers()
	assert(not addon.Craft.View().search, "an emptied field drops the results")
	box:SetText("ПЛАЩ")
	box.scripts.OnEnterPressed(box)
	assert(texts():find(string.format(L.CRAFT_FOUND, 1), 1, true), "found by any case")
	local row
	for _, w in ipairs(visible("Button")) do
		if rawget(w, "result") then row = w end
	end
	-- Its tooltip: the item, then the recipe from LibForeverProfessions (CraftRecipes.lua): the skill it is learnt at,
	-- the reagents, how it is learnt.
	local recipe, tip = addon.CraftRecipes.Find(row.result), {}
	assert(recipe and recipe.spell == 18409, "the library's recipe of the catalog's entry")
	GameTooltip.AddLine = function(_, t) tip[#tip + 1] = t end
	row.scripts.OnEnter(row)
	GameTooltip.AddLine = nil
	tip = table.concat(tip, "\n")
	assert(tip:find(string.format(L.CRAFT_TT_SKILL, recipe.skill), 1, true) and tip:find(L.CRAFT_TT_REAGENTS, 1, true)
		and tip:find(string.format(L.CRAFT_TT_RECIPE, ""), 1, true), tip)
	click(row, "the recipe found")
	-- The crafters but the player, each skill in its colour against the recipe: 260 still gives Тошка points (green),
	-- 300 none.
	local C = addon.CraftRecipes.COLORS
	assert(button(L.CRAFT_ORDER) and button("Тошка |cff" .. C.green .. "260|r")
		and not button("Данпиэль |cff" .. C.grey .. "300|r"), "the crafters but the player")
	local note = visible("EditBox")[2]
	note:SetText("к пятнице")
	click(button(L.CRAFT_ORDER), "order")
	local own = CraftCore.Find(loot, "o:Данпиэль:" .. clock)
	assert(own and own.Crafter == "тошка-а" and own.Note == "к пятнице" and own.By == "Данпиэль" and own.Recipe == 99903)
	assert(texts():find(string.format(L.CRAFT_ORDERED, "Плащ из рунной ткани", "Тошка"), 1, true))
	assert(texts():find(L.CRAFT_STATE.saved, 1, true), "it waits for the reload")
	assert(UI.Frame().pill:IsShown() and UI.Frame().pill:GetText() == string.format(L.RELOAD_PILL, 1), "the pill counts it")
	click(button(L.CRAFT_CANCEL), "take it back")
	assert(not CraftCore.Find(loot, "o:Данпиэль:" .. clock) and not UI.Frame().pill:IsShown())
	click(button(L.CRAFT_ACCEPT), "take the order made to the player")
	assert(CraftCore.Find(loot, "m:8:Данпиэль").Status == "accepted")
	assert(not button(L.CRAFT_ACCEPT) and button(L.CRAFT_DECLINE), "taken: declining is left")
	loot.Orders = {}
	-- A shift-click on an item while the field is active searches by it; the chat gets the link as before.
	box.HasFocus = function() return true end
	local cloakLink = "|cff1eff00|Hitem:13860::::::::60:::::|h[Runecloth Cloak]|h|r"
	ChatEdit_InsertLink(cloakLink)
	box.HasFocus = nil
	assert(linked[#linked] == cloakLink and box:GetText() == "Runecloth Cloak")
	assert(addon.Craft.View().search.item == 13860 and texts():find(string.format(L.CRAFT_FOUND, 1), 1, true))
	ChatEdit_InsertLink(cloakLink)
	assert(addon.Craft.View().search.item == 13860 and box:GetText() == "Runecloth Cloak", "not without the field")
	SlashCmdList.CRLOOT("craft рунной")
	assert(UI.Frame().view == "craft" and box:GetText() == "рунной" and addon.Craft.View().search.text == "рунной")
	-- A member searches through an officer with Sidekick; none is online here.
	function GetGuildInfo() return "Chain Reaction", "Member", 2 end
	SlashCmdList.CRLOOT("craft плащ")
	assert(UI.Frame().tabs.craft:IsShown() and not UI.Frame().tabs.guild:IsShown())
	assert(texts():find(L.CRAFT_NO_OFFICER, 1, true) and texts():find(L.CRAFT_UNKNOWN, 1, true))
	function GetGuildInfo() return "Chain Reaction", "Officer", 1 end
	UI.Show("loot")
end

-- The master looter's loot window: it opens with a boss's loot in the guild's raid, runs the roll and goes when the
-- loot is closed and nothing waits. /cr loot opens it by hand.
local choker = "|cffa335ee|Hitem:18814::::::::60:::::|h[Choker of the Fire Lord]|h|r"
function GetNumLootItems() return 1 end
function GetLootSlotLink() return choker end
function GetLootSlotInfo() return "icon", "Choker of the Fire Lord", 1, nil, 4 end
local function plainFrame(children)
	local fr = { alpha = 1, mouse = true, children = children or {} }
	function fr:SetAlpha(a) self.alpha = a end
	function fr:GetAlpha() return self.alpha end
	function fr:EnableMouse(on) self.mouse = on end
	function fr:IsMouseEnabled() return self.mouse end
	function fr:GetChildren() return unpack(self.children) end
	return fr
end
local slotButton = plainFrame()
addon.Loot.DB().Settings.HideGameLoot = nil -- the Settings tab's clicks above turned it off
LootFrame = plainFrame({ slotButton })
fire("LOOT_OPENED")
local popup = addon.LootPopup.Frame()
assert(popup and popup:IsShown() and popup.rows[1]:IsShown() and not popup.rows[2]:IsShown())
-- The master looter's game loot window is see-through and lets the mouse pass; the eye brings it back and hides it.
assert(LootFrame.alpha == 0 and not LootFrame.mouse and not slotButton.mouse and addon.LootPopup.GameLootVeiled())
assert(popup.eye:IsShown() and not popup.rest:IsShown(), "the eye; nothing beyond the rows")
click(popup.eye, "the eye")
assert(LootFrame.alpha == 1 and LootFrame.mouse and slotButton.mouse and not addon.LootPopup.GameLootVeiled())
click(popup.eye, "the eye again")
assert(LootFrame.alpha == 0 and not slotButton.mouse)
function GetNumLootItems() return 3 end
function GetLootSlotLink(slot) return slot == 1 and choker or nil end -- money and a grey item besides
fire("LOOT_SLOT_CLEARED")
assert(popup.rest:IsShown() and popup.rest:GetText():find("2", 1, true), "money and an item more")
click(popup.rest, "the rest")
assert(LootFrame.alpha == 1 and not popup.rest:IsShown())
click(popup.eye, "hidden again")
function GetNumLootItems() return 1 end
function GetLootSlotLink() return choker end
fire("LOOT_SLOT_CLEARED")
assert(not popup.rest:IsShown() and LootFrame.alpha == 0)
assert(popup.rows[1].link.text:GetText() == choker and popup.rows[1].info:GetText():find("Тошка", 1, true))
assert(not popup.panel:IsShown())
click(popup.rows[1].roll, "roll")
assert(addon.Loot.session and popup.panel:IsShown() and popup.panel.next:GetText() == L.STOP)
click(popup.panel.next, "stop")
assert(addon.Loot.result and popup.panel.result:GetText() == L.NOBODY_ROLLED and not popup.panel.next:IsShown())
assert(popup.panel.give:IsShown() and popup.panel.give:GetText():find(L.GIVE_TO:gsub("…", ""), 1, true), "nobody rolled: give it")
fire("LOOT_CLOSED")
assert(popup:IsShown(), "a result waits")
assert(LootFrame.alpha == 1 and LootFrame.mouse and slotButton.mouse, "the game's window is itself again")
-- The list of the group (reservers first, as SR): a pick gives the item; the player reserved nothing, so a window asks
-- what for, and its button awards it.
click(popup.panel.give, "give to")
local choice
for _, w in ipairs(visible("Button")) do
	if rawget(w, "value") == "Данпиэль" then choice = w end
end
local awarded = #ChronicleCompanionForeverDB.loot.Awards
click(choice, "the player in the list")
local ask = addon.LootAsk.Frame()
assert(ask and ask:IsShown() and ask.title:GetText() == L.ASK_TITLE and ask.link.text:GetText() == choker)
assert(ask.who:GetText():find("Данпиэль", 1, true) and ask.buttons.ms:IsVisible() and ask.buttons.de:IsVisible())
assert(#ChronicleCompanionForeverDB.loot.Awards == awarded, "not logged before the answer")
click(ask.buttons.os, "off spec")
assert(not ask:IsShown(), "answered: the question goes")
local rec = ChronicleCompanionForeverDB.loot.Awards[awarded + 1]
assert(rec and rec.Name == "Данпиэль" and rec.Kind == "os" and rec.Item == 18814, "given as off spec")
assert(not addon.Loot.result and not popup.panel.give:IsShown(), "given: the list goes")
click(popup.panel.cancel, "cancel")
assert(not popup:IsShown(), "nothing left: the window goes")
table.remove(ChronicleCompanionForeverDB.loot.Awards, awarded + 1)

-- No roll: the row's own list of the group gives the item at once, and the question follows.
fire("LOOT_OPENED")
local row = popup.rows[1]
assert(popup:IsShown() and row.roll:IsShown() and row.random:IsShown() and row.give:IsShown())
assert(row.give:GetText():find(L.NO_ROLL, 1, true) and row.random:GetText() == L.RANDOM)
click(row.give, "no roll")
choice = nil
for _, w in ipairs(visible("Button")) do
	if rawget(w, "value") == "Данпиэль" then choice = w end
end
awarded = #ChronicleCompanionForeverDB.loot.Awards
click(choice, "the player in the row's list")
assert(ask:IsShown())
click(ask.buttons.os, "off spec again")
rec = ChronicleCompanionForeverDB.loot.Awards[awarded + 1]
assert(rec and rec.Name == "Данпиэль" and rec.Kind == "os" and rec.Item == 18814 and rec.Quality == 4, "given without a roll")
assert(not addon.Loot.result and not addon.Loot.session and not popup.panel:IsShown())
table.remove(ChronicleCompanionForeverDB.loot.Awards, awarded + 1)

-- Two wait in turn; a disenchant is logged as one; the close button leaves the item out of the log and says so.
addon.Loot.Give(row.item, "Данпиэль")
addon.Loot.Give(row.item, "Данпиэль")
assert(ask:IsShown() and ask.subtitle:GetText() == string.format(L.ASK_MORE, 1))
click(ask.buttons.de, "disenchant")
assert(ask:IsShown() and ask.subtitle:GetText() == "" and #ChronicleCompanionForeverDB.loot.Awards == awarded + 1)
assert(ChronicleCompanionForeverDB.loot.Awards[awarded + 1].Kind == "de")
click(ask.close, "not logged")
assert(not ask:IsShown() and #ChronicleCompanionForeverDB.loot.Awards == awarded + 1)
assert(printed[#printed] == L.LOOT_PREFIX .. string.format(L.ASK_DROPPED, choker, "Данпиэль", "Данпиэль"))
UI.Show("loot")
local shownDE = false
for _, w in ipairs(UI.Frame().awards) do shownDE = shownDE or w:IsShown() and w.kind:GetText():find("DE", 1, true) ~= nil end
assert(shownDE, "the Loot tab lists the disenchant")
UI.Frame():Hide()
table.remove(ChronicleCompanionForeverDB.loot.Awards, awarded + 1)

-- The item's tooltip comes under the mouse on its icon as on its name.
local tipped
function GameTooltip:SetHyperlink(link) tipped = link end
for name, over in pairs({ row = row.over, ask = ask.over }) do
	tipped = nil
	over.scripts.OnEnter(over)
	assert(tipped == choker and GameTooltip:IsShown(), name)
	over.scripts.OnLeave(over)
	assert(not GameTooltip:IsShown(), name)
end
GameTooltip.SetHyperlink = nil

-- Random: the group numbered in the chat, the master looter's own /roll 1-N picks; the rows wait meanwhile, and the
-- result is awarded as off spec.
local rolled
function RandomRoll(low, high) rolled = { low, high } end
click(row.random, "random")
local rr = addon.Loot.random
assert(rr and rolled and rolled[1] == 1 and rolled[2] == #rr.names and #rr.names >= 1, "the server's roll over the group")
assert(popup.panel:IsShown() and popup.panel.state:GetText():find("/roll 1-" .. #rr.names, 1, true))
assert(not row.roll:IsEnabled() and not row.random:IsEnabled() and not row.give:IsEnabled(), "the rows wait")
assert(popup.panel.cancel:IsShown() and not popup.panel.next:IsShown() and not popup.panel.give:IsShown())
local n = #rr.names
fire("CHAT_MSG_SYSTEM", string.format(RANDOM_ROLL_RESULT, "Кто-то", 1, 1, n))
assert(addon.Loot.random == rr, "someone else's roll does not pick")
fire("CHAT_MSG_SYSTEM", string.format(RANDOM_ROLL_RESULT, "Данпиэль", n, 1, n))
local r = addon.Loot.result
assert(not addon.Loot.random and r and r.random and r.kind == "os" and r.winners[1] == rr.names[n] and r.roll == n)
assert(popup.panel.result:GetText():find(rr.names[n], 1, true))
assert(popup.panel.next:IsShown() and popup.panel.next:GetText() == string.format(L.AWARD_TO, rr.names[n], "OS"))
assert(row.random:IsEnabled(), "the rows are free again")
click(popup.panel.next, "award the random's winner")
rec = ChronicleCompanionForeverDB.loot.Awards[awarded + 1]
assert(rec and rec.Name == rr.names[n] and rec.Kind == "os" and rec.Roll == n, "the random's award: OS")
table.remove(ChronicleCompanionForeverDB.loot.Awards, awarded + 1)
-- A random that waits can be cancelled; its roll coming after that picks nobody.
click(row.random, "random again")
click(popup.panel.cancel, "cancel the random")
assert(not addon.Loot.random and not addon.Loot.result)
fire("CHAT_MSG_SYSTEM", string.format(RANDOM_ROLL_RESULT, "Данпиэль", 1, 1, n))
assert(not addon.Loot.result and #ChronicleCompanionForeverDB.loot.Awards == awarded)
RandomRoll = nil
fire("LOOT_CLOSED")
assert(not popup:IsShown())
SlashCmdList.CRLOOT("loot")
assert(popup:IsShown() and popup.empty:GetText() == L.POPUP_EMPTY)
SlashCmdList.CRLOOT("loot")
assert(not popup:IsShown())

-- The loot window and the Loot tab are the guild master's and the officers' (rank 0 or 1). A member who is master
-- looter gets one line in the chat instead of the window, and the window opens on the Raid tab: no Loot tab.
ChronicleLootSync.raids[1].awards = { { uid = "site-1", item = 18814, name = "Тошка", slug = "тошка-а", kind = "sr",
	at = clock - 60 } }
UI.Show("loot")
local undo = UI.Frame().awards[1].undo
assert(UI.Frame().popupButton:IsVisible() and undo:IsVisible(), "an officer has them")
function GetGuildInfo() return "Chain Reaction", "Member", 2 end
local lines = #printed
fire("LOOT_OPENED")
assert(not popup:IsShown() and #printed == lines + 1 and printed[#printed]:find(L.OFFICERS_ONLY, 1, true))
fire("LOOT_OPENED")
assert(#printed == lines + 1, "once a session")
SlashCmdList.CRLOOT("loot")
assert(not popup:IsShown() and #printed == lines + 2, "/cr loot answers in the chat")
UI.Show("loot")
assert(UI.Frame().view == "raid" and not UI.Frame().tabs.loot:IsShown() and not UI.Frame().tabs.guild:IsShown()
	and UI.Frame().tabs.raid:IsShown() and UI.Frame().tabs.craft:IsShown() and UI.Frame().tabs.options:IsShown(),
	"a member: Raid, Craft and Settings")
function GetGuildInfo() return "Chain Reaction", "Guild Master", 0 end
UI.Show("loot")
assert(UI.Frame().view == "loot" and UI.Frame().tabs.guild:IsShown(), "the guild master has them")
assert(UI.Frame().popupButton:IsVisible() and undo:IsVisible())
fire("LOOT_OPENED")
assert(popup:IsShown())
function GetGuildInfo() return "Chain Reaction", "Officer", 1 end
ChronicleLootSync.raids[1].awards = {}
fire("LOOT_CLOSED")
function GetNumLootItems() return 0 end

-- A boss killed in the guild raid: the officer's addon records it once and asks for the saved instances, whose
-- answer gives the lockout (KillGame.lua).
local raidInfo = 0
function RequestRaidInfo() raidInfo = raidInfo + 1 end
function GetNumSavedInstances() return 1 end
function GetSavedInstanceInfo()
	return "Molten Core", 1, 3 * 86400, 9, true, false, 0, true, 40, "Normal", 10, 1, false, 409
end
function GetSavedInstanceEncounterInfo(_, j) return ({ "Lucifron" })[j], 0, j == 1 end
fire("ENCOUNTER_END", 663, "Lucifron", 9, 40, 1)
fire("ENCOUNTER_END", 663, "Lucifron", 9, 40, 1)
local kills = ChronicleCompanionForeverDB.loot.Kills
assert(#kills == 1 and kills[1].Uid == "k:42:663" and kills[1].By == "Данпиэль" and raidInfo == 2)
fire("UPDATE_INSTANCE_INFO")
assert(kills[1].Index == 1 and kills[1].Count == 10 and kills[1].Resets == clock + 3 * 86400)

-- The old folder beside the new one: switched off, with a line in the chat; alone, nothing happens.
local disabled = {}
C_AddOns = {
	GetAddOnInfo = function(name)
		if name == "ChronicleCompanionForever" then return name, "Chain Reaction Companion", "", true, nil end
		return name, nil, nil, false, "MISSING"
	end,
	DisableAddOn = function(name) disabled[#disabled + 1] = name end,
}
assert(addon.OldFolder() and disabled[1] == "ChronicleCompanionForever" and printed[#printed] == L.OLD_FOLDER)
C_AddOns.GetAddOnInfo = function(name) return name, nil, nil, false, "MISSING" end
assert(not addon.OldFolder() and #disabled == 1)
C_AddOns = nil

-- The game data recorded along, without an error: the boss killed above (its event came twice), in this client's
-- bucket.
assert(addon.GameData.errors == 0, addon.GameData.lastError)
local gamedata = addon.GameDataCore.FindBucket(ChainReactionCompanionGameData,
	{ build = "1.60.1.71542", locale = LOCALE, realm = "Thunderstrike" })
assert(gamedata and gamedata.encounters.encounters[663].kills == 1, "the game data's bucket: the event twice is one kill")

print("smoke tests passed (" .. LOCALE .. ")")
if LOCALE == "enUS" then
	widgets, timers = {}, {}
	LibStub = nil
	assert(loadfile(arg[0]))("ruRU")
end
