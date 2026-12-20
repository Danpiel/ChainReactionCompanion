-- Options.lua alone: the defaults, broken values mended, the old minimap switch moved, and which instances log.
local addon = {}
assert(loadfile('Options.lua'))('test', addon)
local Options = addon.Options

-- Defaults for a new player: raids log (dungeons and the rest once switched on), guild invites are accepted, keywords
-- answer whispers.
local saved = {}
local s = Options.DB(saved)
assert(saved.settings == s and type(s.minimap) == 'table' and s.minimap.hide == nil)
for k, v in pairs(Options.DEFAULTS) do assert(s[k] == v, k) end
assert(s.AutoLog and s.LogRaid and s.LogDungeon == nil and s.LogOther == nil)
assert(s.AcceptGuild and s.InviteWhisper and not s.InviteGuild and not s.InviteGuildOnly)
-- Keyword invites go by rank until set: on for the guild master and officers.
assert(s.AutoInvite == nil and s.Version == Options.VERSION)
assert(Options.AutoInvite(s, true) and not Options.AutoInvite(s, false))
s.AutoInvite = false
assert(not Options.AutoInvite(s, true) and Options.DB(saved).AutoInvite == false, "set, it stays")
assert(s.Keywords == 'inv, инв, +' and not s.InviteMaybe)

-- What the player set stays; broken values go back to the default; the 1.2 switch moves into LibDBIcon's table.
-- Settings from before 2 had AutoInvite filled in with true for everyone: a true goes back to "by rank" once,
-- a false (only ever the player's own) stays off.
saved = { minimapHidden = true, settings = { LogDungeon = false, Keywords = 'go', AutoInvite = true, minimap = 5 } }
s = Options.DB(saved)
assert(s.LogDungeon == false and s.Keywords == 'go' and s.AutoInvite == nil and s.Version == 3)
-- Settings from before 3 had LogDungeon and LogOther filled in with true for everyone: a true goes back to "not set"
-- (off) once, a false stays; from 3 on, a true is the player's own.
local old = Options.DB({ settings = { Version = 2, LogDungeon = true, LogOther = false } })
assert(old.LogDungeon == nil and old.LogOther == false and old.Version == 3)
old.LogDungeon = true
assert(Options.DB({ settings = old }).LogDungeon == true, "switched on from 3, it stays on")
assert(Options.DB({ settings = { AutoInvite = false } }).AutoInvite == false, "switched off before 2, it stays off")
saved.settings.AutoInvite = 'yes'
assert(Options.DB(saved).AutoInvite == nil, "a broken value")
assert(s.minimap.hide == true and saved.minimapHidden == nil)
saved = { minimapHidden = false, settings = { minimap = { minimapPos = 200, hide = true } } }
s = Options.DB(saved)
assert(s.minimap.hide == false and s.minimap.minimapPos == 200)
saved = { settings = 'broken' }
assert(Options.DB(saved).AutoLog == true)

-- Get works on the live saved variables, made if missing.
ChronicleCompanionForeverDB = nil
assert(Options.Get().AutoLog == true and type(ChronicleCompanionForeverDB.settings) == 'table')
Options.Get().LogRaid = false
assert(Options.Get().LogRaid == false)

-- ShouldLog: by the kind of instance; never the open world or battlegrounds.
s = Options.DB({})
local function log(inInstance, kind) return Options.ShouldLog(s, inInstance, kind) end
assert(log(true, 'raid') and not log(true, 'party') and not log(true, 'arena') and not log(true, 'scenario'))
s.LogDungeon, s.LogOther = true, true
assert(log(true, 'party') and log(true, 'arena') and log(true, 'scenario'))
assert(not log(true, 'pvp') and not log(false, 'none') and not log(false, 'raid') and not log(true, nil))
s.LogRaid = false
assert(not log(true, 'raid') and log(true, 'party'))
s.LogDungeon, s.LogOther = false, false
assert(not log(true, 'party') and not log(true, 'arena'))
s.LogRaid = true
assert(log(true, 'raid'))
s.AutoLog = false
assert(not log(true, 'raid'))

-- LogKinds names what logs, for the minimap tooltip.
s = Options.DB({})
assert(table.concat(Options.LogKinds(s), ',') == 'raid')
s.LogOther = true
assert(table.concat(Options.LogKinds(s), ',') == 'raid,other')
s.AutoLog = false
assert(#Options.LogKinds(s) == 0)

print('options tests passed')
