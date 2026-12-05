-- Options.lua alone: the defaults, broken values mended, the old minimap switch moved, and which instances log.
local addon = {}
assert(loadfile('Options.lua'))('test', addon)
local Options = addon.Options

-- Defaults for a new player: every kind of instance logs, guild invites are accepted, keywords answer whispers.
local saved = {}
local s = Options.DB(saved)
assert(saved.settings == s and type(s.minimap) == 'table' and s.minimap.hide == nil)
for k, v in pairs(Options.DEFAULTS) do assert(s[k] == v, k) end
assert(s.AutoLog and s.LogRaid and s.LogDungeon and s.LogOther)
assert(s.AcceptGuild and s.AutoInvite and s.InviteWhisper and not s.InviteGuild and not s.InviteGuildOnly)
assert(s.Keywords == 'inv, инв, +' and not s.InviteMaybe)

-- What the player set stays; broken values go back to the default; the 1.2 switch moves into LibDBIcon's table.
saved = { minimapHidden = true, settings = { LogDungeon = false, Keywords = 'go', AutoInvite = 'yes', minimap = 5 } }
s = Options.DB(saved)
assert(s.LogDungeon == false and s.Keywords == 'go' and s.AutoInvite == true)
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
assert(log(true, 'raid') and log(true, 'party') and log(true, 'arena') and log(true, 'scenario'))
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
assert(table.concat(Options.LogKinds(s), ',') == 'raid,dungeon,other')
s.LogDungeon = false
assert(table.concat(Options.LogKinds(s), ',') == 'raid,other')
s.AutoLog = false
assert(#Options.LogKinds(s) == 0)

print('options tests passed')
