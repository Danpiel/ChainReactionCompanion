-- The player's settings of the addon (ChainReactionCompanionDB.settings), set in the settings window (/cr config):
-- when combat logging switches itself on, the minimap icon, and group invites. The rules here run without the game, so
-- tests load this file alone.
local ADDON_NAME, addon = ...
local Options = {}
addon.Options = Options

-- New files copied under a running game: a /reload runs them with the .toc the game read at its start, so without
-- SavedData.lua, and saves the old name only. Both names then are the same table, and the next start moves it.
if not addon.Saved and CreateFrame then
	local frame = CreateFrame("Frame")
	frame:RegisterEvent("ADDON_LOADED")
	frame:SetScript("OnEvent", function(_, _, name)
		if name ~= ADDON_NAME then return end
		if type(ChronicleCompanionForeverDB) ~= "table" then
			ChronicleCompanionForeverDB = type(ChainReactionCompanionDB) == "table" and ChainReactionCompanionDB or {}
		end
		ChainReactionCompanionDB = ChronicleCompanionForeverDB
		if type(ChainReactionLootSync) ~= "table" then ChainReactionLootSync = ChronicleLootSync end
	end)
end

Options.DEFAULT_KEYWORDS = "inv, инв, +"
-- The settings' shape (settings.Version): 2 (1.9.0) AutoInvite goes by rank until set; 3 (1.17.0) dungeons and other
-- instances are not logged until set.
Options.VERSION = 3

Options.DEFAULTS = {
	AutoLog = true, -- switch combat logging on in instances of the kinds below
	LogRaid = true,
	-- LogDungeon and LogOther (arenas, scenarios and other instanced content; never battlegrounds) have no default
	-- here: nil is off until the player switches them on (Options.ShouldLog), so raids alone are logged by default.
	AcceptGuild = true, -- accept group invites from guild members
	-- AutoInvite (invite who sends one of the keywords) has no default here: nil goes by rank (Options.AutoInvite).
	InviteWhisper = true,
	InviteGuild = false, -- in guild chat every addon user would invite: off unless wanted
	InviteGuildOnly = false, -- only guild members
	Keywords = Options.DEFAULT_KEYWORDS,
	InviteMaybe = false, -- inviting the sign-ups takes in "maybe" too
	GatherMinutes = 15, -- how long a raid gathering (InviteGame.lua) invites from guild chat
}

-- DB is the settings table in saved (ChainReactionCompanionDB), with every missing or broken value at its
-- default. minimap is LibDBIcon's own table; the old icon switch (minimapHidden, 1.2) moves into it. windows holds
-- where the player left each window (Style.Position: main is the /cr window, panel the loot panel, prompt the combat
-- log prompt).
function Options.DB(saved)
	if type(saved.settings) ~= "table" then saved.settings = {} end
	local s = saved.settings
	for k, v in pairs(Options.DEFAULTS) do
		if type(s[k]) ~= type(v) then s[k] = v end
	end
	-- Before 2 the defaults filled AutoInvite with true for everyone: once, a true goes back to "by rank". A false
	-- was always the player's own, so it stays.
	if (tonumber(s.Version) or 1) < 2 and s.AutoInvite == true or type(s.AutoInvite) ~= "boolean" then s.AutoInvite = nil end
	-- Before 3 the defaults filled LogDungeon and LogOther with true for everyone: once, a true goes back to "not
	-- set" (off). A false was the player's own, so it stays.
	for _, k in ipairs({ "LogDungeon", "LogOther" }) do
		if (tonumber(s.Version) or 1) < 3 and s[k] == true or type(s[k]) ~= "boolean" then s[k] = nil end
	end
	s.Version = Options.VERSION
	if type(s.minimap) ~= "table" then s.minimap = {} end
	if type(s.windows) ~= "table" then s.windows = {} end
	if saved.minimapHidden ~= nil then
		s.minimap.hide = saved.minimapHidden == true
		saved.minimapHidden = nil
	end
	return s
end

-- AutoInvite says whether a keyword invites: as set, else on for the guild master and officers (officer) only.
function Options.AutoInvite(s, officer)
	if s.AutoInvite ~= nil then return s.AutoInvite end
	return officer == true
end

-- Get is the live settings. Only after ADDON_LOADED: before it the saved table is not there yet.
function Options.Get()
	if type(ChainReactionCompanionDB) ~= "table" then ChainReactionCompanionDB = {} end
	return Options.DB(ChainReactionCompanionDB)
end

-- ShouldLog says whether combat logging belongs on in an instance of instanceType (IsInInstance's second value):
-- raids, dungeons ("party") and the rest as set (dungeons and the rest only once switched on), battlegrounds ("pvp")
-- and the open world never.
function Options.ShouldLog(s, inInstance, instanceType)
	if not s.AutoLog or not inInstance then return false end
	if instanceType == "raid" then return s.LogRaid == true end
	if instanceType == "party" then return s.LogDungeon == true end
	if instanceType == "pvp" or instanceType == "none" or instanceType == nil then return false end
	return s.LogOther == true
end

-- LogKinds lists the kinds of instance logged, for the minimap tooltip: keys of names.
function Options.LogKinds(s)
	local out = {}
	if not s.AutoLog then return out end
	if s.LogRaid then out[#out + 1] = "raid" end
	if s.LogDungeon then out[#out + 1] = "dungeon" end
	if s.LogOther then out[#out + 1] = "other" end
	return out
end
