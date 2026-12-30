-- Chain Reaction loot in the game: rolls announced in the raid chat and read from /roll lines, master loot,
-- the award log, the raid edits, item tooltips and /cr. The rules are LootCore.lua's; the windows are MainUI.lua's
-- (the raid) and LootPanel.lua's (giving the loot out); the texts are Locale.lua's.
local ADDON_NAME, addon = ...
local Core, L = addon.LootCore, addon.L
-- calledOff: the items (by id) whose rolls were called off and that are not given yet (Loot.Cancel, settle).
local Loot = { items = {}, asks = {}, calledOff = {} }
addon.Loot = Loot

local DEFAULT_SECONDS = 30 -- how long a roll lasts until the master looter sets it (/cr time, the settings window)
local MAX_CHAT = 250 -- bytes; the game takes 255
local RANDOM_WAIT, RANDOM_WAIT_BY_HAND = 15, 60 -- seconds a random waits for the master looter's /roll line
local GIVE_WAIT = 3 -- seconds the game has to hand an item out before the chat says it did not

-- Game calls -------------------------------------------------------------------------------------------------------

local function pass(ok, ...)
	if ok then return ... end
end
-- safe calls a game function that may be missing or fail on this client: its results, or nil.
local function safe(fn, ...)
	if type(fn) == "function" then return pass(pcall(fn, ...)) end
end
Loot.Safe = safe

local function secret(v)
	return type(issecretvalue) == "function" and issecretvalue(v) == true
end

local function now()
	return safe(time) or 0
end

local function say(msg)
	if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage(L.LOOT_PREFIX .. msg) end
end
Loot.Print = say

local function refresh()
	if addon.Main then addon.Main.Refresh() end
	if addon.LootPanel then addon.LootPanel.Refresh() end
	if addon.CraftUI then addon.CraftUI.Refresh() end
end
Loot.Refresh = refresh

function Loot.ItemOf(link)
	if type(link) ~= "string" or secret(link) then return nil end
	local id = tonumber(link:match("item:(%d+)"))
	if not id then return nil end
	return { id = id, link = link, name = link:match("%[(.-)%]") or ("item " .. id) }
end

-- The item qualities of the link colours, for an item the game's cache does not know yet.
local LINK_QUALITY = { ["9d9d9d"] = 0, ffffff = 1, ["1eff00"] = 2, ["0070dd"] = 3, a335ee = 4, ff8000 = 5, e6cc80 = 6 }

-- gameQuality is an item's quality by id from the game's item cache (2 uncommon, 3 rare, 4 epic); nil when the game
-- does not know it yet.
local function gameQuality(id)
	local q = C_Item and safe(C_Item.GetItemQualityByID, id)
	if type(q) ~= "number" then q = select(3, safe(GetItemInfo, id)) end
	if type(q) == "number" and not secret(q) then return q end
end
Loot.GameQuality = gameQuality

-- Quality is an item's ({id, link, quality}) quality: as the loot window gave it, else the game's item cache, the
-- site's data or the link's colour; nil when none knows. Below epic an MS win adds no +1 (LootCore.CountsPlus).
function Loot.Quality(item)
	if not item then return nil end
	if type(item.quality) == "number" and item.quality > 0 then return item.quality end
	local q = gameQuality(item.id) or Core.ItemQuality(Loot.Raid(), item.id)
	if q then return q end
	local color = type(item.link) == "string" and item.link:match("^|c%x%x(%x%x%x%x%x%x)")
	return color and LINK_QUALITY[color:lower()] or nil
end

-- Data ---------------------------------------------------------------------------------------------------------------

function Loot.DB()
	if type(ChainReactionCompanionDB) ~= "table" then ChainReactionCompanionDB = {} end
	return Core.DB(ChainReactionCompanionDB)
end

-- OwnSync is the site's data as this computer's Sidekick wrote it (LootSync.lua, read at login or /reload); nil
-- without it. Only with it does the addon keep members' signups and raid edits: Sidekick uploads them.
function Loot.OwnSync()
	return Core.Sync(_G.ChainReactionLootSync)
end

-- SiteSync is the site's data: OwnSync, or the raids another officer's addon gave when they are newer
-- (LootCore.Merge, Loot.TakePeer); nil with neither.
function Loot.SiteSync()
	local own, peer = Loot.OwnSync(), Loot.peer
	if not peer then return own end
	local m = Loot.merged
	if not m or m.own ~= own or m.peer ~= peer then
		m = { own = own, peer = peer, sync = Core.Merge(own, peer) }
		Loot.merged = m
	end
	return m.sync
end

-- TakePeer takes the site's raids another officer's addon gave (SignupGame.lua): { generated, raids, from, at }.
function Loot.TakePeer(peer)
	Loot.peer, Loot.merged = peer, nil
	refresh()
end

-- EditedSync is the site's data with the raid edits made here that have not reached the site yet
-- (LootCore.WithEdits), the signups as the site has them: what members are told (SignupGame.lua).
function Loot.EditedSync()
	return Core.WithEdits(Loot.SiteSync(), Loot.DB())
end

-- Sync is the site's data with the raid edits made here and the raid signups taken here (SignupCore.WithSignups) that
-- have not reached the site yet: the raids as they will be once Sidekick has uploaded both.
function Loot.Sync()
	local sync = Loot.EditedSync()
	if addon.SignupCore then sync = addon.SignupCore.WithSignups(sync, Loot.DB()) end
	return sync
end

-- EditRaid changes a site raid from the officers' pages (LootCore.EditRaid): fields Status, Title, Starts, SR. Sidekick
-- takes the change to the site after the next /reload or logout. Only for the guild master and officers, as on the
-- site.
function Loot.EditRaid(id, fields)
	local sync = Loot.SiteSync()
	local raid = Core.RaidByID(sync, id)
	if not raid or not Loot.Allowed(L.RAID_OFFICERS_ONLY) then return end
	if not Loot.OwnSync() then return say(L.RAID_NEED_SIDEKICK) end
	local me = safe(UnitName, "player")
	Core.EditRaid(Loot.DB(), sync, raid, fields, safe(UnitGUID, "player") or me or "?",
		type(me) == "string" and not secret(me) and me or "", now())
	refresh()
end

-- PendingEdits is how many raids have changes made here that have not reached the site yet.
function Loot.PendingEdits()
	return Core.PendingCount(Loot.DB(), Loot.SiteSync())
end

-- PendingSignups is how many raid signups taken here (members' and the player's own) have not reached the site yet.
function Loot.PendingSignups()
	if not addon.SignupCore then return 0 end
	return addon.SignupCore.PendingCount(Loot.DB(), Loot.SiteSync())
end

-- Reload reloads the interface: the game writes the SavedVariables (Sidekick then uploads the awards and raid edits)
-- and reads the newest LootSync.lua. Only from a click.
function Loot.Reload()
	if type(ReloadUI) == "function" then ReloadUI() end
end

function Loot.Instance()
	local inInstance = safe(IsInInstance)
	if not inInstance then return nil end
	local id = select(8, safe(GetInstanceInfo))
	return type(id) == "number" and id or nil
end

-- Raid is the site's raid the loot is for now (LootCore.PickRaid); nil without one.
function Loot.Raid()
	return Core.PickRaid(Loot.Sync(), Loot.DB().ActiveRaid, Loot.Instance(), now())
end

function Loot.Seconds()
	local s = Loot.DB().Settings.Seconds
	return type(s) == "number" and s >= 5 and s <= 60 and s or DEFAULT_SECONDS
end

-- eachMember calls fn(unit, name) for everyone in the group (the player included) whose name the game knows.
local function eachMember(fn)
	local function one(unit)
		local name = safe(UnitName, unit)
		if type(name) == "string" and not secret(name) and name ~= "" and name ~= UNKNOWNOBJECT then fn(unit, name) end
	end
	one("player")
	if safe(IsInRaid) then
		for i = 1, 40 do one("raid" .. i) end
	else
		for i = 1, 4 do one("party" .. i) end
	end
end

-- Present maps the folded names of those in the group (the player included) to their names.
function Loot.Present()
	local out = {}
	eachMember(function(_, name) out[Core.Fold(name)] = name end)
	return out
end

function Loot.Awards()
	return Core.RaidAwards(Loot.DB(), Loot.Raid(), now())
end

-- Plus is the raid's +1 by folded name: MS wins of epics (LootCore.Plus), the item's quality from the award, the
-- site's data or the game's item cache.
function Loot.Plus()
	return Core.Plus(Loot.Awards(), gameQuality)
end

-- Officers -----------------------------------------------------------------------------------------------------------

-- OFFICER_RANK is the lowest guild rank that gives loot out: rank index 0 is the guild master, 1 the officers. The
-- site's GUILD_OFFICER_RANK is the same, and the site takes awards only from them.
local OFFICER_RANK = 1

-- IsOfficer says the player is the guild master or an officer: only they get the loot window, run rolls, award loot
-- and change the site's raids. Outside a guild, or before the game knows the rank, no.
function Loot.IsOfficer()
	local guild, _, rank = safe(GetGuildInfo, "player")
	return type(guild) == "string" and not secret(guild) and type(rank) == "number" and not secret(rank)
		and rank <= OFFICER_RANK
end

-- Allowed says whether the player may do what only officers do (Loot.IsOfficer); if not, the chat says who does it:
-- msg, or that the guild master and officers give the loot out.
function Loot.Allowed(msg)
	if Loot.IsOfficer() then return true end
	say(msg or L.OFFICERS_ONLY)
	return false
end

-- Chat ---------------------------------------------------------------------------------------------------------------

local function sendChat(msg, channel)
	local fn = C_ChatInfo and C_ChatInfo.SendChatMessage or SendChatMessage
	if type(fn) ~= "function" or not pcall(fn, msg, channel) then say(msg) end
end

-- Announce says a message to the raid (the opening of rolls as a raid warning, for the leader and assistants), to
-- the party, or alone to the player; a long one in parts, at sentence ends.
function Loot.Announce(msg, warn)
	local channel
	if safe(IsInRaid) then
		channel = "RAID"
		if warn and (safe(UnitIsGroupLeader, "player") or safe(UnitIsGroupAssistant, "player")) then channel = "RAID_WARNING" end
	elseif safe(IsInGroup) then
		channel = "PARTY"
	end
	for _, part in ipairs(Loot.Split(msg)) do
		if channel then sendChat(part, channel) else say(part) end
		if channel == "RAID_WARNING" then channel = "RAID" end
	end
end

-- Split cuts a message into parts the chat takes: at the last sentence end that fits, else the last space.
function Loot.Split(msg)
	local parts = {}
	while #msg > MAX_CHAT do
		local head = msg:sub(1, MAX_CHAT)
		local cut = head:match("^.*()%. ")
		if not cut or cut < 40 then cut = head:match("^.*() ") end
		if not cut or cut < 40 then cut = MAX_CHAT end
		parts[#parts + 1] = msg:sub(1, cut)
		msg = msg:sub(cut + 1):gsub("^%s+", "")
	end
	if msg ~= "" then parts[#parts + 1] = msg end
	return parts
end

-- Rolls --------------------------------------------------------------------------------------------------------------

local ticker

local function stopTicker()
	if ticker then ticker:Cancel() end
	ticker = nil
end

local reroll -- (s, res): those tied roll again, below

-- finish ends the rolls under way: the result waits for Award, or, with a tie, those tied roll again at once.
local function finish()
	stopTicker()
	local s = Loot.session
	if not s or s.closed then return end
	s.closed = true
	local res = s:Result()
	if not res.tie then
		Loot.result = { item = s.item, kind = res.kind, winners = res.winners, roll = res.roll, session = s }
		Loot.Announce(Core.ResultText(s.item.link, res))
	end
	if addon.Roll then addon.Roll.Ended(s, res) end
	if res.tie then return reroll(s, res) end
	refresh()
end
Loot.Finish = finish

local function tick()
	local s = Loot.session
	if not s or s.closed then return stopTicker() end
	local left = s.ends - now()
	if left <= 0 then return finish() end
	if left <= 3 and s.said ~= left then
		s.said = left
		Loot.Announce(string.format("%s — %d...", s.item.link, left))
	end
	refresh()
end

local function run(s)
	Loot.session, Loot.result, Loot.random = s, nil, nil
	stopTicker()
	if C_Timer and C_Timer.NewTicker then ticker = C_Timer.NewTicker(1, tick) end
	refresh()
end

-- What the master looter hands out from the open loot, by slot: { item, name, kind, roll } (kind and roll nil for what
-- was given from the game's own window). It is given once the server empties the slot (slotCleared): a refusal (full
-- bags, too far) leaves the slot as it was.
local handed = {}

-- unhand forgets the addon's own hand-outs of an item that the game has not done: it is rolled for anew or called off.
local function unhand(item)
	for slot, h in pairs(handed) do
		if h.kind and h.item.id == item.id then handed[slot] = nil end
	end
end

-- Busy is the item whose rolls or random run now; nil when none does.
function Loot.Busy()
	if Loot.session and not Loot.session.closed then return Loot.session.item end
	if Loot.random then return Loot.random.item end
end

-- Start opens the rolls for an item ({id, link, name}): a hard reserve is only announced, a lone reserver wins at
-- once, several roll among themselves, else main spec and off spec roll. An item below epic rolls without the +1 and
-- its MS win adds none. Only for the guild master and officers.
function Loot.Start(item)
	if not item or not Loot.Allowed() then return end
	local busy = Loot.Busy()
	if busy then
		say(string.format(L.FINISH_FIRST, busy.link))
		return
	end
	unhand(item)
	local raid, seconds = Loot.Raid(), Loot.Seconds()
	local free = not Core.CountsPlus(Loot.Quality(item))
	local present, plus = Loot.Present(), free and {} or Loot.Plus()
	local plan = Core.Plan(raid, item.id, present)
	Loot.Announce(Core.StartText(item.link, plan, seconds, Core.PlusLine(plus, present), free), true)
	local Roll = addon.Roll
	if plan.mode == "hr" then
		Loot.session, Loot.result = nil, nil
		if Roll then Roll.Ended(nil, nil, item, "hr") end
	elseif plan.winner then
		Loot.session = nil
		Loot.result = { item = item, kind = "sr", winners = { plan.winner }, roll = 0 }
		if Roll then Roll.Ended(nil, { kind = "sr", winners = { plan.winner }, roll = 0 }, item) end
	else
		run(Core.NewSession({ item = item, mode = plan.mode, eligible = plan.eligible, plus = plus, free = free,
			ends = now() + seconds }))
		if Roll then Roll.Opened(Loot.session, seconds, plan.eligible, plus, present) end
	end
	if addon.LootPanel then addon.LootPanel.Show() end
	refresh()
end

-- reroll has those with the same highest roll (res, how the rolls s ended) roll again, with the full time.
function reroll(s, res)
	local seconds = Loot.Seconds()
	local again = s:Reroll(now() + seconds)
	Loot.Announce(Core.StartText(s.item.link, { mode = "reroll", kind = res.kind, roll = res.roll, eligible = res.winners },
		seconds), true)
	run(again)
	if addon.Roll then addon.Roll.Opened(again, seconds, res.winners, again.plus, Loot.Present()) end
end

function Loot.Stop()
	if Loot.session and not Loot.session.closed then finish() end
end

-- Cancel calls off the rolls or the random under way, or drops their result. Such rolls no longer say what the item
-- goes for (someone rolled main spec by mistake, say), so the panel then asks (Loot.calledOff, LootPanel.lua).
function Loot.Cancel()
	stopTicker()
	local s, r = Loot.session, Loot.result
	local item = s and not s.closed and s.item or Loot.random and Loot.random.item
	local off = item or r and r.item
	if off then
		Loot.calledOff[off.id] = true
		unhand(off)
	end
	Loot.session, Loot.result, Loot.random = nil, nil, nil
	if item then
		Loot.Announce(string.format(L.ROLL_CANCELLED, item.link))
		if addon.Roll then addon.Roll.Ended(s, nil, item, "cancel") end
	end
	refresh()
end

-- OnChoice takes a member's choice in the rolls under way (their addon's buttons, RollGame.lua): pass is shown in the
-- window, the others come with their /roll line.
function Loot.OnChoice(name, roll, choice)
	local s = Loot.session
	if not s or s.closed or s.id ~= roll or not Loot.Present()[Core.Fold(name)] then return end
	if s:Choose(name, choice) then refresh() end
end

-- randomDone ends a random with the name its roll picked: like a roll's, the result waits for Award, as OS.
local function randomDone(rr, roll, winner)
	Loot.random = nil
	Loot.result = { item = rr.item, kind = "os", winners = { winner }, roll = roll, random = true }
	Loot.Announce(string.format(L.RANDOM_WIN, rr.item.link, roll, winner))
	if addon.Roll then addon.Roll.Ended(nil, { kind = "os", winners = { winner }, roll = roll }, rr.item) end
	refresh()
end

-- OnRoll reads a roll line of the chat: a roll of the rolls under way, or the master looter's own /roll 1-N of a
-- random (anyone else's, or another range, does not pick).
function Loot.OnRoll(line)
	local s, rr = Loot.session, Loot.random
	if (not s or s.closed) and not rr or not Loot.parse or secret(line) then return end
	local name, roll, low, high = Loot.parse(line)
	if not name then return end
	if rr then
		local winner = Core.Fold(name) == rr.me and Core.RandomWinner(rr.names, roll, low, high)
		if winner then randomDone(rr, roll, winner) end
		return
	end
	s:Add(name, roll, low, high)
	refresh()
end

-- RandomNames are whom an item can go to by a random, sorted: the master loot candidates for it while it lies in the
-- open loot window (those the game lets it go to), else the group online.
function Loot.RandomNames(item)
	local names, seen = {}, {}
	local function add(name)
		if type(name) ~= "string" or secret(name) or name == "" then return end
		local key = Core.Fold(name)
		if key ~= "" and not seen[key] then
			seen[key] = true
			names[#names + 1] = name
		end
	end
	if type(GetMasterLootCandidate) == "function" then
		for slot = 1, safe(GetNumLootItems) or 0 do
			local it = Loot.ItemOf(safe(GetLootSlotLink, slot))
			if it and it.id == item.id then
				for i = 1, 40 do add(safe(GetMasterLootCandidate, slot, i)) end
				break
			end
		end
	end
	if #names == 0 then
		eachMember(function(unit, name)
			if safe(UnitIsConnected, unit) ~= false then add(name) end
		end)
	end
	table.sort(names)
	return names
end

-- Random gives an item to someone of the group by chance, nobody rolling (LootCore, «The random of the whole
-- group»): the names are numbered in the raid chat and the master looter's /roll 1-N (RandomRoll: the server's number,
-- in the chat for all to see) picks one; the result waits for Award, as OS. Only for the guild master and officers.
function Loot.Random(item)
	if not item or not Loot.Allowed() then return end
	local busy = Loot.Busy()
	if busy then
		say(string.format(L.FINISH_FIRST, busy.link))
		return
	end
	local names = Loot.RandomNames(item)
	if #names == 0 then
		say(string.format(L.RANDOM_NOBODY, item.link))
		return
	end
	stopTicker()
	unhand(item)
	local me = safe(UnitName, "player")
	local rr = { item = item, names = names, me = type(me) == "string" and not secret(me) and Core.Fold(me) or "" }
	Loot.session, Loot.result, Loot.random = nil, nil, rr
	Loot.Announce(Core.RandomText(item.link, names))
	local wait = RANDOM_WAIT
	if type(RandomRoll) ~= "function" or not pcall(RandomRoll, 1, #names) then
		say(string.format(L.RANDOM_BY_HAND, #names))
		wait = RANDOM_WAIT_BY_HAND
	end
	-- The roll line may never come (a click lost, the chat): the random gives up after a while.
	if C_Timer and type(C_Timer.After) == "function" then
		C_Timer.After(wait, function()
			if Loot.random ~= rr then return end
			Loot.random = nil
			say(string.format(L.RANDOM_LOST, item.link, #names))
			refresh()
		end)
	end
	if addon.LootPanel then addon.LootPanel.Show() end
	refresh()
end

-- Awards -------------------------------------------------------------------------------------------------------------

local handing = false -- giveMasterLoot's own call runs: the hook of GiveMasterLoot lets it be

-- giveMasterLoot asks the game to hand the item from the open loot window to the character, for kind (and roll): true
-- once asked (slotCleared then logs it), or false, why, and whether the item lies in the open loot at all.
local function giveMasterLoot(item, name, kind, roll)
	if type(GiveMasterLoot) ~= "function" or type(GetMasterLootCandidate) ~= "function" then
		return false, L.ML_NONE, false
	end
	local key = Core.Fold(name)
	for slot = 1, safe(GetNumLootItems) or 0 do
		local it = Loot.ItemOf(safe(GetLootSlotLink, slot))
		if it and it.id == item.id then
			for i = 1, 40 do
				local cand = safe(GetMasterLootCandidate, slot, i)
				if type(cand) == "string" and Core.Fold(cand) == key then
					local h = { item = item, name = name, kind = kind, roll = roll }
					handed[slot], handing = h, true
					local ok = pcall(GiveMasterLoot, slot, i)
					handing = false
					if not ok then
						handed[slot] = nil
						return false, L.ML_REFUSED, true
					end
					if C_Timer and type(C_Timer.After) == "function" then
						C_Timer.After(GIVE_WAIT, function()
							if handed[slot] == h then say(string.format(L.GIVE_REFUSED, item.link, name)) end
						end)
					end
					return true
				end
			end
			return false, string.format(L.ML_NOT_CANDIDATE, name), true
		end
	end
	return false, L.ML_NOT_IN_WINDOW, false
end

-- unwait takes an item that waits to be handed over to the character off the list: the first such; nil without one.
local function unwait(id, name)
	local list = Loot.DB().Waiting
	for i, w in ipairs(list) do
		if w.Item == id and Core.Fold(w.Name) == Core.Fold(name) then return table.remove(list, i) end
	end
end

-- record logs an item given to a character by a rule (sr, ms, os, de), with the item's quality (an MS win below epic
-- adds no +1), and tells the raid. Only what the character really has is logged: the +1 go by the log. raid is the one
-- it was won in, the loot's (Loot.Raid) by default. Sidekick uploads the log to the site.
local function record(item, name, kind, roll, raid)
	local db, t = Loot.DB(), now()
	raid = raid or Loot.Raid()
	local me = safe(UnitName, "player")
	local quality = Loot.Quality(item)
	Core.Record(db, {
		Raid = raid and raid.id or 0, Zone = raid and raid.zone or 0, Item = item.id,
		ItemName = item.name or Core.ItemName(raid, item.id) or "", Quality = quality, Name = name,
		Slug = Core.SlugOf(raid, name), Kind = kind, Roll = roll or 0, At = t,
		By = type(me) == "string" and not secret(me) and me or "",
	}, safe(UnitGUID, "player") or me or "?", t)
	local plus = Core.Plus(Core.RaidAwards(db, raid, t), gameQuality)[Core.Fold(name)] or 0
	Loot.Announce(Core.AwardText(item.link, name, kind, plus, not Core.CountsPlus(quality)))
	if not raid then say(L.AWARD_NO_RAID) end
	if addon.Roll then addon.Roll.Given(item, name, kind) end
	refresh()
end

-- settle ends the wait of an item's result: the item is given, and its finished rolls no longer hold the next ones up.
local function settle(item)
	Loot.calledOff[item.id] = nil
	if Loot.result and Loot.result.item.id == item.id then Loot.result = nil end
	local s = Loot.session
	if s and s.closed and s.item.id == item.id then Loot.session = nil end
end

-- wait puts an item the game cannot hand out by itself on the list of those to hand over (loot.Waiting, kept over a
-- /reload), with the raid it was won in; why is what the chat gives as the reason.
local function wait(item, name, kind, roll, why)
	local raid, list = Loot.Raid(), Loot.DB().Waiting
	list[#list + 1] = { Item = item.id, Link = item.link, ItemName = item.name, Quality = Loot.Quality(item), Name = name,
		Kind = kind, Roll = roll or 0, Raid = raid and raid.id or 0, Zone = raid and raid.zone or 0, At = now() }
	say(string.format(L.HAND_OVER, item.link, name, why))
	refresh()
end

-- Award gives an item to a character by a rule. It is logged, and an MS win adds its +1, once the character has it: when
-- the server has emptied the item's slot of the open loot (slotCleared), and for an item that is not there, or cannot go
-- to them from there, when it is handed over (Loot.Waiting). At once only when the master looter keeps an item they
-- already hold, or says it is given (said: /cr award). Only for the guild master and officers.
function Loot.Award(item, name, kind, roll, said)
	if not item or not name or not Core.KINDS[kind] or not Loot.Allowed() then return end
	local asked, why, there = giveMasterLoot(item, name, kind, roll)
	if asked then return end
	if why == L.ML_REFUSED then return say(string.format("%s: %s.", item.link, why)) end
	settle(item)
	local me = safe(UnitName, "player")
	local own = type(me) == "string" and not secret(me) and Core.Fold(me) == Core.Fold(name)
	if not there and (said or own) then
		unwait(item.id, name)
		return record(item, name, kind, roll)
	end
	wait(item, name, kind, roll, why)
end

-- To hand over ---------------------------------------------------------------------------------------------------------

-- Waiting are the items won that their winners do not have yet, oldest first: the master looter holds them and trades
-- them over. Until then they are not in the log and add no +1. Each: { Item, Link, ItemName, Quality, Name, Kind, Roll,
-- Raid, Zone, At }. A finished trade with the winner that has the item logs it (tradeDone), or the panel's button does.
function Loot.Waiting()
	return Loot.DB().Waiting
end

local function indexOf(list, w)
	for i, x in ipairs(list) do
		if x == w then return i end
	end
end

-- HandedOver logs an item of Loot.Waiting: its winner has it.
function Loot.HandedOver(w)
	local i = indexOf(Loot.Waiting(), w)
	if not i or not Loot.Allowed() then return end
	table.remove(Loot.Waiting(), i)
	local raid = (w.Raid or 0) ~= 0 and (Core.RaidByID(Loot.Sync(), w.Raid) or { id = w.Raid, zone = w.Zone }) or nil
	record({ id = w.Item, link = w.Link, name = w.ItemName, quality = w.Quality }, w.Name, w.Kind, w.Roll, raid)
end

-- NotHandedOver drops an item of Loot.Waiting without logging it: its winner does not get it.
function Loot.NotHandedOver(w)
	local i = indexOf(Loot.Waiting(), w)
	if not i then return end
	table.remove(Loot.Waiting(), i)
	say(string.format(L.WAIT_DROPPED, w.Link, w.Name))
	refresh()
end

-- The trade under way: whom with, and the player's items in it (ids) as of the last accept, by either side: a change
-- after that takes the accepts back. The game says it went through in an info line, before or after TRADE_CLOSED.
local TRADE_SLOTS = 6 -- the seventh is not traded
local trade -- { name, items }

local function tradeShown()
	local name = safe(UnitName, "NPC")
	trade = { name = type(name) == "string" and not secret(name) and name or "", items = {} }
end

local function tradeAccepted(mine, theirs)
	if not trade or mine ~= 1 and theirs ~= 1 then return end
	trade.items = {}
	for i = 1, TRADE_SLOTS do
		local it = Loot.ItemOf(safe(GetTradePlayerItemLink, i))
		if it then trade.items[#trade.items + 1] = it.id end
	end
end

local function tradeDone(_, msg)
	if not trade or secret(msg) or type(msg) ~= "string" or msg ~= ERR_TRADE_COMPLETE then return end
	local t = trade
	trade = nil
	for _, id in ipairs(t.items) do
		for _, w in ipairs(Loot.Waiting()) do
			if w.Item == id and Core.Fold(w.Name) == Core.Fold(t.name) then
				Loot.HandedOver(w)
				break
			end
		end
	end
end

-- Given without a roll ---------------------------------------------------------------------------------------------------

-- An item given outside the rolls says nothing of what it went for, so the master looter is asked: MS, OS or
-- disenchant (LootPanel.lua). Loot.asks are the items that wait for the answer, oldest first: { item, name }. Answer logs
-- the first, DropAsk leaves it out of the log.

-- IsReserver says name reserved the item in the raid the loot is for: given without a roll, it goes as SR.
function Loot.IsReserver(item, name)
	for _, res in ipairs(Core.Reserves(Loot.Raid(), item.id)) do
		if Core.Fold(res.name) == Core.Fold(name) then return true end
	end
	return false
end

-- known is the rule an item went by when there is nothing to ask, and its roll: name won the item's rolls, which
-- waited for Award, or reserved it. nil when it is not known.
local function known(item, name)
	local r = Loot.result
	if r and r.item.id == item.id and #r.winners == 1 and Core.Fold(r.winners[1]) == Core.Fold(name) then
		return r.kind, r.roll
	end
	if Loot.IsReserver(item, name) then return "sr", 0 end
end

-- handedOut follows the server emptying the slot of a hand-out (handed): the character has the item, and no longer
-- waits for it.
local function handedOut(h)
	local kind, roll, w = h.kind, h.roll, unwait(h.item.id, h.name)
	if not kind then kind, roll = known(h.item, h.name) end
	if not kind and w then kind, roll = w.Kind, w.Roll end
	settle(h.item)
	if kind then return record(h.item, h.name, kind, roll) end
	Loot.asks[#Loot.asks + 1] = { item = h.item, name = h.name }
	refresh()
end

function Loot.Answer(kind)
	local q = Loot.asks[1]
	if not q or not Core.KINDS[kind] then return end
	table.remove(Loot.asks, 1)
	record(q.item, q.name, kind, 0)
end

function Loot.DropAsk()
	local q = table.remove(Loot.asks, 1)
	if not q then return end
	say(string.format(L.ASK_DROPPED, q.item.link, q.name, q.name))
	refresh()
end

-- Undo takes an award back in the log (and, after the upload, on the site): raid is the one it is in, the loot's
-- (Loot.Raid) by default. Only for the guild master and officers.
function Loot.Undo(uid, raid)
	if not Loot.Allowed() then return end
	raid = raid or Loot.Raid()
	local site
	for _, a in ipairs(Core.RaidAwards(Loot.DB(), raid, now())) do
		if a.uid == uid then site = a.site end
	end
	if Core.Undo(Loot.DB(), uid, site, raid, now()) then say(L.AWARD_UNDONE) end
	refresh()
end

-- The loot window ------------------------------------------------------------------------------------------------------

-- IsMasterLooter says the player gives the group's loot out.
function Loot.IsMasterLooter()
	local method, party, raid
	if C_PartyInfo and C_PartyInfo.GetLootMethod then
		method, party, raid = safe(C_PartyInfo.GetLootMethod)
	else
		method, party, raid = safe(GetLootMethod)
	end
	if method ~= 2 and method ~= "master" then return false end
	return party == 0 or (type(raid) == "number" and safe(UnitIsUnit, "raid" .. raid, "player") == true)
end

-- lootItem is the item in a slot of the open loot window when it is worth a roll: of rare quality and above, or
-- reserved; nil otherwise.
local function lootItem(raid, slot)
	local it = Loot.ItemOf(safe(GetLootSlotLink, slot))
	if not it then return nil end
	local quality = select(5, safe(GetLootSlotInfo, slot))
	it.quality = type(quality) == "number" and quality or 0
	if it.quality >= 3 or #Core.Reserves(raid, it.id) > 0 or Core.Hard(raid, it.id) then return it end
end

-- ScanLoot reads the open loot window: the items worth a roll.
function Loot.ScanLoot()
	local raid, out = Loot.Raid(), {}
	for slot = 1, safe(GetNumLootItems) or 0 do out[#out + 1] = lootItem(raid, slot) end
	Loot.items = out
	return out
end

-- guildLoot says the loot here is the guild's and the player's to give out: the loot method is master loot, the player
-- gives the loot out, and the guild's site has a raid for this instance now (LootCore.GuildRaid).
local function guildLoot()
	return Loot.IsMasterLooter() and Core.GuildRaid(Loot.Sync(), Loot.DB().ActiveRaid, Loot.Instance(), now()) ~= nil
end

-- wanted says whether the loot window belongs open with a boss's loot here: with the setting on (AutoOpen), only where
-- it is needed (guildLoot). /cr loot opens it anywhere.
local function wanted()
	return Loot.DB().Settings.AutoOpen ~= false and guildLoot()
end

-- AutoOpens says whether the loot window opens by itself with a boss's loot: where the settings ask for it (wanted),
-- and only for the guild master and officers.
function Loot.AutoOpens()
	return wanted() and Loot.IsOfficer()
end

-- lootOpened reads the loot and opens the window where it is wanted. A master looter who is not an officer gets no
-- window: one line in the chat, once a session, says who gives the loot out.
local function lootOpened()
	local items = Loot.ScanLoot()
	if #items > 0 and addon.LootPanel and wanted() then
		if Loot.IsOfficer() then
			addon.LootPanel.Show()
			addon.LootPanel.LootOpened()
			if addon.Roll then addon.Roll.Dropped(items) end
		elseif not Loot.toldOfficersOnly then
			Loot.toldOfficersOnly = true
			say(L.OFFICERS_ONLY)
		end
	end
	refresh()
end

-- The master looter may also give an item from the game's own loot window. The addon sees that call (a hook of
-- GiveMasterLoot), keeps what went to whom by slot (handed), and takes it as given once the server empties the slot.
-- Only the guild's loot, and the items worth a roll.
local function onGiveMasterLoot(slot, candidate)
	if type(slot) ~= "number" or handing then return end
	handed[slot] = nil
	if not Loot.IsOfficer() or not guildLoot() then return end
	local item, name = lootItem(Loot.Raid(), slot), safe(GetMasterLootCandidate, slot, candidate)
	if item and type(name) == "string" and not secret(name) and name ~= "" then
		handed[slot] = { item = item, name = name }
	end
end
if type(hooksecurefunc) == "function" and type(GiveMasterLoot) == "function" then
	hooksecurefunc("GiveMasterLoot", onGiveMasterLoot)
end

-- The game's own master loot menu ("Assign Loot", "Request Roll") is about the slot its loot window remembers, and the
-- window remembers one only from a click on its row. Quick looting (EllesmereUI's, Polestar's) calls LootSlot itself, so
-- the menu came up for no slot, and "Assign Loot" was an error (GetMasterLootCandidate without a slot), or for the slot
-- clicked on an earlier corpse, another item. So the window is told of an item that such a call left to the master
-- looter: one with candidates. Its owner is the window, not a row: a menu closes once its owner is out of sight.
local function onLootSlot(slot)
	local lf, it = LootFrame, Loot.ItemOf(safe(GetLootSlotLink, slot))
	if type(lf) ~= "table" or not it or (lf.selectedSlot == slot and lf.selectedItemLink == it.link) then return end
	local listed = false
	for i = 1, 40 do listed = listed or safe(GetMasterLootCandidate, slot, i) ~= nil end
	if not listed then return end
	local icon, name, _, _, quality = safe(GetLootSlotInfo, slot)
	lf.selectedLootFrame, lf.selectedSlot, lf.selectedItemLink = lf, slot, it.link
	lf.selectedQuality, lf.selectedItemName, lf.selectedTexture = quality or 1, name or it.name, icon
end
if type(hooksecurefunc) == "function" and type(LootSlot) == "function" then
	hooksecurefunc("LootSlot", onLootSlot)
end

-- Taken by the master looter: "Take it" on a card of the panel and in the game's own master loot menu. Both go by the
-- game's own call, so what follows is as with its window (onGiveMasterLoot): an item worth a roll is asked about once
-- the server emptied the slot, a green just goes to the bags, and nothing is logged when the game refused (full bags).

-- myIndex is the player's place among those the game lets the item in a slot go to, and their name there; nil when it
-- cannot go to them.
local function myIndex(slot)
	local me = safe(UnitName, "player")
	if type(slot) ~= "number" or type(me) ~= "string" or secret(me) then return nil end
	for i = 1, 40 do
		local name = safe(GetMasterLootCandidate, slot, i)
		if type(name) == "string" and not secret(name) and Core.Fold(name) == Core.Fold(me) then return i, name end
	end
end

-- mySlot is the slot of the open loot with the item that can go to the player, and myIndex there.
local function mySlot(item)
	for slot = 1, safe(GetNumLootItems) or 0 do
		local it = Loot.ItemOf(safe(GetLootSlotLink, slot))
		local i = it and it.id == item.id and myIndex(slot)
		if i then return slot, i end
	end
end

-- CanTake says whether the player can take the item: they give the loot out, and it lies in the open loot.
function Loot.CanTake(item)
	return item ~= nil and type(GiveMasterLoot) == "function" and Loot.IsMasterLooter() and mySlot(item) ~= nil
end

-- Take gives an item of the open loot to the player, nobody rolling. Only for the guild master and officers.
function Loot.Take(item)
	if not item or not Loot.Allowed() then return end
	local slot, i = mySlot(item)
	if not slot then return say(string.format("%s: %s.", item.link, L.ML_NOT_IN_WINDOW)) end
	if not pcall(GiveMasterLoot, slot, i) then say(string.format("%s: %s.", item.link, L.ML_REFUSED)) end
end

-- takeSelected gives the player the item the game's menu came up for. The game's own function of its list asks first
-- about an epic.
local function takeSelected()
	local slot = type(LootFrame) == "table" and LootFrame.selectedSlot
	local i, name = myIndex(slot)
	if not i then
		say(string.format(L.ML_NOT_CANDIDATE, safe(UnitName, "player") or "?") .. ".")
	elseif type(MasterLooterFrame_SelectLootRecipient) == "function" then
		MasterLooterFrame_SelectLootRecipient(i, name)
	else
		pcall(GiveMasterLoot, slot, i)
	end
end
if type(Menu) == "table" and type(Menu.ModifyMenu) == "function" then
	Menu.ModifyMenu("MENU_GROUP_LOOT", function(_, root) root:CreateButton(L.TAKE, takeSelected) end)
end

local function slotCleared(slot)
	Loot.ScanLoot()
	if addon.LootPanel then addon.LootPanel.LootChanged() end
	local h = slot and handed[slot]
	if h then
		handed[slot] = nil
		handedOut(h)
	end
	refresh()
end

-- Tooltips -----------------------------------------------------------------------------------------------------------

local function tooltipLines(tt, id)
	local raid = Loot.Raid()
	if not raid or not id then return end
	local note = Core.Hard(raid, id)
	if note then tt:AddLine(L.TT_HARD .. (note ~= "" and " — " .. note or ""), 1, 0.5, 0.25) end
	local names = {}
	for _, r in ipairs(Core.Reserves(raid, id)) do names[#names + 1] = r.name end
	if #names > 0 then tt:AddLine("CR SR: " .. Core.List(names, 12), 0.31, 0.76, 1, true) end
	tt:Show()
end

local function hookTooltips()
	if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
		TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tt, data)
			if (tt == GameTooltip or tt == ItemRefTooltip) and data and type(data.id) == "number" and not secret(data.id) then
				tooltipLines(tt, data.id)
			end
		end)
		return
	end
	for _, tt in ipairs({ GameTooltip, ItemRefTooltip }) do
		if tt and tt.HookScript and tt:HasScript("OnTooltipSetItem") then
			tt:HookScript("OnTooltipSetItem", function(self)
				local it = Loot.ItemOf(select(2, self:GetItem()))
				if it then tooltipLines(self, it.id) end
			end)
		end
	end
end

-- /cr ---------------------------------------------------------------------------------------------------------------------

-- dateOf is a time as the window and the chat show it (the locale's format, which ends in "HH:MM").
local function dateOf(t)
	return safe(date, L.DATE, t) or tostring(t)
end
Loot.Date = dateOf

local function slash(msg)
	msg = msg or ""
	local cmd, rest = msg:match("^%s*(%S*)%s*(.-)%s*$")
	cmd = (cmd or ""):lower()
	if cmd == "" then
		if addon.Main then addon.Main.Toggle() end
	elseif cmd == "roll" then
		local it = Loot.ItemOf(rest)
		if it then Loot.Start(it) else say(L.NEED_ITEM) end
	elseif cmd == "award" then
		local name, kind, link = rest:match("^(%S+)%s+(%a%a)%s*(.-)$")
		kind = kind and kind:lower()
		local it = Loot.ItemOf(link) or (Loot.result and Loot.result.item) or (Loot.session and Loot.session.item)
		if not name or not Core.KINDS[kind] or not it then
			say(L.AWARD_USAGE)
		else
			Loot.Award(it, name, kind, 0, true)
		end
	elseif cmd == "raid" then
		local sync, db = Loot.Sync(), Loot.DB()
		if rest == "auto" then
			db.ActiveRaid = nil
		elseif tonumber(rest) then
			if Core.RaidByID(sync, tonumber(rest)) then db.ActiveRaid = tonumber(rest) else say(L.NO_SUCH_RAID) end
		elseif not sync then
			say(L.NO_SITE_DATA)
		else
			for _, r in ipairs(sync.raids) do
				say(string.format(L.RAID_LINE, r.id, r.title or "?", dateOf(r.starts), L.RAID_STATUS[r.status] or r.status or "?", r.sr or 0,
					#(r.reserves or {})))
			end
		end
		local raid = Loot.Raid()
		say(raid and string.format(L.RAID_CURRENT, raid.title or "?", dateOf(raid.starts), db.ActiveRaid and L.CHOSEN or L.AUTO)
			or L.RAID_NONE)
		refresh()
	elseif cmd == "awards" or cmd == "log" then -- /cr log: its name before 1.9.0
		local awards = Loot.Awards()
		if #awards == 0 then say(L.LOG_EMPTY) end
		local plus = {}
		for _, a in ipairs(awards) do
			local key, adds = Core.Fold(a.name), Core.AddsPlus(a, gameQuality)
			if adds then plus[key] = (plus[key] or 0) + 1 end
			say(string.format("%s %s — %s %s%s", dateOf(a.at), a.itemName ~= "" and a.itemName or string.format(L.ITEM, a.item), a.name,
				Core.KIND_NAMES[a.kind] or a.kind, adds and " +" .. plus[key] or ""))
		end
	elseif cmd == "time" then
		local s = tonumber(rest)
		if s and s >= 5 and s <= 60 then Loot.DB().Settings.Seconds = s end
		say(string.format(L.ROLL_LASTS, Loot.Seconds()))
	elseif cmd == "auto" then
		local st = Loot.DB().Settings
		st.AutoOpen = st.AutoOpen == false
		say(st.AutoOpen and L.AUTO_ON or L.AUTO_OFF)
	elseif cmd == "loot" then
		if addon.LootPanel then addon.LootPanel.Toggle() end
	elseif cmd == "rolls" then
		if addon.RollUI then addon.RollUI.Toggle() end
	elseif cmd == "raids" then
		if addon.Main then addon.Main.Show("lead", 1) end
	elseif cmd == "signup" or cmd == "sr" then
		if addon.Main then addon.Main.Show("mine") end
	elseif cmd == "guest" then
		-- /cr guest: a random's soft reserves, entered by hand (LeadUI.Command).
		if addon.LeadUI and Loot.Allowed(L.GUEST_CANNOT.officer) then addon.LeadUI.Command(rest) end
	elseif cmd == "craft" then
		-- /cr craft opens the craft orders, /cr craft <query> searches the catalog too.
		if addon.CraftUI then addon.CraftUI.Show() end
		if rest ~= "" and addon.CraftUI then addon.CraftUI.Search(rest) end
	elseif cmd == "invite" then
		if addon.Invite then addon.Invite.InviteSignups() end
	elseif cmd == "gather" then
		-- /cr gather opens or closes the raid gathering, /cr gather 20 opens it for 20 minutes, /cr gather stop closes.
		local inv = addon.Invite
		if not inv then return end
		if rest == "stop" then
			inv.StopGather()
		elseif tonumber(rest) then
			inv.Gather(nil, tonumber(rest))
		else
			inv.ToggleGather()
		end
	elseif cmd == "config" or cmd == "options" or cmd == "settings" then
		if addon.OptionsUI then addon.OptionsUI.Show() end
	elseif cmd == "gamedata" then
		-- /cr gamedata: whether the game data for the LibForever* libraries is recorded, its bucket and counts.
		if addon.GameData then addon.GameData.Status() end
	elseif cmd == "mapshots" then
		-- /cr mapshots: pictures of the minimap inside dungeons, on or off.
		if addon.MapShots then addon.MapShots.Command(rest) end
	else
		-- The help: everyone's few commands, then the loot and raid ones of the guild master and officers.
		for _, line in ipairs(L.HELP) do say(line) end
		if Loot.IsOfficer() then
			for _, line in ipairs(L.HELP_OFFICER) do say(line) end
		end
	end
end

SLASH_CRLOOT1, SLASH_CRLOOT2, SLASH_CRLOOT3 = "/cr", "/crl", "/crloot"
SlashCmdList.CRLOOT = slash

-- Events ---------------------------------------------------------------------------------------------------------------

local frame = CreateFrame("Frame")
local handlers = {
	ADDON_LOADED = function(name)
		if name ~= ADDON_NAME then return end
		local db = Loot.DB()
		Core.Prune(db, now())
		Core.PruneEdits(db, Loot.SiteSync(), now())
		if addon.SignupCore then addon.SignupCore.Prune(db, Loot.SiteSync(), now()) end
		Loot.parse = Core.RollParser(type(RANDOM_ROLL_RESULT) == "string" and RANDOM_ROLL_RESULT or "%s rolls %d (%d-%d)")
		hookTooltips()
		refresh()
	end,
	CHAT_MSG_SYSTEM = Loot.OnRoll,
	LOOT_OPENED = lootOpened,
	LOOT_READY = lootOpened,
	LOOT_SLOT_CLEARED = slotCleared,
	LOOT_CLOSED = function()
		-- An award the game has not answered yet: whether they got the item is the master looter's to say.
		local open = handed
		Loot.items, handed = {}, {}
		for _, h in pairs(open) do
			if h.kind then
				settle(h.item)
				wait(h.item, h.name, h.kind, h.roll, L.ML_CLOSED)
			end
		end
		if addon.LootPanel then addon.LootPanel.LootClosed() end
		refresh()
	end,
	TRADE_SHOW = tradeShown,
	TRADE_ACCEPT_UPDATE = tradeAccepted,
	UI_INFO_MESSAGE = tradeDone,
	GROUP_ROSTER_UPDATE = refresh,
	PLAYER_ENTERING_WORLD = refresh,
	ZONE_CHANGED_NEW_AREA = refresh,
}
for event in pairs(handlers) do pcall(frame.RegisterEvent, frame, event) end
frame:SetScript("OnEvent", function(_, event, ...) handlers[event](...) end)
