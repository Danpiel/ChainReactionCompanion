-- The loot rolls for everyone in the raid (docs/loot.md, «Окно добычи у всех в рейде»). The master looter's addon (the
-- guild master's or an officer's: LootGame.lua) tells the group what the boss dropped (L), when the rolls for an item
-- open (V) and how they ended (E), and who got it (G). Every other addon in the group shows that in a window of its own
-- (RollUI.lua): the drop with the reserves, and during the rolls buttons for main spec, off spec and pass. The window
-- opens by itself only for news that concern the player (a drop with their reserve, rolls they have buttons in, an
-- item they won); any other news only refreshes it when it is open. A button
-- rolls with the game's own roll (RandomRoll: 1-100 main spec and SR, 1-99 off spec), so the number is the server's,
-- the chat shows it as before and the master looter's addon reads it from there; the addon also whispers the choice
-- (C), so the master looter's window shows who passed. Only messages from an officer in the player's group count. The
-- messages go through SignupGame.lua (G.On, G.Send); what they carry is CommCore.lua's.
local _, addon = ...
local Core, Comm, Loot, G, L = addon.LootCore, addon.Comm, addon.Loot, addon.Signup, addon.L
local R = {}
addon.Roll = R

local LIST_KEEP = 15 * 60 -- seconds a drop list is kept without news
local LOST_AFTER = 15 -- seconds past their end the rolls wait for the master looter's result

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
local function fold(name)
	return Core.Fold(name)
end
local function nameOf(sender)
	return addon.SignupCore.Name(sender) or sender
end
local function ui(method, ...)
	local U = addon.RollUI
	if U and type(U[method]) == "function" then return U[method](...) end
end
local function refresh()
	ui("Refresh")
end

-- myKey is the player's folded name ("" before the game knows it).
local function myKey()
	local n = safe(UnitName, "player")
	return type(n) == "string" and not secret(n) and fold(n) or ""
end

-- State ----------------------------------------------------------------------------------------------------------------

-- list: the drop the master looter's addon told of: { id, from, by, title, at, items = { { id, mode ("hr", "sr",
-- "open"), names (reservers here), item, state ("roll", "win", "tie", "none", "cancel", "hr", "given"), winners,
-- kind, value, winner } } }. roll: the rolls under way or just ended: { id, from, by, item, mode, kind, seconds, ends,
-- session (LootCore's, fed by the chat's roll lines), choice (the player's), outcome ({ outcome, kind, value,
-- winners }), ended, given ({ name, kind }) }.
R.list, R.roll = nil, nil

-- The master looter's side ---------------------------------------------------------------------------------------------

local seq
local function nextID()
	seq = (seq or (now() % 100000) * 10) + 1
	return seq
end

-- groupChannel is the addon channel of the player's group: RAID, PARTY, or nil alone.
local function groupChannel()
	if safe(IsInRaid) then return "RAID" end
	if safe(IsInGroup) then return "PARTY" end
end

local function broadcast(payload)
	local channel = groupChannel()
	return channel ~= nil and G.Send(payload, channel)
end

-- Opened tells the group the rolls for an item are open (LootGame's Start and Reroll): s the session (it gets its id
-- here), eligible the names that may roll (nil: anyone), plus the +1 by folded name, present the group by folded name.
function R.Opened(s, seconds, eligible, plus, present)
	s.id = nextID()
	local named = {}
	for key, n in pairs(plus or {}) do
		if type(n) == "number" and n > 0 and present and present[key] then named[present[key]] = n end
	end
	return broadcast(Comm.RollStart({ id = s.id, item = s.item.id, mode = s.mode, kind = s.kind, seconds = seconds,
		eligible = eligible, plus = named }))
end

-- Ended tells the group how an item's rolls ended: s the session (nil for an item not rolled), res its Result (or a
-- lone reserver's win), item (s's when nil), outcome (cancel or hr; else from res: win, tie or none).
function R.Ended(s, res, item, outcome)
	item = item or (s and s.item)
	if not item then return false end
	if not outcome then
		outcome = (not res or #(res.winners or {}) == 0) and "none" or res.tie and "tie" or "win"
	end
	return broadcast(Comm.RollEnd(s and s.id or 0, item.id, outcome, res and res.kind, res and res.roll,
		res and res.winners))
end

function R.Given(item, name, kind)
	return broadcast(Comm.Given(item.id, name, kind))
end

-- Dropped tells the group what the boss dropped (LootGame's loot window): each item with how it goes and its
-- reservers here. The same loot again within five minutes is not told twice.
function R.Dropped(items)
	local raid, present = Loot.Raid(), Loot.Present()
	local ids, out = {}, {}
	for _, it in ipairs(items) do
		local plan = Core.Plan(raid, it.id, present)
		out[#out + 1] = { id = it.id, mode = plan.mode == "hr" and "hr" or plan.mode,
			names = plan.winner and { plan.winner } or plan.eligible or {} }
		ids[#ids + 1] = it.id
	end
	local key = table.concat(ids, ":")
	if key == "" or R.sent and R.sent.key == key and now() - R.sent.at < 300 then return false end
	R.sent = { key = key, at = now() }
	return broadcast(Comm.LootList(nextID(), raid and raid.title, out))
end

-- Everyone's side ------------------------------------------------------------------------------------------------------

-- trusted says a message about the loot comes from the guild master or an officer in the player's group.
local function trusted(sender)
	return G.IsOfficerName(sender) and Loot.Present()[fold(sender)] ~= nil
end

-- Enabled says the window opens by itself (the settings' switch, on by default).
function R.Enabled()
	return Loot.DB().Settings.RollWindow ~= false
end

-- show opens the window, with the setting on, when mine says the news concern the player; it refreshes anyway.
local function show(mine)
	if mine and R.Enabled() then ui("Show") end
	refresh()
end

-- named says the player is among names.
local function named(names)
	local me = myKey()
	for _, n in ipairs(names or {}) do
		if me ~= "" and fold(n) == me then return true end
	end
	return false
end

-- Item is an item as the window shows it: { id, link (nil until the game knows the item), name }.
function R.Item(id)
	local name, link = safe(GetItemInfo, id)
	if type(link) ~= "string" or secret(link) then
		link = nil
		if type(C_Item) == "table" then safe(C_Item.RequestLoadItemDataByID, id) end
	end
	if type(name) ~= "string" or secret(name) then name = nil end
	if not name then
		local m = G.Member()
		for _, raid in ipairs(m and m.Raids or {}) do name = name or Core.ItemName(raid, id) end
		local sync = Loot.SiteSync()
		for _, raid in ipairs(sync and sync.raids or {}) do name = name or Core.ItemName(raid, id) end
	end
	return { id = id, link = link, name = name or string.format(L.ITEM, id) }
end

-- entry is the drop list's row of an item: the first not given yet.
local function entry(id)
	for _, it in ipairs(R.list and R.list.items or {}) do
		if it.id == id and it.state ~= "given" then return it end
	end
end

local function onList(sender, msg)
	if not trusted(sender) then return end
	local items = {}
	for _, it in ipairs(msg.items) do
		items[#items + 1] = { id = it.id, mode = it.mode, names = it.names, item = R.Item(it.id) }
	end
	R.list = { id = msg.id, from = sender, by = nameOf(sender), title = msg.title, items = items, at = now() }
	local mine = false
	for _, it in ipairs(items) do mine = mine or named(it.names) end
	show(mine)
end

local function onStart(sender, msg)
	if not trusted(sender) then return end
	local item, plus = R.Item(msg.item), {}
	for name, n in pairs(msg.plus) do plus[fold(name)] = n end
	-- Below epic the +1 do not count (the master looter's addon sends none then): the window shows none.
	local s = Core.NewSession({ item = item, mode = msg.mode, kind = msg.rollKind,
		eligible = #msg.eligible > 0 and msg.eligible or nil, plus = plus, ends = now() + msg.seconds,
		free = not Core.CountsPlus(Loot.Quality(item)) })
	R.roll = { id = msg.id, from = sender, by = nameOf(sender), item = item, mode = msg.mode, kind = msg.rollKind,
		seconds = msg.seconds, ends = s.ends, session = s }
	local e = entry(msg.item)
	if e then e.state = "roll" end
	if R.list then R.list.at = now() end
	show(next(R.Options()) ~= nil)
end

local function onEnd(sender, msg)
	if not trusted(sender) then return end
	local e = entry(msg.item)
	if e then e.state, e.winners, e.kind, e.value = msg.outcome, msg.winners, msg.rollKind, msg.value end
	local outcome = { outcome = msg.outcome, kind = msg.rollKind, value = msg.value, winners = msg.winners }
	local r = R.roll
	if r and msg.id ~= 0 and r.id == msg.id and fold(r.from) == fold(sender) then
		r.session.closed, r.outcome, r.ended = true, outcome, now()
	elseif msg.id == 0 then
		-- An item not rolled (a lone reserver's, a hard reserve): its result alone.
		local item = R.Item(msg.item)
		local s = Core.NewSession({ item = item, mode = "sr" })
		s.closed = true
		R.roll = { id = 0, from = sender, by = nameOf(sender), item = item, mode = msg.outcome == "hr" and "hr" or "sr",
			session = s, outcome = outcome, ended = now() }
	end
	if R.list then R.list.at = now() end
	show(msg.outcome == "win" and named(msg.winners))
end

local function onGiven(sender, msg)
	if not trusted(sender) then return end
	local e = entry(msg.item)
	if e then e.state, e.winner, e.kind = "given", msg.name, msg.rollKind end
	local r = R.roll
	if r and r.item.id == msg.item and r.session.closed then r.given = { name = msg.name, kind = msg.rollKind } end
	show(named({ msg.name }))
end

-- Expire closes rolls whose result never came (the master looter gone) and forgets a drop list without news.
function R.Expire()
	local r, t = R.roll, now()
	if r and not r.session.closed and t > (r.ends or 0) + LOST_AFTER then
		r.session.closed, r.outcome, r.ended = true, { outcome = "lost", winners = {} }, t
	end
	if R.list and t - R.list.at > LIST_KEEP and not (R.roll and not R.roll.session.closed) then R.list = nil end
end

-- Options are the player's buttons in the rolls under way: { ms, os, pass } when anyone rolls, { sr, pass } for a
-- reserver in the SR rolls, { reroll, pass } for one of those tied; none once the player chose or rolled (by hand
-- too), or when the rolls are not theirs.
function R.Options()
	local r = R.roll
	if not r or r.session.closed or r.choice then return {} end
	local me = myKey()
	if me == "" or r.session.by[me] then return {} end
	if r.mode == "open" then return { ms = true, os = true, pass = true } end
	if r.session.eligible and not r.session.eligible[me] then return {} end
	if r.mode == "sr" then return { sr = true, pass = true } end
	return { reroll = true, pass = true }
end

-- Mine is the player's part in the rolls: { eligible (the rolls are theirs), choice, roll (theirs from the chat) }.
function R.Mine()
	local r = R.roll
	if not r then return {} end
	local me = myKey()
	local rolled = r.session.by[me]
	return { eligible = r.mode == "open" or not r.session.eligible or r.session.eligible[me] ~= nil,
		choice = r.choice or rolled and rolled.kind, roll = rolled and rolled.roll }
end

-- Choose answers the rolls: ms and sr roll 1-100, os 1-99, reroll the tied kind's range, pass nothing. The choice goes
-- to the master looter's addon by whisper. false when the player has no such button.
function R.Choose(choice)
	local r = R.roll
	if not R.Options()[choice] then return false end
	if choice ~= "pass" then
		local os = choice == "os" or choice == "reroll" and r.kind == "os"
		if type(RandomRoll) ~= "function" or not pcall(RandomRoll, 1, os and Core.OS_RANGE or Core.MS_RANGE) then
			Loot.Print(os and L.RW_ROLL_BY_HAND_OS or L.RW_ROLL_BY_HAND)
			return false
		end
	end
	r.choice = choice
	G.Send(Comm.Choice(r.id, choice), "WHISPER", r.from)
	refresh()
	return true
end

-- Back takes a pass back: the buttons are there again while the rolls last. A roll after it counts, as the master
-- looter's addon goes by the chat (Session:Passed).
function R.Back()
	local r = R.roll
	if not r or r.session.closed or r.choice ~= "pass" then return false end
	r.choice = nil
	refresh()
	return true
end

-- OnRoll reads a roll line of the chat into the rolls under way, as the master looter's addon does.
function R.OnRoll(line)
	local r = R.roll
	if not r or r.session.closed or not Loot.parse or secret(line) then return end
	local name, roll, low, high = Loot.parse(line)
	if not name then return end
	r.session:Add(name, roll, low, high)
	refresh()
end

-- Messages and events ----------------------------------------------------------------------------------------------------

local GROUP = { RAID = true, PARTY = true }
G.On("L", GROUP, onList, Comm.ParseLootList)
G.On("V", GROUP, onStart)
G.On("E", GROUP, onEnd)
G.On("G", GROUP, onGiven)
G.On("C", { WHISPER = true }, function(sender, msg) Loot.OnChoice(nameOf(sender), msg.id, msg.choice) end)

-- An item's name came from the server: the rows that had only its number get its link.
local function itemInfo()
	local changed = false
	local function fix(it)
		if it and not it.link then
			local fresh = R.Item(it.id)
			if fresh.link then
				it.link, it.name, changed = fresh.link, fresh.name, true
			end
		end
	end
	for _, e in ipairs(R.list and R.list.items or {}) do fix(e.item) end
	if R.roll then fix(R.roll.item) end
	if changed then refresh() end
end

local frame = CreateFrame("Frame")
local handlers = { CHAT_MSG_SYSTEM = R.OnRoll, GET_ITEM_INFO_RECEIVED = itemInfo }
for event in pairs(handlers) do pcall(frame.RegisterEvent, frame, event) end
frame:SetScript("OnEvent", function(_, event, ...) handlers[event](...) end)
