-- Craft orders taken in the game, without the game (docs/crafts.md): the guild's crafts catalog as the site sends it
-- (LootSync.lua's crafts) and its search, the site's orders and what each status allows, the records an officer's
-- addon keeps for CR Sidekick (ChronicleCompanionForeverDB.loot.Orders) and how they lie over the site's orders until
-- the site has them, and a member's own orders and answers: waiting for an officer, handed to one, refused, on the
-- site. CraftGame.lua drives it, CommCore.lua carries it between the addons, CraftUI.lua shows it.
local _, addon = ...
local C = {}
addon.CraftCore = C
local Loot = addon.LootCore

C.KEEP = 7 * 86400 -- a record Sidekick never took is dropped after this long, as the signups are
C.MEMBER_KEEP = 14 * 86400 -- a member's own order or answer no officer settled is dropped after this long
C.NOTE_MAX = 100 -- characters in an order's note at most, as the site takes it
C.QUERY_MAX = 50 -- characters of a search that go to an officer
C.RESULTS = 15 -- recipes a search shows at most
C.HELD_MAX = 10 -- orders of one character an officer's addon keeps at most before the site has them

-- What each answer to an order needs: who gives it (the crafter character, or the asking one) and the site's statuses
-- it may follow, as the site has them.
C.MOVES = {
	accepted = { by = "crafter", from = { open = true } },
	done = { by = "crafter", from = { open = true, accepted = true } },
	declined = { by = "crafter", from = { open = true, accepted = true } },
	cancelled = { by = "asker", from = { open = true, accepted = true } },
}
C.STATUSES = { open = true, accepted = true, done = true, declined = true, cancelled = true }

local function list(t)
	return type(t) == "table" and t or {}
end

local function str(v)
	return type(v) == "string" and v or ""
end

local function num(v)
	return type(v) == "number" and v or 0
end

-- Fold is a text for searching: small letters, Cyrillic too, "ё" as "е".
function C.Fold(s)
	return (Loot.Lower(str(s)):gsub("\209\145", "\208\181"))
end

-- Chars is how many characters a UTF-8 text has; Cut is its first n characters.
function C.Chars(s)
	return select(2, str(s):gsub("[^\128-\191]", ""))
end

function C.Cut(s, n)
	s = str(s)
	if C.Chars(s) <= n then return s end
	local count, stop = 0, #s
	for i = 1, #s do
		local b = s:byte(i)
		if b < 0x80 or b >= 0xC0 then
			count = count + 1
			if count > n then
				stop = i - 1
				break
			end
		end
	end
	return s:sub(1, stop)
end

-- Name is a character's first name from a name as the game gives it ("Тошка-Realm"); nil when nothing is left.
function C.Name(s)
	if type(s) ~= "string" then return nil end
	return s:match("^%s*([^%s%-]+)")
end

local function same(a, b)
	local fa = Loot.Fold(a)
	return fa ~= "" and fa == Loot.Fold(b)
end
C.Same = same

-- The catalog (LootSync.lua's crafts) --------------------------------------------------------------------------------

local EMPTY = { recipes = {}, byId = {}, crafters = {}, professions = {} }
local built = setmetatable({}, { __mode = "k" })

-- Crafts is the site's crafts catalog, read once per data: { recipes (in the site's order, each { id, profession,
-- name, nameEn, item, search, crafters = { slug } }), byId, crafters (slug → { slug, name, skills = profession →
-- { skill, max } }), professions (id → name) }. Empty without the site's data or a Sidekick that sends none.
function C.Crafts(sync)
	local crafts = sync and type(sync.crafts) == "table" and sync.crafts or nil
	if not crafts then return EMPTY end
	if built[crafts] then return built[crafts] end
	local c = { recipes = {}, byId = {}, crafters = {}, professions = {} }
	for _, p in ipairs(list(crafts.professions)) do
		if type(p) == "table" and type(p.id) == "number" then c.professions[p.id] = str(p.name) end
	end
	for _, cr in ipairs(list(crafts.crafters)) do
		if type(cr) == "table" and type(cr.slug) == "string" and cr.slug ~= "" then
			local skills = {}
			for _, s in ipairs(list(cr.skills)) do
				if type(s) == "table" and type(s.profession) == "number" then
					skills[s.profession] = { skill = num(s.skill), max = num(s.max) }
				end
			end
			c.crafters[cr.slug] = { slug = cr.slug, name = str(cr.name), skills = skills }
		end
	end
	for _, r in ipairs(list(crafts.recipes)) do
		if type(r) == "table" and type(r.id) == "number" then
			local search = str(r.search) ~= "" and r.search or str(r.name) .. " " .. str(r.nameEn)
			local rec = { id = r.id, profession = num(r.profession), name = str(r.name), nameEn = str(r.nameEn),
				item = num(r.item), search = C.Fold(search), crafters = {} }
			for _, slug in ipairs(list(r.crafters)) do
				if type(slug) == "string" and slug ~= "" then rec.crafters[#rec.crafters + 1] = slug end
			end
			c.recipes[#c.recipes + 1] = rec
			c.byId[rec.id] = rec
		end
	end
	built[crafts] = c
	return c
end

-- Query reads what the player typed in the search: an item link or an item id searches by the item (with the link's
-- name as the text), anything else by its words. Returns text (at most QUERY_MAX characters) and item (0: none).
function C.Query(s)
	s = str(s)
	local id = tonumber(s:match("item:(%d+)") or "")
	if id then return C.Cut(s:match("%[(.-)%]") or "", C.QUERY_MAX), id end
	s = s:match("^%s*(.-)%s*$")
	if s:match("^%d+$") then return "", tonumber(s) end
	return C.Cut(s, C.QUERY_MAX), 0
end

local function matches(r, words)
	if #words == 0 then return false end
	for _, w in ipairs(words) do
		if not r.search:find(w, 1, true) then return false end
	end
	return true
end

-- Search finds the catalog's recipes for a query: by the item they make when item is given (and, finding none, by the
-- text), else those whose names hold every word of text. Returns the first max of them (all without max) and how many
-- there are.
function C.Search(crafts, text, item, max)
	local out, total = {}, 0
	local function take(r)
		total = total + 1
		if not max or #out < max then out[#out + 1] = r end
	end
	if (item or 0) > 0 then
		for _, r in ipairs(crafts.recipes) do
			if r.item == item then take(r) end
		end
		if total > 0 then return out, total end
	end
	local words = {}
	for w in C.Fold(text):gmatch("%S+") do words[#words + 1] = w end
	for _, r in ipairs(crafts.recipes) do
		if matches(r, words) then take(r) end
	end
	return out, total
end

-- Result is a recipe as a search shows it: { id, profession, item, name, nameEn, crafters = { { slug, name, skill } }
-- }, the crafters best first as the site has them, each with their skill in the recipe's profession.
function C.Result(crafts, r)
	local out = { id = r.id, profession = r.profession, item = r.item, name = r.name, nameEn = r.nameEn, crafters = {} }
	for _, slug in ipairs(r.crafters) do
		local cr = crafts.crafters[slug]
		local sk = cr and cr.skills[r.profession]
		out.crafters[#out.crafters + 1] = { slug = slug, name = cr and cr.name or slug, skill = sk and sk.skill or 0 }
	end
	return out
end

-- The site's orders (LootSync.lua's orders) --------------------------------------------------------------------------

function C.Orders(sync)
	local out = {}
	for _, o in ipairs(list(sync and sync.orders)) do
		if type(o) == "table" and type(o.id) == "number" then out[#out + 1] = o end
	end
	return out
end

function C.OrderByID(sync, id)
	for _, o in ipairs(list(sync and sync.orders)) do
		if type(o) == "table" and o.id == id then return o end
	end
end

-- Uploaded is when Sidekick last uploaded the orders (0: never, or a Sidekick that does not).
function C.Uploaded(sync)
	local up = sync and type(sync.uploaded) == "table" and sync.uploaded.orders
	return type(up) == "number" and up or 0
end

-- Allowed says the character name may give an answer (status) to an order of the site: theirs to give (the crafter's,
-- or the asker's to cancel) and one the order's status allows.
function C.Allowed(order, status, name)
	local rule = C.MOVES[status]
	if not rule or type(order) ~= "table" or not rule.from[order.status] then return false end
	if rule.by == "crafter" then return same(order.crafterName, name) end
	return same(order.forName, name)
end

-- The officer's records (ChronicleCompanionForeverDB.loot.Orders) -----------------------------------------------------
-- As the contract has them: an order { Uid = "o:<Name>:<At>", Kind = "new", Name, Recipe, Crafter, Note, At, Changed,
-- By } and an answer { Uid = "m:<Order>:<Name>", Kind = "move", Name, Order, Status, At, Changed, By }. Name is the
-- character that sent it, At when the player did it (their addon's clock), Changed when this addon stored it, By the
-- officer. CR Sidekick uploads them after a /reload or logout and says so in LootSync.lua (uploaded.orders).

function C.Records(db)
	if type(db.Orders) ~= "table" then db.Orders = {} end
	return db.Orders
end

-- Pending says the record has not reached the site yet.
function C.Pending(rec, sync)
	return type(rec) == "table" and (rec.Changed or 0) > C.Uploaded(sync)
end

function C.NewUid(name, at)
	return "o:" .. name .. ":" .. at
end

function C.MoveUid(order, name)
	return "m:" .. order .. ":" .. name
end

-- Find is the record of a Uid (and its place); nil without one.
function C.Find(db, uid)
	for i, rec in ipairs(C.Records(db)) do
		if type(rec) == "table" and rec.Uid == uid then return rec, i end
	end
end

local function put(db, rec)
	local _, i = C.Find(db, rec.Uid)
	local recs = C.Records(db)
	if i then recs[i] = rec else recs[#recs + 1] = rec end
	return rec
end

-- PutNew keeps an order ({ Name, Recipe, Crafter, Note, At }) by the officer by; the same order again (a retry)
-- changes nothing. Returns the record kept and whether it changed.
function C.PutNew(db, o, by, now)
	local uid = C.NewUid(o.Name, o.At)
	local old = C.Find(db, uid)
	if old and old.Recipe == o.Recipe and old.Crafter == o.Crafter and old.Note == (o.Note or "") then
		return old, false
	end
	return put(db, { Uid = uid, Kind = "new", Name = o.Name, Recipe = o.Recipe, Crafter = o.Crafter, Note = o.Note or "",
		At = o.At, Changed = now, By = by or "" }), true
end

-- PutMove keeps an answer ({ Name, Order, Status, At }): a later answer of the same character to the same order
-- replaces the record; an older one and the same one again change nothing. Returns the record and whether it changed.
function C.PutMove(db, mv, by, now)
	local uid = C.MoveUid(mv.Order, mv.Name)
	local old = C.Find(db, uid)
	if old and ((old.At or 0) > mv.At or old.At == mv.At and old.Status == mv.Status) then return old, false end
	return put(db, { Uid = uid, Kind = "move", Name = mv.Name, Order = mv.Order, Status = mv.Status, At = mv.At,
		Changed = now, By = by or "" }), true
end

-- Remove drops a record (an order the player withdrew before Sidekick took it).
function C.Remove(db, uid)
	local _, i = C.Find(db, uid)
	if i then table.remove(C.Records(db), i) end
	return i ~= nil
end

-- Prune drops the records the site has (Changed up to uploaded.orders), those Sidekick never took within KEEP, and
-- broken ones.
function C.Prune(db, sync, now)
	local kept = {}
	for _, rec in ipairs(C.Records(db)) do
		if type(rec) == "table" and type(rec.Uid) == "string" and (rec.Kind == "new" or rec.Kind == "move")
			and type(rec.Name) == "string" and C.Pending(rec, sync) and (rec.Changed or 0) >= now - C.KEEP then
			kept[#kept + 1] = rec
		end
	end
	db.Orders = kept
end

-- PendingCount is how many records have not reached the site yet.
function C.PendingCount(db, sync)
	local n = 0
	for _, rec in ipairs(C.Records(db)) do
		if C.Pending(rec, sync) then n = n + 1 end
	end
	return n
end

-- Check reads a member's order (CommCore.ParseCraft's o) for the officer's addon to keep. name is the first name of
-- the message's sender (never the message's own), member their guild roster entry (nil: not in the guild), crafts the
-- catalog. Returns the order ({ Name, Recipe, Crafter, Note, At }), or nil and why: "guild", "bad", "note" (too long),
-- "recipe" (not in the catalog), "crafter" (does not know it), "self" (the crafter is the sender), "many" (too many of
-- theirs wait for the site).
function C.Check(msg, name, member, crafts, db, sync)
	if not name or not member then return nil, "guild" end
	if type(msg.recipe) ~= "number" or type(msg.crafter) ~= "string" or type(msg.at) ~= "number" then
		return nil, "bad"
	end
	local note = str(msg.note)
	if C.Chars(note) > C.NOTE_MAX then return nil, "note" end
	local r = crafts.byId[msg.recipe]
	if not r then return nil, "recipe" end
	local knows = false
	for _, slug in ipairs(r.crafters) do
		if slug == msg.crafter then knows = true end
	end
	local cr = crafts.crafters[msg.crafter]
	if not knows or not cr then return nil, "crafter" end
	if same(cr.name, name) then return nil, "self" end
	if not C.Find(db, C.NewUid(name, msg.at)) then
		local held = 0
		for _, rec in ipairs(C.Records(db)) do
			if rec.Kind == "new" and same(rec.Name, name) and C.Pending(rec, sync) then held = held + 1 end
		end
		if held >= C.HELD_MAX then return nil, "many" end
	end
	return { Name = name, Recipe = r.id, Crafter = msg.crafter, Note = note, At = msg.at }
end

-- CheckMove reads a member's answer (CommCore.ParseCraft's m): the order must be in the site's data, the sender its
-- crafter (accepted, done, declined) or asker (cancelled), and its status on the site must allow the answer. Returns
-- { Name, Order, Status, At }, or nil and why: "guild", "bad", "order", "who", "status".
function C.CheckMove(msg, name, member, sync)
	if not name or not member then return nil, "guild" end
	local rule = C.MOVES[msg.status]
	if type(msg.order) ~= "number" or not rule or type(msg.at) ~= "number" then return nil, "bad" end
	local order = C.OrderByID(sync, msg.order)
	if not order then return nil, "order" end
	if not same(rule.by == "crafter" and order.crafterName or order.forName, name) then return nil, "who" end
	if not rule.from[order.status] then return nil, "status" end
	return { Name = name, Order = order.id, Status = msg.status, At = msg.at }
end

-- Overlay is the site's orders with the records not on the site yet laid over them, newest first: each order a copy
-- with held = { { Name, Status, At, Changed } } (the answers kept for it), and each order kept but not on the site as
-- one of id 0, status "open", held its record (Status "new").
function C.Overlay(sync, db)
	local crafts, out, byID = C.Crafts(sync), {}, {}
	for _, o in ipairs(C.Orders(sync)) do
		local c = {}
		for k, v in pairs(o) do c[k] = v end
		c.held = {}
		out[#out + 1] = c
		byID[o.id] = c
	end
	for _, rec in ipairs(C.Records(db)) do
		if C.Pending(rec, sync) then
			local h = { Name = rec.Name, Status = rec.Kind == "new" and "new" or rec.Status, At = rec.At, Changed = rec.Changed }
			if rec.Kind == "move" and byID[rec.Order] then
				table.insert(byID[rec.Order].held, h)
			elseif rec.Kind == "new" then
				local r = crafts.byId[rec.Recipe]
				local cr = crafts.crafters[rec.Crafter]
				out[#out + 1] = { id = 0, recipe = rec.Recipe, name = r and r.name or "", profession = r and r.profession or 0,
					crafter = rec.Crafter, crafterName = cr and cr.name or "", forName = rec.Name, note = rec.Note or "",
					status = "open", at = rec.At or 0, updated = rec.At or 0, held = { h }, uid = rec.Uid }
			end
		end
	end
	for i, o in ipairs(out) do o.place = i end
	table.sort(out, function(a, b)
		if (a.at or 0) ~= (b.at or 0) then return (a.at or 0) > (b.at or 0) end
		return a.place < b.place
	end)
	for _, o in ipairs(out) do o.place = nil end
	return out
end

-- For is the orders a character asked for or is asked to make.
function C.For(orders, name)
	local out = {}
	for _, o in ipairs(orders) do
		if same(o.forName, name) or same(o.crafterName, name) then out[#out + 1] = o end
	end
	return out
end

-- The member's side (ChronicleCompanionForeverDB.craft) --------------------------------------------------------------
-- By character (name-realm), apart from `loot` (Sidekick never takes it): the orders an officer last sent (Orders,
-- with At when they came, From the officer, Uploaded its last orders upload, Generated the time of its site data,
-- Professions id → name), the player's orders and answers not settled yet (Queue: "o:<At>" an order { Kind = "new",
-- Recipe, Crafter, Note, At, Name, CrafterName, Profession, ProfessionName }, "m:<order>" an answer { Kind = "move",
-- Order, Status, At, Name }; each with State "pending" (to send, or sent and not acknowledged), "handed" (an officer
-- keeps it: Officer, Changed by the officer's clock) or "refused" (Why), and Next, Sent, To, Tries while it goes),
-- and the statuses of the player's orders as last seen (Seen: order id → status), for the chat to tell what changed.

function C.Member(saved, char)
	if type(saved.craft) ~= "table" then saved.craft = {} end
	local s = saved.craft
	if type(s.Chars) ~= "table" then s.Chars = {} end
	local c = s.Chars[char]
	if type(c) ~= "table" then
		c = {}
		s.Chars[char] = c
	end
	if type(c.Orders) ~= "table" then c.Orders = {} end
	if type(c.Queue) ~= "table" then c.Queue = {} end
	if type(c.Professions) ~= "table" then c.Professions = {} end
	return c
end

-- QueueNew queues an order ({ Recipe, Crafter, Note, Name, CrafterName, Profession, ProfessionName }) made at now;
-- its At is unique among the player's orders (it names the order). Returns the entry.
function C.QueueNew(m, o, now)
	local at = now
	while m.Queue["o:" .. at] do at = at + 1 end
	local e = { Kind = "new", Recipe = o.Recipe, Crafter = o.Crafter, Note = o.Note or "", At = at, Name = o.Name or "",
		CrafterName = o.CrafterName or "", Profession = o.Profession, ProfessionName = o.ProfessionName, State = "pending" }
	m.Queue["o:" .. at] = e
	return e
end

-- QueueMove queues an answer to an order of the site; it replaces the player's answer to it not settled yet.
function C.QueueMove(m, mv, now)
	local e = { Kind = "move", Order = mv.Order, Status = mv.Status, At = now, Name = mv.Name or "", State = "pending" }
	m.Queue["m:" .. mv.Order] = e
	return e
end

-- QueueKey is the entry of an acknowledgement or a refusal (CommCore.ParseCraft's k, n), when it is one sent and not
-- settled: an order by its recipe and At, an answer by its order and At.
function C.QueueKey(m, msg)
	local key = msg.what == "o" and "o:" .. msg.at or "m:" .. msg.ref
	local e = m.Queue[key]
	if not e or e.State ~= "pending" or e.At ~= msg.at then return nil end
	if msg.what == "o" and (e.Kind ~= "new" or e.Recipe ~= msg.ref) then return nil end
	if msg.what == "m" and e.Kind ~= "move" then return nil end
	return key, e
end

local function heldBy(order, name, status, at)
	for _, h in ipairs(list(order.held)) do
		if same(h.Name, name) and h.Status == status and h.At == at then return h end
	end
end

-- Settle keeps the orders an officer sent (reply: CommCore.ParseCraftOrders; from: the officer's name; me: the
-- player's character) and settles the player's queue by them. An answer the site shows is done with; an entry the
-- officer still keeps stays handed; one it no longer keeps after an upload that came later is done with too (the site
-- has answered it: the orders show how); one it lost before any upload goes again.
function C.Settle(m, reply, from, me, now)
	m.Orders, m.At, m.From = reply.orders, now, from
	m.Uploaded, m.Generated, m.Professions = reply.uploaded, reply.generated, reply.professions or {}
	local byID = {}
	for _, o in ipairs(reply.orders) do
		if o.id > 0 then byID[o.id] = o end
	end
	for key, e in pairs(m.Queue) do
		local site = e.Kind == "move" and byID[e.Order]
		if site and site.status == e.Status then
			m.Queue[key] = nil
		elseif e.State == "handed" and same(e.Officer, from) then
			local h
			if e.Kind == "new" then
				for _, o in ipairs(reply.orders) do h = h or o.id == 0 and heldBy(o, me, "new", e.At) end
			elseif site then
				h = heldBy(site, me, e.Status, e.At)
			end
			if h then
				e.Changed = h.Changed
			elseif (reply.uploaded or 0) >= (e.Changed or 0) then
				m.Queue[key] = nil
			else
				e.State, e.Next, e.Sent = "pending", nil, nil
			end
		end
	end
end

-- PruneMember drops the player's entries nobody settled within MEMBER_KEEP.
function C.PruneMember(m, now)
	for key, e in pairs(m.Queue) do
		if type(e) ~= "table" or (e.At or 0) < now - C.MEMBER_KEEP then m.Queue[key] = nil end
	end
end

-- View is the player's orders as the Craft tab shows them, newest first: mine (those the character asked for) and
-- toMe (those it is asked to make). orders are the site's with the officer's records laid over them (Overlay's, or an
-- officer's reply), m the member's data (its queue), me the character. Each item: { id (0: not on the site), name,
-- profession, crafterName, forName, note, at, status (the site's; nil off the site), order (the site's), move (the
-- player's answer not on the site yet: { Status, state, officer, why, key }), state ("pending", "handed", "refused"
-- for an order off the site), officer, why, key (the queue entry or record a withdrawal takes) }.
function C.View(orders, m, me, here)
	local mine, toMe, taken = {}, {}, {}
	local queue = m and m.Queue or {}
	for _, o in ipairs(orders) do
		local item = { id = o.id, name = o.name, profession = o.profession, crafterName = o.crafterName,
			forName = o.forName, note = o.note, at = o.at or 0 }
		if o.id > 0 then
			item.status, item.order = o.status, o
			local e = queue["m:" .. o.id]
			for _, h in ipairs(list(o.held)) do
				if same(h.Name, me) and h.Status ~= "new" then
					item.move = { Status = h.Status, state = here and "saved" or "handed",
						officer = not here and m and m.From or nil }
				end
			end
			if e then
				item.move = { Status = e.Status, state = e.State, officer = e.Officer or e.To, why = e.Why, key = "m:" .. o.id }
			end
		else
			local h = heldBy(o, o.forName, "new", o.at)
			local e = h and queue["o:" .. (h.At or 0)]
			if e then taken["o:" .. h.At] = true end
			item.state = here and "saved" or "handed"
			item.officer = not here and m and m.From or nil
			item.key = here and o.uid or nil
			if e and e.State ~= "handed" then item.state, item.why, item.key = e.State, e.Why, "o:" .. h.At end
		end
		if same(o.forName, me) then mine[#mine + 1] = item end
		if same(o.crafterName, me) then toMe[#toMe + 1] = item end
	end
	local extra = {}
	for key, e in pairs(queue) do
		if e.Kind == "new" and not taken[key] then
			extra[#extra + 1] = { id = 0, name = e.Name, profession = e.Profession, professionName = e.ProfessionName,
				crafterName = e.CrafterName, forName = me, note = e.Note, at = e.At or 0, state = e.State,
				officer = e.Officer or e.To, why = e.Why, key = key }
		end
	end
	table.sort(extra, function(a, b) return a.at > b.at end)
	for i = #extra, 1, -1 do table.insert(mine, 1, extra[i]) end
	return { mine = mine, toMe = toMe }
end

-- Waiting is how many orders to the player wait for their answer: open on the site, no answer of theirs on the way.
function C.Waiting(view)
	local n = 0
	for _, item in ipairs(view.toMe) do
		if item.status == "open" and not item.move then n = n + 1 end
	end
	return n
end

local TOLD = { accepted = true, done = true, declined = true }

-- Changes is what the chat tells of the player's orders on the site since they were last seen (m.Seen): the ones
-- now accepted, done or declined ({ name, status, crafterName }). Seen is noted anew; the first time, nothing is told.
function C.Changes(m, view)
	local seen, out, first = {}, {}, type(m.Seen) ~= "table"
	for _, item in ipairs(view.mine) do
		if item.id > 0 and item.status then
			seen[item.id] = item.status
			local was = not first and m.Seen[item.id]
			if was and was ~= item.status and TOLD[item.status] then
				out[#out + 1] = { name = item.name, status = item.status, crafterName = item.crafterName }
			end
		end
	end
	m.Seen = seen
	return out
end
