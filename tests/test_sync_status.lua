-- SyncStatus.lua alone: how the addon's data stands with the site. Runs in English, then again as a Russian client.
local LOCALE = ... or 'enUS'
function GetLocale() return LOCALE end
local addon = {}
assert(loadfile('Locale.lua'))('test', addon)
assert(loadfile('SyncStatus.lua'))('test', addon)
local S, L = addon.SyncStatus, addon.L
local now = 1000000

-- No site data yet.
local st = S.Compute(nil, nil, now)
assert(not st.site and not st.known and st.pending == 0 and st.age == nil)
assert(S.Summary(L, st) == L.MM_SYNC_NONE)
assert(S.Compute({ version = 2 }, {}, now).site == false)

local saved = {
	loot = { Awards = {
		{ Uid = 'a', At = now - 7200 },
		{ Uid = 'b', At = now - 7200, Changed = now - 600 }, -- undone after the upload
		{ Uid = 'c', At = now - 300 },
		'broken',
	} },
	guild = {
		Roster = { { At = now - 5000 }, { At = now - 100 }, { At = now - 90000, Seen = now - 50 } }, -- the last from the log
		Bank = { At = now - 50, Items = {} },
		Calendar = {},
	},
}

-- An older Sidekick: the site's data, but no word on uploads.
local data = { version = 1, generated = now - 1800, guild = 'Chain Reaction' }
st = S.Compute(data, saved, now)
assert(st.site and st.guild == 'Chain Reaction' and st.age == 1800 and not st.known and st.pending == 0)
assert(st.parts.awards.count == 3 and st.parts.awards.pending == nil and S.State(L, st.parts.awards) == '')
assert(st.parts.bank.count == 1 and st.parts.calendar.count == 0)
assert(S.Summary(L, st) == string.format(L.MM_SYNC, string.format(L.AGO_MIN, 30)))

-- Sidekick reports its uploads: what was recorded after them waits.
data.uploaded = { awards = now - 3600, roster = now - 1000, bank = now - 10, calendar = 0 }
st = S.Compute(data, saved, now)
assert(st.known)
assert(st.parts.awards.uploaded == now - 3600 and st.parts.awards.pending == 2)
assert(st.parts.roster.pending == 2 and st.parts.bank.pending == 0 and st.parts.calendar.pending == 0)
assert(st.pending == 4)
assert(S.State(L, st.parts.awards) == string.format(L.UP_PENDING, 2))
assert(S.State(L, st.parts.bank) == L.UP_DONE and select(2, S.State(L, st.parts.bank)) == 'good')
assert(select(2, S.State(L, st.parts.awards)) == 'warn')
assert(S.State(L, st.parts.calendar) == '', 'nothing recorded, nothing to say')
assert(S.Summary(L, st) == string.format(L.MM_SYNC, string.format(L.AGO_MIN, 30)) ..
	string.format(L.MM_SYNC_PENDING, 4))
saved.guild.Bank.At = now
st = S.Compute(data, saved, now)
assert(S.State(L, st.parts.bank) == L.UP_SNAP_PENDING and st.pending == 5)

-- A part switched off in Sidekick is never uploaded: not counted, no state.
data.features = { loot = false, roster = true }
st = S.Compute(data, saved, now)
assert(st.parts.awards.off and not st.parts.roster.off and st.pending == 3)
assert(S.State(L, st.parts.awards) == '')

-- Everything uploaded.
data.features = nil
data.uploaded = { awards = now, roster = now, bank = now, calendar = now }
st = S.Compute(data, saved, now)
assert(st.pending == 0 and S.Summary(L, st):sub(-#L.MM_SYNC_DONE) == L.MM_SYNC_DONE)
-- Broken upload times count as never.
data.uploaded = { awards = 'x' }
st = S.Compute(data, saved, now)
assert(st.parts.awards.uploaded == 0 and st.parts.awards.pending == 3 and st.parts.roster.pending == 3)

-- Ago.
assert(S.Ago(L, 5) == L.AGO_NOW and S.Ago(L, -5) == L.AGO_NOW and S.Ago(L, nil) == L.AGO_NOW)
assert(S.Ago(L, 125) == string.format(L.AGO_MIN, 2))
assert(S.Ago(L, 7300) == string.format(L.AGO_HOUR, 2))
assert(S.Ago(L, 3 * 86400 + 5) == string.format(L.AGO_DAY, 3))

-- Now reads the game's globals.
ChainReactionLootSync, ChainReactionCompanionDB = { version = 1, generated = now - 60 }, saved
function time() return now end
st = S.Now()
assert(st.site and st.age == 60 and st.parts.awards.count == 3)

print('sync status tests passed (' .. LOCALE .. ')')
if LOCALE == 'enUS' then assert(loadfile(arg[0]))('ruRU') end
