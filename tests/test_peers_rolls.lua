-- SignupGame.lua and RollGame.lua between several clients (the harness of test_signup_game.lua, with a raid group):
-- officers' addons give each other the site's raids whole when one has newer ones, so an officer without Sidekick has
-- the reserves and only the changed part goes again; with no officer online a member's addon passes on the raids an
-- officer sent it, named as such, and an officer's come first again; the master looter's addon tells the raid what
-- dropped and opens the rolls, the members' addons roll with the game's /roll at a button and whisper the choice, and
-- the master looter sees who passed. Forged messages are turned away. Runs in English, then again as a Russian client.
local LOCALE = ... or 'enUS'
local FILES = { 'Locale.lua', 'LootCore.lua', 'CommCore.lua', 'SignupCore.lua', 'LootGame.lua', 'SignupGame.lua', 'RollGame.lua' }
local PREFIX = 'CRCompanion'
local NOT_FOUND = "No player named '%s' is currently playing."
local clock = 1764870000

local function copy(t)
	if type(t) ~= 'table' then return t end
	local out = {}
	for k, v in pairs(t) do out[k] = copy(v) end
	return out
end

-- The clock and the timers of every client --------------------------------------------------------------------------

local timers = {}
local function schedule(client, delay, fn, every)
	local t = { client = client, at = clock + delay, fn = fn, every = every }
	timers[#timers + 1] = t
	return t
end
-- advance moves the clock on by dt seconds, running every timer due on the way at its time.
local function advance(dt)
	local stop = clock + dt
	while true do
		local best, idx
		for i, t in ipairs(timers) do
			if t.at <= stop and (not best or t.at < best.at) then best, idx = t, i end
		end
		if not best then break end
		if best.at > clock then clock = best.at end
		local dead = best.cancelled or best.client and best.client.gone
		if best.every and not dead then best.at = best.at + best.every else table.remove(timers, idx) end
		if not dead then best.fn() end
	end
	clock = stop
end

-- The guild and the server ---------------------------------------------------------------------------------------------

local roster = {
	{ name = 'Данпиэль', rank = 1, level = 60, class = 'MAGE' },
	{ name = 'Тошка', rank = 4, level = 60, class = 'PRIEST' },
	{ name = 'Вася', rank = 4, level = 55, class = 'WARRIOR' },
	{ name = 'Коля', rank = 3, level = 60, class = 'DRUID' },
	{ name = 'Лиана', rank = 1, level = 60, class = 'PALADIN' },
	{ name = 'Гром', rank = 1, level = 60, class = 'WARRIOR' },
	{ name = 'Мия', rank = 4, level = 60, class = 'MAGE' },
	{ name = 'Рома', rank = 4, level = 60, class = 'ROGUE' },
}
local group = {} -- first name → true: the raid group
local function groupList()
	local out = {}
	for n in pairs(group) do out[#out + 1] = n end
	table.sort(out)
	return out
end
local chat = {} -- the raid chat: { from, msg, channel }
local rollQueue = {} -- first name → the numbers their next /roll gives
local ITEMS = { [18814] = 'Choker of the Fire Lord', [17076] = "Bonereaver's Edge", [18815] = 'Essence of the Pure Flame',
	[17078] = 'Sapphiron Drape' }
local online = {} -- first name → client
local wire = {} -- every frame the server carried: { from, text, channel, target, at }
local throttle = {} -- client → how many of its next frames the client refuses as throttled

local function first(name) return name and name:match('^[^%-]+') end

local function deliver(to, fn)
	schedule(to, 0.05, fn)
end

local function serverSend(from, prefix, text, channel, target)
	assert(from.prefixes[prefix], 'the prefix is registered before sending')
	assert(#prefix <= 16 and #text <= 255, 'a frame the game takes: ' .. #text)
	assert(not text:find('[%z\r\n|]'), 'nothing the chat could take apart')
	if (throttle[from] or 0) > 0 then
		throttle[from] = throttle[from] - 1
		return 3 -- Enum.SendAddonMessageResult.AddonMessageThrottle
	end
	wire[#wire + 1] = { from = from.name, text = text, channel = channel, target = target, at = clock }
	local function to(c)
		if c.prefixes[prefix] then
			deliver(c, function() c.fire('CHAT_MSG_ADDON', prefix, text, channel, from.sender) end)
		end
	end
	if channel == 'GUILD' then
		for _, c in pairs(online) do
			if c.guild then to(c) end -- the sender too, as the game does
		end
	elseif channel == 'RAID' or channel == 'PARTY' then
		if group[from.name] then
			for _, n in ipairs(groupList()) do
				if online[n] then to(online[n]) end
			end
		end
	elseif channel == 'WHISPER' then
		local c = online[first(target)]
		if c then
			to(c)
		else
			deliver(from, function() from.fire('CHAT_MSG_SYSTEM', string.format(NOT_FOUND, target)) end)
		end
	end
	return 0
end

-- The clients ------------------------------------------------------------------------------------------------------------

local function newClient(name, opts)
	local c = { name = name, sender = name .. '-Forever', frames = {}, printed = {}, filters = {}, prefixes = {},
		guild = opts.rank ~= nil }
	local env = setmetatable({}, { __index = _G })
	env._G = env
	c.env = env
	env.GetLocale = function() return LOCALE end
	env.time = function() return math.floor(clock) end
	env.GetTime = function() return clock end
	env.date = function(fmt, t) return os.date('!' .. (fmt or '%c'), t or math.floor(clock)) end
	env.C_Timer = {
		After = function(sec, fn) schedule(c, sec, fn) end,
		NewTicker = function(sec, fn)
			local t = schedule(c, sec, fn, sec)
			return { Cancel = function() t.cancelled = true end }
		end,
	}
	env.CreateFrame = function()
		local f = { events = {}, scripts = {} }
		function f:RegisterEvent(e) self.events[e] = true end
		function f:SetScript(k, fn) self.scripts[k] = fn end
		c.frames[#c.frames + 1] = f
		return f
	end
	env.DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) c.printed[#c.printed + 1] = m end }
	env.SlashCmdList = {}
	env.UnitName = function(unit)
		if unit == 'player' then return name end
		local i = type(unit) == 'string' and tonumber(unit:match('^raid(%d+)$'))
		if i and group[name] then return groupList()[i] end
	end
	env.IsInRaid = function() return group[name] ~= nil end
	env.IsInGroup = function() return group[name] ~= nil end
	env.UnitIsGroupLeader = function() return false end
	env.UnitIsGroupAssistant = function() return false end
	env.RANDOM_ROLL_RESULT = '%s rolls %d (%d-%d)'
	env.SendChatMessage = function(msg, channel) chat[#chat + 1] = { from = name, msg = msg, channel = channel } end
	env.GetItemInfo = function(id)
		local n = ITEMS[id]
		if n then return n, '|cffa335ee|Hitem:' .. id .. '::::::::60:::::|h[' .. n .. ']|h|r' end
	end
	-- The server rolls and tells the group (the player too), as the game's /roll does.
	env.RandomRoll = function(low, high)
		local q = rollQueue[name] or {}
		local n = table.remove(q, 1) or 50
		for _, other in ipairs(groupList()) do
			local c2 = online[other]
			if c2 then
				deliver(c2, function() c2.fire('CHAT_MSG_SYSTEM', string.format('%s rolls %d (%d-%d)', name, n, low, high)) end)
			end
		end
	end
	env.GetRealmName = function() return 'Forever' end
	env.UnitLevel = function() return opts.level end
	env.UnitClass = function() return opts.class:lower(), opts.class, 1 end
	env.IsInGuild = function() return c.guild end
	env.GetGuildInfo = function(unit)
		if unit == 'player' and c.guild then return 'Chain Reaction', 'Rank', opts.rank end
	end
	env.GetNumGuildMembers = function() return #roster, #roster end
	env.GetGuildRosterInfo = function(i)
		local r = roster[i]
		if r then
			return r.name .. '-Forever', 'Rank', r.rank, r.level, r.class, '', '', '', online[r.name] ~= nil, 0, r.class
		end
	end
	env.C_GuildInfo = { GuildRoster = function() deliver(c, function() c.fire('GUILD_ROSTER_UPDATE') end) end }
	env.Enum = { SendAddonMessageResult = { Success = 0, AddonMessageThrottle = 3, ChannelThrottle = 8, GeneralError = 9 } }
	env.ERR_CHAT_PLAYER_NOT_FOUND_S = NOT_FOUND
	env.ChatFrame_AddMessageEventFilter = function(event, fn) c.filters[event] = fn end
	env.C_ChatInfo = {
		RegisterAddonMessagePrefix = function(p)
			c.prefixes[p] = true
			return true
		end,
		SendAddonMessage = function(prefix, text, channel, target) return serverSend(c, prefix, text, channel, target) end,
	}
	env.ChainReactionLootSync = opts.sync
	env.ChainReactionCompanionDB = opts.saved
	c.addon = {}
	for _, file in ipairs(FILES) do
		local chunk = assert(loadfile(file))
		setfenv(chunk, env)
		chunk('ChainReactionCompanion', c.addon)
	end
	c.G, c.L = c.addon.Signup, c.addon.L
	-- The window as the signup that opens by itself drives it: its face (c.window, nil while closed), the raids
	-- opened. c.instance and c.combat are where the player is.
	env.IsInInstance = function() return c.instance end
	env.InCombatLockdown = function() return c.combat end
	c.opened = {}
	c.addon.Main = { IsShown = function() return c.window ~= nil end, Refresh = function() end,
		OpenSignup = function(id)
			c.window = 'mine'
			c.opened[#c.opened + 1] = id
			return true
		end }
	c.rollShown = 0
	c.addon.RollUI = { Show = function() c.rollShown = c.rollShown + 1 end, Refresh = function() end }
	function c.fire(event, ...)
		for _, f in ipairs(c.frames) do
			if f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
		end
	end
	function c.db() return c.addon.Loot.DB() end
	function c.m() return c.G.Member() end
	function c.saved() return copy(env.ChainReactionCompanionDB) end
	-- inject hands the addon a message as if sender had sent it.
	local n = 0
	function c.inject(payload, channel, sender)
		n = n + 1
		c.fire('CHAT_MSG_ADDON', PREFIX, '1zz' .. n .. '.1.1:' .. payload, channel, sender)
	end
	return c
end

local function login(c)
	c.fire('ADDON_LOADED', 'ChainReactionCompanion')
	online[c.name] = c
	c.fire('PLAYER_LOGIN')
end
-- logout takes a client off the server: its timers stop, its SavedVariables stay with the test.
local function logout(c)
	online[c.name] = nil
	c.gone = true
end

-- kinds lists the kinds of the messages from a client since wire index since (first frames only), as "K>target".
local function kinds(from, since)
	local out = {}
	for i = (since or 0) + 1, #wire do
		local w = wire[i]
		local part = w.text:match('^1%w+%.1%.%d+:(.*)$')
		if w.from == from and part then out[#out + 1] = part:sub(1, 1) .. (w.target and '>' .. first(w.target) or '') end
	end
	return table.concat(out, ' ')
end
-- message is the whole text of the last message of a kind a client sent since wire index since, and its frames.
local function message(from, kind, since)
	local parts, n, got = {}, 0, nil
	for i = (since or 0) + 1, #wire do
		local w = wire[i]
		local j, total, part = w.text:match('^1%w+%.(%d+)%.(%d+):(.*)$')
		if w.from == from then
			if j == '1' then
				if part:sub(1, 1) == kind then
					parts, n, got = { part }, tonumber(total), nil
				else
					n = 0
				end
			elseif n > 0 then
				parts[#parts + 1] = part
			end
			if n > 0 and #parts == n then got = { text = table.concat(parts), frames = n } end
		end
	end
	return got
end

-- The site's data an officer's Sidekick wrote: MC open with a loot list long enough for a reply of many frames,
-- Onyxia with closed reserves, a finished BWL.
local BOSSES = { 'Lucifron', 'Magmadar', 'Gehennas', 'Garr', 'Shazzrah', 'Baron Geddon', 'Golemagg', 'Sulfuron',
	'Majordomo Executus', 'Ragnaros' }
local function siteData(opts)
	opts = opts or {}
	local loot, items = {}, {}
	for b, boss in ipairs(BOSSES) do
		local list = {}
		for i = 1, 8 do
			local id = 18000 + b * 10 + i
			list[i] = id
			items[id] = { name = 'Item ' .. i .. ' of ' .. boss, quality = 4 }
		end
		loot[b] = { boss = boss, items = list }
	end
	items[17076] = { name = "Bonereaver's Edge", quality = 5 }
	table.insert(loot[10].items, 17076)
	return {
		version = 1, generated = opts.generated or clock, guild = 'Chain Reaction', site = 'https://cr.danpiel.net',
		features = { loot = true }, uploaded = { awards = 0, raids = 0, signups = opts.uploaded or 0 },
		raids = { {
			id = 42, title = 'MC, четверг', zone = 2717, instance = 409, zoneName = 'Огненные Недра', starts = clock + 86400,
			status = 'open', sr = 2, locks = clock + 80000, hard = { { item = 17076, note = '' } }, awards = {},
			signups = opts.signups or {}, declined = opts.declined or {}, reserves = opts.reserves or {},
			loot = loot, items = items,
		}, {
			id = 43, title = 'Onyxia', zone = 2159, instance = 249, zoneName = 'Логово Ониксии', starts = clock + 3600,
			status = 'locked', sr = 1, locks = 0, hard = {}, awards = {}, signups = {}, declined = {}, reserves = {},
			loot = { { boss = 'Onyxia', items = { 17078 } } }, items = { [17078] = { name = 'Sapphiron Drape', quality = 4 } },
		}, {
			id = 41, title = 'BWL', starts = clock - 86400, status = 'done', sr = 1, hard = {}, awards = {}, signups = {},
			reserves = {}, items = {},
		} },
	}
end

local function raidOf(view, id)
	for _, raid in ipairs(view.raids) do
		if raid.id == id then return raid end
	end
end
local function shownOf(c, id)
	local view = c.G.View()
	return c.addon.SignupCore.Shown(view.member, assert(raidOf(view, id), 'raid ' .. id))
end

-- The site's data of the officer with Sidekick: Onyxia soon, reserved by three; the same data later with one more
-- reserve (copied, so only the people part differs).
local data1 = siteData({ generated = clock - 300 })
data1.raids[2].reserves = { { item = 17078, name = 'Тошка', slug = 'toshka' }, { item = 17078, name = 'Коля', slug = 'kolya' },
	{ item = 17078, name = 'Мия', slug = 'mia' } }
data1.raids[2].signups = { { name = 'Тошка', slug = 'toshka', status = 'yes', group = 1, role = 'healer', spec = 'priest_healer' } }
local data2 = copy(data1)
data2.generated = clock
table.insert(data2.raids[1].reserves, { item = 18814, name = 'Рома', slug = 'roma' })

-- An officer without Sidekick takes the raids whole from the one with it -----------------------------------------------

local danp = newClient('Данпиэль', { rank = 1, level = 60, class = 'MAGE', sync = data1 })
login(danp)
advance(15)
local liana = newClient('Лиана', { rank = 1, level = 60, class = 'PALADIN' })
login(liana)
local mark = #wire
advance(120)
assert(not liana.G.IsRelay() and liana.addon.Loot.OwnSync() == nil, 'raids from another officer do not make a relay')
local ls = liana.addon.Loot.SiteSync()
assert(ls and ls.peer and ls.peer.from == 'Данпиэль' and ls.generated == data1.generated, 'the raids whole came')
local ony = liana.addon.LootCore.RaidByID(ls, 43)
assert(#ony.reserves == 3 and ony.signups[1].spec == 'priest_healer' and ony.instance == 249 and ony.zone == 2159)
assert(liana.addon.LootCore.RaidByID(ls, 42).items[17076].name == "Bonereaver's Edge")
assert(kinds('Лиана', mark):find('O>Данпиэль', 1, true), kinds('Лиана', mark))
assert(liana.printed[#liana.printed]:find('Данпиэль', 1, true), 'the chat says where they came from')
assert(liana.addon.Loot.Raid().id == 43, 'the loot goes by them')

-- The officer with Sidekick reloads with a new reserve: only the people part of the raid that changed comes again.
logout(danp)
danp = newClient('Данпиэль', { rank = 1, level = 60, class = 'MAGE', sync = data2, saved = danp.saved() })
mark = #wire
login(danp)
advance(60)
local u = assert(message('Данпиэль', 'U', mark), 'the officer answers the full ask')
assert(u.frames <= 2 and not u.text:find('Bonereaver', 1, true) and u.text:find('roma', 1, true), u.text)
ls = liana.addon.Loot.SiteSync()
assert(ls.generated == data2.generated and #liana.addon.LootCore.RaidByID(ls, 42).reserves == 1)
assert(#liana.addon.LootCore.RaidByID(ls, 43).reserves == 3, 'the parts not sent are kept')

-- An officer with Sidekick but older data takes the newer raids when the window opens; it still keeps signups.
local grom = newClient('Гром', { rank = 1, level = 60, class = 'WARRIOR', sync = siteData({ generated = clock - 3000 }) })
login(grom)
advance(30)
assert(grom.addon.Loot.SiteSync().generated == clock - 3000 - 30, 'nobody pushed: the hellos only tell')
assert(grom.G.Check())
assert(not grom.G.Check(), 'at most every half minute')
advance(120)
assert(grom.addon.Loot.SiteSync().generated == data2.generated and grom.G.IsRelay())
assert(#grom.addon.LootCore.RaidByID(grom.addon.Loot.SiteSync(), 43).reserves == 3)

-- Forged: the raids whole from a member, and a full ask from one, are turned away.
local before = liana.addon.Loot.SiteSync()
liana.inject('U,' .. (clock + 99999) .. ';F,43,0,0,sp;T,Fake,x,0,open,1,0', 'WHISPER', 'Мия-Forever')
assert(liana.addon.Loot.SiteSync() == before)
mark = #wire
danp.inject('O,', 'WHISPER', 'Мия-Forever')
advance(5)
assert(not kinds('Данпиэль', mark):find('U', 1, true))

-- The raid's loot: everyone sees the drop, rolls at a button, the master looter sees who passed -------------------------

local toshka = newClient('Тошка', { rank = 4, level = 60, class = 'PRIEST' })
local kolya = newClient('Коля', { rank = 3, level = 60, class = 'DRUID' })
local mia = newClient('Мия', { rank = 4, level = 60, class = 'MAGE' })
login(toshka)
login(kolya)
login(mia)
advance(90)
for _, n in ipairs({ 'Лиана', 'Тошка', 'Коля', 'Мия' }) do group[n] = true end
for _, c in ipairs({ liana, toshka, kolya, mia }) do c.fire('GROUP_ROSTER_UPDATE') end

liana.addon.Roll.Dropped({ { id = 17078 }, { id = 18815 } })
advance(1)
local list = toshka.addon.Roll.list
assert(list and list.by == 'Лиана' and #list.items == 2 and toshka.rollShown == 1, 'a drop with her reserve is shown')
assert(list.items[1].mode == 'sr' and table.concat(list.items[1].names, ',') == 'Коля,Мия,Тошка')
assert(list.items[2].mode == 'open' and list.items[2].item.link:find('Essence', 1, true))
assert(liana.addon.Roll.list == nil, 'the master looter has the loot window, not this one')
assert(not liana.addon.Roll.Dropped({ { id = 17078 }, { id = 18815 } }), 'the same loot is told once')

-- The SR rolls: only the reservers roll; one passes.
local drape = { id = 17078, link = '[Sapphiron Drape]', name = 'Sapphiron Drape' }
liana.addon.Loot.DB().Settings.Seconds = 12 -- the master looter's rolls last 12 s, as she set
liana.addon.Loot.Start(drape)
advance(1)
local r = toshka.addon.Roll.roll
assert(r and r.mode == 'sr' and r.by == 'Лиана' and r.item.id == 17078)
assert(toshka.rollShown == 2 and kolya.rollShown == 2, 'rolls with her buttons open the window')
local opts = toshka.addon.Roll.Options()
assert(opts.sr and opts.pass and not opts.ms and not opts.os)
assert(list.items[1].state == 'roll')
rollQueue['Тошка'], rollQueue['Коля'] = { 77 }, { 91 }
assert(toshka.addon.Roll.Choose('sr') and kolya.addon.Roll.Choose('sr') and mia.addon.Roll.Choose('pass'))
assert(not toshka.addon.Roll.Choose('sr'), 'one choice')
assert(not toshka.addon.Roll.Choose('ms'), 'no main spec in the SR rolls')
advance(1)
local s = liana.addon.Loot.session
assert(s.by['тошка'].roll == 77 and s.by['тошка'].kind == 'sr' and s.by['коля'].roll == 91)
assert(table.concat(s:Passed(), ',') == 'Мия', 'the master looter sees who passed')
assert(s.choices['тошка'].choice == 'sr')
assert(toshka.addon.Roll.roll.session.by['коля'].roll == 91, 'the members see the rolls too')
assert(toshka.addon.Roll.Mine().roll == 77)
advance(15)
r = toshka.addon.Roll.roll
assert(r.session.closed and r.outcome.outcome == 'win' and r.outcome.winners[1] == 'Коля' and r.outcome.kind == 'sr')
assert(list.items[1].state == 'win')
assert(toshka.rollShown == 2 and kolya.rollShown == 3, "the winner's window opens; the others' only refresh")
liana.addon.Loot.Award(drape, 'Коля', 'sr', 91)
advance(1)
assert(list.items[1].state == 'win' and not r.given, 'told once it is handed over')
liana.addon.Loot.HandedOver(liana.addon.Loot.Waiting()[1])
advance(1)
assert(list.items[1].state == 'given' and list.items[1].winner == 'Коля' and r.given.name == 'Коля')
assert(toshka.rollShown == 2 and kolya.rollShown == 4)

-- Main spec and off spec: the buttons roll 1-100 and 1-99; main spec wins.
local essence = { id = 18815, link = '[Essence]', name = 'Essence of the Pure Flame' }
liana.addon.Loot.Start(essence)
advance(1)
opts = mia.addon.Roll.Options()
assert(opts.ms and opts.os and opts.pass)
rollQueue['Тошка'], rollQueue['Коля'] = { 40 }, { 95 }
assert(toshka.addon.Roll.Choose('ms') and kolya.addon.Roll.Choose('os') and mia.addon.Roll.Choose('pass'))
advance(1)
s = liana.addon.Loot.session
assert(s.by['тошка'].kind == 'ms' and s.by['коля'].kind == 'os' and s.by['коля'].roll == 95)
assert(table.concat(s:Passed(), ',') == 'Мия')
assert(next(mia.addon.Roll.Options()) == nil, 'no buttons after a choice')
-- Forged: rolls opened by a raid member who is no officer, a choice from outside the group.
toshka.inject(toshka.addon.Comm.RollStart({ id = 1, item = 17076, mode = 'open', seconds = 10 }), 'RAID', 'Коля-Forever')
assert(toshka.addon.Roll.roll.item.id == 18815)
liana.inject(liana.addon.Comm.Choice(s.id, 'pass'), 'WHISPER', 'Рома-Forever')
assert(s.choices['рома'] == nil)
advance(15)
r = toshka.addon.Roll.roll
assert(r.outcome.outcome == 'win' and r.outcome.winners[1] == 'Тошка' and r.outcome.kind == 'ms' and r.outcome.value == 40)
-- A tie: those tied get the button again by themselves, the others only see it.
liana.addon.Loot.Start(essence)
advance(1)
rollQueue['Тошка'], rollQueue['Коля'], rollQueue['Мия'] = { 70, 12 }, { 70, 90 }, { 30 }
assert(toshka.addon.Roll.Choose('ms') and kolya.addon.Roll.Choose('ms') and mia.addon.Roll.Choose('ms'))
advance(16)
s, r = liana.addon.Loot.session, toshka.addon.Roll.roll
assert(s.mode == 'reroll' and not s.closed and r.id == s.id and r.mode == 'reroll' and not r.session.closed)
assert(toshka.addon.Roll.Options().reroll and kolya.addon.Roll.Options().reroll and next(mia.addon.Roll.Options()) == nil)
assert(toshka.addon.Roll.Choose('reroll') and kolya.addon.Roll.Choose('reroll'))
advance(16)
r = mia.addon.Roll.roll
assert(r.outcome.outcome == 'win' and r.outcome.winners[1] == 'Коля' and r.outcome.kind == 'ms' and r.outcome.value == 90)
-- A cancelled roll ends in the members' windows too.
liana.addon.Loot.Start(drape)
advance(1)
liana.addon.Loot.Cancel()
advance(1)
assert(toshka.addon.Roll.roll.outcome.outcome == 'cancel')
-- The master looter gone mid-roll: the members' rolls close by themselves.
liana.addon.Loot.Start(essence)
advance(1)
logout(liana)
group['Лиана'] = nil
advance(40)
toshka.addon.Roll.Expire()
assert(toshka.addon.Roll.roll.outcome.outcome == 'lost')

-- No officer online: a member's addon passes on the raids an officer sent it, named as such ------------------------------

logout(danp)
logout(grom)
for n in pairs(group) do group[n] = nil end
advance(60)
local roma = newClient('Рома', { rank = 4, level = 60, class = 'ROGUE' })
mark = #wire
login(roma)
advance(60)
assert(kinds('Рома', mark):find('Q>', 1, true), kinds('Рома', mark))
local view = roma.G.View()
assert(view.relayBy and view.from == 'Данпиэль' and #view.raids == 2, 'raids passed on by a member')
assert(roma.m().Generated == data2.generated)
for _, raid in ipairs(view.raids) do assert(raid.mine.status == nil) end
assert(not roma.G.Change(42, { status = 'yes' }) or roma.m().Pending[42].State == 'pending',
	'a signup still waits for an officer')
-- Raids passed on are not passed on again.
local vasya = newClient('Вася', { rank = 4, level = 55, class = 'WARRIOR' })
mark = #wire
login(vasya)
advance(60)
assert(not kinds('Рома', mark):find('h', 1, true), 'raids passed on are not passed on again')
-- An officer comes online: their raids replace the passed-on ones.
danp = newClient('Данпиэль', { rank = 1, level = 60, class = 'MAGE', sync = data2, saved = danp.saved() })
login(danp)
advance(90)
view = roma.G.View()
assert(view.relayBy == nil and view.from == 'Данпиэль' and roma.m().Relay == nil, 'an officer comes first')

print('peers and rolls tests passed (' .. LOCALE .. ')')
if LOCALE == 'enUS' then assert(loadfile(arg[0]))('ruRU') end
