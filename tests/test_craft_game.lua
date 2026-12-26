-- CraftGame.lua between several clients, on the harness of test_signup_game.lua: each client the addon's files in an
-- environment of its own, all on one clock, with a mock server that carries the addon messages over the guild channel
-- and whispers. A member orders with no officer online (kept, taken back), then with one: their addon hands the order
-- over, the officer's addon keeps it for Sidekick and acknowledges it, searches the catalog for the member and tells
-- them their orders; the member answers an order made to them; forged and wrong messages are refused; the officer's
-- own orders and answers go straight into its records; a record the officer lost goes again, and Sidekick's upload
-- settles everything. Runs in English, then again as a Russian client.
local LOCALE = ... or 'enUS'
local FILES = { 'Locale.lua', 'LootCore.lua', 'CommCore.lua', 'SignupCore.lua', 'CraftCore.lua', 'LootGame.lua',
	'SignupGame.lua', 'CraftGame.lua' }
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
	{ name = 'Коля', rank = 3, level = 60, class = 'DRUID' },
}
local online = {}
local wire = {}

local function first(name) return name and name:match('^[^%-]+') end

local function deliver(to, fn)
	schedule(to, 0.05, fn)
end

local function serverSend(from, prefix, text, channel, target)
	assert(from.prefixes[prefix], 'the prefix is registered before sending')
	assert(#prefix <= 16 and #text <= 255, 'a frame the game takes: ' .. #text)
	assert(not text:find('[%z\r\n|]'), 'nothing the chat could take apart')
	wire[#wire + 1] = { from = from.name, text = text, channel = channel, target = target, at = clock }
	local function to(c)
		if c.prefixes[prefix] then
			deliver(c, function() c.fire('CHAT_MSG_ADDON', prefix, text, channel, from.sender) end)
		end
	end
	if channel == 'GUILD' then
		for _, c in pairs(online) do
			if c.guild then to(c) end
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
	local c = { name = name, sender = name .. '-Forever', frames = {}, printed = {}, prefixes = {}, opts = opts,
		guild = opts.rank ~= nil }
	local env = setmetatable({}, { __index = _G })
	env._G = env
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
	env.C_ChatInfo = {
		RegisterAddonMessagePrefix = function(p)
			c.prefixes[p] = true
			return true
		end,
		SendAddonMessage = function(prefix, text, channel, target) return serverSend(c, prefix, text, channel, target) end,
	}
	env.ChainReactionLootSync = opts.sync
	env.ChainReactionCompanionDB = opts.saved
	c.env = env
	c.addon = {}
	for _, file in ipairs(FILES) do
		local chunk = assert(loadfile(file))
		setfenv(chunk, env)
		chunk('ChainReactionCompanion', c.addon)
	end
	c.G, c.K, c.Core, c.L = c.addon.Signup, c.addon.Craft, c.addon.CraftCore, c.addon.L
	c.refreshed = 0
	c.addon.Main = { Show = function() end, IsShown = function() return false end,
		Refresh = function() c.refreshed = c.refreshed + 1 end }
	function c.fire(event, ...)
		for _, f in ipairs(c.frames) do
			if f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
		end
	end
	function c.db() return c.addon.Loot.DB() end
	function c.m() return c.K.Member() end
	function c.saved() return copy(env.ChainReactionCompanionDB) end
	local n = 0
	function c.inject(payload, channel, sender)
		n = n + 1
		c.fire('CHAT_MSG_ADDON', PREFIX, '1zz' .. n .. '.1.1:' .. payload, channel, sender)
	end
	-- said says the chat got a line of the craft orders that holds s.
	function c.said(s, since)
		for i = (since or 0) + 1, #c.printed do
			if c.printed[i]:find(s, 1, true) then return true end
		end
		return false
	end
	return c
end

local function login(c)
	c.fire('ADDON_LOADED', 'ChainReactionCompanion')
	online[c.name] = c
	c.fire('PLAYER_LOGIN')
end
local function logout(c)
	online[c.name] = nil
	c.gone = true
end
-- reload is a /reload or a new session: the SavedVariables kept (changed by saved when given), new site data.
local function reload(c, sync, saved)
	local s = c.saved()
	if saved then saved(s) end
	logout(c)
	local opts = copy(c.opts)
	opts.saved, opts.sync = s, sync
	local n = newClient(c.name, opts)
	login(n)
	return n
end

local function kinds(from, since)
	local out = {}
	for i = (since or 0) + 1, #wire do
		local w = wire[i]
		local part = w.text:match('^1%w+%.1%.%d+:(.*)$')
		if w.from == from and part then out[#out + 1] = part:sub(1, 1) .. (w.target and '>' .. first(w.target) or '') end
	end
	return table.concat(out, ' ')
end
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

-- The site's data an officer's Sidekick wrote: two crafters, the cloak both make, the bag and twenty patterns only
-- Тошка makes (a search for "рунной" finds 22, more than a reply carries), and three orders: the cloak Тошка asked of
-- Данпиэль (open), the bag Коля asked of Тошка (open), a bag Данпиэль asked of Тошка (accepted).
local function siteData(opts)
	opts = opts or {}
	local recipes = {
		{ id = 99903, profession = 197, name = 'Плащ из рунной ткани', nameEn = 'Runecloth Cloak', item = 13860,
			search = 'плащ из рунной ткани runecloth cloak', crafters = { 'данпиэль-д', 'тошка-ф' } },
		{ id = 99904, profession = 197, name = 'Сумка из рунной ткани', nameEn = 'Runecloth Bag', item = 14046,
			search = 'сумка из рунной ткани runecloth bag', crafters = { 'тошка-ф' } },
	}
	for i = 1, 20 do
		recipes[#recipes + 1] = { id = 99910 + i, profession = 197, name = 'Узор из рунной ткани ' .. i,
			nameEn = 'Runecloth Pattern ' .. i, item = 0, search = 'узор из рунной ткани ' .. i .. ' runecloth pattern ' .. i,
			crafters = { 'тошка-ф' } }
	end
	local function order(id, recipe, name, crafter, crafterName, forName, status, at)
		return { id = id, recipe = recipe, name = name, profession = 197, crafter = crafter, crafterName = crafterName,
			forSlug = forName:lower(), forName = forName, note = '', status = status, at = at, updated = at }
	end
	return {
		version = 1, generated = opts.generated or clock, guild = 'Chain Reaction', site = 'https://cr.danpiel.net',
		features = opts.features or { loot = true }, uploaded = { awards = 0, raids = 0, signups = 0, orders = opts.uploaded },
		raids = {},
		crafts = {
			professions = { { id = 197, name = 'Портняжное дело' } },
			crafters = {
				{ slug = 'данпиэль-д', name = 'Данпиэль', skills = { { profession = 197, skill = 300, max = 300 } } },
				{ slug = 'тошка-ф', name = 'Тошка', skills = { { profession = 197, skill = 260, max = 300 } } },
			},
			recipes = recipes,
		},
		orders = opts.orders or {
			order(42, 99903, 'Плащ из рунной ткани', 'данпиэль-д', 'Данпиэль', 'Тошка', 'open', clock - 3000),
			order(41, 99904, 'Сумка из рунной ткани', 'тошка-ф', 'Тошка', 'Коля', 'open', clock - 5000),
			order(40, 99904, 'Сумка из рунной ткани', 'тошка-ф', 'Тошка', 'Данпиэль', 'accepted', clock - 9000),
		},
	}
end

local function itemOf(list, id)
	for _, it in ipairs(list) do
		if it.id == id then return it end
	end
end

local cloak = { id = 99903, profession = 197, name = 'Плащ из рунной ткани', nameEn = 'Runecloth Cloak', item = 13860,
	crafters = { { slug = 'данпиэль-д', name = 'Данпиэль', skill = 300 }, { slug = 'тошка-ф', name = 'Тошка', skill = 260 } } }

-- A member with no officer online: the search needs one, an order waits for one (and may be taken back) ---------------

local member = newClient('Тошка', { rank = 4, level = 60, class = 'PRIEST' })
login(member)
advance(15)
local K, L = member.K, member.L
local ok, why = K.Search('плащ')
assert(not ok and why == 'officer' and K.View().search.state == 'none', 'no officer to search through')
assert(select(2, K.Search('   ')) == 'empty')
ok, why = K.Order(cloak, 'тошка-ф', '')
assert(not ok and why == 'self', 'not from oneself')
assert(select(2, K.Order(cloak, 'данпиэль-д', string.rep('ж', 101))) == 'note')
assert(select(2, K.Order(cloak, 'нет-такого', '')) == 'crafter')
local mark = #wire
assert(K.Order(cloak, 'данпиэль-д', 'к пятнице'))
assert(K.Order(cloak, 'данпиэль-д', 'второй'))
local m = member.m()
local keys = {}
for key in pairs(m.Queue) do keys[#keys + 1] = key end
table.sort(keys)
assert(#keys == 2 and m.Queue[keys[2]].At == m.Queue[keys[1]].At + 1, 'each order its own At')
local orderKey = keys[1]
local orderAt = m.Queue[orderKey].At
assert(K.Withdraw(keys[2]) and not m.Queue[keys[2]], 'taken back before it went')
-- Only an officer's acknowledgement counts; nobody else's.
member.inject('k,o,99903,' .. orderAt .. ',5', 'WHISPER', 'Коля-Forever')
member.inject('z,0,0;co,1,99903,197,open,x,Коля,Тошка,1,1,Фальшивка,', 'WHISPER', 'Коля-Forever')
advance(10)
assert(m.Queue[orderKey].State == 'pending' and #m.Orders == 0, 'a member is no officer')
assert(not kinds('Тошка', mark):find('o>', 1, true), 'nothing goes with no officer online')
local view = K.View()
assert(#view.mine == 1 and view.mine[1].state == 'pending' and view.mine[1].key == orderKey and #view.toMe == 0)
assert(not view.relay and view.officer == nil and view.at == nil)

-- An officer with Sidekick logs in: the order goes to it, it keeps it and says so; the member's orders come back -------

local officer = newClient('Данпиэль', { rank = 1, level = 60, class = 'MAGE', sync = siteData() })
login(officer)
mark = #wire
advance(40)
local said = kinds('Тошка', mark)
assert(said:find('o>Данпиэль', 1, true) and said:find('j>Данпиэль', 1, true), said)
local answered = kinds('Данпиэль', mark)
assert(answered:find('k>Тошка', 1, true) and answered:find('z>Тошка', 1, true), answered)
assert(#assert(message('Тошка', 'o', mark)).text < 200, 'an order is one frame')
local db = officer.db()
local rec = db.Orders[1]
assert(#db.Orders == 1 and rec.Uid == 'o:Тошка:' .. orderAt and rec.Kind == 'new' and rec.Name == 'Тошка')
assert(rec.Recipe == 99903 and rec.Crafter == 'данпиэль-д' and rec.Note == 'к пятнице' and rec.At == orderAt)
assert(rec.By == 'Данпиэль' and rec.Changed >= orderAt)
assert(officer.said(string.format(L.CRAFT_TAKEN, 'Тошка', 'Плащ из рунной ткани', 'Данпиэль')))
assert(officer.K.Pending() == 1)
local e = m.Queue[orderKey]
assert(e.State == 'handed' and e.Officer == 'Данпиэль' and e.Changed == rec.Changed)
view = K.View()
assert(view.officer and view.officer.name == 'Данпиэль' and view.from == 'Данпиэль' and view.at)
assert(#view.mine == 2 and view.mine[1].id == 0 and view.mine[1].state == 'handed' and view.mine[1].officer == 'Данпиэль')
assert(view.mine[1].key == nil, 'an officer keeps it: no taking back')
assert(itemOf(view.mine, 42).status == 'open' and itemOf(view.mine, 42).crafterName == 'Данпиэль')
assert(#view.toMe == 2 and itemOf(view.toMe, 41).status == 'open' and itemOf(view.toMe, 40).status == 'accepted')
assert(not itemOf(view.mine, 40), 'another\'s order of the officer is not the member\'s')
assert(member.said(L.CRAFT_PREFIX .. string.format(L.CRAFT_WAITING, 1)), 'one order waits for the member\'s answer')

-- The search through the officer: the first 15 of 22, then by an item -------------------------------------------------------

mark = #wire
assert(K.Search('РУННОЙ'))
local s = K.View().search
assert(s.state == 'asking' and s.from == 'Данпиэль')
advance(3)
s = K.View().search
assert(s.state == 'done' and s.total == 22 and #s.results == 15 and s.professions[197] == 'Портняжное дело', s.state)
assert(s.results[1].id == 99903 and #s.results[1].crafters == 2 and s.results[1].crafters[1].skill == 300)
assert(assert(message('Данпиэль', 'y', mark)).frames > 1, 'results of many frames')
assert(K.ProfessionName(197) == 'Портняжное дело')
K.Search('|cffffffff|Hitem:14046::::::::60:::::|h[Runecloth Bag]|h|r')
advance(3)
s = K.View().search
assert(s.state == 'done' and s.item == 14046 and s.total == 1 and s.results[1].id == 99904)
assert(s.results[1].crafters[1].name == 'Тошка')

-- The member answers an order made to them: only as its status allows; a later answer replaces the earlier ---------------

mark = #wire
assert(K.Move(41, 'accepted'))
assert(select(2, K.Move(42, 'accepted')) == 'status', 'not theirs to take')
assert(select(2, K.Move(99, 'accepted')) == 'status', 'no such order')
advance(3)
assert(kinds('Тошка', mark):find('m>Данпиэль', 1, true))
local Core = officer.Core
local mrec = Core.Find(db, 'm:41:Тошка')
assert(mrec and mrec.Kind == 'move' and mrec.Order == 41 and mrec.Status == 'accepted' and mrec.Name == 'Тошка')
assert(m.Queue['m:41'].State == 'handed')
assert(officer.said(string.format(L.CRAFT_TAKEN_MOVE, 'Тошка', 'Сумка из рунной ткани', L.CRAFT_STATUS.accepted)))
view = K.View()
local bag = itemOf(view.toMe, 41)
assert(bag.status == 'open' and bag.move.Status == 'accepted' and bag.move.state == 'handed')
assert(K.Move(41, 'declined'))
advance(3)
assert(Core.Find(db, 'm:41:Тошка').Status == 'declined' and #db.Orders == 2, 'the same record, replaced')

-- Forged and wrong messages: refused with the reason, or not heard at all ---------------------------------------------------

local function refused(sender, payload, channel)
	local since = #wire
	officer.inject(payload, channel or 'WHISPER', sender)
	advance(1)
	local msg = message('Данпиэль', 'n', since)
	return msg and msg.text:match('([^,]*)$')
end
local before = #db.Orders
assert(refused('Тошка-Forever', 'm,42,accepted,1764870000') == 'who', 'only the crafter takes an order')
assert(refused('Коля-Forever', 'm,41,done,1764870000') == 'who')
assert(refused('Тошка-Forever', 'm,40,accepted,1764870000') == 'status', 'taken already')
assert(refused('Тошка-Forever', 'm,77,accepted,1764870000') == 'order')
assert(refused('Коля-Forever', 'o,99904,данпиэль-д,1764870001,', nil) == 'crafter')
assert(refused('Тошка-Forever', 'o,99904,тошка-ф,1764870002,') == 'self')
assert(refused('Тошка-Forever', 'o,1,тошка-ф,1764870003,') == 'recipe')
assert(refused('Чужой-Forever', 'o,99903,данпиэль-д,1764870004,') == 'guild', 'not in the guild')
assert(refused('Тошка-Forever', 'o,99903,данпиэль-д,1764870005,' .. string.rep('ж', 101)) == 'note')
assert(refused('Тошка-Forever', 'o,99903,данпиэль-д,1764870006,', 'GUILD') == nil, 'whispers only')
assert(refused('Тошка-Forever', 'o,99903,данпиэль-д,x,') == nil, 'a malformed order is not read')
assert(#db.Orders == before, 'nothing kept')
-- The asker cancels their own order; the same answer again is acknowledged and changes nothing.
mark = #wire
officer.inject('m,41,cancelled,1764870007', 'WHISPER', 'Коля-Forever')
officer.inject('m,41,cancelled,1764870007', 'WHISPER', 'Коля-Forever')
advance(1)
assert(kinds('Данпиэль', mark) == 'k>Коля k>Коля' and Core.Find(db, 'm:41:Коля').Status == 'cancelled')
assert(#db.Orders == before + 1)
db.Orders[#db.Orders] = nil

-- The officer's own orders and answers go into its records at once; its own search is its own data's -------------------

local OK = officer.K
mark = #wire
assert(OK.Search('плащ') and OK.View().search.state == 'done' and OK.View().search.total == 1)
assert(select(2, OK.Order(cloak, 'данпиэль-д', '')) == 'self')
assert(OK.Order(cloak, 'тошка-ф', 'себе'))
local ownUid = 'o:Данпиэль:' .. math.floor(clock)
local own = Core.Find(db, ownUid)
assert(own and own.Name == 'Данпиэль' and own.Crafter == 'тошка-ф' and own.By == 'Данпиэль' and own.Note == 'себе')
assert(OK.Move(42, 'accepted') and Core.Find(db, 'm:42:Данпиэль').Status == 'accepted')
assert(select(2, OK.Move(41, 'accepted')) == 'who')
assert(kinds('Данпиэль', mark) == '', 'nothing to send')
assert(OK.Pending() == #db.Orders and #db.Orders == 4)
local ov = OK.View()
assert(ov.relay and ov.recipes == 22)
local ownItem = itemOf(ov.mine, 0)
assert(ownItem and ownItem.state == 'saved' and ownItem.key == ownUid, 'its own order, made in this session')
assert(itemOf(ov.toMe, 42).move.Status == 'accepted' and itemOf(ov.toMe, 42).move.state == 'saved')
assert(OK.Withdraw(ownUid) and not Core.Find(db, ownUid) and #db.Orders == 3, 'taken back before the reload')
-- What it tells the member about their orders: the order it keeps, and nothing of others'.
mark = #wire
member.inject('j', 'WHISPER', 'Данпиэль-Forever') -- only an officer's addon answers that
officer.inject('j', 'WHISPER', 'Тошка-Forever')
advance(1)
local z = officer.addon.Comm.ParseCraftOrders(officer.addon.Comm.Decode(assert(message('Данпиэль', 'z', mark)).text))
assert(#z.orders == 4 and z.orders[1].id == 0 and z.orders[1].held[1].Status == 'new', 'the kept order, then 42, 41, 40')
assert(itemOf(z.orders, 41).held[1].Status == 'declined' and itemOf(z.orders, 42).held[1].Name == 'Данпиэль')
assert(kinds('Тошка', mark) == '', 'a member\'s addon does not answer an ask')

-- The officer reloads having lost the records (a crash before the game wrote them): the member's addon sends again ----

officer = reload(officer, siteData(), function(saved) saved.loot.Orders = {} end)
db = officer.db()
assert(#db.Orders == 0)
mark = #wire
advance(40)
said = kinds('Тошка', mark)
assert(said:find('o>Данпиэль', 1, true) and said:find('m>Данпиэль', 1, true), said)
assert(Core.Find(db, 'o:Тошка:' .. orderAt) and Core.Find(db, 'm:41:Тошка').Status == 'declined', 'kept again')
assert(m.Queue[orderKey].State == 'handed' and m.Queue['m:41'].State == 'handed')
local waits = 0
for _, line in ipairs(member.printed) do
	if line:find(string.format(L.CRAFT_WAITING, 1), 1, true) then waits = waits + 1 end
end
assert(waits == 1, 'what waits is told once a session')

-- Sidekick uploads them: the site has the order (43) and the answer, and has taken 42 by the officer's answer. The
-- officer's records go; the member's queue settles; the chat tells the member their order was taken.
local function order(id, recipe, name, crafter, crafterName, forName, status, at)
	return { id = id, recipe = recipe, name = name, profession = 197, crafter = crafter, crafterName = crafterName,
		forName = forName, note = '', status = status, at = at, updated = clock }
end
local uploaded = siteData({ uploaded = clock + 1, generated = clock + 1, orders = {
	order(43, 99903, 'Плащ из рунной ткани', 'данпиэль-д', 'Данпиэль', 'Тошка', 'open', orderAt),
	order(42, 99903, 'Плащ из рунной ткани', 'данпиэль-д', 'Данпиэль', 'Тошка', 'accepted', clock - 3000),
	order(41, 99904, 'Сумка из рунной ткани', 'тошка-ф', 'Тошка', 'Коля', 'declined', clock - 5000),
	order(40, 99904, 'Сумка из рунной ткани', 'тошка-ф', 'Тошка', 'Данпиэль', 'accepted', clock - 9000),
} })
advance(2)
officer = reload(officer, uploaded)
db = officer.db()
assert(#db.Orders == 0, 'the site has them all')
local lines = #member.printed
advance(40)
assert(next(m.Queue) == nil, 'settled')
view = K.View()
assert(#view.mine == 2 and itemOf(view.mine, 43).status == 'open' and itemOf(view.mine, 42).status == 'accepted')
assert(itemOf(view.toMe, 41).status == 'declined' and not itemOf(view.toMe, 41).move)
assert(member.said(L.CRAFT_PREFIX .. string.format(L.CRAFT_CHANGED, 'Плащ из рунной ткани', L.CRAFT_STATUS.accepted,
	'Данпиэль'), lines), 'the chat tells what changed')
assert(not member.said(L.CRAFT_STATUS.declined, lines), 'the member\'s own answer is not news to them')
-- The member's addon remembers what it has seen across a reload: nothing is told twice.
member = reload(member, nil)
lines = #member.printed
advance(60)
assert(#member.m().Orders == 4 and not member.said(string.format(L.CRAFT_CHANGED, 'Плащ из рунной ткани',
	L.CRAFT_STATUS.accepted, 'Данпиэль'), lines))

-- An officer's other character searches, orders and answers in the site's data on this computer, with no officer online
-- and nothing on the wire. A member's own Sidekick uploads no orders: theirs still go through an officer.
do
	local OFFICERS = { loot = true, roster = true, bank = true, calendar = true }
	local MEMBERS = { loot = true, roster = false, bank = false, calendar = false }
	logout(officer)
	logout(member)
	mark = #wire
	local alt = newClient('Коля', { rank = 3, level = 26, class = 'DRUID', sync = siteData({ features = OFFICERS }) })
	login(alt)
	advance(15)
	assert(alt.K.Search('плащ'))
	local v = alt.K.View()
	assert(v.relay and v.recipes == 22 and v.search.state == 'done' and v.search.total == 1 and #v.mine == 1)
	assert(alt.K.Order(v.search.results[1], 'данпиэль-д', ''))
	assert(alt.K.Move(41, 'cancelled'))
	assert(#alt.db().Orders == 2 and alt.db().Orders[1].Name == 'Коля' and next(alt.m().Queue) == nil)
	alt.inject('j', 'WHISPER', 'Тошка-Forever')
	advance(30)
	assert(kinds('Коля', mark) == '', kinds('Коля', mark))
	logout(alt)

	local own = newClient('Коля', { rank = 3, level = 60, class = 'DRUID', sync = siteData({ features = MEMBERS }) })
	login(own)
	advance(15)
	ok, why = own.K.Search('плащ')
	assert(not ok and why == 'officer' and not own.K.View().relay)
	assert(own.K.Order(cloak, 'данпиэль-д', '') and #own.db().Orders == 0 and next(own.m().Queue))
	logout(own)
end

print('craft game tests passed (' .. LOCALE .. ')')
if LOCALE == 'enUS' then assert(loadfile(arg[0]))('ruRU') end
