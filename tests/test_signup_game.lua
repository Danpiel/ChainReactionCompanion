-- SignupGame.lua between several clients: each one the addon's files in an environment of its own (its globals, its
-- SavedVariables), all on one clock, with a mock server that carries the addon messages over the guild channel and
-- whispers as the game does (a whisper to someone offline answers with the game's "no such player" line). A member
-- signs up with no officer online, then with one; the officer's addon answers with the raids, keeps the signup and
-- acknowledges it; forged and wrong messages are turned away; the signup survives the officer logging out, a lost
-- record and Sidekick's upload. The signup opens by itself on a raid the player has not answered, when the game is
-- quiet, once a raid. Runs in English, then again as a Russian client.
local LOCALE = ... or 'enUS'
local FILES = { 'Locale.lua', 'LootCore.lua', 'CommCore.lua', 'SignupCore.lua', 'LootGame.lua', 'SignupGame.lua' }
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
}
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
	env.UnitName = function(unit) if unit == 'player' then return name end end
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
		features = opts.features or { loot = true },
		uploaded = { awards = 0, raids = 0, signups = opts.uploaded or 0 },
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

-- A member logs in with no officer online: their addon asks the guild channel and nobody answers -----------------------

local member = newClient('Тошка', { rank = 4, level = 60, class = 'PRIEST' })
login(member)
advance(15)
assert(kinds('Тошка') == 'A', kinds('Тошка'))
local view = member.G.View()
assert(not view.relay and #view.raids == 0 and view.officer == nil and view.asking)
assert(member.G.CanSignUp())
local ok, why = member.G.Change(42, { status = 'yes' })
assert(not ok and why == 'raid', 'no raids yet')
assert(not member.G.IsRelay())

-- An officer with Sidekick logs in and says so; the member's addon asks it for the raids ---------------------------------

local officer = newClient('Данпиэль', { rank = 1, level = 60, class = 'MAGE', sync = siteData() })
login(officer)
local mark = #wire
advance(9)
assert(kinds('Данпиэль', mark) == '', 'the hello waits ten seconds after login')
advance(40)
assert(officer.G.IsRelay() and officer.G.View().relay)
assert(kinds('Данпиэль', mark):match('^H R>Тошка'), kinds('Данпиэль', mark))
assert(kinds('Тошка', mark) == 'Q>Данпиэль', kinds('Тошка', mark))
local reply = assert(message('Данпиэль', 'R', mark))
assert(reply.frames > 8, 'a reply of many frames: ' .. reply.frames)
-- The pace: 8 frames at once at most, then one a second.
local function paced(from)
	local list, most = {}, 0
	for _, w in ipairs(wire) do if w.from == from then list[#list + 1] = w.at end end
	for i = 1, #list do
		for _, window in ipairs({ 0, 1, 3, 10 }) do
			local n = 0
			for j = i, #list do
				if list[j] <= list[i] + window + 1e-9 then n = n + 1 end
			end
			assert(n <= 8 + window, from .. ': ' .. n .. ' frames within ' .. window .. ' s')
			if window == 0 and n > most then most = n end
		end
	end
	return most
end
assert(paced('Данпиэль') == 8, 'the burst is used, not passed')
paced('Тошка')
local m = member.m()
assert(#m.Raids == 2 and m.Raids[1].id == 43 and m.Raids[2].id == 42, 'the coming raids, soonest first')
local mc = m.Raids[2]
assert(mc.title == 'MC, четверг' and mc.zoneName == 'Огненные Недра' and mc.sr == 2 and mc.status == 'open')
assert(#mc.loot == 10 and mc.loot[1].boss == 'Lucifron' and #mc.loot[10].items == 9)
assert(mc.items[18011].name == 'Item 1 of Lucifron' and mc.items[17076].quality == 5 and mc.hard[1].item == 17076)
assert(m.From == 'Данпиэль' and m.At and m.Generated == officer.env.ChainReactionLootSync.generated)
view = member.G.View()
assert(view.officer and view.officer.name == 'Данпиэль' and view.from == 'Данпиэль' and not view.asking)
assert(member.G.Best().name == 'Данпиэль')
assert(mc.team and #mc.team == 0 and #mc.picks == 0, 'nobody signed up yet: an empty line-up, not none')

-- The member signs up: a few clicks go as one signup, which the officer's addon keeps and acknowledges ------------------

mark = #wire
assert(member.G.Change(42, { status = 'yes' }))
assert(m.Pending[42].State == 'pending' and m.Pending[42].Status == 'yes')
advance(1)
assert(member.G.Change(42, { spec = 'priest_healer' }))
assert(member.G.Change(42, { item = 18011 }))
ok, why = member.G.Change(42, { item = 17076 })
assert(not ok and why == 'hard')
assert(member.G.Change(42, { item = 18101 }))
ok, why = member.G.Change(42, { item = 18012 })
assert(not ok and why == 'full', 'SR 2')
ok, why = member.G.Change(42, { item = 18011 })
assert(not ok and why == 'cooldown', 'a pick is given back only after the cooldown')
assert(m.SRAt[42] == clock and #m.Pending[42].Reserves == 2)
ok, why = member.G.Change(43, { item = 17078 })
assert(not ok and why == 'closed', 'Onyxia\'s reserves are closed')
ok, why = member.G.Change(43, { spec = 'priest_dps' })
assert(ok, 'a spec before an answer is a draft')
assert(m.Pending[43].State == 'draft')
advance(1)
assert(kinds('Тошка', mark) == '', 'not before the clicks settle')
local at = m.Pending[42].At
-- The client refuses the signup's frame once (throttled): it goes again two seconds later.
throttle[member] = 1
advance(5)
assert(throttle[member] == 0, 'the frame was refused once')
assert(kinds('Тошка', mark) == 'S>Данпиэль', 'one signup, the draft stays: ' .. kinds('Тошка', mark))
assert(kinds('Данпиэль', mark) == 'K>Тошка', kinds('Данпиэль', mark))
local recs = officer.db().Signups
assert(#recs == 1)
local rec = recs[1]
assert(rec.Uid == '42:Тошка' and rec.Raid == 42 and rec.Name == 'Тошка' and rec.Status == 'yes')
assert(rec.Spec == 'priest_healer' and #rec.Reserves == 2 and rec.Reserves[1] == 18011 and rec.Reserves[2] == 18101)
assert(rec.At == at and rec.By == 'Данпиэль' and rec.Changed >= at)
assert(m.Pending[42].State == 'handed' and m.Pending[42].Officer == 'Данпиэль' and m.Pending[42].Changed == rec.Changed)
assert(shownOf(member, 42).state == 'handed')
local L = officer.L
assert(officer.printed[#officer.printed] == L.SIGNUP_PREFIX .. string.format(L.SIGNUP_TAKEN, 'Тошка', 'MC, четверг',
	L.ANSWERS.yes))
-- The officer's raids show it until the site has it.
assert(officer.addon.Loot.PendingSignups() == 1)
local over = officer.addon.LootCore.RaidByID(officer.addon.Loot.Sync(), 42)
assert(over.signups[1].name == 'Тошка' and over.signups[1].role == 'healer' and over.signups[1].pending == rec)
assert(#over.reserves == 2 and over.reserves[1].name == 'Тошка')
assert(#officer.addon.LootCore.RaidByID(officer.addon.Loot.EditedSync(), 42).signups == 0, 'members are told the site')

-- Asked again, the officer's addon names the raids the member's addon has, and says it keeps the signup ------------------

advance(11)
mark = #wire
assert(member.G.Refresh())
advance(5)
local q = assert(message('Тошка', 'Q', mark))
assert(q.text:find('42=%x+') and q.text:find('43=%x+'), q.text)
reply = assert(message('Данпиэль', 'R', mark))
assert(reply.frames == 1 and reply.text:find(';D,42,', 1, true) and reply.text:find(';P,42,yes,', 1, true), reply.text)
assert(m.Raids[2].loot[1].boss == 'Lucifron' and m.Raids[2].items[18011], 'kept from before')
assert(m.Raids[2].held and m.Raids[2].heldBy == 'Данпиэль' and m.Pending[42].State == 'handed')
-- The line-up came along: the officer's addon counts the signup it keeps, with its reserves.
assert(#m.Raids[2].team == 1 and m.Raids[2].team[1].name == 'Тошка' and m.Raids[2].team[1].status == 'yes')
assert(#m.Raids[2].picks == #m.Raids[2].held.Reserves and officer.G.View().raids[2].team[1].name == 'Тошка')
assert(not member.G.Refresh(), 'at most every ten seconds')
-- A reply naming a raid the member's addon no longer has (its raids changed meanwhile): everything is asked for again,
-- once the officer's addon answers this member again.
advance(11)
mark = #wire
assert(member.G.Refresh())
m.Raids = {}
advance(15)
assert(kinds('Тошка', mark) == 'Q>Данпиэль Q>Данпиэль', kinds('Тошка', mark))
assert(message('Тошка', 'Q', mark).text == 'Q,,-')
assert(#m.Raids == 2 and m.Raids[2].loot[1].boss == 'Lucifron' and m.Pending[42].State == 'handed')

-- The officer's own signup goes straight into its records ----------------------------------------------------------------

mark = #wire
assert(officer.G.Change(43, { status = 'maybe' }))
assert(officer.G.Change(43, { spec = 'mage_dps' }))
local own = officer.addon.SignupCore.Find(officer.db(), 43, 'Данпиэль')
assert(own and own.Status == 'maybe' and own.Spec == 'mage_dps' and own.By == 'Данпиэль' and own.Reserves == nil)
assert(shownOf(officer, 43).state == 'saved')
ok, why = officer.G.Change(43, { spec = 'priest_dps' })
assert(ok, 'the officer\'s addon trusts its own player; the site checks the class')
advance(3)
assert(kinds('Данпиэль', mark) == '', 'nothing on the wire')

-- Forged and wrong messages ------------------------------------------------------------------------------------------------

-- Someone outside the guild: refused, nothing kept.
mark = #wire
officer.inject('S,42,yes,-,-,' .. clock, 'WHISPER', 'Чужой-Forever')
assert(kinds('Данпиэль', mark) == 'N>Чужой' and message('Данпиэль', 'N', mark).text:find(',guild$'))
assert(#officer.db().Signups == 2)
-- The name is the sender's, never the message's: Коля's signup is Коля's. A spec of another class is refused.
mark = #wire
officer.inject('S,42,yes,priest_dps,-,' .. clock, 'WHISPER', 'Коля-Forever')
assert(message('Данпиэль', 'N', mark).text:find(',spec$'))
officer.inject('S,42,maybe,druid_feralbear,-,' .. clock, 'WHISPER', 'Коля-Forever')
assert(officer.addon.SignupCore.Find(officer.db(), 42, 'Коля').Spec == 'druid_feralbear')
assert(officer.addon.SignupCore.Find(officer.db(), 42, 'Тошка').Status == 'yes', 'Тошка\'s stays')
-- A raid not coming, a broken signup, the wrong channel.
mark = #wire
officer.inject('S,41,yes,-,-,' .. clock, 'WHISPER', 'Тошка-Forever')
officer.inject('S,42,yes,-,1:2:3:4,' .. clock, 'WHISPER', 'Тошка-Forever')
officer.inject('S,42,no,-,-,' .. clock, 'GUILD', 'Тошка-Forever')
officer.inject('S,42,no,-,-,' .. clock, 'WHISPER', 'Данпиэль-Forever')
assert(kinds('Данпиэль', mark) == 'N>Тошка N>Тошка', kinds('Данпиэль', mark))
assert(officer.addon.SignupCore.Find(officer.db(), 42, 'Тошка').Status == 'yes')
-- A signup giving a reserve back within 30 seconds of the member's last change is refused (made ten seconds after it:
-- the game's clock here has run past the cooldown since).
local tosh = officer.addon.SignupCore.Find(officer.db(), 42, 'Тошка')
assert(tosh.SRAt == tosh.At and #tosh.Reserves == 2, 'the record keeps when the reserves changed')
mark = #wire
officer.inject('S,42,yes,-,18011,' .. (tosh.SRAt + 10), 'WHISPER', 'Тошка-Forever')
assert(message('Данпиэль', 'N', mark).text:find(',cooldown$'))
assert(#officer.addon.SignupCore.Find(officer.db(), 42, 'Тошка').Reserves == 2)
-- Another version's frames, and messages of another prefix, are ignored.
officer.fire('CHAT_MSG_ADDON', PREFIX, '2zz.1.1:S,42,no,-,-,' .. clock, 'WHISPER', 'Тошка-Forever')
officer.fire('CHAT_MSG_ADDON', 'Other', '1zz.1.1:S,42,no,-,-,' .. clock, 'WHISPER', 'Тошка-Forever')
assert(officer.addon.SignupCore.Find(officer.db(), 42, 'Тошка').Status == 'yes')
-- A request from outside the guild gets nothing.
mark = #wire
officer.inject('Q,', 'WHISPER', 'Чужой-Forever')
advance(1)
assert(kinds('Данпиэль', mark) == '')
-- On the member's side: a hello, a reply, an acknowledgement from someone who is not an officer count for nothing.
member.inject('H,' .. (clock + 999) .. ',5', 'GUILD', 'Коля-Forever')
member.inject('H,' .. (clock + 999) .. ',5', 'GUILD', 'Чужой-Forever')
member.inject('R,1,1;F,99,00000000;T,Fake,,1,open,3,0;M,99,,,', 'WHISPER', 'Коля-Forever')
member.inject('N,42,' .. at .. ',guild', 'WHISPER', 'Коля-Forever')
advance(3)
assert(member.G.Best().name == 'Данпиэль' and #m.Raids == 2 and m.Pending[42].State == 'handed')
-- An acknowledgement of another signup than the one sent changes nothing either.
member.inject('K,42,' .. (at - 5) .. ',' .. clock, 'WHISPER', 'Данпиэль-Forever')
assert(m.Pending[42].Changed == rec.Changed)

-- A member below level 60 sees the raids but cannot sign up; their addon's ask is answered with a whisper ---------------

local low = newClient('Вася', { rank = 4, level = 55, class = 'WARRIOR' })
mark = #wire
login(low)
advance(25)
assert(kinds('Вася', mark) == 'A Q>Данпиэль', kinds('Вася', mark))
assert(kinds('Данпиэль', mark):match('^H>Вася R>Вася'), kinds('Данпиэль', mark))
assert(#low.m().Raids == 2)
ok, why = low.G.CanSignUp()
assert(not ok and why == 'level')
ok, why = low.G.Change(42, { status = 'yes' })
assert(not ok and why == 'level')
logout(low)

-- The officer logs out. The member's next change goes to them, the game says nobody by that name is playing, and the
-- signup waits; the game's line is hidden, being the addon's doing --------------------------------------------------------

local saved = officer.saved()
logout(officer)
mark = #wire
assert(member.G.Change(42, { status = 'maybe' }))
assert(m.Pending[42].State == 'pending' and m.Pending[42].Spec == 'priest_healer' and #m.Pending[42].Reserves == 2)
advance(3)
assert(kinds('Тошка', mark) == 'S>Данпиэль')
assert(member.G.Best() == nil and member.G.View().officer == nil)
assert(shownOf(member, 42).state == 'pending')
local filter = member.filters.CHAT_MSG_SYSTEM
assert(filter(nil, 'CHAT_MSG_SYSTEM', string.format(NOT_FOUND, 'Данпиэль-Forever')) == true, 'hidden')
assert(filter(nil, 'CHAT_MSG_SYSTEM', string.format(NOT_FOUND, 'Кто-то')) == false, 'not the addon\'s whisper')
assert(filter(nil, 'CHAT_MSG_SYSTEM', 'Данпиэль has gone offline.') == false)
advance(5) -- the officer comes back before the signup is due again (twenty seconds): its hello hurries it
assert(kinds('Тошка', mark) == 'S>Данпиэль', 'nothing more while no officer is known')

-- The officer is back (a /reload: the same SavedVariables, newer site data). Its hello brings the signup to it ---------

officer = newClient('Данпиэль', { rank = 1, level = 60, class = 'MAGE', sync = siteData(), saved = saved })
mark = #wire
login(officer)
advance(30)
assert(kinds('Тошка', mark):match('^S>Данпиэль Q>Данпиэль'), kinds('Тошка', mark))
rec = officer.addon.SignupCore.Find(officer.db(), 42, 'Тошка')
assert(rec.Status == 'maybe' and rec.Spec == 'priest_healer' and #rec.Reserves == 2)
assert(m.Pending[42].State == 'handed' and m.Pending[42].Changed == rec.Changed)
assert(shownOf(member, 42).state == 'handed')

-- A record the officer's addon lost (no SavedVariables written) before Sidekick took it: the officer's hello makes the
-- member's addon ask (it keeps one of the player's signups), which sees the record missing from the reply and sends it
-- again. The site's data is the same as before, so only that makes it ask --------------------------------------------

saved = officer.saved()
advance(11)
mark = #wire
assert(member.G.Change(42, { status = 'no' }))
advance(5)
assert(kinds('Тошка', mark) == 'S>Данпиэль' and m.Pending[42].State == 'handed')
assert(officer.addon.SignupCore.Find(officer.db(), 42, 'Тошка').Status == 'no')
local sent = message('Тошка', 'S', mark).text
assert(sent:match('^S,42,no,priest_healer,%-,%d+$'), 'no reserves with a "no": ' .. sent)
local generated = officer.env.ChainReactionLootSync.generated
logout(officer)
officer = newClient('Данпиэль', { rank = 1, level = 60, class = 'MAGE', sync = siteData({ generated = generated }),
	saved = saved })
assert(officer.addon.SignupCore.Find(officer.db(), 42, 'Тошка').Status == 'maybe', 'the older record')
mark = #wire
login(officer)
advance(30)
assert(kinds('Тошка', mark) == 'Q>Данпиэль S>Данпиэль', kinds('Тошка', mark))
rec = officer.addon.SignupCore.Find(officer.db(), 42, 'Тошка')
assert(rec.Status == 'no' and m.Pending[42].State == 'handed' and m.Pending[42].Changed == rec.Changed)

-- Sidekick uploads the signups: the officer's addon drops its records, and the member's addon sees the site has it ------

saved = officer.saved()
logout(officer)
advance(60)
officer = newClient('Данпиэль', { rank = 1, level = 60, class = 'MAGE', saved = saved, sync = siteData({
	generated = clock, uploaded = clock,
	signups = { { name = 'Коля', slug = 'коля-в', status = 'maybe', role = 'tank', group = 0, spec = 'druid_feralbear' } },
	declined = { { name = 'Тошка', slug = 'тошка-а' } },
}) })
mark = #wire
login(officer)
assert(#officer.db().Signups == 0, 'the site has them all')
assert(officer.addon.Loot.PendingSignups() == 0 and officer.addon.Loot.Sync() == officer.addon.Loot.SiteSync())
advance(30)
assert(kinds('Тошка', mark) == 'Q>Данпиэль', kinds('Тошка', mark))
assert(m.Pending[42] == nil and shownOf(member, 42).state == 'site' and shownOf(member, 42).status == 'no')
assert(m.Pending[43].State == 'draft', 'the draft waits for an answer')
assert(m.Uploaded == officer.env.ChainReactionLootSync.uploaded.signups)

-- The player's own signups that wait for an officer go into their addon's records once it keeps signups itself
-- (Sidekick came to this computer, or the player became an officer); one for a finished raid is dropped.
local kolya = newClient('Коля', { rank = 1, level = 60, class = 'DRUID', sync = siteData(), saved = { signup = {
	Chars = { ['Коля-Forever'] = { Raids = {}, Pending = {
		[42] = { Raid = 42, Status = 'yes', Spec = 'druid_feralbear', Reserves = { 18011 }, At = clock - 100, State = 'pending' },
		[41] = { Raid = 41, Status = 'yes', At = clock - 100, State = 'pending' },
		[43] = { Raid = 43, Spec = 'druid_balance', At = clock - 100, State = 'draft' },
	} } },
} } })
mark = #wire
login(kolya)
advance(6)
local adopted = kolya.addon.SignupCore.Find(kolya.db(), 42, 'Коля')
assert(adopted and adopted.Status == 'yes' and adopted.Spec == 'druid_feralbear' and adopted.By == 'Коля')
assert(#adopted.Reserves == 1 and adopted.Reserves[1] == 18011 and adopted.At == clock - 106)
assert(kolya.addon.SignupCore.Find(kolya.db(), 41, 'Коля') == nil)
local left = kolya.m().Pending
assert(left[42] == nil and left[41] == nil and left[43].State == 'draft')
assert(kinds('Коля', mark) == '', 'nothing on the wire')
logout(kolya)

-- An officer's other character, no officer itself: the raids come from the site's data on this computer, with nobody
-- asked, and its signup goes straight into the records the officer's Sidekick uploads. It answers no other member:
-- their addons trust officers only.
do
	local OFFICERS = { loot = true, roster = true, bank = true, calendar = true, events = true, gamedata = true }
	local MEMBERS = { loot = true, roster = false, bank = false, calendar = false, events = true, gamedata = true }
	mark = #wire
	local alt = newClient('Коля', { rank = 3, level = 60, class = 'DRUID', sync = siteData({ features = OFFICERS }) })
	login(alt)
	advance(30)
	local seen = alt.G.View()
	assert(alt.G.Keeps() and not alt.G.IsRelay() and seen.relay and not seen.asking and #seen.raids == 2, #seen.raids)
	alt.G.Opened()
	assert(alt.G.Change(42, { status = 'yes', spec = 'druid_feralbear' }))
	local kept = alt.addon.SignupCore.Find(alt.db(), 42, 'Коля')
	assert(kept and kept.Status == 'yes' and kept.Spec == 'druid_feralbear' and next(alt.m().Pending) == nil)
	assert(shownOf(alt, 42).state == 'saved')
	local before = #alt.db().Signups
	alt.inject('A,0', 'GUILD', 'Тошка-Forever')
	alt.inject('Q,', 'WHISPER', 'Тошка-Forever')
	alt.inject('S,42,yes,-,-,' .. clock, 'WHISPER', 'Тошка-Forever')
	advance(30)
	assert(#alt.db().Signups == before, 'takes no one else\'s signup')
	assert(kinds('Коля', mark) == '', kinds('Коля', mark))
	logout(alt)

	-- A member's own Sidekick uploads no signups, so nothing may stay in this computer's records: the answer goes to an
	-- officer, as without a Sidekick.
	mark = #wire
	local own = newClient('Коля', { rank = 3, level = 60, class = 'DRUID', sync = siteData({ features = MEMBERS }) })
	login(own)
	advance(30)
	assert(not own.G.Keeps() and not own.G.View().relay and #own.G.View().raids == 2)
	assert(own.G.Change(42, { status = 'yes', spec = 'druid_feralbear' }))
	advance(5)
	assert(#own.db().Signups == 0 and own.m().Pending[42].State == 'handed')
	assert(kinds('Коля', mark):find('S>Данпиэль', 1, true), kinds('Коля', mark))
	logout(own)
	-- An officer's data of another guild's character is not used either.
	local stranger = newClient('Коля', { rank = 3, level = 60, class = 'DRUID', sync = siteData({ features = OFFICERS }) })
	stranger.env.ChainReactionLootSync.guild = 'Another Guild'
	assert(not stranger.G.Keeps())
	-- An officer who switched the roster, the bank and the calendar off is one still, by rank.
	local plain = newClient('Данпиэль', { rank = 1, level = 60, class = 'MAGE', sync = siteData({ features = MEMBERS }) })
	assert(plain.G.Keeps() and plain.G.IsRelay())
end

-- The signup opens by itself on the soonest coming raid the player has not answered, once the game is quiet after the
-- loading screen: never in an instance or a fight, once a raid (a reload does not open it again), not with the setting
-- off, not once the player opened the signups themselves --------------------------------------------------------------

do
	-- ZG, a raid posted later.
	local function withZG(opts)
		local sync = siteData(opts)
		table.insert(sync.raids, { id = 44, title = 'ZG', starts = clock + 7200, status = 'open', sr = 1, hard = {},
			awards = {}, signups = {}, declined = {}, reserves = {}, loot = {}, items = {} })
		return sync
	end
	-- Коля, signed up for MC on the site.
	local kolyaOnMC = { { name = 'Коля', slug = 'коля-в', status = 'maybe', role = 'tank', group = 0,
		spec = 'druid_feralbear' } }
	-- session logs the officer out and in again (a reload) with these SavedVariables and site data, in the open world.
	local function session(saved, sync)
		logout(officer)
		officer = newClient('Данпиэль', { rank = 1, level = 60, class = 'MAGE', sync = sync, saved = saved })
		login(officer)
		officer.fire('PLAYER_ENTERING_WORLD', false, true)
		return officer
	end

	-- An officer with Sidekick goes by its own data. In an instance, then in a fight, nothing opens; a few quiet seconds
	-- after the fight, Onyxia does (the soonest), and MC, in the list, counts as shown.
	logout(officer)
	officer = newClient('Данпиэль', { rank = 1, level = 60, class = 'MAGE', sync = siteData() })
	officer.instance = true
	login(officer)
	officer.fire('PLAYER_ENTERING_WORLD', true, false)
	advance(30)
	assert(#officer.opened == 0 and officer.window == nil, 'not in an instance')
	officer.instance, officer.combat = false, true
	officer.fire('PLAYER_ENTERING_WORLD', false, false)
	advance(30)
	assert(#officer.opened == 0, 'not in a fight')
	officer.combat = false
	officer.fire('PLAYER_REGEN_ENABLED')
	advance(4)
	assert(#officer.opened == 0, 'a few quiet seconds first')
	advance(2)
	assert(#officer.opened == 1 and officer.opened[1] == 43, 'Onyxia, the soonest')
	assert(officer.window == 'mine', 'the signup face, not the management')
	assert(officer.printed[#officer.printed] == L.SIGNUP_PREFIX .. string.format(L.SIGNUP_AUTO, 'Onyxia'))
	local shown = officer.m().Prompted
	assert(shown[43] and shown[42] and not shown[41], 'both coming raids count as shown')
	officer.window = nil
	advance(60)
	assert(#officer.opened == 1, 'once a session')

	-- A reload opens nothing again.
	session(officer.saved(), siteData())
	advance(30)
	assert(#officer.opened == 0, 'not again after a reload')

	-- ZG, posted since, opens on the next login, unless the setting is off or the player opened the signups first.
	local saved = officer.saved()
	saved.loot.Settings.AutoSignup = false
	session(saved, withZG())
	advance(30)
	assert(#officer.opened == 0, 'the setting is off')
	saved = officer.saved()
	saved.loot.Settings.AutoSignup = nil
	session(saved, withZG())
	officer.G.Opened()
	advance(30)
	assert(#officer.opened == 0, 'the player opened the signups themselves')
	-- Коля signed up for MC on the site meanwhile.
	session(officer.saved(), withZG({ signups = kolyaOnMC }))
	advance(30)
	assert(#officer.opened == 1 and officer.opened[1] == 44, 'ZG opens')
	shown = officer.m().Prompted
	assert(shown[42] and shown[43] and shown[44])

	-- A member without Sidekick goes by the raids an officer sends in this session: not by the ones kept from before
	-- (MC unanswered there, answered on the site since), nor over the window the player has open. MC, answered, neither
	-- opens nor counts as shown.
	officer.window = nil
	local kept = { id = 42, title = 'MC, четверг', starts = clock + 86400, status = 'open', sr = 2, hard = {}, loot = {},
		items = {}, mine = { reserves = {} } }
	local kolya = newClient('Коля', { rank = 3, level = 60, class = 'DRUID', saved = { signup = { Chars = {
		['Коля-Forever'] = { Raids = { kept }, Pending = {}, From = 'Данпиэль', At = clock - 86400 } } } } })
	login(kolya)
	kolya.fire('PLAYER_ENTERING_WORLD', true, false)
	advance(10)
	assert(#kolya.opened == 0 and kolya.m().Raids[1] == kept, 'not by the raids kept from before')
	kolya.window = 'guild'
	advance(15)
	assert(#kolya.m().Raids == 3 and #kolya.opened == 0, 'the raids came; the player has the window open')
	kolya.window = nil
	advance(5)
	assert(#kolya.opened == 1 and kolya.opened[1] == 43 and kolya.window == 'mine', kolya.opened[1])
	shown = kolya.m().Prompted
	assert(shown[43] and shown[44] and not shown[42], 'MC is answered')

	-- Reloaded, the member's addon finds nothing new in the officer's reply. AQ20, posted later, comes with the next
	-- reply in the same session (the officer's reload brings newer site data) and opens.
	saved = kolya.saved()
	logout(kolya)
	kolya = newClient('Коля', { rank = 3, level = 60, class = 'DRUID', saved = saved })
	login(kolya)
	kolya.fire('PLAYER_ENTERING_WORLD', false, true)
	advance(30)
	assert(#kolya.opened == 0 and kolya.m().At, 'nothing new')
	local sync = withZG({ signups = kolyaOnMC })
	table.insert(sync.raids, { id = 45, title = 'AQ20', starts = clock + 10800, status = 'open', sr = 1, hard = {},
		awards = {}, signups = {}, declined = {}, reserves = {}, loot = {}, items = {} })
	session(officer.saved(), sync)
	advance(30)
	assert(#kolya.opened == 1 and kolya.opened[1] == 45, 'AQ20 opens')
	logout(kolya)
end

print('signup game tests passed (' .. LOCALE .. ')')
if LOCALE == 'enUS' then assert(loadfile(arg[0]))('ruRU') end
