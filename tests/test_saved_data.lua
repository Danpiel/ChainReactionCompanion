-- SavedData.lua: the saved data and the site's data move to their present names, and an old Sidekick still finds the
-- saved data under the old one.
local frame
function CreateFrame()
	frame = { events = {} }
	function frame:RegisterEvent(e) self.events[e] = true end
	function frame:SetScript(_, f) self.run = f end
	return frame
end

-- session is a login and a logout with the given globals; between(db) plays in the middle. It returns what the game
-- would save.
local function session(saved, old, site, oldSite, between)
	ChainReactionCompanionDB, ChronicleCompanionForeverDB = saved, old
	ChainReactionLootSync, ChronicleLootSync = site, oldSite
	assert(loadfile("SavedData.lua"))("ChainReactionCompanion", {})
	assert(frame.events.ADDON_LOADED and frame.events.PLAYER_LOGOUT)
	local before = ChainReactionCompanionDB
	frame.run(frame, "ADDON_LOADED", "SomeoneElse")
	assert(ChainReactionCompanionDB == before and ChronicleCompanionForeverDB == old, "another addon loaded")
	frame.run(frame, "ADDON_LOADED", "ChainReactionCompanion")
	assert(ChronicleCompanionForeverDB == nil and ChronicleLootSync == nil)
	if between then between(ChainReactionCompanionDB) end
	frame.run(frame, "PLAYER_LOGOUT")
	return ChainReactionCompanionDB, ChronicleCompanionForeverDB
end

local new, oldSync = { version = 1 }, { version = 1 }
local data = { loot = { Awards = { 1 } } }

-- The first login after the update, with a new Sidekick: the data moves, the old name empties.
local saved, old = session(nil, data, new, new)
assert(saved == data and old == nil and ChainReactionLootSync == new)
-- And stays.
saved, old = session(data, nil, new, new)
assert(saved == data and old == nil)
-- Without a Sidekick (LootSync.lua is the empty copy), too.
saved, old = session(nil, data)
assert(saved == data and old == nil and ChainReactionLootSync == nil)
-- A first install: nothing to move, the addon makes its table later.
saved, old = session()
assert(saved == nil and old == nil)

-- An old Sidekick: the addon reads its file, and the data is saved under both names, with all changes.
saved, old = session(nil, data, nil, oldSync, function(db) db.changed = 1 end)
assert(saved == data and old == data and old.changed == 1 and ChainReactionLootSync == oldSync)
-- It may have changed its copy while the game was closed: that one is used.
local theirs = { loot = { Awards = {} } }
saved, old = session(data, theirs, nil, oldSync)
assert(saved == theirs and old == theirs)
-- Once Sidekick is updated, the old name goes.
saved, old = session(data, theirs, new, new)
assert(saved == theirs and old == nil)

-- The addon's old folder, loaded after this one, brings its own old data: it is not saved over ours.
saved, old = session(data, nil, new, new, function() ChronicleCompanionForeverDB = { stale = true } end)
assert(saved == data and old == nil)
-- Unless there was none of ours: the first session after an update by hand from before 1.9.0.
local theirOwn = { loot = { Awards = { 7 } } }
saved, old = session(nil, nil, new, new, function()
	ChainReactionCompanionDB = {} -- another file of the addon made its empty table
	ChronicleCompanionForeverDB = theirOwn
	frame.run(frame, "ADDON_LOADED", "ChronicleCompanionForever")
end)
assert(saved == theirOwn and old == nil)

-- New files under a running game, after a /reload: SavedData.lua is not in the .toc the game read, which saves the old
-- name. Everything goes on in that table.
ChainReactionCompanionDB, ChronicleCompanionForeverDB = nil, data
ChainReactionLootSync, ChronicleLootSync = nil, oldSync
frame = nil
assert(loadfile("Options.lua"))("ChainReactionCompanion", {})
frame.run(frame, "ADDON_LOADED", "ChainReactionCompanion")
assert(ChainReactionCompanionDB == data and ChronicleCompanionForeverDB == data and ChainReactionLootSync == oldSync)
frame = nil
assert(loadfile("Options.lua"))("ChainReactionCompanion", { Saved = {} })
assert(frame == nil, "SavedData.lua does it")
print("ok")
