-- Raid signups in the game (docs/raid.md, «Запись на рейды в игре»). A member signs up for the guild's coming raids in
-- the window's "My signup", with the spec and the soft reserves; their addon hands the signup to an officer's addon online, which
-- keeps it for CR Sidekick (ChainReactionCompanionDB.loot.Signups) and acknowledges it. Members have no Sidekick,
-- so the raids reach them the same way: a member's addon asks in the guild channel, an officer's addon that has the
-- site's data (LootSync.lua) answers by whisper, and the member's addon keeps what came for when nobody is online. An
-- officer coming online says so in the guild channel, and what waits goes to it. An officer's own signup goes straight
-- into its records, and so does one of their other characters on the same computer (G.Keeps). After a login or a
-- reload, a coming raid the player has not answered opens its signup by itself once the game is quiet (G.Prompt). Each opening of the window asks for newer raids (G.Check). Officers' addons give
-- each other the site's raids whole when one has newer ones (O, U): the master looter then has reserves that came
-- after their own last /reload, even without a Sidekick of their own. With no officer online, a member's addon may
-- pass on the raids an officer sent it (h, W), named as such in the view; an officer's always come first. The
-- messages of the loot rolls (RollGame.lua) go the same way (G.On, G.Send). The messages are CommCore.lua's, the rules
-- SignupCore.lua's, the view MemberUI.lua's. None of the client's addon message calls is verified on WoW Forever: each one is checked for
-- existence and called under pcall.
local ADDON_NAME, addon = ...
local Core, Comm, LootCore, Loot, L = addon.SignupCore, addon.Comm, addon.LootCore, addon.Loot, addon.L
local G = {}
addon.Signup = G

local ASK_AFTER, HELLO_AFTER = 12, 10 -- seconds after login: a member's addon asks, an officer's says it is online
local GATHER = 2 -- seconds the answers to an ask are gathered before the raids are asked of the best officer
local ACK_WAIT = 20 -- seconds a signup waits for an acknowledgement before it goes again
local RETRY_MAX = 300 -- the longest wait between two tries of a signup
local ASK_IDLE = 300 -- seconds between asks of the guild while signups wait and no officer is known
local OPEN_EVERY = 30 -- seconds: an opening of the window asks for newer raids at most this often
local REFRESH_EVERY = 10 -- "Ask again" works at most this often
local PEER_MARGIN = 60 -- seconds another's data must be newer than this addon's before it is asked for
local PEER_EVERY = 30 -- an officer's addon asks another's for the raids whole, and answers it, at most this often
local RELAY_FRESH = 6 * 3600 -- a member's addon passes on raids an officer sent it at most this long ago
local RELAY_EVERY = 60 -- and answers the same member at most this often
local ANSWER_EVERY = 10 -- an officer's addon says hello to the same member at most this often
local REPLY_EVERY = 3 -- and sends them the raids at most this often
local DEBOUNCE = 2 -- seconds after a member's last change before the signup goes: a few clicks go as one
local TICK = 5 -- seconds between looks at what waits
local MISSES = 2 -- signups an officer left unanswered before a member's addon stops counting on it
local QUIET = 10 -- seconds the game's "no player named" line is hidden after the addon whispered that name
local SETTLE = 5 -- seconds after a loading screen or a fight before the signup may open by itself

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
-- clock is the game's running time in seconds, with fractions, for the pace of the messages.
local function clock()
	return safe(GetTime) or now()
end
local function after(sec, fn)
	if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
		C_Timer.After(sec, fn)
		return true
	end
	return false
end
local function fold(name)
	return LootCore.Fold(name)
end
local function refresh()
	Loot.Refresh()
end
local function say(msg)
	if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage(L.SIGNUP_PREFIX .. msg) end
end

-- State --------------------------------------------------------------------------------------------------------------

local inbox, outbox = Comm.NewInbox(), Comm.NewOutbox(Comm.BURST, Comm.RATE)
local roster, rosterAsked = {}, 0 -- the guild: folded name → { name, rank, level, class, online }
-- A member's side: the officers online with the site's raids, folded name → { sender, name, generated, seen, misses }.
local officers = {}
local unheard = {} -- hellos from senders not in the roster yet, read again when it comes
local hellos, replies = {}, {} -- an officer's side: folded name → when it last said hello to them, sent them the raids
-- Officers between themselves: the officers online with the site's raids (folded name → { sender, name, generated,
-- seen }), when this addon last asked each for the raids whole and last sent them to each.
local peers, peerAsked, peerReplies = {}, {}, {}
-- A member's side, with no officer online: members whose raids are newer (folded name → { sender, name, generated,
-- officer, at, seen }) and when this addon last offered its own to each.
local relays, relayHellos = {}, {}
local whispered = {} -- folded name → when the addon last whispered them
local state = { asked = 0, refreshed = 0, replied = false, gathering = false, announced = false, opened = 0 }
-- The signup that opens by itself: due (raids came that it may open for), prompted (it opened, or the player opened
-- the view, in this session), settled (the game's running time from which it may open).
state.due, state.prompted, state.settled = false, false, nil
local msgID, pumping

-- Sending --------------------------------------------------------------------------------------------------------------

local function registerPrefix()
	local fn = C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix or RegisterAddonMessagePrefix
	if type(fn) == "function" then pcall(fn, Comm.PREFIX) end
end
registerPrefix()

local function rawSend(frame, channel, target)
	local fn = C_ChatInfo and C_ChatInfo.SendAddonMessage or SendAddonMessage
	if type(fn) ~= "function" then return "failed" end
	if channel == "WHISPER" then whispered[fold(target)] = now() end
	local ok, res = pcall(fn, Comm.PREFIX, frame, channel, target)
	return Comm.Result(ok, res, type(Enum) == "table" and Enum.SendAddonMessageResult or nil)
end

-- pump sends what the pace allows and comes back when more may go.
local function pump()
	pumping = false
	local wait = outbox:Pump(clock(), rawSend)
	if wait then pumping = after(math.max(0.2, wait), pump) end
end

-- send queues a message for a channel ("GUILD", "WHISPER" with target) in frames the chat takes.
local function send(payload, channel, target)
	msgID = ((msgID or now() % 1000 * 1000) + 1) % 1679616
	local frames = Comm.Frames(Comm.Base36(msgID), payload)
	if not frames then return false end
	outbox:Push(frames, channel, target)
	if not pumping then pump() end
	return true
end

-- The guild roster -----------------------------------------------------------------------------------------------------

-- AskRoster asks the server for a fresh guild roster (GUILD_ROSTER_UPDATE follows), at most every 10 seconds.
function G.AskRoster()
	if not safe(IsInGuild) or now() - rosterAsked < 10 then return end
	rosterAsked = now()
	if C_GuildInfo and type(C_GuildInfo.GuildRoster) == "function" then
		safe(C_GuildInfo.GuildRoster)
	else
		safe(GuildRoster)
	end
end

local function number(v)
	return type(v) == "number" and not secret(v) and v or nil
end

-- ReadRoster reads the guild roster: rank (0 the guild master, 1 the officers), level, class and whether each is
-- online (GetGuildRosterInfo's 3rd, 4th, 11th and 9th values). An officer gone offline is no longer counted on.
function G.ReadRoster()
	local out, n = {}, 0
	for i = 1, safe(GetNumGuildMembers) or 0 do
		local name, _, rank, level, _, _, _, _, online, _, class = safe(GetGuildRosterInfo, i)
		if type(name) == "string" and not secret(name) and name ~= "" then
			out[fold(name)] = { name = name, rank = number(rank), level = number(level),
				class = type(class) == "string" and not secret(class) and class or nil, online = online and true or false }
			n = n + 1
		end
	end
	if n == 0 then return end
	roster = out
	for key in pairs(officers) do
		if roster[key] and not roster[key].online then officers[key] = nil end
	end
end

local function entry(sender)
	return roster[fold(sender)]
end

local function officerEntry(sender)
	local e = entry(sender)
	return e and e.rank ~= nil and e.rank <= 1 and e or nil
end

-- RosterEntry is a guild member's entry by the player's roster ({ name, rank, level, class, online }; nil: not in it),
-- RosterKnown says the roster has been read: the craft orders (CraftGame.lua) check their senders by it.
function G.RosterEntry(name)
	return entry(name)
end

function G.RosterKnown()
	return next(roster) ~= nil
end

-- The player ------------------------------------------------------------------------------------------------------------

local function myName()
	local n = safe(UnitName, "player")
	return type(n) == "string" and not secret(n) and Core.Name(n) or nil
end

local function isMe(sender)
	local me = myName()
	return me ~= nil and fold(sender) == fold(me)
end

-- CharKey is the player's character as the member's data keeps it: "Name-Realm".
function G.CharKey()
	local n = safe(UnitName, "player")
	if type(n) ~= "string" or secret(n) or n == "" then return nil end
	local r = safe(GetRealmName)
	return type(r) == "string" and not secret(r) and r ~= "" and n .. "-" .. r or n
end

-- Member is the player's own signup data (SignupCore.Member); nil before the game knows the player.
function G.Member()
	local key = G.CharKey()
	if not key then return nil end
	if type(ChainReactionCompanionDB) ~= "table" then ChainReactionCompanionDB = {} end
	return Core.Member(ChainReactionCompanionDB, key)
end

-- Keeps says the player's addon goes by its own site data (LootSync.lua) and keeps the player's own signups and craft
-- orders itself, for the CR Sidekick of this computer to upload: the character is in the site's guild and is the guild
-- master or an officer, or another character of one (an officer's Sidekick wrote the data, SignupCore.FromOfficer).
-- Raids another officer's addon gave do not count.
function G.Keeps()
	local sync = Loot.OwnSync()
	if not sync or not (Loot.IsOfficer() or Core.FromOfficer(sync)) then return false end
	local guild = safe(GetGuildInfo, "player")
	if type(guild) ~= "string" or secret(guild) then return false end
	return type(sync.guild) ~= "string" or sync.guild == "" or sync.guild == guild
end

-- IsRelay says the player's addon also takes other members' signups and orders and tells them the raids: Keeps, and
-- the character is the guild master or an officer, as the members' addons trust no one else.
function G.IsRelay()
	return Loot.IsOfficer() and G.Keeps()
end

-- CanSignUp says whether the player may sign up: in a guild and at the raids' level; else false and why ("guild",
-- "level").
function G.CanSignUp()
	if not safe(IsInGuild) then return false, "guild" end
	local level = number(safe(UnitLevel, "player"))
	if level and level < Core.LEVEL then return false, "level" end
	return true
end

-- An officer's side ------------------------------------------------------------------------------------------------------

local function coming(sync)
	local n = 0
	for _, raid in ipairs(sync and sync.raids or {}) do
		if raid.status ~= "done" then n = n + 1 end
	end
	return n
end

local function hello()
	local sync = Loot.EditedSync()
	return Comm.Hello(sync.generated, coming(sync))
end

-- Announce says in the guild channel that this addon has the site's raids, so the members' addons ask it for them and
-- send it what waits: once a login (a /reload is one).
function G.Announce()
	if state.announced or not G.IsRelay() then return false end
	state.announced = true
	return send(hello(), "GUILD")
end

-- recent says target was answered within every seconds (and notes the answer now when not).
local function recent(log, sender, every)
	local key, t = fold(sender), now()
	if log[key] and t - log[key] < every then return true end
	log[key] = t
	return false
end

-- myGenerated is the time of the site's data this addon has (its own or another officer's), 0 without any.
local function myGenerated()
	local sync = Loot.SiteSync()
	return sync and sync.generated or 0
end

-- relayable says the player's addon may pass its raids on to a member: raids an officer sent it directly within
-- RELAY_FRESH, newer than the asker's (generated).
local function relayable(m, generated)
	return m ~= nil and m.Relay == nil and m.From ~= nil and (m.At or 0) >= now() - RELAY_FRESH and #m.Raids > 0
		and (m.Generated or 0) > (generated or 0) + PEER_MARGIN
end

-- onAsk answers an ask: an officer's addon with Sidekick says hello. Any other answers only when its raids from an
-- officer are newer than the asker's, a moment later at random, so a guild's answers do not come at once: the asker
-- takes them only if no officer answers.
local function onAsk(sender, msg)
	if G.IsRelay() then
		if recent(hellos, sender, ANSWER_EVERY) then return end
		return send(hello(), "WHISPER", sender)
	end
	local m = G.Member()
	if not entry(sender) or not relayable(m, msg.generated) or recent(relayHellos, sender, RELAY_EVERY) then return end
	local function go() send(Comm.MemberHello(m.Generated, m.From, m.At), "WHISPER", sender) end
	if not after(0.3 + math.random() * 1.5, go) then go() end
end

-- onRequest sends a member the coming raids and their own answer in each, leaving out the raids their addon has.
-- Only to a guild member.
-- relayRequest answers a member's request with the raids an officer sent this addon (no officer's addon: its own
-- answers are not known here).
local function relayRequest(sender, msg)
	local m = G.Member()
	if not entry(sender) or not relayable(m, 0) then return end
	if outbox:Queued(sender) > 1 or recent(replies, sender, RELAY_EVERY) then return end
	send(Comm.Relayed(m.Raids, msg.have, m.Generated, m.From, m.At, msg.people), "WHISPER", sender)
end

local function onRequest(sender, msg)
	if not G.IsRelay() then return relayRequest(sender, msg) end
	if not entry(sender) then return G.AskRoster() end
	if outbox:Queued(sender) > 1 or recent(replies, sender, REPLY_EVERY) then return end
	local sync = Loot.EditedSync()
	local raids = Core.View(sync, Loot.DB(), Core.Name(sender), msg.people and Loot.Sync() or nil)
	send(Comm.Reply(raids, msg.have, sync.generated, Core.Uploaded(sync), msg.people), "WHISPER", sender)
end

-- onSignup keeps a member's signup for Sidekick. The character is the message's sender, never a name in the message,
-- and must be in the guild roster; the raid must be in the site's data and not done; a signup giving a reserve back
-- must come after the cooldown since the member's last change (SignupCore.Cooldown). The member's addon is told
-- either way. Without a roster yet nothing is said: their addon tries again.
local function onSignup(sender, msg)
	if not G.IsRelay() then return end
	local e = entry(sender)
	if not e and next(roster) == nil then return G.AskRoster() end
	local name = Core.Name(sender)
	local sync = Loot.EditedSync()
	local su, why = Core.Check(msg, name, e, sync)
	if su and Core.Cooldown(su, LootCore.RaidByID(sync, su.Raid), Loot.DB(), sync) > 0 then su, why = nil, "cooldown" end
	if not su then
		send(Comm.Refuse(msg.raid, msg.at, why), "WHISPER", sender)
		return
	end
	local rec, changed = Core.Put(Loot.DB(), su, myName() or "", now())
	send(Comm.Ack(su.Raid, su.At, rec.Changed), "WHISPER", sender)
	if changed then
		local raid = LootCore.RaidByID(Loot.SiteSync(), su.Raid)
		say(string.format(L.SIGNUP_TAKEN, name, raid and raid.title or "?", L.ANSWERS[su.Status]))
		refresh()
	end
end

-- A member's side ---------------------------------------------------------------------------------------------------------

-- Best is the officer online with the newest site data (of equal ones the one heard last); nil when none is known.
function G.Best()
	local best
	for key, o in pairs(officers) do
		local e = roster[key]
		if not (e and not e.online) then
			local g, bg = o.generated or 0, best and best.generated or 0
			if not best or g > bg or g == bg and o.seen > best.seen then best = o end
		end
	end
	return best
end

local function heard(sender, generated)
	local key = fold(sender)
	local o = officers[key] or { misses = 0 }
	o.sender, o.name, o.seen = sender, Core.Name(sender), now()
	if generated then o.generated = generated end
	officers[key] = o
	-- A message is proof they are online, whatever an older roster said.
	if roster[key] then roster[key].online = true end
	return o
end

-- Ask asks the guild channel which officers online have the site's raids, at most every gap seconds.
function G.Ask(gap)
	if G.Keeps() or not safe(IsInGuild) then return false end
	if now() - state.asked < (gap or ASK_IDLE) then return false end
	state.asked = now()
	local m = G.Member()
	return send(Comm.Ask(m and m.Generated or 0), "GUILD")
end

-- request is the request for the raids, naming those the player's addon has and their line-ups; m nil: for everything.
local function request(m)
	local have, people = {}, {}
	for _, raid in ipairs(m and m.Raids or {}) do
		if type(raid.id) == "number" and type(raid.hash) == "string" then have[raid.id] = raid.hash end
		if type(raid.id) == "number" and type(raid.teamHash) == "string" then people[raid.id] = raid.teamHash end
	end
	return Comm.Request(have, people)
end

-- Request asks the best officer online for the raids.
function G.Request()
	local o, m = G.Best(), G.Member()
	if not o or not m then return false end
	return send(request(m), "WHISPER", o.sender)
end

-- gather waits a moment for the hellos an ask brings before asking the best of them for the raids.
local function gather()
	if state.gathering then return end
	state.gathering = true
	local function go()
		state.gathering = false
		G.Request()
	end
	if not after(GATHER, go) then go() end
end

-- Flush sends the player's signups that are due to the best officer online; with none known, the guild is asked who
-- is online.
function G.Flush()
	if G.Keeps() then return end
	local m = G.Member()
	if not m then return end
	local t, due = now(), {}
	for _, p in pairs(m.Pending) do
		if p.State == "pending" and p.Status and (p.Next or 0) <= t then due[#due + 1] = p end
	end
	if #due == 0 then return end
	local o = G.Best()
	if not o then
		G.Ask(ASK_IDLE)
		return
	end
	local byID = {}
	for _, raid in ipairs(m.Raids) do byID[raid.id] = raid end
	for _, p in ipairs(due) do
		send(Comm.Signup(Core.Outgoing(p, byID[p.Raid])), "WHISPER", o.sender)
		p.Tries = (p.Tries or 0) + 1
		p.Sent, p.To = t, o.name
		p.Next = t + math.min(RETRY_MAX, ACK_WAIT * 2 ^ (p.Tries - 1))
	end
	refresh()
end

-- handedTo says one of the player's signups is kept by the officer sender (not on the site yet).
local function handedTo(m, sender)
	for _, p in pairs(m.Pending) do
		if p.State == "handed" and fold(p.Officer) == fold(sender) then return true end
	end
	return false
end

-- Officers between themselves ---------------------------------------------------------------------------------------

-- PeerRequest asks the officer online with the newest site data for the raids whole, when theirs is newer than this
-- addon's by PEER_MARGIN: the parts this addon has come back as their hashes only.
function G.PeerRequest()
	if not Loot.IsOfficer() then return false end
	local best
	for key, p in pairs(peers) do
		local e = roster[key]
		if not (e and not e.online) and (not best or p.generated > best.generated) then best = p end
	end
	if not best or best.generated <= myGenerated() + PEER_MARGIN then return false end
	if recent(peerAsked, best.sender, PEER_EVERY) then return false end
	local have, sync = {}, Loot.SiteSync()
	for _, raid in ipairs(sync and sync.raids or {}) do have[raid.id] = Comm.PeerHashes(raid) end
	return send(Comm.PeerRequest(have), "WHISPER", best.sender)
end

-- peerHeard notes another officer's hello: with newer data, the raids whole are asked for once the hellos of a moment
-- are in.
local function peerHeard(sender, generated)
	peers[fold(sender)] = { sender = sender, name = Core.Name(sender), generated = generated or 0, seen = now() }
	if (generated or 0) <= myGenerated() + PEER_MARGIN or state.peerGathering then return end
	state.peerGathering = true
	local function go()
		state.peerGathering = false
		G.PeerRequest()
	end
	if not after(GATHER, go) then go() end
end

-- AskPeers asks the guild channel which officers online have the site's raids (their addons say hello by whisper), at
-- most every PEER_EVERY seconds: an officer's addon then takes newer raids from them.
function G.AskPeers()
	if not Loot.IsOfficer() or not safe(IsInGuild) or now() - (state.peerAsked or 0) < PEER_EVERY then return false end
	state.peerAsked = now()
	return send(Comm.Ask(myGenerated()), "GUILD")
end

-- onPeerRequest sends another officer the site's raids whole (those not done, and the last two days' done ones),
-- leaving out the parts they have. Only an addon with Sidekick answers, only to an officer.
local function onPeerRequest(sender, msg)
	if not G.IsRelay() or not officerEntry(sender) then return end
	if outbox:Queued(sender) > 1 or recent(peerReplies, sender, PEER_EVERY) then return end
	local sync = Loot.SiteSync()
	send(Comm.PeerReply(LootCore.PeerRaids(sync, now()), msg.have, sync.generated), "WHISPER", sender)
end

-- onPeerReply takes the raids another officer's addon sent, when newer than this addon's: the loot rolls and the
-- members' raids go by them from now on (Loot.TakePeer). A part it named and this addon no longer has: everything
-- again, once that addon answers again.
local function onPeerReply(sender, msg)
	if not Loot.IsOfficer() or not officerEntry(sender) then return end
	if msg.missing then
		local function again() send(Comm.PeerRequest({}), "WHISPER", sender) end
		if not after(PEER_EVERY + 1, again) then again() end
		return
	end
	if msg.generated <= myGenerated() then return end
	local name = Core.Name(sender)
	Loot.TakePeer({ generated = msg.generated, raids = msg.raids, from = name, at = now() })
	Loot.Print(string.format(L.PEER_TOOK, name or "?", Loot.Date(msg.generated)))
end

-- onHello notes an officer online with the site's raids: what waits goes to it now, and the raids are asked for when
-- none came yet in this session, its data is newer, or it keeps one of the player's signups (back from a reload or a
-- crash, it may have lost it: its reply tells). Only an officer by the player's guild roster counts. An officer's
-- addon also takes the raids whole from it when they are newer (peerHeard).
local helloListeners = {}

-- OnHello adds fn(sender), told of each hello from an officer's addon with Sidekick that a member's addon counts on:
-- the craft orders waiting go to it too (CraftGame.lua).
function G.OnHello(fn)
	helloListeners[#helloListeners + 1] = fn
end

local function onHello(sender, msg)
	if not entry(sender) then
		unheard[fold(sender)] = { sender = sender, msg = msg }
		return G.AskRoster()
	end
	if not officerEntry(sender) then return end
	if Loot.IsOfficer() then peerHeard(sender, msg.generated) end
	if G.Keeps() then return end
	heard(sender, msg.generated)
	for _, fn in ipairs(helloListeners) do fn(sender) end
	local m = G.Member()
	if not m then return end
	for _, p in pairs(m.Pending) do
		if p.State == "pending" then p.Next = nil end
	end
	G.Flush()
	if not state.replied or msg.generated > (m.Generated or 0) or handedTo(m, sender) then gather() end
	refresh()
end

-- A member's side, with no officer online ---------------------------------------------------------------------------

-- RelayRequest asks the member with the newest raids for them, when no officer online answered: an officer's raids
-- always come first.
function G.RelayRequest()
	if G.Keeps() or G.Best() or state.replied then return false end
	local m, best = G.Member(), nil
	for _, r in pairs(relays) do
		if now() - r.seen < 60 and (not best or r.generated > best.generated) then best = r end
	end
	if not m or not best or best.generated <= (m.Generated or 0) then return false end
	return send(request(m), "WHISPER", best.sender)
end

-- onMemberHello notes a member whose raids from an officer are newer than the player's; once the answers of a moment
-- are in, and no officer answered, they are asked for.
local function onMemberHello(sender, msg)
	if G.Keeps() or not entry(sender) then return end
	local m = G.Member()
	if not m or msg.generated <= (m.Generated or 0) then return end
	relays[fold(sender)] = { sender = sender, name = Core.Name(sender), generated = msg.generated,
		officer = msg.officer, at = msg.at, seen = now() }
	if state.relayGathering then return end
	state.relayGathering = true
	local function go()
		state.relayGathering = false
		G.RelayRequest()
	end
	if not after(GATHER + 1, go) then go() end
end

-- onRelayed keeps the raids a member passed on, named in the view as theirs and the officer's they came from; never
-- over an officer's of this session, and never older ones.
local function onRelayed(sender, msg)
	if not entry(sender) or state.replied or G.Best() then return end
	local m = G.Member()
	if not m or msg.generated <= (m.Generated or 0) then return end
	if msg.missing then
		local function again() send(request(), "WHISPER", sender) end
		if not after(RELAY_EVERY + 1, again) then again() end
		return
	end
	Core.TakeRelayed(m, msg, Core.Name(sender), now())
	refresh()
end

local function onReply(sender, msg)
	if G.Keeps() then return end
	if msg.kind == "W" then return onRelayed(sender, msg) end
	if not officerEntry(sender) then return end
	local m = G.Member()
	if not m then return end
	if msg.missing then
		-- The reply names a raid the player's addon no longer has: everything again, once the officer's addon
		-- answers this member again (REPLY_EVERY).
		local function again() send(request(), "WHISPER", sender) end
		if not after(REPLY_EVERY + 1, again) then again() end
		return
	end
	heard(sender, msg.generated)
	Core.Take(m, msg, Core.Name(sender), now())
	state.replied, state.due = true, true
	G.Flush()
	refresh()
	G.Prompt()
end

local function pendingFor(sender, msg)
	if not officerEntry(sender) then return nil end
	local m = G.Member()
	local p = m and m.Pending[msg.raid]
	if p and p.At == msg.at and p.State == "pending" then return p end
end

local function onAck(sender, msg)
	local p = pendingFor(sender, msg)
	if not p then return end
	p.State, p.Officer, p.Changed, p.Handed = "handed", Core.Name(sender), msg.changed, now()
	p.Next, p.Sent, p.Tries, p.Why = nil, nil, nil, nil
	local o = officers[fold(sender)]
	if o then o.misses = 0 end
	refresh()
end

local function onRefuse(sender, msg)
	local p = pendingFor(sender, msg)
	if not p then return end
	p.State, p.Officer, p.Why = "refused", Core.Name(sender), msg.why
	p.Next, p.Sent = nil, nil
	say(string.format(L.SIGNUP_REFUSED, p.Officer or "?", L.SIGNUP_WHY[msg.why] or msg.why))
	refresh()
end

-- The view's calls -------------------------------------------------------------------------------------------------------

-- View is what the members' view shows: { raids (SignupCore.View's, the player's answer in each), relay (the raids are
-- this addon's own site data), generated, from and at (the officer and when the raids came), officer (the best one
-- online), asking (an ask has no answer yet), pending (signups taken here that wait for a reload), member }.
function G.View()
	local m = G.Member()
	if G.Keeps() then
		local sync = Loot.EditedSync()
		local raids = Core.View(sync, Loot.DB(), myName(), Loot.Sync())
		for _, raid in ipairs(raids) do raid.here = true end
		return { relay = true, raids = raids, generated = sync.generated, member = m, pending = Loot.PendingSignups() }
	end
	return {
		raids = m and m.Raids or {}, member = m, from = m and m.From, at = m and m.At, generated = m and m.Generated,
		officer = G.Best(), asking = not state.replied and state.asked > 0 and now() - state.asked < 30,
		relayBy = m and m.Relay and m.Relay.by,
	}
end

-- DefaultSpec is the spec a signup starts with: the class's only one, else the one this character picked last; nil
-- when there is none to go by.
function G.DefaultSpec()
	local _, class = safe(UnitClass, "player")
	local keys = Core.SPECS[class] or {}
	if #keys == 1 then return keys[1] end
	local m = G.Member()
	for _, key in ipairs(keys) do
		if m and key == m.LastSpec then return key end
	end
end

-- Change changes the player's signup for a raid of the view (SignupCore.Edit: fields status, spec or item). An
-- addon with the site's data (Keeps) keeps it in its records at once; any other sends it to an officer DEBOUNCE
-- seconds after the last change, or keeps it until one is online. A spec chosen before an answer waits as a draft;
-- an answer without a spec takes DefaultSpec's, and the spec picked is the next raid's default. false and why when
-- the change is not allowed.
function G.Change(id, fields)
	local ok, why = G.CanSignUp()
	if not ok then return false, why end
	local view, raid = G.View(), nil
	for _, r in ipairs(view.raids) do
		if r.id == id then raid = r end
	end
	local m = view.member
	if not raid or not m then return false, "raid" end
	local cur = Core.Shown(m, raid)
	if fields.status and fields.status ~= "no" and not fields.spec and not cur.spec then
		fields = { status = fields.status, spec = G.DefaultSpec() }
	end
	local rec
	rec, why = Core.Edit(cur, raid, fields, G.Wait(m, raid))
	if not rec then return false, why end
	if fields.spec then m.LastSpec = fields.spec end
	rec.Raid, rec.At = id, now()
	-- A change of the reserves starts the cooldown before the next one (SignupCore.LastChange); a "no" does not.
	local changed = rec.Status ~= "no" and raid.status == "open" and not Core.SameSet(cur.reserves, rec.Reserves)
	if changed then
		if type(m.SRAt) ~= "table" then m.SRAt = {} end
		m.SRAt[id] = rec.At
	end
	if view.relay and rec.Status then
		local su = Core.Outgoing(rec, raid)
		su.Name = myName()
		if not su.Name then return false, "raid" end
		su.SRAt = changed and rec.At or cur.rec and cur.rec.SRAt or nil
		m.Pending[id] = nil
		Core.Put(Loot.DB(), su, su.Name, now())
	else
		rec.State = rec.Status and "pending" or "draft"
		rec.Next = now() + DEBOUNCE
		m.Pending[id] = rec
		if rec.Status and not view.relay then after(DEBOUNCE, G.Flush) end
	end
	refresh()
	return true
end

-- Wait is how many seconds the player still waits before giving back or swapping a reserve in a raid of the view
-- (SignupCore.Wait after LastChange); 0 when they may now.
function G.Wait(m, raid)
	return Core.Wait(Core.LastChange(m, raid), now())
end

-- Check asks for newer raids, at most every OPEN_EVERY seconds: an officer's addon asks the other officers (newer
-- raids whole come from them, peerHeard), any other the best officer online (naming the raids it has, so only the
-- changed ones come) or, with none known, the guild. The window's every opening calls it.
function G.Check()
	if now() - state.opened < OPEN_EVERY then return false end
	state.opened = now()
	local officer = Loot.IsOfficer()
	if officer then G.AskPeers() end
	if G.Keeps() then return true end
	if G.Best() then
		G.Request()
	elseif not officer then
		G.Ask(0)
	end
	return true
end

-- Opened is told the members' view is shown: newer raids are asked for (Check). The player has seen the raids then, so
-- the signup no longer opens by itself in this session.
function G.Opened()
	state.prompted = true
	G.Check()
end

-- Refresh asks for the raids again ("Ask again"): of the best officer online, or of the guild when none is known.
function G.Refresh()
	if now() - state.refreshed < REFRESH_EVERY then return false end
	state.refreshed = now()
	state.replied = false
	if G.Best() then return G.Request() end
	return G.Ask(0)
end

-- Randoms ---------------------------------------------------------------------------------------------------------------
-- A random from outside the guild tells the officer the items it reserves, and the officer enters them (SignupCore's
-- randoms; LeadUI.lua, /cr guest).

-- unitOf is the unit of a character by name among the target, the player and the group; nil when it is none of them.
local function unitOf(name)
	local key = fold(name)
	if key == "" then return nil end
	local units = { "target", "player" }
	for i = 1, 40 do units[#units + 1] = "raid" .. i end
	for i = 1, 4 do units[#units + 1] = "party" .. i end
	for _, u in ipairs(units) do
		local n = safe(UnitName, u)
		if type(n) == "string" and not secret(n) and fold(n) == key then return u end
	end
end

-- GuestClass is the class (its file name, "WARRIOR") of a character in the group or targeted, by name; nil when the
-- game does not show it.
function G.GuestClass(name)
	local u = unitOf(name)
	if not u then return nil end
	local _, class = safe(UnitClass, u)
	return type(class) == "string" and not secret(class) and Core.SPECS[class] and class or nil
end

-- TargetName is the first name of the player's target when it is another player's character; nil otherwise.
function G.TargetName()
	if not safe(UnitIsPlayer, "target") or safe(UnitIsUnit, "target", "player") then return nil end
	local n = safe(UnitName, "target")
	return type(n) == "string" and not secret(n) and Core.Name(n) or nil
end

-- member says a name is a guild member's: in the roster, the player, or signed up for the raid as no random is.
local function member(raid, name)
	if entry(name) or isMe(name) then return true end
	for _, list in ipairs({ raid.signups or {}, raid.declined or {} }) do
		for _, su in ipairs(list) do
			if not su.guest and fold(su.name) == fold(name) then return true end
		end
	end
	return false
end

-- Guest changes a random's reserves in a raid by the player's hand (SignupCore.GuestSignup): fields item (an item id,
-- taken or, when held, given back) or remove (the random leaves the raid; taken back at once when the site does not
-- have them yet). Only an officer whose addon keeps the records (IsRelay: Sidekick on this computer uploads them).
-- Returns the random's name as kept, or nil and why: "officer", "sidekick", "raid" (not in the site's data), "name"
-- (not a character's name), "guild" (a guild member's: members choose their reserves themselves), or GuestSignup's.
function G.Guest(id, name, fields)
	if not Loot.IsOfficer() then return nil, "officer" end
	if not G.IsRelay() then return nil, "sidekick" end
	local raid = LootCore.RaidByID(Loot.Sync(), id)
	if not raid then return nil, "raid" end
	name = Core.GuestName(name)
	if not name then return nil, "name" end
	if not G.RosterKnown() then G.AskRoster() end
	if member(raid, name) then return nil, "guild" end
	local db = Loot.DB()
	if fields.remove and not Core.Answer(LootCore.RaidByID(Loot.EditedSync(), id) or {}, name).status then
		Core.Forget(db, id, name)
		refresh()
		return name
	end
	local old = Core.Find(db, id, name)
	local su, why = Core.GuestSignup(raid, name, fields, G.GuestClass(name) or old and old.Class, now())
	if not su then return nil, why end
	Core.Put(db, su, myName() or "", now())
	refresh()
	return name
end

-- The signup that opens by itself ----------------------------------------------------------------------------------------

-- shown says a frame of the game's (by its global name) is on screen.
local function shown(name)
	local w = _G[name]
	return type(w) == "table" and type(w.IsShown) == "function" and w:IsShown() and true or false
end

-- busy says the game is not quiet enough for a window to open by itself: a fight, an instance, typing, or a window the
-- player has open (this addon's, or one of the game's panels, its menu or its map).
local function busy()
	if safe(InCombatLockdown) or safe(UnitAffectingCombat, "player") or safe(IsInInstance) then return true end
	if safe(GetCurrentKeyBoardFocus) then return true end
	if addon.Main and addon.Main.IsShown() or addon.LootPanel and addon.LootPanel.IsShown()
		or addon.CraftUI and addon.CraftUI.Shown() then
		return true
	end
	for _, side in ipairs({ "left", "center", "right", "doublewide", "fullscreen" }) do
		if safe(GetUIPanel, side) then return true end
	end
	return shown("GameMenuFrame") or shown("WorldMapFrame")
end

-- settle waits SETTLE seconds of quiet (after a loading screen or a fight) before the signup may open by itself.
local function settle()
	state.settled = math.max(state.settled or 0, clock() + SETTLE)
	after(SETTLE + 0.5, G.Prompt)
end

-- open shows the player's own answer to a raid in the window.
local function open(raid)
	return addon.Main ~= nil and addon.Main.OpenSignup(raid.id)
end

-- Prompt opens the signup by itself on the soonest coming raid the player has not answered (SignupCore.Prompt): once a
-- raid, with the others in the list counted as shown, and at most once a session. Only with the setting on, at the
-- raids' level, and when the game is quiet; until then the next tick looks again. A member's addon goes by the raids an
-- officer sent in this session (the ones kept from before may be stale: an answer given on the site since would not
-- show), one with the site's data (Keeps) by that data. true when it opened.
function G.Prompt()
	if state.prompted or not state.due then return false end
	if Loot.DB().Settings.AutoSignup == false then
		state.due = false
		return false
	end
	if not state.settled or clock() < state.settled or not G.CanSignUp() or busy() then return false end
	local view = G.View()
	local m = view.member
	if not m or not view.relay and not state.replied then return false end
	local t = now()
	local raids = Core.Prompt(m, view.raids, t)
	Core.Prompted(m, view.raids, t)
	state.due = false
	if #raids == 0 or not open(raids[1]) then return false end
	state.prompted = true
	Core.Prompted(m, view.raids, t, raids)
	say(string.format(L.SIGNUP_AUTO, raids[1].title or "?"))
	return true
end

-- Messages -------------------------------------------------------------------------------------------------------------

local CHANNELS = {
	H = { GUILD = true, WHISPER = true }, A = { GUILD = true }, Q = { WHISPER = true }, R = { WHISPER = true },
	S = { WHISPER = true }, K = { WHISPER = true }, N = { WHISPER = true }, h = { WHISPER = true },
	W = { WHISPER = true }, O = { WHISPER = true }, U = { WHISPER = true },
}
local HANDLERS = { H = onHello, A = onAsk, Q = onRequest, R = onReply, S = onSignup, K = onAck, N = onRefuse,
	h = onMemberHello, W = onReply, O = onPeerRequest, U = onPeerReply }
local PARSERS = {}

-- On adds a kind of message another file reads (RollGame.lua): the channels it comes on, its handler (sender, msg,
-- channel) and its parser (records → msg; Comm.Parse when nil).
function G.On(kind, channels, handler, parse)
	CHANNELS[kind], HANDLERS[kind], PARSERS[kind] = channels, handler, parse
end

-- Send queues a message for a channel ("GUILD", "RAID", "PARTY", "WHISPER" with target), paced with all the others.
G.Send = send

-- IsOfficerName says a guild member by the player's roster is the guild master or an officer.
function G.IsOfficerName(name)
	return officerEntry(name) ~= nil
end

-- OnMessage reads an addon message (CHAT_MSG_ADDON: prefix, text, channel, sender): a frame, and once a message is
-- whole, what it says. Messages from the player, of another prefix, on a channel their kind does not use, or that the
-- client hides from addons (secret values) are ignored.
function G.OnMessage(prefix, text, channel, sender)
	if prefix ~= Comm.PREFIX or secret(text) or secret(sender) or secret(channel) then return end
	if type(text) ~= "string" or type(sender) ~= "string" or sender == "" or isMe(sender) then return end
	local payload = inbox:Add(sender, text, now())
	if not payload then return end
	local records = Comm.Decode(payload)
	local kind = records[1] and records[1][1]
	if not HANDLERS[kind] or not CHANNELS[kind][channel] then return end
	local msg
	if PARSERS[kind] then
		msg = PARSERS[kind](records)
	elseif kind == "R" or kind == "W" then
		local m, kept = G.Member(), {}
		for _, raid in ipairs(m and m.Raids or {}) do
			if raid.id then kept[raid.id] = raid end
		end
		msg = Comm.ParseReply(records, kept)
	elseif kind == "U" then
		local kept, sync = {}, Loot.SiteSync()
		for _, raid in ipairs(sync and sync.raids or {}) do
			local h = Comm.PeerHashes(raid)
			kept[raid.id] = { raid = raid, s = h.s, p = h.p }
		end
		msg = Comm.ParsePeer(records, kept)
	else
		msg = Comm.Parse(records)
	end
	if msg then HANDLERS[kind](sender, msg, channel) end
end

-- adopt takes the player's own signups that wait for an officer into this addon's records, once it keeps signups
-- itself (an officer's Sidekick came to this computer, or the player became an officer): nobody else would take them.
local function adopt(m)
	local name, sync = myName(), Loot.EditedSync()
	if not name then return end
	for id, p in pairs(m.Pending) do
		if p.State == "pending" and p.Status then
			local raid = LootCore.RaidByID(sync, id)
			if raid and raid.status ~= "done" then
				local su = Core.Outgoing(p, raid)
				su.Name = name
				Core.Put(Loot.DB(), su, name, now())
			end
			m.Pending[id] = nil
		end
	end
end

-- tick looks at what waits: a signup an officer left unanswered counts against it (after MISSES it is no longer counted
-- on), and the signups due go again. The signup that waits for a quiet moment to open by itself gets one more look.
local function tick()
	inbox:Purge(now())
	G.Prompt()
	local m = G.Member()
	if not m then return end
	if G.Keeps() then return adopt(m) end
	local t = now()
	for _, p in pairs(m.Pending) do
		if p.State == "pending" and p.Sent and t - p.Sent >= ACK_WAIT then
			local key = fold(p.To)
			local o = officers[key]
			if o then
				o.misses = (o.misses or 0) + 1
				if o.misses >= MISSES then officers[key] = nil end
			end
			p.Sent = nil
		end
	end
	G.Flush()
end

-- The game's line for a whisper to someone offline ("No player named '%s' is currently playing."): an officer it names
-- is no longer counted on, what waits for them is dropped, and the line is hidden when the addon whispered them.
local notFound = Comm.Pattern(type(ERR_CHAT_PLAYER_NOT_FOUND_S) == "string" and ERR_CHAT_PLAYER_NOT_FOUND_S or nil)

local function offline(msg)
	if not notFound or type(msg) ~= "string" or secret(msg) then return nil end
	return msg:match(notFound)
end

local function onSystem(msg)
	local name = offline(msg)
	if not name then return end
	local key = fold(name)
	officers[key] = nil
	outbox:Drop(function(target) return fold(target) == key end)
end

if type(ChatFrame_AddMessageEventFilter) == "function" then
	pcall(ChatFrame_AddMessageEventFilter, "CHAT_MSG_SYSTEM", function(_, _, msg)
		local name = offline(msg)
		local at = name and whispered[fold(name)]
		return at ~= nil and now() - at < QUIET
	end)
end

-- Events ---------------------------------------------------------------------------------------------------------------

local itemRefresh = false
local frame = CreateFrame("Frame")
local handlers = {
	PLAYER_LOGIN = function()
		state.loggedIn, state.due = now(), true
		local m = G.Member()
		if m then Core.PruneMember(m, now()) end
		G.AskRoster()
		after(HELLO_AFTER, G.Announce)
		after(ASK_AFTER, function() G.Ask(0) end)
		if type(C_Timer) == "table" and type(C_Timer.NewTicker) == "function" and not G.ticker then
			G.ticker = safe(C_Timer.NewTicker, TICK, tick)
		end
	end,
	GUILD_ROSTER_UPDATE = function()
		G.ReadRoster()
		local waiting = unheard
		unheard = {}
		for _, h in pairs(waiting) do onHello(h.sender, h.msg) end
		-- The rank may come only with the roster: an officer then says hello as soon as it is known.
		if state.loggedIn and now() - state.loggedIn >= HELLO_AFTER then G.Announce() end
	end,
	CHAT_MSG_ADDON = G.OnMessage,
	CHAT_MSG_SYSTEM = onSystem,
	-- A loading screen (the login and a reload too) or a fight: the signup opens by itself only once it is quiet.
	PLAYER_ENTERING_WORLD = settle,
	PLAYER_REGEN_ENABLED = settle,
	-- An item's name arrived from the server: the loot list shows it (once for a burst).
	GET_ITEM_INFO_RECEIVED = function()
		if itemRefresh or not (addon.Main and addon.Main.IsShown() or addon.LootPanel and addon.LootPanel.IsShown()) then
			return
		end
		itemRefresh = true
		local function go()
			itemRefresh = false
			Loot.Refresh()
		end
		if not after(0.3, go) then go() end
	end,
}
for event in pairs(handlers) do pcall(frame.RegisterEvent, frame, event) end
frame:SetScript("OnEvent", function(_, event, ...) handlers[event](...) end)
G.Tick = tick
