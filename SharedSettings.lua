-- The addon's page in the settings window Danpiel's addons share (/daddons, LibDanpielUI): the same settings as the
-- Settings tab of the /cr window (OptionsUI.lua), read and stored in the same places, in three tabs. The loot part is
-- the guild master's and officers' only, as there.
local _, addon = ...
local Options, Invite, L = addon.Options, addon.InviteCore, addon.L
local UI = addon.DanpielUI
if not UI then return end -- an update with the game running: /reload does not load a file the TOC did not list

local TOP = 42 -- where a tab's rows start, under the tabs
local SUB = 24 -- how far the rows that depend on another stand to its right

local function s()
	return Options.Get()
end

local function loot()
	return addon.Loot.DB().Settings
end

local function officer()
	return addon.Loot.IsOfficer()
end

-- relay redraws the /cr window's Settings tab, should it be open beside this one.
local function relay()
	addon.OptionsUI.Refresh()
end

-- page makes a tab's frame: rows go one under another; needs (optional) says whether a row can be used now.
local function page(host)
	local p = CreateFrame("Frame", nil, host)
	p:SetPoint("TOPLEFT", 0, -TOP)
	p:SetPoint("BOTTOMRIGHT")
	p.rows, p.y = {}, 0

	function p:Place(row, height, indent, needs)
		row:SetPoint("TOPLEFT", indent or 0, -self.y)
		row:SetPoint("TOPRIGHT", 0, -self.y)
		self.y = self.y + height
		if row.SetStripe then
			self.rows[#self.rows + 1] = { row = row, needs = needs }
			row:SetStripe(#self.rows)
		end
		return row
	end

	function p:Switch(label, get, set, indent, needs, parent)
		return self:Place(UI:Switch(parent or self, label, get, function(on)
			set(on)
			self:Update()
			relay()
		end), 34, indent, needs)
	end

	-- Setting is a switch over a key of Options.Get(); after(on) runs once it is stored.
	function p:Setting(label, key, indent, needs, after)
		return self:Switch(label, function() return s()[key] end, function(on)
			s()[key] = on
			if after then after(on) end
		end, indent, needs)
	end

	function p:Note(text, parent)
		local note = UI:Label(parent or self, 12, UI.style.textDim[4])
		note:SetPoint("TOPLEFT", 14, -self.y - 12)
		note:SetPoint("TOPRIGHT", -14, -self.y - 12)
		note:SetWordWrap(true)
		note:SetText(text)
		return note
	end

	function p:Update()
		for _, r in ipairs(self.rows) do
			local usable = not r.needs or r.needs() and true or false
			r.row:SetAlpha(usable and 1 or 0.4)
			r.row:EnableMouse(usable)
			if r.row.box then r.row.box:EnableMouse(usable) end
			if r.row.Refresh then r.row:Refresh() end
		end
	end
	return p
end

local function buildLogs(host)
	local p = page(host)
	local function relog()
		if addon.ReconcileLogging then addon.ReconcileLogging() end
	end
	local function on() return s().AutoLog end
	p:Setting(L.OPT_AUTOLOG, "AutoLog", 0, nil, relog)
	p:Setting(L.OPT_LOG_RAID, "LogRaid", SUB, on, relog)
	p:Setting(L.OPT_LOG_DUNGEON, "LogDungeon", SUB, on, relog)
	p:Setting(L.OPT_LOG_OTHER, "LogOther", SUB, on, relog)
	p:Switch(L.OPT_ICON, function() return addon.Minimap and addon.Minimap.IsShown() end, function(shown)
		if addon.Minimap then addon.Minimap.SetShown(shown) end
	end)
	p:Note(L.OPT_LOG_HINT)
	return p
end

local function buildInvites(host)
	local p = page(host)
	local function on() return Options.AutoInvite(s(), officer()) end
	p:Setting(L.OPT_ACCEPT, "AcceptGuild")
	p:Switch(L.OPT_AUTOINV, on, function(v) s().AutoInvite = v end)
	p:Place(UI:Edit(p, L.OPT_KEYWORDS, function() return s().Keywords end, function(text)
		s().Keywords = table.concat(Invite.Keywords(text), ", ")
		relay()
	end, 260), 34, SUB, on)
	p:Setting(L.OPT_WHISPER, "InviteWhisper", SUB, on)
	p:Setting(L.OPT_GUILDCHAT, "InviteGuild", SUB, on)
	p:Setting(L.OPT_GUILDONLY, "InviteGuildOnly", SUB, on)
	p:Note(L.OPT_INV_HINT)
	return p
end

local function buildRaid(host)
	local p = page(host)
	-- lootSwitch is a switch over a key of the loot data's settings, on until switched off.
	local function lootSwitch(label, key, parent, after)
		return p:Switch(label, function() return loot()[key] ~= false end, function(on)
			loot()[key] = on
			if after then after() end
		end, 0, nil, parent)
	end
	lootSwitch(L.OPT_AUTOSIGNUP, "AutoSignup")
	lootSwitch(L.OPT_ROLLWINDOW, "RollWindow")
	p:Note(L.OPT_RAID_HINT)
	p.y = p.y + 84 -- the hint's lines
	local g = CreateFrame("Frame", nil, p)
	g:SetAllPoints(p)
	p.officers = g
	p:Place(UI:Section(g, L.OPT_LOOT_HEADER), 36)
	lootSwitch(L.OPT_AUTOOPEN, "AutoOpen", g)
	lootSwitch(L.OPT_HIDEGAMELOOT, "HideGameLoot", g, function()
		if addon.LootPopup then addon.LootPopup.SettingChanged() end
	end)
	p:Place(UI:Edit(g, L.OPT_SECONDS, function() return addon.Loot.Seconds() end, function(text)
		local n = tonumber(text)
		if n and n >= 5 and n <= 60 then loot().Seconds = math.floor(n) end
		relay()
	end, 60), 34)
	p:Note(L.OPT_LOOT_HINT, g)
	return p
end

local TABS = {
	{ "logs", L.OPT_LOG_HEADER, buildLogs },
	{ "invites", L.OPT_INV_HEADER, buildInvites },
	{ "raid", L.OPT_RAID_HEADER, buildRaid },
}

local show
function show(host)
	if not host.tabs then
		host.pages = {}
		host.tabs = UI:Tabs(host, TABS, function(key)
			host.selected = key
			show(host)
		end)
		host.tabs.frame:SetPoint("TOPLEFT")
		for _, tab in ipairs(TABS) do host.pages[tab[1]] = tab[3](host) end
		host.open = UI:Button(host, L.OPT_OPEN, 280, function()
			UI.frame:Hide()
			addon.LootUI.Show("options")
		end)
		host.open:SetPoint("BOTTOMLEFT")
		host.selected = "logs"
	end
	host.tabs:Select(host.selected)
	host.pages.raid.officers:SetShown(officer() and true or false)
	for key, p in pairs(host.pages) do
		p:SetShown(key == host.selected)
		p:Update()
	end
end

UI:Register("ChainReactionCompanion", L.ADDON_NAME, show)
