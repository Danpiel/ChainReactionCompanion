-- The settings window (/cr config, right-click on the minimap icon, the gear in the windows' title bars): what a raider
-- sees first, then the group invites, the combat log, and last the loot, for the guild master and officers only. A
-- click changes a setting at once. The same settings are a page of the window Danpiel's addons share (/daddons,
-- SharedSettings.lua). The values live in Options.lua and the loot data (LootGame.lua).
local _, addon = ...
local Options, Invite, L, Style = addon.Options, addon.InviteCore, addon.L, addon.Style
local function Loot() return addon.Loot end
local UI = {}
addon.OptionsUI = UI

local W, H, PAD = 720, 600, 22
local HEAD_W = 176 -- the sections' names
local RW = W - 2 * PAD - HEAD_W - 8 -- and their rows
local ROW_H, ROW_TALL = 42, 50
local SEC_MIN, SEC_MAX, SEC_STEP = 5, 60, 5
local f

local function s() return Options.Get() end
local function settings() return Loot().DB().Settings end
local function invites() return Options.AutoInvite(s(), Loot().IsOfficer()) end

local function relog()
	if addon.ReconcileLogging then addon.ReconcileLogging() end
end

-- Rows ----------------------------------------------------------------------------------------------------------------

-- section starts a part of the window under the last one: its name at the left, note under it in small. Its rows are
-- added by the functions below, which give each control to all (redrawn by Refresh; needs() says whether it is of use).
local function section(title, note)
	local g = CreateFrame("Frame", nil, f.scroll.child)
	g:SetWidth(W - 2 * PAD - 8)
	g.title = Style.Text(g, 15, "text", "bold", HEAD_W - 12)
	g.title:SetPoint("TOPLEFT", 0, -25)
	g.title:SetText(title)
	if note then
		g.note = Style.Text(g, 12, "warn", nil, HEAD_W - 12, true)
		g.note:SetPoint("TOPLEFT", 0, -45)
		g.note:SetText(note)
	end
	g.y = 12
	g.rule = Style.Rule(g)
	g.rule:SetPoint("BOTTOMLEFT")
	g.rule:SetPoint("BOTTOMRIGHT")
	f.sections[#f.sections + 1] = g
	return g
end

local function row(g, label, hint)
	local r = CreateFrame("Frame", nil, g)
	local h = hint and ROW_TALL or ROW_H
	r:SetSize(RW, h)
	r:SetPoint("TOPLEFT", HEAD_W, -g.y)
	g.y = g.y + h
	r.label = Style.Text(r, 14, "text")
	r.label:SetPoint("LEFT", 0, hint and 9 or 0)
	r.label:SetText(label)
	if hint then
		r.hint = Style.Text(r, 12, "dim", nil, RW - 70)
		r.hint:SetPoint("LEFT", 0, -9)
		r.hint:SetText(hint)
	end
	return r
end

local function keep(control, needs, r)
	f.controls[#f.controls + 1] = { control = control, needs = needs, row = r }
	return control
end

-- switch is a row with a switch at its end: get() and set(on), and what it needs.
local function switch(g, label, hint, get, set, needs)
	local r = row(g, label, hint)
	local c = Style.Switch(r, get, function(on)
		set(on)
		UI.Refresh()
	end)
	c:SetPoint("RIGHT", 0, 0)
	return keep(c, needs, r)
end

-- chips is a row with several small switches at its end: { { label, get, set }, ... }.
local function chips(g, label, list, needs)
	local r, out, x = row(g, label), {}, 0
	for i = #list, 1, -1 do
		local e = list[i]
		local c = Style.Chip(r, e[1], e[2], function(on)
			e[3](on)
			UI.Refresh()
		end)
		c:SetPoint("RIGHT", -x, 0)
		x = x + c:GetWidth() + 7
		out[i] = keep(c, needs, r)
	end
	return out
end

-- key is a pair of functions over a setting of Options.Get(); after() runs once it is stored.
local function key(name, after)
	return function() return s()[name] end, function(on)
		s()[name] = on
		if after then after() end
	end
end

-- lootKey is one over the loot data's settings, on until switched off.
local function lootKey(name, after)
	return function() return settings()[name] ~= false end, function(on)
		settings()[name] = on
		if after then after() end
	end
end

-- logKinds sets which instances are logged; with none left the log's own switch is off, with one on it is on.
local function logKind(name)
	return function() return s().AutoLog and s()[name] == true end, function(on)
		local st = s()
		if not st.AutoLog then
			-- It was off altogether: only what was clicked comes on.
			for _, k in ipairs({ "LogRaid", "LogDungeon", "LogOther" }) do st[k] = false end
		end
		st[name] = on
		st.AutoLog = (st.LogRaid or st.LogDungeon or st.LogOther) and true or false
		relog()
	end
end

-- Seconds changes how long the rolls last by a step.
function UI.Seconds(delta)
	settings().Seconds = math.max(SEC_MIN, math.min(SEC_MAX, Loot().Seconds() + delta))
	UI.Refresh()
end

local function create()
	f = CreateFrame("Frame", "CROptionsWindow", UIParent)
	f:SetSize(W, H)
	Style.Window(f, L.TAB_OPTIONS, { moved = function(frame) s().windows.options = Style.Position(frame) end })
	Style.Place(f, s().windows.options, { "CENTER", 0, 20 })
	f:Hide()
	f.scroll = Style.Scroll(f, W - 2 * PAD, H - Style.BAR - 8)
	f.scroll:SetPoint("TOPLEFT", PAD, -(Style.BAR + 4))
	f.sections, f.controls = {}, {}

	local g = section(L.OPT_RAID_HEADER)
	f.autoSignup = switch(g, L.OPT_AUTOSIGNUP, L.OPT_AUTOSIGNUP_HINT, lootKey("AutoSignup"))
	f.rollWindow = switch(g, L.OPT_ROLLWINDOW, nil, lootKey("RollWindow"))

	g = section(L.OPT_INV_HEADER)
	f.accept = switch(g, L.OPT_ACCEPT, nil, key("AcceptGuild"))
	f.autoInvite = switch(g, L.OPT_AUTOINV, nil, invites, function(on) s().AutoInvite = on end)
	local r = row(g, L.OPT_KEYWORDS)
	f.keywords = Style.Edit(r, 210, 34, function(text)
		local words = table.concat(Invite.Keywords(text), ", ")
		s().Keywords = words ~= "" and words or Options.DEFAULT_KEYWORDS
		UI.Refresh()
	end, function() return s().Keywords end)
	f.keywords:SetPoint("RIGHT", 0, 0)
	keep(f.keywords, invites, r)
	local where = chips(g, L.OPT_LISTEN, { { L.OPT_WHISPER, key("InviteWhisper") }, { L.OPT_GUILDCHAT, key("InviteGuild") } },
		invites)
	f.whisper, f.guildChat = where[1], where[2]
	local get, set = key("InviteGuildOnly")
	f.guildOnly = switch(g, L.OPT_GUILDONLY, nil, get, set, invites)

	g = section(L.OPT_LOG_HEADER)
	local kinds = chips(g, L.OPT_AUTOLOG, { { L.OPT_LOG_RAID, logKind("LogRaid") },
		{ L.OPT_LOG_DUNGEON, logKind("LogDungeon") }, { L.OPT_LOG_OTHER, logKind("LogOther") } })
	f.logRaid, f.logDungeon, f.logOther = kinds[1], kinds[2], kinds[3]
	f.icon = switch(g, L.OPT_ICON, nil, function() return addon.Minimap and addon.Minimap.IsShown() end, function(on)
		if addon.Minimap then addon.Minimap.SetShown(on) end
	end)

	g = section(L.OPT_LOOT_HEADER, L.OPT_LOOT_WHO)
	f.officers = g
	f.autoOpen = switch(g, L.OPT_AUTOOPEN, nil, lootKey("AutoOpen"))
	f.hideGame = switch(g, L.OPT_HIDEGAMELOOT, nil, lootKey("HideGameLoot", function()
		addon.LootPanel.SettingChanged()
	end))
	r = row(g, L.OPT_SECONDS)
	f.more = Style.IconButton(r, "plus", 34, function() UI.Seconds(SEC_STEP) end, nil, true)
	f.more:SetPoint("RIGHT", 0, 0)
	f.seconds = Style.Text(r, 15, "text", "bold", 56)
	f.seconds:SetJustifyH("CENTER")
	f.seconds:SetPoint("RIGHT", f.more, "LEFT", 0, 0)
	f.less = Style.IconButton(r, "minus", 34, function() UI.Seconds(-SEC_STEP) end, nil, true)
	f.less:SetPoint("RIGHT", f.seconds, "LEFT", 0, 0)
	f:SetScript("OnShow", function() UI.Refresh() end)
end

function UI.Refresh()
	if not f or not f:IsShown() then return end
	local officer = Loot().IsOfficer()
	local y, last = 0, nil
	for _, g in ipairs(f.sections) do
		local shown = g ~= f.officers or officer
		g:SetShown(shown)
		if shown then
			g:ClearAllPoints()
			g:SetPoint("TOPLEFT", 0, -y)
			g:SetHeight(g.y + 12)
			y = y + g.y + 12
			g.rule:Show()
			last = g
		end
	end
	last.rule:Hide()
	f.scroll:SetContent(y)
	for _, e in ipairs(f.controls) do
		local usable = not e.needs or e.needs() and true or false
		if e.control.SetEnabled then e.control:SetEnabled(usable) else e.control:EnableMouse(usable) end
		e.row:SetAlpha(usable and 1 or 0.5)
		if e.control.Refresh then e.control:Refresh() end
	end
	if not f.keywords:HasFocus() then f.keywords:SetText(s().Keywords) end
	local n = Loot().Seconds()
	f.seconds:SetText(string.format(L.SECONDS, n))
	f.less:SetEnabled(n > SEC_MIN)
	f.more:SetEnabled(n < SEC_MAX)
end

function UI.Show()
	if not f then create() end
	if f:IsShown() then UI.Refresh() else f:Show() end
	f:Raise()
end

function UI.Toggle()
	if f and f:IsShown() then f:Hide() else UI.Show() end
end

function UI.Frame()
	return f
end
