-- Raid signups taken in the game, without the game: the site's spec keys and the role each gives, the records an
-- officer's addon keeps for CR Sidekick (ChainReactionCompanionDB.loot.Signups, docs/cr-loot-sync.md of Sidekick),
-- how they lie over the site's data until the site has them, what a member's addon is told of each coming raid, and how
-- a member's own signup stands: waiting for an officer, handed to one, refused, on the site. SignupGame.lua drives it,
-- CommCore.lua carries it between the addons, MemberUI.lua shows it.
local _, addon = ...
local S = {}
addon.SignupCore = S
local Loot = addon.LootCore

S.LEVEL = 60 -- the raids' level: a character below it cannot sign up
S.SR_MAX = 3 -- reserves per character at most, as the site takes them
S.SR_COOLDOWN = 30 -- taking a reserve back or swapping one waits this long after the last change, as on the site
S.KEEP = 7 * 86400 -- a record Sidekick never took is dropped after this long, as the raid edits are
S.MEMBER_KEEP = 14 * 86400 -- a member's own signup no officer settled is dropped after this long
S.ANSWERS = { "yes", "maybe", "no" }
S.STATUSES = { yes = true, maybe = true, no = true }

-- Specs ----------------------------------------------------------------------------------------------------------------

-- SPECS are the site's spec keys (wow.Spec) by class (the game's class file name), in the site's order.
S.SPECS = {
	WARRIOR = { "warrior_dps", "warrior_protection" },
	PALADIN = { "paladin_holy", "paladin_protection", "paladin_retribution" },
	HUNTER = { "hunter_dps" },
	ROGUE = { "rogue_dps" },
	PRIEST = { "priest_healer", "priest_dps" },
	SHAMAN = { "shaman_elemental", "shaman_enhancement", "shaman_restoration" },
	MAGE = { "mage_dps" },
	WARLOCK = { "warlock_dps" },
	DRUID = { "druid_balance", "druid_feralcat", "druid_feralbear", "druid_restoration" },
}
-- The roles the specs give on the site; every other spec is dps.
local ROLES = {
	warrior_protection = "tank", paladin_protection = "tank", druid_feralbear = "tank",
	paladin_holy = "healer", priest_healer = "healer", shaman_restoration = "healer", druid_restoration = "healer",
}
local CLASS = {}
for class, specs in pairs(S.SPECS) do
	for _, key in ipairs(specs) do CLASS[key] = class end
end

-- RoleOf is the role a spec key gives ("tank", "healer", "dps"); nil for an unknown key.
function S.RoleOf(spec)
	if CLASS[spec] then return ROLES[spec] or "dps" end
end

-- ValidSpec says spec is a site spec key, of class when it is known.
function S.ValidSpec(spec, class)
	return CLASS[spec] ~= nil and (class == nil or CLASS[spec] == class)
end

-- Name is a character's first name as the site knows it, from a name as the game gives it ("Тошка-Realm", "Danpiel
-- Evergrowing"): the realm and a surname go, the letters keep their case. nil when nothing is left.
function S.Name(s)
	if type(s) ~= "string" then return nil end
	return s:match("^%s*([^%s%-]+)")
end

local function list(t)
	return type(t) == "table" and t or {}
end

local function copy(t)
	if type(t) ~= "table" then return nil end
	local out = {}
	for i, v in ipairs(t) do out[i] = v end
	return out
end

-- SameSet says two lists hold the same items in any order; nil equals only nil.
function S.SameSet(a, b)
	if a == nil or b == nil then return a == b end
	if #a ~= #b then return false end
	local n = {}
	for _, x in ipairs(a) do n[x] = (n[x] or 0) + 1 end
	for _, x in ipairs(b) do
		if not n[x] or n[x] == 0 then return false end
		n[x] = n[x] - 1
	end
	return true
end

-- The officer's records (ChainReactionCompanionDB.loot.Signups) ----------------------------------------------------
-- One record per raid and character, as the contract has it: { Uid = "<raid>:<name>", Raid, Name, Status, Spec,
-- Reserves, At, Changed, By }. Spec and Reserves are absent when the member left them as they were; At is when the
-- member made the signup (their addon's clock), Changed when this addon last changed the record, By the officer. A
-- random's record, which the officer entered by hand (Randoms below), has Guest = true, and Class (the class file
-- name) when the officer's game showed it. SRAt, this addon's own (Sidekick does not send it), is the member's last change of the reserves it knows of
-- (Cooldown).
-- CR Sidekick uploads them after a /reload or logout and says so in LootSync.lua (uploaded.signups).

function S.Records(db)
	if type(db.Signups) ~= "table" then db.Signups = {} end
	return db.Signups
end

-- FromOfficer says an officer's CR Sidekick wrote the site's data (sync), so the signups and craft orders kept beside it
-- reach the site, whatever character took them. A member's Sidekick (0.37.0 and newer) brings the raids into the game
-- and uploads neither; it writes the officers' features (roster, bank, calendar) as off. An officer who has switched
-- all three off cannot be told from a member.
function S.FromOfficer(sync)
	local f = sync and sync.features
	if type(f) ~= "table" or f.loot == false then return false end
	return f.roster == true or f.bank == true or f.calendar == true
end

-- Uploaded is when Sidekick last uploaded the signups (0: never, or a Sidekick that does not).
function S.Uploaded(sync)
	local up = sync and type(sync.uploaded) == "table" and sync.uploaded.signups
	return type(up) == "number" and up or 0
end

-- Pending says the record has not reached the site yet.
function S.Pending(rec, sync)
	return type(rec) == "table" and (rec.Changed or 0) > S.Uploaded(sync)
end

-- Find is the character's record for a raid (and its place); nil without one.
function S.Find(db, raid, name)
	local key = Loot.Fold(name)
	if key == "" then return nil end
	for i, rec in ipairs(S.Records(db)) do
		if type(rec) == "table" and rec.Raid == raid and Loot.Fold(rec.Name) == key then return rec, i end
	end
end

-- Put keeps a signup ({Raid, Name, Status, Spec, Reserves, At}; Guest and Class for a random's) the officer's addon took, by the officer by: a new
-- record, or the character's record for the raid replaced whole (Changed now). A signup older than the one kept (an
-- earlier At) and the same signup again change nothing. Returns the record kept and whether it changed.
function S.Put(db, su, by, now)
	local old, i = S.Find(db, su.Raid, su.Name)
	if old and ((old.At or 0) > (su.At or 0) or old.At == su.At and old.Status == su.Status and old.Spec == su.Spec
		and S.SameSet(old.Reserves, su.Reserves)) then
		return old, false
	end
	local rec = {
		Uid = su.Raid .. ":" .. su.Name, Raid = su.Raid, Name = su.Name, Status = su.Status, Spec = su.Spec,
		Reserves = copy(su.Reserves), At = su.At or now, Changed = now, By = by or "", SRAt = su.SRAt,
		Guest = su.Guest and true or nil, Class = su.Guest and su.Class or nil,
	}
	local recs = S.Records(db)
	if i then recs[i] = rec else recs[#recs + 1] = rec end
	return rec, true
end

-- Prune drops the records the site has (Changed up to uploaded.signups), those Sidekick never took within KEEP, and
-- broken ones.
function S.Prune(db, sync, now)
	local kept = {}
	for _, rec in ipairs(S.Records(db)) do
		if type(rec) == "table" and rec.Uid and type(rec.Raid) == "number" and type(rec.Name) == "string"
			and S.Pending(rec, sync) and (rec.Changed or 0) >= now - S.KEEP then
			kept[#kept + 1] = rec
		end
	end
	db.Signups = kept
end

-- PendingCount is how many records have not reached the site yet.
function S.PendingCount(db, sync)
	local n = 0
	for _, rec in ipairs(S.Records(db)) do
		if S.Pending(rec, sync) then n = n + 1 end
	end
	return n
end

-- Overlay is a copy of the site's raid with signups (records not on the site yet) laid over it: the character's answer
-- and spec replace the site's (keeping their place, group and slug), a "no" moves them to `declined` and takes their
-- reserves back, the items they picked replace their reserves while the raid's reserves are open (up to its SR,
-- without hard reserves and items off its loot list, as the site does). A random's reserves, an officer's entry,
-- replace theirs while the raid is not done. Entries laid over carry .pending (the record), a random's .guest; the
-- raid counts the records in .signupsPending.
function S.Overlay(raid, recs)
	local out = {}
	for k, v in pairs(raid) do out[k] = v end
	local signups, declined, reserves = copy(list(raid.signups)), copy(list(raid.declined)), copy(list(raid.reserves))
	for _, rec in ipairs(recs) do
		local key = Loot.Fold(rec.Name)
		local prev, place, slug
		for j = #signups, 1, -1 do
			if Loot.Fold(signups[j].name) == key then
				prev, place = signups[j], j
				table.remove(signups, j)
			end
		end
		for j = #declined, 1, -1 do
			if Loot.Fold(declined[j].name) == key then
				slug = declined[j].slug
				table.remove(declined, j)
			end
		end
		slug = prev and prev.slug or slug or Loot.SlugOf(raid, rec.Name)
		if slug == "" and rec.Guest then slug = Loot.Fold(rec.Name) end -- the site's slug of a first name
		local guest = rec.Guest or prev and prev.guest or nil
		local takeBack = rec.Status == "no"
			or rec.Reserves and (out.status == "open" or rec.Guest and out.status ~= "done")
		if takeBack then
			for j = #reserves, 1, -1 do
				if Loot.Fold(reserves[j].name) == key then table.remove(reserves, j) end
			end
		end
		if rec.Status == "no" then
			declined[#declined + 1] = { name = rec.Name, slug = slug, pending = rec, guest = guest }
		else
			local entry = { name = rec.Name, slug = slug, status = rec.Status, group = prev and prev.group or 0,
				role = S.RoleOf(rec.Spec) or prev and prev.role, spec = rec.Spec or prev and prev.spec or "", pending = rec,
				guest = guest }
			if place then table.insert(signups, place, entry) else signups[#signups + 1] = entry end
			if takeBack then
				local n = 0
				for _, item in ipairs(rec.Reserves) do
					if n < (out.sr or 0) and not Loot.Hard(raid, item) and S.OnList(raid, item) then
						reserves[#reserves + 1] = { item = item, name = rec.Name, slug = slug, pending = rec }
						n = n + 1
					end
				end
			end
		end
	end
	out.signups, out.declined, out.reserves = signups, declined, reserves
	out.signupsPending = #recs
	return out
end

-- WithSignups is the site's data with the records not on the site yet laid over their raids (Overlay); the data
-- itself when there are none.
function S.WithSignups(sync, db)
	if not sync or type(db.Signups) ~= "table" or #db.Signups == 0 then return sync end
	local byRaid, any = {}, false
	for _, rec in ipairs(db.Signups) do
		if S.Pending(rec, sync) and S.STATUSES[rec.Status] and type(rec.Name) == "string" then
			byRaid[rec.Raid] = byRaid[rec.Raid] or {}
			table.insert(byRaid[rec.Raid], rec)
			any = true
		end
	end
	if not any then return sync end
	local raids, changed = {}, false
	for i, raid in ipairs(sync.raids) do
		if byRaid[raid.id] then
			raids[i], changed = S.Overlay(raid, byRaid[raid.id]), true
		else
			raids[i] = raid
		end
	end
	if not changed then return sync end
	local out = {}
	for k, v in pairs(sync) do out[k] = v end
	out.raids = raids
	return out
end

-- OnList says an item is on a raid's loot list (boss by boss, raid.loot); any item is when the raid has none.
function S.OnList(raid, item)
	local any = false
	for _, b in ipairs(list(raid and raid.loot)) do
		for _, x in ipairs(list(type(b) == "table" and b.items)) do
			if x == item then return true end
			any = true
		end
	end
	return not any
end

-- Randoms --------------------------------------------------------------------------------------------------------------
-- A character from outside the guild (a random) has no signup of its own in the game: it tells an officer or the
-- master looter the items it reserves, and the officer enters them in the raid's details (LeadUI.lua) or with
-- /cr guest. The officer's addon keeps that as a record with Guest = true, which Sidekick uploads as any other; the site
-- signs the random up as a guest of the raid (docs/cr-loot-sync.md of Sidekick). An officer's entry takes the reserves
-- while the raid is not done (randoms join at its start, after the reserves closed), within the raid's SR, without
-- hard reserves or items off its loot list, and without the cooldown between changes. The record lies over the raid at
-- once (Overlay), so the rolls of the loot window count the random's reserves before any upload.

S.GUEST_NAME_MAX = 24 -- letters in a random's name at most, as the site takes it

-- capital is s with its first letter capital, Latin or Cyrillic (UTF-8); the rest as it is.
local function capital(s)
	local b1, b2 = s:byte(1, 2)
	if b1 and b1 >= 97 and b1 <= 122 then return string.char(b1 - 32) .. s:sub(2) end
	if b1 == 208 and b2 and b2 >= 176 and b2 <= 191 then return "\208" .. string.char(b2 - 32) .. s:sub(3) end -- а-п
	if b1 == 209 and b2 and b2 >= 128 and b2 <= 143 then return "\208" .. string.char(b2 + 32) .. s:sub(3) end -- р-я
	if b1 == 209 and b2 and b2 >= 144 and b2 <= 159 then return "\208" .. string.char(b2 - 16) .. s:sub(3) end -- ѐ-џ
	return s
end

-- GuestName is a random's name as the records keep it and the site shows it: the first name (a realm and a surname
-- dropped) in small letters with the first one capital, the game's way ("тошка" is Тошка). nil unless it is letters
-- only (no digits, no item link), at most GUEST_NAME_MAX of them.
function S.GuestName(s)
	local name = S.Name(s)
	if not name or name:gsub("%a", ""):gsub("[\192-\255][\128-\191]+", "") ~= "" then return nil end
	local _, letters = name:gsub("[^\128-\191]", "")
	if letters > S.GUEST_NAME_MAX then return nil end
	return capital(Loot.Lower(name))
end

-- Guests are a raid's randoms who come (signups marked guest: "yes" or "maybe"), in the raid's order: { name, slug,
-- reserves = { items }, pending = the record not on the site yet, or nil }.
function S.Guests(raid)
	local out = {}
	for _, su in ipairs(list(raid and raid.signups)) do
		if su.guest then
			out[#out + 1] = { name = su.name, slug = su.slug, reserves = S.Answer(raid, su.name).reserves,
				pending = su.pending }
		end
	end
	return out
end

-- GuestEdit is a random's reserves (held) after an officer's change of item: taken, or given back when held. nil and
-- why when it is not allowed: "done" (the raid is over), "hard" (a hard reserve), "list" (off the raid's loot list),
-- "full" (the raid's SR held already).
function S.GuestEdit(raid, held, item)
	if raid.status == "done" then return nil, "done" end
	local out, at = copy(held) or {}, nil
	for i, x in ipairs(out) do
		if x == item then at = i end
	end
	if at then
		table.remove(out, at)
		return out
	end
	if Loot.Hard(raid, item) then return nil, "hard" end
	if not S.OnList(raid, item) then return nil, "list" end
	if #out >= (raid.sr or 0) then return nil, "full" end
	out[#out + 1] = item
	return out
end

-- GuestSignup is the signup an officer's change makes for a random of a raid (raid: with the records laid over), for
-- Put: fields item (an item id, GuestEdit's) or remove (the random leaves the raid: "no", which gives the reserves
-- back). class is the random's class file name when known. nil and why as GuestEdit's, or "item" without an item.
function S.GuestSignup(raid, name, fields, class, now)
	if raid.status == "done" then return nil, "done" end
	local answer = S.Answer(raid, name)
	local su = { Raid = raid.id, Name = name, Status = "yes", At = now, Guest = true, Class = class }
	if answer.status == "maybe" then su.Status = "maybe" end
	if fields.remove then
		su.Status, su.Reserves = "no", {}
		return su
	end
	if type(fields.item) ~= "number" then return nil, "item" end
	local why
	su.Reserves, why = S.GuestEdit(raid, answer.status ~= "no" and answer.reserves or {}, fields.item)
	if not su.Reserves then return nil, why end
	return su
end

-- Forget drops the character's record for a raid (a random taken back before the site had them); says it was there.
function S.Forget(db, raid, name)
	local _, i = S.Find(db, raid, name)
	if i then table.remove(S.Records(db), i) end
	return i ~= nil
end

-- The cooldown between changes -----------------------------------------------------------------------------------------
-- A member changes the soft reserves they hold in a raid at most once every SR_COOLDOWN seconds: an item goes into a
-- free reserve at any time, but taking one back or swapping it waits SR_COOLDOWN after the character's last change of
-- its reserves, wherever that was made (the site sends it as signups[].srChanged). The member's addon shows the time
-- left and refuses a change too early (Edit); the officer's addon refuses such a signup (Cooldown); the site checks
-- it once more. An answer of "no" gives the reserves back at any time, as on the site.

-- Removes says the set of reserves after gives back an item of the set before.
function S.Removes(before, after)
	local kept = {}
	for _, item in ipairs(list(after)) do kept[item] = true end
	for _, item in ipairs(list(before)) do
		if not kept[item] then return true end
	end
	return false
end

-- Wait is how many seconds are left at the time at before a reserve may be given back or swapped, the last change
-- having been at last (0 or nil: none); 0 when it may now.
function S.Wait(last, at)
	if type(last) ~= "number" or last <= 0 or type(at) ~= "number" then return 0 end
	return math.max(0, last + S.SR_COOLDOWN - at)
end

-- LastChange is when the player last changed their reserves in a raid of the view, as far as this addon knows: the
-- site's time (mine.srChanged), the record an officer keeps for them (held.SRAt) and their own changes in the game
-- (m.SRAt, by raid id). 0 for none.
function S.LastChange(m, raid)
	local last = raid.mine and raid.mine.srChanged or 0
	if raid.held and type(raid.held.SRAt) == "number" then last = math.max(last, raid.held.SRAt) end
	local own = m and type(m.SRAt) == "table" and m.SRAt[raid.id]
	if type(own) == "number" then last = math.max(last, own) end
	return last
end

-- Cooldown checks a member's signup (Check's) on the officer's addon: the seconds the member still had to wait when
-- they made it (0: none), against the site's raid (without the records laid over it) and this addon's record for
-- them (db; pending, by sync). A signup that keeps the reserves or only fills free ones never waits. It sets su.SRAt,
-- the last change the record keeps: the signup's time when it changes the reserves, else the record's before.
function S.Cooldown(su, raid, db, sync)
	local held = S.Find(db, su.Raid, su.Name)
	if held and not S.Pending(held, sync) then held = nil end
	local answer = S.Answer(raid, su.Name)
	local before = held and held.Reserves or answer.reserves
	su.SRAt = held and held.SRAt or nil
	if not su.Reserves or raid.status ~= "open" or su.Status == "no" or S.SameSet(before, su.Reserves) then return 0 end
	local last = math.max(answer.srChanged or 0, held and held.SRAt or 0)
	local wait = S.Removes(before, su.Reserves) and S.Wait(last, su.At) or 0
	if wait == 0 then su.SRAt = su.At end
	return wait
end

-- What a member is told -----------------------------------------------------------------------------------------------

-- Answer is how the site's raid has a character: { status = "yes"|"maybe"|"no"|nil, spec = key or nil, reserves =
-- { items }, srChanged = when the character last changed its reserves itself, or nil }.
function S.Answer(raid, name)
	local key = Loot.Fold(name)
	local out = { reserves = {} }
	if key == "" then return out end
	for _, su in ipairs(list(raid.signups)) do
		if Loot.Fold(su.name) == key and (su.status == "yes" or su.status == "maybe") then
			out.status = su.status
			out.spec = type(su.spec) == "string" and su.spec ~= "" and su.spec or nil
			out.srChanged = type(su.srChanged) == "number" and su.srChanged > 0 and su.srChanged or nil
			break
		end
	end
	if not out.status then
		for _, d in ipairs(list(raid.declined)) do
			if Loot.Fold(d.name) == key then
				out.status = "no"
				break
			end
		end
	end
	for _, r in ipairs(list(raid.reserves)) do
		if Loot.Fold(r.name) == key then out.reserves[#out.reserves + 1] = r.item end
	end
	return out
end

-- View is what a member is told of the guild's coming raids (not done), soonest first: each raid's title, zone,
-- start, state, SR count, closing time, loot list boss by boss, the items' names, hard reserves; the member's answer as
-- the site has it (mine) and the record of this officer's addon for them that has not reached the site (held).
-- sync is the site's data with the raid edits laid over it (not the signups: mine is the site's). people is the same
-- with the signups not on the site yet laid over it (WithSignups): who goes (team: name, spec, role, status, group,
-- guest) and what each reserved (picks: item, name) are told as the officers see them.
function S.View(sync, db, name, people)
	local out = {}
	for _, raid in ipairs(Loot.SortedRaids(sync)) do
		if raid.status ~= "done" then
			local held = name and S.Find(db, raid.id, name)
			out[#out + 1] = {
				id = raid.id, title = raid.title, zoneName = raid.zoneName, instance = raid.instance, starts = raid.starts,
				status = raid.status, sr = raid.sr, locks = raid.locks, loot = list(raid.loot), items = list(raid.items),
				hard = list(raid.hard), mine = S.Answer(raid, name),
				held = held and S.Pending(held, sync) and held or nil,
			}
			local full = people and Loot.RaidByID(people, raid.id)
			if full then
				local r = out[#out]
				r.team, r.picks = S.Team(full)
			end
		end
	end
	return out
end

-- Team is who goes to a raid (yes or maybe) and what they reserved: { { name, spec, role, status, group, guest } },
-- { { item, name } }.
function S.Team(raid)
	local team, picks, in_ = {}, {}, {}
	for _, s in ipairs(list(raid.signups)) do
		if type(s.name) == "string" and s.name ~= "" and s.status ~= "no" and not in_[s.name] then
			in_[s.name] = true
			local spec = type(s.spec) == "string" and s.spec ~= "" and s.spec or nil
			team[#team + 1] = { name = s.name, spec = spec, role = s.role or S.RoleOf(spec), status = s.status,
				group = s.group or 0, guest = s.guest and true or nil }
		end
	end
	for _, r in ipairs(list(raid.reserves)) do
		if in_[r.name] and type(r.item) == "number" then picks[#picks + 1] = { item = r.item, name = r.name } end
	end
	return team, picks
end

-- ClassOf is the class file name a spec key belongs to; nil for an unknown one.
function S.ClassOf(spec)
	return CLASS[spec]
end

-- Check reads a member's signup (CommCore.Parse's S) for the officer's addon to keep. name is the first name of the
-- message's sender (never the message's own), member their guild roster entry ({class, …}; nil: not in the guild),
-- sync the officer's site data. Returns the signup ({Raid, Name, Status, Spec, Reserves, At}), or nil and why:
-- "guild", "raid" (not in the site's data, or done), "spec" (not of the character's class), "bad".
function S.Check(msg, name, member, sync)
	if not name or not member then return nil, "guild" end
	if type(msg.raid) ~= "number" or not S.STATUSES[msg.status] or type(msg.at) ~= "number" then return nil, "bad" end
	local raid = Loot.RaidByID(sync, msg.raid)
	if not raid or raid.status == "done" then return nil, "raid" end
	if msg.spec ~= nil and not S.ValidSpec(msg.spec, member.class) then return nil, "spec" end
	local reserves
	if msg.reserves then
		reserves = {}
		local seen = {}
		for _, item in ipairs(msg.reserves) do
			if type(item) ~= "number" or item <= 0 then return nil, "bad" end
			if not seen[item] then
				seen[item] = true
				reserves[#reserves + 1] = item
			end
		end
		if #reserves > S.SR_MAX then return nil, "bad" end
	end
	return { Raid = raid.id, Name = name, Status = msg.status, Spec = msg.spec, Reserves = reserves, At = msg.at }
end

-- The member's side (ChainReactionCompanionDB.signup) ------------------------------------------------------------
-- By character (name-realm), apart from `loot` (Sidekick never takes it): the raids an officer last sent (Raids, with
-- At when they came, From the officer, Generated the time of the officer's site data, Uploaded the officer's last
-- signup upload) and the player's own signups not settled yet (Pending, by raid id): { Raid, Status, Spec,
-- Reserves, At, State, Officer, Changed, Handed, Why, Next, Sent, To, Tries }. State is "draft" (no answer chosen,
-- not sent), "pending" (to send, or sent and not acknowledged), "handed" (an officer keeps it: Officer, Changed by
-- the officer's clock) or "refused" (Why). Prompted lists the raids whose signup opened by itself (at the end).
-- SRAt (raid id → time) is when the player last changed their reserves in the game, for the cooldown (LastChange).

function S.Member(saved, char)
	if type(saved.signup) ~= "table" then saved.signup = {} end
	local s = saved.signup
	if type(s.Chars) ~= "table" then s.Chars = {} end
	local c = s.Chars[char]
	if type(c) ~= "table" then
		c = {}
		s.Chars[char] = c
	end
	if type(c.Raids) ~= "table" then c.Raids = {} end
	if type(c.Pending) ~= "table" then c.Pending = {} end
	return c
end

-- Shown is the player's answer to show for a raid of the view, and how it stands: their own signup not settled yet,
-- else the one an officer keeps for them (raid.held: "handed", or "saved" when this is the officer's own addon,
-- raid.here), else the site's ("site", or "none" without an answer). { status, spec, reserves, state, rec }.
function S.Shown(m, raid)
	local mine = raid.mine or {}
	local p = m and m.Pending[raid.id]
	if p then
		return { status = p.Status, spec = p.Spec or mine.spec, reserves = copy(p.Reserves or mine.reserves) or {},
			state = p.State or "pending", rec = p }
	end
	local h = raid.held
	if h then
		return { status = h.Status, spec = h.Spec or mine.spec, reserves = copy(h.Reserves or mine.reserves) or {},
			state = raid.here and "saved" or "handed", rec = h, officer = raid.heldBy }
	end
	return { status = mine.status, spec = mine.spec, reserves = copy(mine.reserves) or {},
		state = mine.status and "site" or "none" }
end

-- Edit is the player's signup for a raid after one change, from what is shown: fields status (an answer), spec (a
-- key) or item (an item id to take or give back). A "no" gives every reserve back. wait is the seconds left of the
-- cooldown between changes (Wait; nil or 0: none). nil and why when the change is not allowed: "closed" (the raid's
-- reserves are not open), "answer" (no "yes" or "maybe" to pick for), "hard" (a hard reserve), "full" (the raid's SR
-- picked already), "cooldown" (giving a reserve back before the cooldown is over; a free one is filled at any time).
function S.Edit(shown, raid, fields, wait)
	local rec = { Status = shown.status, Spec = shown.spec, Reserves = copy(shown.reserves) or {} }
	if fields.status then
		rec.Status = fields.status
		if fields.status == "no" then rec.Reserves = {} end
	end
	if fields.spec then rec.Spec = fields.spec end
	if fields.item then
		if raid.status ~= "open" then return nil, "closed" end
		if rec.Status ~= "yes" and rec.Status ~= "maybe" then return nil, "answer" end
		if Loot.Hard(raid, fields.item) then return nil, "hard" end
		local at
		for i, item in ipairs(rec.Reserves) do
			if item == fields.item then at = i end
		end
		if at then
			if (wait or 0) > 0 then return nil, "cooldown" end
			table.remove(rec.Reserves, at)
		elseif #rec.Reserves >= (raid.sr or 0) then
			return nil, "full"
		else
			rec.Reserves[#rec.Reserves + 1] = fields.item
		end
	end
	return rec
end

-- Outgoing is a signup as it goes to the site: the reserves only while the raid's reserves are open and the answer
-- is not "no" (otherwise the site keeps or drops them by itself), the whole set then.
function S.Outgoing(rec, raid)
	local open = raid and raid.status == "open" and rec.Status ~= "no"
	return { Raid = rec.Raid, Status = rec.Status, Spec = rec.Spec, Reserves = open and copy(rec.Reserves or {}) or nil,
		At = rec.At }
end

-- Matches says the site's answer (mine) shows the signup as sent. A "no" has no spec on the site (declined).
function S.Matches(rec, mine, raid)
	if not mine or rec.Status ~= mine.status then return false end
	if rec.Status ~= "no" and rec.Spec and rec.Spec ~= mine.spec then return false end
	if rec.Status ~= "no" and rec.Reserves and raid and raid.status == "open"
		and not S.SameSet(rec.Reserves, mine.reserves or {}) then
		return false
	end
	return true
end

-- Take keeps the raids an officer sent (reply: CommCore.ParseReply; from: the officer's name) as the member's raids
-- and settles the player's own signups by them. A signup the site shows as sent is done with; so is one whose
-- officer no longer keeps it after an upload that came later (the site has answered it: it shows as the site has
-- it), and one of a raid no longer coming. One whose officer lost it before any upload goes again.
function S.Take(m, reply, from, now)
	m.Raids, m.At, m.From, m.Relay = reply.raids, now, from, nil
	m.Generated, m.Uploaded = reply.generated, reply.uploaded
	local byID = {}
	for _, raid in ipairs(reply.raids) do
		byID[raid.id] = raid
		if raid.held then raid.heldBy = from end
	end
	for id, p in pairs(m.Pending) do
		local raid = byID[id]
		if not raid then
			m.Pending[id] = nil
		elseif (p.State == "pending" or p.State == "handed") and p.Status and S.Matches(p, raid.mine, raid) then
			m.Pending[id] = nil
		elseif p.State == "handed" and Loot.Fold(p.Officer) == Loot.Fold(from) then
			local h = raid.held
			if h and h.At == p.At then
				p.Changed = h.Changed
			elseif h and (h.At or 0) > (p.At or 0) then
				m.Pending[id] = nil -- a later signup of the player's, from elsewhere, is kept
			elseif (reply.uploaded or 0) >= (p.Changed or 0) then
				m.Pending[id] = nil
			else
				p.State, p.Next, p.Sent = "pending", nil, nil
			end
		end
	end
end

-- TakeRelayed keeps the raids another member passed on (reply: CommCore.ParseReply's W; by: that member's name) when
-- no officer is online: From and At are the officer they came from and when that member got them, Relay = { by, got }
-- says they were passed on. The player's own answers stay as they were (the member passing them on does not know
-- them), and nothing of the player's signups is settled by them.
function S.TakeRelayed(m, reply, by, now)
	local old = {}
	for _, raid in ipairs(m.Raids) do old[raid.id] = raid end
	for _, raid in ipairs(reply.raids) do
		local o = old[raid.id]
		raid.mine = o and o.mine or { reserves = {} }
		raid.held, raid.heldBy = o and o.held, o and o.heldBy
	end
	m.Raids, m.Generated = reply.raids, reply.generated
	m.From, m.At, m.Relay = reply.officer, reply.at, { by = by, got = now }
end

-- PruneMember drops the player's own signups nobody settled within MEMBER_KEEP, and their changes of reserves as old.
function S.PruneMember(m, now)
	for id, p in pairs(m.Pending) do
		if type(p) ~= "table" or (p.At or 0) < now - S.MEMBER_KEEP then m.Pending[id] = nil end
	end
	if type(m.SRAt) == "table" then
		for id, at in pairs(m.SRAt) do
			if type(at) ~= "number" or at < now - S.MEMBER_KEEP then m.SRAt[id] = nil end
		end
	end
end

-- The signup that opens by itself ---------------------------------------------------------------------------------------
-- After a login or a reload, a coming raid the player has not answered opens its signup by itself (SignupGame.lua),
-- once: the member's data keeps the raids it was shown for (Prompted: raid id → true), so a reload does not open it
-- again, while a raid posted later gets its own.

-- Unanswered says the player has no answer for a raid of the view: none on the site, and no signup of their own
-- (waiting, handed to an officer, kept, refused, or a spec picked before an answer).
function S.Unanswered(m, raid)
	return S.Shown(m, raid).state == "none"
end

local function coming(raid, now)
	return raid.status ~= "done" and type(raid.starts) == "number" and raid.starts > now
end

-- Prompt lists the raids of the view (raids) the signup opens by itself for, soonest first: still to come (not done,
-- not started), not answered, not shown before. The first one opens; the list shows the rest, so all count as shown.
function S.Prompt(m, raids, now)
	local shown, out = list(m.Prompted), {}
	for _, raid in ipairs(raids) do
		if coming(raid, now) and not shown[raid.id] and S.Unanswered(m, raid) then out[#out + 1] = raid end
	end
	table.sort(out, function(a, b)
		if a.starts ~= b.starts then return a.starts < b.starts end
		return (a.id or 0) < (b.id or 0)
	end)
	return out
end

-- Prompted notes the raids shown (Prompt's) and forgets the ones no longer coming: not among raids (the view's, from
-- fresh data), started or done. Without shown it only forgets.
function S.Prompted(m, raids, now, shown)
	local keep, out = {}, {}
	for _, raid in ipairs(raids) do
		if coming(raid, now) then keep[raid.id] = true end
	end
	for id in pairs(list(m.Prompted)) do
		if keep[id] then out[id] = true end
	end
	for _, raid in ipairs(shown or {}) do out[raid.id] = true end
	m.Prompted = out
end
