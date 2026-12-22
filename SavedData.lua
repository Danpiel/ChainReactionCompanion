-- The addon's saved data and the site's data under their present names. Until 1.20.0 the saved data was the global
-- ChronicleCompanionForeverDB, and CR Sidekick before 0.39.0 writes LootSync.lua as ChronicleLootSync and reads the
-- saved data under its old name only.
--
-- This file comes first in the .toc: the game hands ADDON_LOADED to the frames in the order they asked for it, so the
-- names are right before any other file of the addon looks at them. It is a file of its own on purpose: the game reads
-- the .toc, with the names it saves, only at its start, and a new file keeps CR Sidekick from installing this version
-- under a running game, where a /reload would not save the new name.
local ADDON_NAME, addon = ...
local Saved = {}
addon.Saved = Saved
local OLD_FOLDER = "ChronicleCompanionForever"

-- Load moves both globals to the present names. Data under the old name wins: it is there only when 1.19 or older
-- saved it, or Save for an old Sidekick, which may have changed it since.
function Saved.Load()
	Saved.oldSidekick = type(ChainReactionLootSync) ~= "table" and type(ChronicleLootSync) == "table"
	if Saved.oldSidekick then ChainReactionLootSync = ChronicleLootSync end
	ChronicleLootSync = nil
	if type(ChronicleCompanionForeverDB) == "table" then ChainReactionCompanionDB = ChronicleCompanionForeverDB end
	ChronicleCompanionForeverDB = nil
	Saved.fresh = type(ChainReactionCompanionDB) ~= "table"
end

-- Adopt takes the data of the addon's old folder (before 1.9.0), loaded after this one: a first session after an update
-- by hand has nothing else.
function Saved.Adopt()
	if Saved.fresh and type(ChronicleCompanionForeverDB) == "table" then
		ChainReactionCompanionDB, Saved.fresh = ChronicleCompanionForeverDB, false
	end
end

-- Save sets what the game writes under the old name: the same data for a Sidekick that knows no other, else nothing.
-- Nothing also when the addon's old folder is loaded beside this one and brought its own old data.
function Saved.Save()
	ChronicleCompanionForeverDB = Saved.oldSidekick and ChainReactionCompanionDB or nil
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_LOGOUT")
frame:SetScript("OnEvent", function(_, event, name)
	if event == "PLAYER_LOGOUT" then
		Saved.Save()
	elseif name == ADDON_NAME then
		Saved.Load()
	elseif name == OLD_FOLDER then
		Saved.Adopt()
	end
end)
