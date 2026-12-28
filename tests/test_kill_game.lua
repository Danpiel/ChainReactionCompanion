-- KillGame.lua against a mocked client: an officer's addon records a boss killed in a guild raid once, asks for the
-- saved instances and takes the lockout from their answer; a wipe, a lower rank, a dungeon or an instance without a
-- site raid record nothing, and a client without the saved-instance calls does no harm.
function GetLocale() return 'enUS' end
local clock = 1000000
local DAY = 86400
local frames, timers, printed = {}, {}, {}
local asked = 0

function time() return clock end
function date(fmt, t) return os.date('!' .. fmt, t) end
function CreateFrame()
	local f = { events = {}, scripts = {} }
	function f:RegisterEvent(e) self.events[e] = true end
	function f:SetScript(k, v) self.scripts[k] = v end
	frames[#frames + 1] = f
	return f
end
C_Timer = { After = function(sec, fn) timers[#timers + 1] = { sec = sec, fn = fn } end }
local function runTimers()
	local due = timers
	timers = {}
	for _, t in ipairs(due) do t.fn() end
end
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) printed[#printed + 1] = m end }
SlashCmdList = {}
function UnitName(unit) if unit == 'player' then return 'Данпиэль' end end
-- The raid: the player, one near, one far off but in the instance, one in a city, one offline; no surname for the third.
local group = {}
local RAID = {
	{ 'Данпиэль', 'Вечнорастущий', 'DRUID', 'Molten Core', true, true },
	{ 'Тошка', 'Быстрая', 'MAGE', 'Molten Core', true, true },
	{ 'Далёкий', nil, 'PRIEST', 'Molten Core', true, false },
	{ 'Городской', 'Житель', 'ROGUE', 'Orgrimmar', true, false },
	{ 'Спящий', 'Дом', 'WARRIOR', 'Molten Core', false, false },
}
local function member(unit)
	if unit == 'player' then return RAID[1] end
	return group[tonumber(unit:match('^raid(%d+)$'))]
end
function IsInRaid() return #group > 0 end
function GetNumGroupMembers() return #group end
function GetRaidRosterInfo(i) local m = group[i]; if m then return m[1], 0, 1, 60, m[3], m[3], m[4], m[5], false end end
function UnitFullName(u) local m = member(u); if m then return m[1], m[2] end end
function UnitClass(u) local m = member(u); if m then return m[3], m[3] end end
function UnitIsConnected(u) local m = member(u); return m and m[5] or false end
function UnitIsVisible(u) local m = member(u); return m and m[6] or false end
function UnitIsUnit(a, b) return member(a) ~= nil and member(a) == member(b) end
function UnitGUID() return 'Player-1-ABC' end
local guildRank = 1 -- an officer; 0 is the guild master, nil outside a guild
function GetGuildInfo(unit) if unit == 'player' and guildRank then return 'Chain Reaction', 'Officer', guildRank end end
local where = { true, 'raid' }
function IsInInstance() return where[1], where[2] end
local instance = { 'Molten Core', 409 }
function GetInstanceInfo() return instance[1], where[2], 9, '', 40, 0, false, instance[2] end
function RequestRaidInfo() asked = asked + 1 end

-- The saved instances the server tells: Molten Core (10 bosses, resets in five days) and a dungeon.
local MC_BOSSES = { 'Lucifron', 'Magmadar', 'Gehennas', 'Garr', 'Baron Geddon', 'Shazzrah', 'Sulfuron Harbinger',
	'Golemagg the Incinerator', 'Majordomo Executus', 'Ragnaros' }
local saved = {
	{ name = 'Scholomance', reset = DAY, raid = false, bosses = { 'Darkmaster Gandling' }, id = 289 },
	{ name = 'Molten Core', reset = 5 * DAY, raid = true, bosses = MC_BOSSES, id = 409 },
}
local withMapID = true
function GetNumSavedInstances() return #saved end
function GetSavedInstanceInfo(i)
	local s = saved[i]
	if not s then return end
	local id = withMapID and s.id or nil
	return s.name, 1234 + i, s.reset, 9, true, false, s.high or 0, s.raid, 40, 'Normal', #s.bosses, 0, false, id
end
function GetSavedInstanceEncounterInfo(i, j)
	local name = saved[i] and saved[i].bosses[j]
	if name then return name, 0, saved[i].dead and saved[i].dead[j] or false end
end

ChainReactionLootSync = { version = 1, generated = clock - 60, raids = {
	{ id = 42, title = 'MC', zone = 2717, instance = 409, starts = clock - 1800, status = 'locked', sr = 1,
		reserves = {}, hard = {}, items = {}, awards = {} },
	{ id = 41, title = 'MC last week', zone = 2717, instance = 409, starts = clock - 7 * DAY, status = 'done', sr = 1,
		reserves = {}, hard = {}, items = {}, awards = {} },
	{ id = 43, title = 'MC, the second group', zone = 2717, instance = 409, starts = clock + 3 * 3600, status = 'open',
		sr = 1, reserves = {}, hard = {}, items = {}, awards = {} },
} }

local addon = { Style = { MEDIA = '' } }
for _, file in ipairs({ 'Locale.lua', 'Art.lua', 'LootCore.lua', 'LootGame.lua', 'KillCore.lua', 'KillGame.lua' }) do
	assert(loadfile(file))('ChainReactionCompanion', addon)
end
local Kill = addon.Kill
local events = frames[#frames]
local function fire(event, ...) events.scripts.OnEvent(events, event, ...) end
assert(events.events.ENCOUNTER_END and events.events.UPDATE_INSTANCE_INFO and events.events.PLAYER_LOGIN)
ChainReactionCompanionDB = {}
frames[1].scripts.OnEvent(frames[1], 'ADDON_LOADED', 'ChainReactionCompanion') -- LootGame's
local function kills() return ChainReactionCompanionDB.loot.Kills or {} end

-- A login without kills waiting asks nothing.
fire('PLAYER_LOGIN')
assert(asked == 0)

-- A wipe (success 0) records nothing.
fire('ENCOUNTER_END', 664, 'Magmadar', 9, 40, 0)
assert(#kills() == 0 and asked == 0)

-- The kill in the guild raid: one record for the site's raid 42, then the saved instances are asked for, now and
-- again a little later while the record waits for its lockout.
group = RAID
fire('ENCOUNTER_END', 664, 'Magmadar', 9, 40, 1)
group = {}
local rec = kills()[1]
assert(rec.Group == 'Далёкий:PRIEST;Данпиэль Вечнорастущий:DRUID;Тошка Быстрая:MAGE', rec.Group)
assert(#kills() == 1 and asked == 1)
assert(rec.Uid == 'k:42:664' and rec.Raid == 42 and rec.Instance == 409 and rec.Zone == 'Molten Core' and
	rec.Encounter == 664 and rec.Name == 'Magmadar' and rec.At == clock and rec.By == 'Данпиэль')
assert(rec.Index == nil and rec.Count == nil and rec.Resets == nil)
assert(#timers == 1)
runTimers()
assert(asked == 2, 'asked again: the record still waits')

-- The answer gives the lockout: by the map id, the boss's place among its bosses and when it resets.
clock = clock + 2
fire('UPDATE_INSTANCE_INFO')
assert(rec.Index == 2 and rec.Count == 10 and rec.Resets == clock + 5 * DAY and rec.Lockout == '1236')
local resets = rec.Resets

-- The same kill again (the event twice) is the same record, untouched; the timer then asks nothing.
clock = clock + 10
fire('ENCOUNTER_END', 664, 'Magmadar', 9, 40, 1)
assert(#kills() == 1 and kills()[1] == rec and rec.At == clock - 12 and rec.Resets == resets)
runTimers()
assert(asked == 3, 'asked at the kill, not again: nothing waits')

-- Resets is set once: a later answer, its seconds a little off, does not move it.
saved[2].reset = 5 * DAY - 7
clock = clock + 60
fire('UPDATE_INSTANCE_INFO')
assert(rec.Resets == resets and rec.Index == 2)

-- A client without the lockout's map id (GetSavedInstanceInfo's 14th value): the instance by its name. A number of two
-- halves is both of them.
withMapID = false
saved[2].high = 4294967295
fire('ENCOUNTER_END', 672, 'Ragnaros', 9, 40, 1)
local rag = kills()[2]
assert(#kills() == 2 and rag.Uid == 'k:42:672' and rag.Index == nil)
assert(rag.Group == 'Данпиэль Вечнорастущий:DRUID', 'without a raid group: the player')
fire('UPDATE_INSTANCE_INFO')
assert(rag.Index == 10 and rag.Count == 10 and rag.Resets == clock + saved[2].reset and rag.Lockout == '4294967295:1236')
saved[2].high = nil
withMapID = true

-- Not recorded: a member's addon, one outside a guild, a dungeon, the open world, an instance without a site raid.
local count = #kills()
guildRank = 2
fire('ENCOUNTER_END', 665, 'Gehennas', 9, 40, 1)
guildRank = nil
fire('ENCOUNTER_END', 665, 'Gehennas', 9, 40, 1)
guildRank = 1
where = { true, 'party' }
fire('ENCOUNTER_END', 665, 'Gehennas', 9, 40, 1)
where = { false, 'none' }
fire('ENCOUNTER_END', 665, 'Gehennas', 9, 40, 1)
where = { true, 'raid' }
instance = { "Onyxia's Lair", 249 }
fire('ENCOUNTER_END', 1084, 'Onyxia', 9, 40, 1)
instance = { 'Molten Core', 409 }
-- Nor a kill the event does not name.
fire('ENCOUNTER_END', nil, 'Gehennas', 9, 40, 1)
fire('ENCOUNTER_END', 665, nil, 9, 40, 1)
assert(#kills() == count)

-- The raid picked by hand in the loot panel is the one while it is this instance's within a day (LootCore.GuildRaid);
-- last week's is not, and the nearest in time is taken instead.
ChainReactionCompanionDB.loot.ActiveRaid = 43
fire('ENCOUNTER_END', 665, 'Gehennas', 9, 40, 1)
assert(#kills() == count + 1 and kills()[#kills()].Uid == 'k:43:665')
ChainReactionCompanionDB.loot.ActiveRaid = 41
fire('ENCOUNTER_END', 665, 'Gehennas', 9, 40, 1)
assert(#kills() == count + 2 and kills()[#kills()].Uid == 'k:42:665')
ChainReactionCompanionDB.loot.ActiveRaid = nil

-- A client without the saved-instance calls, or with ones that fail: the kill is recorded, its lockout stays unknown.
local calls = { RequestRaidInfo, GetNumSavedInstances, GetSavedInstanceInfo, GetSavedInstanceEncounterInfo }
RequestRaidInfo, GetNumSavedInstances, GetSavedInstanceInfo, GetSavedInstanceEncounterInfo = nil, nil, nil, nil
C_Timer = nil
local unitCalls = { UnitFullName, UnitClass, GetNumGroupMembers, IsInRaid }
UnitFullName, UnitClass, GetNumGroupMembers, IsInRaid = nil, nil, nil, nil
fire('ENCOUNTER_END', 666, 'Garr', 9, 40, 1)
local garr = kills()[#kills()]
assert(garr.Group == 'Данпиэль:', 'the name alone')
UnitFullName, UnitClass, GetNumGroupMembers, IsInRaid = unpack(unitCalls)
assert(garr.Uid == 'k:42:666')
fire('UPDATE_INSTANCE_INFO')
fire('PLAYER_LOGIN')
assert(garr.Index == nil and garr.Resets == nil)
function GetNumSavedInstances() return 2 end
function GetSavedInstanceInfo() error('not on this client') end
fire('UPDATE_INSTANCE_INFO')
assert(garr.Index == nil and garr.Resets == nil)
-- The instance without its boss list: the reset only, and the record keeps waiting.
GetSavedInstanceInfo = calls[3]
fire('UPDATE_INSTANCE_INFO')
assert(garr.Index == nil and garr.Count == nil and garr.Resets == clock + saved[2].reset)
RequestRaidInfo, GetSavedInstanceEncounterInfo = calls[1], calls[4]

-- After a /reload, a kill still waiting is asked about once; the answer fills its place, its reset stays as set.
local before, garrResets = asked, garr.Resets
clock = clock + 30
fire('PLAYER_LOGIN')
assert(asked == before + 1)
fire('UPDATE_INSTANCE_INFO')
assert(garr.Index == 4 and garr.Count == 10 and garr.Resets == garrResets)
fire('PLAYER_LOGIN')
assert(asked == before + 1, 'nothing waits')

-- Kills older than 14 days go when the lockouts are read.
clock = clock + 13 * DAY
fire('UPDATE_INSTANCE_INFO')
assert(#kills() == 5)
clock = clock + 2 * DAY
fire('UPDATE_INSTANCE_INFO')
assert(#kills() == 0)
-- Each kill recorded has its line in the chat, and nothing else does.
assert(#printed == 5 and printed[1] == addon.L.LOOT_PREFIX .. string.format(addon.L.KILL_RECORDED, 'Magmadar', 'MC'),
	#printed .. ' ' .. tostring(printed[1]))

-- Dead: what this character killed already in the lockout a raid falls in, by the client's own saved instances.
GetNumSavedInstances = calls[2]
local function loot(...)
	local out = {}
	for i, name in ipairs({ ... }) do out[i] = { boss = name, items = {} } end
	return out
end
local raid = { id = 44, instance = 409, zoneName = 'Molten Core', starts = clock + 2 * DAY,
	loot = loot('Lucifron', 'Magmadar', 'Gehennas', 'From several bosses') }
saved[2].reset, saved[2].dead = 5 * DAY, { true, false, true }
local dead, n, till = Kill.Dead(raid)
assert(dead[1] and not dead[2] and dead[3] and not dead[4] and n == 2 and till == clock + 5 * DAY)
raid.starts = clock + 6 * DAY
assert(Kill.Dead(raid) == nil, 'the lockout has reset by then')
raid.starts = clock - 4 * DAY
assert(Kill.Dead(raid) == nil, 'the raid was in the lockout before')
raid.starts, raid.instance = clock + DAY, nil
assert(Kill.Dead(raid)[1], "a member's addon is told the instance's name only")
withMapID = false
assert(Kill.Dead(raid)[1], 'and a client may not tell the map id')
withMapID, raid.zoneName = true, 'Onyxia\'s Lair'
assert(Kill.Dead(raid) == nil, 'another instance')
-- The site's name of a boss and the game's differ: they are one by the faces' list.
saved[3] = { name = 'Вершина Хиджала', reset = 5 * DAY, raid = true, id = 2981, dead = { true },
	bosses = { 'Бандалар Страж Пика' } }
raid = { id = 45, zoneName = 'Hyjal Summit', starts = clock + DAY, loot = loot('Старый мглистый скрытень', 'Бандалар') }
dead, n = Kill.Dead(raid)
assert(n == 1 and dead[2])
saved[3] = nil
-- A client that does not say who is dead: this character's own records do, another's do not.
raid = { id = 46, instance = 409, starts = clock + DAY, loot = loot('Lucifron', 'Magmadar') }
saved[2].dead = nil
assert(Kill.Dead(raid) == nil)
ChainReactionCompanionDB.loot.Kills = {
	{ Uid = 'k:42:664', Raid = 42, Instance = 409, Encounter = 664, Name = 'Magmadar', At = clock, By = 'Данпиэль', Resets = clock + 5 * DAY },
	{ Uid = 'k:42:663', Raid = 42, Instance = 409, Encounter = 663, Name = 'Lucifron', At = clock, By = 'Тошка', Resets = clock + 5 * DAY },
}
dead, n = Kill.Dead(raid)
assert(n == 1 and dead[2] and not dead[1])
GetNumSavedInstances = nil
assert(Kill.Dead(raid)[2], 'and without the saved instances at all')

print('kill game tests passed')
