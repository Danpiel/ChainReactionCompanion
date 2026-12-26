-- A mock of the client for the tests that run the whole addon: the game's globals one by one, so a call to a missing one
-- still fails, on the widgets of widgets.lua. client(locale) installs it afresh and returns its handles; what a test
-- changes (the clock, where the player is, the group, the guild's roster) are its fields. Load() runs the addon's files
-- in the TOC's order, all but LootSync.lua: on the author's computer that is CR Sidekick's real data.
local HERE = (debug.getinfo(1, "S").source:match("^@(.*[/\\])") or "tests/")

return function(LOCALE)
	local W = assert(loadfile(HERE .. "widgets.lua"))()
	local G = { W = W, clock = 1000000, printed = {}, sent = {}, invited = {}, converted = 0, accepted = 0, cvars = {},
		logging = false, refuse = false, where = { false, "none" }, linked = {}, categories = {} }
	W.advances = assert(loadfile(HERE .. "advances.lua"))()
	W.Install()

	function GetLocale() return LOCALE end
	function time(t)
		if not t then return G.clock end
		-- The tests' days are UTC, as date() below.
		local y, m = t.year, t.month
		local a = math.floor((14 - m) / 12)
		y, m = y + 4800 - a, m + 12 * a - 3
		local jdn = t.day + math.floor((153 * m + 2) / 5) + 365 * y + math.floor(y / 4) - math.floor(y / 100)
			+ math.floor(y / 400) - 32045
		return (jdn - 2440588) * 86400 + (t.hour or 12) * 3600 + (t.min or 0) * 60 + (t.sec or 0)
	end
	function date(fmt, t) return os.date("!" .. (fmt or "%c"), t or G.clock) end
	function GetTime() return G.clock end
	-- The client's string and table shorthands, for the libraries.
	strmatch, strfind, strsub, strlower, strupper, strlen, format, gsub =
		string.match, string.find, string.sub, string.lower, string.upper, string.len, string.format, string.gsub
	tinsert, tremove = table.insert, table.remove
	function wipe(t) for k in pairs(t) do t[k] = nil end return t end
	function geterrorhandler() return function(e) error(e, 0) end end
	function securecallfunction(fn, ...) return fn(...) end
	function securecall(fn, ...) return fn(...) end

	local timers = {}
	local function timer(fn)
		local t = { fn = fn }
		function t:Cancel() self.cancelled = true end
		timers[#timers + 1] = t
		return t
	end
	C_Timer = { After = function(_, fn) timer(fn) end, NewTicker = function(_, fn) return timer(fn) end,
		NewTimer = function(_, fn) return timer(fn) end }
	-- Timers runs what waits, once (a ticker too), as if its time had come.
	function G.Timers()
		local due = timers
		timers = {}
		for _, t in ipairs(due) do
			if not t.cancelled then t.fn() end
		end
	end

	DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) G.printed[#G.printed + 1] = m end }
	SendChatMessage = function(msg, channel) G.sent[#G.sent + 1] = { msg = msg, channel = channel } end
	SlashCmdList = {}
	LibStub, LibDanpielUI_1, LibForeverUI_1 = nil, nil, nil -- of the run before
	ChainReactionCompanionDB, ChronicleCompanionForeverDB, ChainReactionLootSync, ChronicleLootSync = nil, nil, nil, nil
	ChainReactionCompanionGameData, ChainReactionCompanionMapShots, LibDanpielUIDB = nil, nil, nil
	RANDOM_ROLL_RESULT = "%s rolls %d (%d-%d)"
	RandomRoll, LootFrame, C_AddOns, GetCursorPosition = nil, nil, nil, nil
	function MasterLooterFrame_Show() end -- the game's own list of the group for an item
	G.given = {}
	function GetMasterLootCandidate() end
	function GiveMasterLoot(slot, i) G.given[#G.given + 1] = { slot = slot, cand = i } end

	-- refuse: the game ignores the switch, as it did once in Upper Blackrock Spire.
	function LoggingCombat(...)
		if select("#", ...) > 0 and not G.refuse then G.logging = (...) == true end
		return G.logging
	end
	function hooksecurefunc(name, hook)
		local original = _G[name]
		_G[name] = function(...)
			local result = original(...)
			hook(...)
			return result
		end
	end
	function GetCVar(k) return G.cvars[k] end
	function SetCVar(k, v) G.cvars[k] = tostring(v) end
	function InCombatLockdown() return G.combat == true end
	function IsInInstance() return G.where[1], G.where[2] end
	function GetInstanceInfo() return "Molten Core", G.where[2], 9, "", 40, 0, false, 409 end
	function issecretvalue() return false end
	-- A WoW Forever client, so the game data (GameDataGame.lua) records through the whole run.
	function GetBuildInfo() return "1.60.1", "71542", "Dec 1 2026", 16001 end
	function GetRealmName() return "Thunderstrike" end

	-- The group: G.group = { inGroup, raid, members }, the player its leader.
	G.group = { inGroup = false, raid = false, members = { "Данпиэль" } }
	function IsInGroup() return G.group.inGroup end
	function IsInRaid() return G.group.raid end
	function GetNumGroupMembers() return G.group.inGroup and #G.group.members or 0 end
	function UnitIsGroupLeader() return true end
	function UnitIsGroupAssistant() return false end
	function UnitName(unit)
		if unit == "player" then return "Данпиэль" end
		if unit == "target" then return G.target end
		local i = tonumber((unit or ""):match("%d+$"))
		return i and G.group.members[i]
	end
	function UnitIsPlayer(unit) return unit == "target" and G.target ~= nil end
	function UnitGUID() return "Player-1-ABC" end
	function UnitClass() return "Class", G.class or "MAGE", 8 end
	function UnitLevel() return G.level or 60 end
	function UnitExists(unit) return UnitName(unit) ~= nil end
	function UnitIsConnected() return true end
	function GetRaidRosterInfo(i) return G.group.members[i] end
	C_PartyInfo = {
		InviteUnit = function(name) G.invited[#G.invited + 1] = name end,
		ConvertToRaid = function() G.converted, G.group.raid = G.converted + 1, true end,
		GetLootMethod = function() return 2, 0, 1 end,
	}
	-- Addon messages: nobody is there to read them. With G.echo set to a name, the group's come back as that player's.
	C_ChatInfo = {
		RegisterAddonMessagePrefix = function() return true end,
		SendAddonMessage = function(prefix, text, channel)
			if G.echo and (channel == "RAID" or channel == "PARTY") then W.Fire("CHAT_MSG_ADDON", prefix, text, channel, G.echo) end
			return true
		end,
	}
	function AcceptGroup() G.accepted = G.accepted + 1 end
	function StaticPopup_Hide() end

	-- The guild: G.roster = { { name, online, class, rank (2) } }, G.rank the player's rank (0 the guild master, 1 an officer).
	G.rank = 1
	G.roster = { { "Данпиэль-Forever", true }, { "Тошка-Forever", true }, { "Вася-Forever", false }, { "Коля-Forever", true } }
	function IsInGuild() return true end
	function GetGuildInfo() return "Chain Reaction", G.rank == 0 and "Guild Master" or G.rank == 1 and "Officer" or "Member", G.rank end
	function GetNumGuildMembers() return #G.roster, #G.roster end
	function GetGuildRosterInfo(i)
		local r = G.roster[i]
		if not r then return end
		return r[1], "Member", r[4] or 2, 60, "Class", "", "", "", r[2], 0, r[3] or "MAGE", 0, 0, false, false, 0, "Player-1-" .. i
	end
	C_GuildInfo = { GuildRoster = function() end, MemberExistsByName = function(name)
		for _, r in ipairs(G.roster) do if r[1]:match("^[^-]+") == name:match("^[^-]+") then return true end end
		return false
	end }
	function IsGuildMember(guid) return type(guid) == "string" and guid:find("^Player%-1%-") ~= nil end
	function CanEditGuildEvent() return true end
	function GetGuildBankMoney() return 0 end
	function GetNumGuildBankTabs() return 0 end
	C_Calendar = setmetatable({}, { __index = function() return function() end end })
	function GetServerTime() return G.clock end
	C_DateAndTime = { GetCurrentCalendarTime = function()
		local d = os.date("!*t", G.clock)
		return { year = d.year, month = d.month, monthDay = d.day, hour = d.hour, minute = d.min, weekday = d.wday }
	end }

	-- Items and loot.
	function GetNumLootItems() return 0 end
	function GetLootSlotLink() end
	function GetLootSlotInfo() end
	function IsShiftKeyDown() return false end
	function IsModifiedClick() return false end
	-- The game's link into the chat: a shift-click on an item calls it (the craft window's search hooks it).
	function ChatEdit_InsertLink(link) G.linked[#G.linked + 1] = link return false end
	function GetItemInfo() end
	function GetItemIcon() end
	C_Item = { GetItemIconByID = function() end, GetItemInfo = function() end, GetItemNameByID = function() end }

	-- The game's options: the addon has no page there, its settings are its own window and /daddons.
	Settings = {
		RegisterCanvasLayoutCategory = function(frame, name) return { frame = frame, name = name } end,
		RegisterAddOnCategory = function(c) G.categories[#G.categories + 1] = c end,
	}

	function G.Load()
		local addon = {}
		local fh = assert(io.open("ChainReactionCompanion.toc", "rb"))
		for line in fh:lines() do
			line = line:gsub("\r$", "")
			if line ~= "" and not line:find("^#") and line ~= "LootSync.lua" then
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
		fh:close()
		assert(addon.Locale == LOCALE)
		return addon
	end

	-- Login is the client starting with the addon loaded.
	function G.Login()
		W.Fire("ADDON_LOADED", "ChainReactionCompanion")
		W.Fire("PLAYER_LOGIN")
		W.Fire("PLAYER_ENTERING_WORLD", true, false)
		G.Timers()
		W.Fire("GUILD_ROSTER_UPDATE")
	end
	return G
end
