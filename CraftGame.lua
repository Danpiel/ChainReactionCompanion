-- Craft orders in the game (docs/crafts.md). A guild member finds a recipe in the guild's crafts catalog, orders it
-- from one of the characters who know it, and answers the orders made to them, in the craft window, as on the site's
-- /crafts and /me. It goes the road the raid signups take (SignupGame.lua): the catalog and the orders are the site's
-- data (LootSync.lua), which only an officer's computer with CR Sidekick has; that officer's addon searches the catalog
-- for members, keeps their orders and answers for Sidekick (ChainReactionCompanionDB.loot.Orders) and tells each
-- member the orders they asked for or are asked to make. A member's addon keeps what it could not hand over yet and
-- sends it to such an officer once one says hello (SignupGame's H). An officer's own orders and answers go straight
-- into its records, and so do those of their other characters on the same computer (SignupGame's Keeps). In the game an
-- order is always for the character that makes it, and only the crafter character answers it, only the asking one
-- cancels it: the game vouches for a message's sender, nothing else. The messages are CommCore.lua's (f y o m k n j z),
-- the rules CraftCore.lua's, the view CraftUI.lua's.
local ADDON_NAME, addon = ...
local Core, Comm, LootCore, Loot, G, L = addon.CraftCore, addon.Comm, addon.LootCore, addon.Loot, addon.Signup, addon.L
local K = {}
addon.Craft = K

local ACK_WAIT = 20 -- seconds an order or answer waits for an acknowledgement before it goes again
local RETRY_MAX = 300 -- the longest wait between two tries
local ASK_IDLE = 300 -- seconds between asks of the guild while orders wait and no officer is known
local ASK_EVERY = 30 -- a member's addon asks for the player's orders at most this often (unless something handed waits)
local GATHER = 2.5 -- seconds after a hello before the orders are asked of the best officer (the other hellos come in)
local REPLY_EVERY = 3 -- an officer's addon sends the same member their orders at most this often
local SEARCH_EVERY = 1 -- and answers the same member's searches at most this often
local SEARCH_WAIT = 10 -- seconds a member's search waits for its answer
local DEBOUNCE = 1 -- seconds after a click before an order or answer goes
local TICK = 5 -- seconds between looks at what waits
local NOTICE_AFTER = 8 -- seconds after login an officer's addon with Sidekick tells the chat what waits

-- Game calls -------------------------------------------------------------------------------------------------------

local function pass(ok, ...)
	if ok then return ... end
end
local function safe(fn, ...)
	if type(fn) == "function" then return pass(pcall(fn, ...)) end
end
local function secret(v)
	return type(issecretvalue) == "function" and issecretvalue(v) == true
end
local function now()
	return safe(time) or 0
end
local function after(sec, fn)
	if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
		C_Timer.After(sec, fn)
		return true
	end
	return false
end
local function refresh()
	Loot.Refresh()
end
local function say(msg)
	if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage(L.CRAFT_PREFIX .. msg) end
end
local function myName()
	local n = safe(UnitName, "player")
	return type(n) == "string" and not secret(n) and Core.Name(n) or nil
end

-- State --------------------------------------------------------------------------------------------------------------

-- asked: when the player's orders were last asked for; replied: an officer sent them in this session; told: the chat
-- said what waits for the player; since: the login (an officer's own order kept since then may still be withdrawn).
local state = { asked = 0, replied = false, told = false, since = 0, gathering = false, force = false }
-- search: the last search, { text, item, state ("asking", "done", "none": no officer, "timeout"), at, from, results,
-- total, professions }.
local search
local replies, searches = {}, {} -- an officer's side: folded name → when it last answered them

-- recent says target was answered within every seconds (and notes the answer now when not).
local function recent(log, sender, every)
	local key, t = LootCore.Fold(sender), now()
	if log[key] and t - log[key] < every then return true end
	log[key] = t
	return false
end

-- Member is the player's own craft data (CraftCore.Member); nil before the game knows the player.
function K.Member()
	local key = G.CharKey()
	if not key then return nil end
	if type(ChainReactionCompanionDB) ~= "table" then ChainReactionCompanionDB = {} end
	return Core.Member(ChainReactionCompanionDB, key)
end

-- Catalog is the guild's crafts catalog (CraftCore.Crafts) of this computer's site data; empty without it.
function K.Catalog()
	return Core.Crafts(Loot.OwnSync())
end

-- ProfessionName is a profession's name as the catalog, the officer's last reply or the last search has it.
function K.ProfessionName(id)
	if not id or id == 0 then return "" end
	local name = K.Catalog().professions[id]
	local m = K.Member()
	name = name or m and m.Professions[id] or search and search.professions[id]
	return name or ""
end

-- Pending is how many orders and answers this addon keeps that have not reached the site yet (the title bar's pill).
function K.Pending()
	return Core.PendingCount(Loot.DB(), Loot.OwnSync())
end

-- The chat ---------------------------------------------------------------------------------------------------------------

-- notices tells the chat what changed in the player's orders since last seen and, once a session, how many orders to
-- them wait for an answer.
local function notices(view, m)
	for _, c in ipairs(Core.Changes(m, view)) do
		say(string.format(L.CRAFT_CHANGED, c.name or "?", L.CRAFT_STATUS[c.status] or c.status, c.crafterName or "?"))
	end
	if state.told then return end
	state.told = true
	local n = Core.Waiting(view)
	if n > 0 then say(string.format(L.CRAFT_WAITING, n)) end
end

-- The view's calls -------------------------------------------------------------------------------------------------------

-- View is what the craft window shows: CraftCore.View's mine and toMe, with relay (this addon keeps orders itself),
-- recipes (how many the catalog has, for an officer's addon), officer (the best one online, for any other), from and at
-- (the officer and when the orders came), search (the last search) and member.
function K.View()
	local m, me = K.Member(), myName()
	local v
	if G.Keeps() then
		local sync, db = Loot.OwnSync(), Loot.DB()
		v = Core.View(Core.Overlay(sync, db), m, me, true)
		for _, item in ipairs(v.mine) do
			local rec = item.key and Core.Find(db, item.key)
			if rec and (rec.Changed or 0) < state.since then item.key = nil end
		end
		v.relay, v.recipes, v.generated = true, #K.Catalog().recipes, sync and sync.generated
	else
		v = Core.View(m and m.Orders or {}, m, me, false)
		v.officer, v.from, v.at = G.Best(), m and m.From, m and m.At
	end
	v.member, v.search, v.me = m, search, me
	return v
end

-- Search searches the catalog for what the player typed (CraftCore.Query: words, an item link or an item id): an
-- officer's addon with Sidekick in its own data, any other through the best officer online. false and why ("empty",
-- "officer") when it cannot.
function K.Search(s)
	local text, item = Core.Query(s)
	if text == "" and item <= 0 then
		search = nil
		refresh()
		return false, "empty"
	end
	if G.Keeps() then
		local crafts = K.Catalog()
		local found, total = Core.Search(crafts, text, item, Core.RESULTS)
		local results = {}
		for i, r in ipairs(found) do results[i] = Core.Result(crafts, r) end
		search = { text = text, item = item, state = "done", at = now(), results = results, total = total,
			professions = crafts.professions }
		refresh()
		return true
	end
	local o = G.Best()
	if not o then
		search = { text = text, item = item, state = "none", at = now(), results = {}, total = 0, professions = {} }
		G.Ask(ASK_EVERY)
		refresh()
		return false, "officer"
	end
	local mine = { text = text, item = item, state = "asking", at = now(), from = o.name, results = {}, total = 0,
		professions = {} }
	search = mine
	G.Send(Comm.CraftSearch(text, item), "WHISPER", o.sender)
	after(SEARCH_WAIT, function()
		if search == mine and mine.state == "asking" then
			mine.state = "timeout"
			refresh()
		end
	end)
	refresh()
	return true
end

-- Order orders a recipe of the search's results (r) from one of its crafters (slug), with a note: an officer's addon
-- with Sidekick keeps it at once, any other sends it to an officer a moment later, or keeps it until one is online.
-- false and why ("crafter", "self", "note", or CraftCore.Check's) when it cannot.
function K.Order(r, slug, note)
	local me = myName()
	note = note or ""
	if not me or type(r) ~= "table" then return false, "bad" end
	if Core.Chars(note) > Core.NOTE_MAX then return false, "note" end
	local cr
	for _, c in ipairs(r.crafters or {}) do
		if c.slug == slug then cr = c end
	end
	if not cr then return false, "crafter" end
	if Core.Same(cr.name, me) then return false, "self" end
	if G.Keeps() then
		local db, sync = Loot.DB(), Loot.OwnSync()
		local o, why = Core.Check({ recipe = r.id, crafter = slug, at = now(), note = note }, me, true, K.Catalog(), db, sync)
		if not o then return false, why end
		Core.PutNew(db, o, me, now())
	else
		local m = K.Member()
		if not m then return false, "bad" end
		Core.QueueNew(m, { Recipe = r.id, Crafter = slug, Note = note, Name = r.name, CrafterName = cr.name,
			Profession = r.profession, ProfessionName = search and search.professions[r.profession] }, now())
		after(DEBOUNCE, K.Flush)
	end
	refresh()
	return true
end

-- Move answers an order of the site (id) for the player: "accepted", "done" or "declined" as its crafter, "cancelled"
-- as its asker, as its status allows (CraftCore.MOVES). false and why when it cannot.
function K.Move(id, status)
	local me = myName()
	if not me then return false, "bad" end
	if G.Keeps() then
		local db = Loot.DB()
		local mv, why = Core.CheckMove({ order = id, status = status, at = now() }, me, true, Loot.OwnSync())
		if not mv then return false, why end
		Core.PutMove(db, mv, me, now())
	else
		local m = K.Member()
		local order
		for _, o in ipairs(m and m.Orders or {}) do
			if o.id == id then order = o end
		end
		if not Core.Allowed(order, status, me) then return false, "status" end
		Core.QueueMove(m, { Order = id, Status = status, Name = order.name }, now())
		after(DEBOUNCE, K.Flush)
	end
	refresh()
	return true
end

-- Withdraw takes back an order of the player's no officer keeps yet (waiting to go, or refused: a queue entry), or,
-- on an officer's computer with Sidekick, one of its own records made in this session.
function K.Withdraw(key)
	if type(key) ~= "string" then return false end
	if G.Keeps() and key:sub(1, 2) == "o:" and key:find(":", 3, true) then
		local db = Loot.DB()
		local rec = Core.Find(db, key)
		if rec and (rec.Changed or 0) >= state.since then
			Core.Remove(db, key)
			refresh()
			return true
		end
	end
	local m = K.Member()
	local e = m and m.Queue[key]
	if not e or e.State == "handed" then return false end
	m.Queue[key] = nil
	refresh()
	return true
end

-- A member's side ---------------------------------------------------------------------------------------------------------

-- Flush sends the player's orders and answers that are due to the best officer online; with none known, the guild is
-- asked who is online.
function K.Flush()
	if G.Keeps() then return end
	local m = K.Member()
	if not m then return end
	local t, due = now(), {}
	for _, e in pairs(m.Queue) do
		if e.State == "pending" and (e.Next or 0) <= t then due[#due + 1] = e end
	end
	if #due == 0 then return end
	local o = G.Best()
	if not o then
		G.Ask(ASK_IDLE)
		return
	end
	table.sort(due, function(a, b) return (a.At or 0) < (b.At or 0) end)
	for _, e in ipairs(due) do
		G.Send(e.Kind == "new" and Comm.CraftOrder(e) or Comm.CraftMove(e), "WHISPER", o.sender)
		e.Tries = (e.Tries or 0) + 1
		e.Sent, e.To = t, o.name
		e.Next = t + math.min(RETRY_MAX, ACK_WAIT * 2 ^ (e.Tries - 1))
	end
	refresh()
end

-- AskOrders asks the best officer online for the player's orders, at most every ASK_EVERY seconds unless forced.
function K.AskOrders(force)
	if G.Keeps() then return false end
	local o = G.Best()
	if not o or not force and now() - state.asked < ASK_EVERY then return false end
	state.asked = now()
	return G.Send(Comm.CraftAsk(), "WHISPER", o.sender)
end

-- Opened is told the craft window is shown: the player's orders are asked for (or, with no officer known, who is online).
function K.Opened()
	if G.Keeps() then return end
	if G.Best() then
		K.AskOrders()
	else
		G.Ask(ASK_EVERY)
	end
end

-- helloed: an officer's addon with Sidekick said hello (SignupGame.lua). What waits goes to it, and once the hellos
-- of a moment are in the orders are asked of the best officer: forced the first time in a session and when that
-- officer keeps something of the player's (back from a reload or a crash, it may have lost it: its reply tells).
local function helloed(sender)
	local m = K.Member()
	if not m then return end
	local handed = false
	for _, e in pairs(m.Queue) do
		if e.State == "pending" then e.Next = nil end
		if e.State == "handed" and Core.Same(e.Officer, sender) then handed = true end
	end
	K.Flush()
	state.force = state.force or handed or not state.replied
	if state.gathering then return end
	state.gathering = true
	local function go()
		state.gathering = false
		local force = state.force
		state.force = false
		K.AskOrders(force)
	end
	if not after(GATHER, go) then go() end
end
G.OnHello(helloed)

local function onFound(sender, msg)
	if G.Keeps() or not G.IsOfficerName(sender) then return end
	local s = search
	if not s or s.state ~= "asking" or s.text ~= msg.text or s.item ~= msg.item then return end
	s.state, s.results, s.total, s.professions, s.from = "done", msg.results, msg.total, msg.professions, Core.Name(sender)
	refresh()
end

local function queued(sender, msg)
	if not G.IsOfficerName(sender) then return nil end
	local m = K.Member()
	if not m then return nil end
	local _, e = Core.QueueKey(m, msg)
	return e
end

local function onAck(sender, msg)
	local e = queued(sender, msg)
	if not e then return end
	e.State, e.Officer, e.Changed, e.Handed = "handed", Core.Name(sender), msg.changed, now()
	e.Next, e.Sent, e.Tries, e.Why = nil, nil, nil, nil
	refresh()
end

local function onRefuse(sender, msg)
	local e = queued(sender, msg)
	if not e then return end
	e.State, e.Officer, e.Why = "refused", Core.Name(sender), msg.why
	e.Next, e.Sent = nil, nil
	say(string.format(L.CRAFT_REFUSED, e.Officer or "?", L.CRAFT_WHY[msg.why] or msg.why))
	refresh()
end

local function onOrders(sender, msg)
	if G.Keeps() or not G.IsOfficerName(sender) then return end
	local m, me = K.Member(), myName()
	if not m or not me then return end
	Core.Settle(m, msg, Core.Name(sender), me, now())
	state.replied = true
	notices(Core.View(m.Orders, m, me, false), m)
	K.Flush()
	refresh()
end

-- An officer's side -------------------------------------------------------------------------------------------------------

-- member is the sender's guild roster entry; without a roster yet the roster is asked for and nothing is said (their
-- addon tries again).
local function member(sender)
	local e = G.RosterEntry(sender)
	if not e and not G.RosterKnown() then G.AskRoster() end
	return e, G.RosterKnown()
end

-- onSearch searches the catalog for a member: the first CRAFT_RESULTS recipes, with their crafters.
local function onSearch(sender, msg)
	if not G.IsRelay() or not member(sender) or recent(searches, sender, SEARCH_EVERY) then return end
	local crafts = K.Catalog()
	local text = Core.Cut(msg.text, Core.QUERY_MAX)
	local found, total = Core.Search(crafts, text, msg.item, Comm.CRAFT_RESULTS)
	local results = {}
	for i, r in ipairs(found) do results[i] = Core.Result(crafts, r) end
	G.Send(Comm.CraftFound(msg.text, msg.item, total, results, crafts.professions), "WHISPER", sender)
end

-- onOrder keeps a member's order for Sidekick (CraftCore.Check). The character is the message's sender, never a name
-- in the message, and must be in the guild roster. The member's addon is told either way.
local function onOrder(sender, msg)
	if not G.IsRelay() then return end
	local e, known = member(sender)
	if not e and not known then return end
	local name, db, sync = Core.Name(sender), Loot.DB(), Loot.OwnSync()
	local crafts = K.Catalog()
	local o, why = Core.Check(msg, name, e, crafts, db, sync)
	if not o then
		G.Send(Comm.CraftRefuse("o", msg.recipe, msg.at, why), "WHISPER", sender)
		return
	end
	local rec, changed = Core.PutNew(db, o, myName() or "", now())
	G.Send(Comm.CraftAck("o", o.Recipe, o.At, rec.Changed), "WHISPER", sender)
	if changed then
		local r, cr = crafts.byId[o.Recipe], crafts.crafters[o.Crafter]
		say(string.format(L.CRAFT_TAKEN, name, r and r.name or "?", cr and cr.name or "?"))
		refresh()
	end
end

-- onMove keeps a member's answer to an order for Sidekick (CraftCore.CheckMove), the same way.
local function onMove(sender, msg)
	if not G.IsRelay() then return end
	local e, known = member(sender)
	if not e and not known then return end
	local name, db, sync = Core.Name(sender), Loot.DB(), Loot.OwnSync()
	local mv, why = Core.CheckMove(msg, name, e, sync)
	if not mv then
		G.Send(Comm.CraftRefuse("m", msg.order, msg.at, why), "WHISPER", sender)
		return
	end
	local rec, changed = Core.PutMove(db, mv, myName() or "", now())
	G.Send(Comm.CraftAck("m", mv.Order, mv.At, rec.Changed), "WHISPER", sender)
	if changed then
		local order = Core.OrderByID(sync, mv.Order)
		say(string.format(L.CRAFT_TAKEN_MOVE, name, order and order.name or "?", L.CRAFT_STATUS[mv.Status] or mv.Status))
		refresh()
	end
end

-- onAskOrders sends a member the orders their character asked for or is asked to make, with this addon's records
-- about them not on the site yet.
local function onAskOrders(sender)
	if not G.IsRelay() or not member(sender) or recent(replies, sender, REPLY_EVERY) then return end
	local sync = Loot.OwnSync()
	local orders = Core.For(Core.Overlay(sync, Loot.DB()), Core.Name(sender))
	G.Send(Comm.CraftOrders(orders, Core.Uploaded(sync), sync and sync.generated or 0, K.Catalog().professions),
		"WHISPER", sender)
end

-- adopt takes the player's own orders and answers that wait for an officer into this addon's records, once it keeps
-- them itself (an officer's Sidekick came to this computer, or the player became an officer): nobody else would take
-- them. One the site's data does not allow is refused here.
local function adopt(m)
	local me, db, sync = myName(), Loot.DB(), Loot.OwnSync()
	if not me then return end
	local changed = false
	for key, e in pairs(m.Queue) do
		if e.State == "pending" then
			local rec, why
			if e.Kind == "new" then
				rec, why = Core.Check({ recipe = e.Recipe, crafter = e.Crafter, at = e.At, note = e.Note }, me, true, K.Catalog(),
					db, sync)
				if rec then Core.PutNew(db, rec, me, now()) end
			else
				rec, why = Core.CheckMove({ order = e.Order, status = e.Status, at = e.At }, me, true, sync)
				if rec then Core.PutMove(db, rec, me, now()) end
			end
			if rec then
				m.Queue[key] = nil
			else
				e.State, e.Why, e.Officer = "refused", why, me
			end
			changed = true
		end
	end
	if changed then refresh() end
end

-- tick looks at what waits: an order or answer left unacknowledged goes again when due, a search left unanswered
-- times out, and on an officer's computer with Sidekick the player's own queue is taken in.
local function tick()
	local m = K.Member()
	if not m then return end
	if G.Keeps() then return adopt(m) end
	local t = now()
	for _, e in pairs(m.Queue) do
		if e.State == "pending" and e.Sent and t - e.Sent >= ACK_WAIT then e.Sent = nil end
	end
	if search and search.state == "asking" and t - (search.at or 0) >= SEARCH_WAIT then
		search.state = "timeout"
		refresh()
	end
	K.Flush()
end
K.Tick = tick

-- Messages -------------------------------------------------------------------------------------------------------------

local WHISPER = { WHISPER = true }
G.On("f", WHISPER, onSearch, Comm.ParseCraft)
G.On("o", WHISPER, onOrder, Comm.ParseCraft)
G.On("m", WHISPER, onMove, Comm.ParseCraft)
G.On("j", WHISPER, onAskOrders, Comm.ParseCraft)
G.On("k", WHISPER, onAck, Comm.ParseCraft)
G.On("n", WHISPER, onRefuse, Comm.ParseCraft)
G.On("y", WHISPER, onFound, Comm.ParseCraftFound)
G.On("z", WHISPER, onOrders, Comm.ParseCraftOrders)

-- Events ---------------------------------------------------------------------------------------------------------------

local frame = CreateFrame("Frame")
local handlers = {
	ADDON_LOADED = function(name)
		if name ~= ADDON_NAME then return end
		Core.Prune(Loot.DB(), Loot.OwnSync(), now())
	end,
	PLAYER_LOGIN = function()
		state.since = now()
		local m = K.Member()
		if m then Core.PruneMember(m, now()) end
		-- An officer's addon with Sidekick has the orders in its own data: it tells what changed once the guild is known.
		after(NOTICE_AFTER, function()
			local mm = K.Member()
			if mm and G.Keeps() then notices(K.View(), mm) end
		end)
		if type(C_Timer) == "table" and type(C_Timer.NewTicker) == "function" and not K.ticker then
			K.ticker = safe(C_Timer.NewTicker, TICK, tick)
		end
	end,
}
for event in pairs(handlers) do pcall(frame.RegisterEvent, frame, event) end
frame:SetScript("OnEvent", function(_, event, ...) handlers[event](...) end)
