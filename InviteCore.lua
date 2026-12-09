-- Group invites without the game: the keywords that ask for an invite, who of a raid's sign-ups to invite, and how
-- many invites fit the group now. InviteGame.lua drives it; the sign-ups come from cr.danpiel.net through Chronicle
-- Sidekick (LootSync.lua, each raid's `signups`).
local _, addon = ...
local Core = {}
addon.InviteCore = Core
local Loot = addon.LootCore

local function trim(s)
	return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

-- Keywords parses the settings' list ("inv, инв, +") into small-letter words: split at commas, semicolons and line
-- breaks, trimmed, empty and repeated ones dropped.
function Core.Keywords(text)
	local out, seen = {}, {}
	if type(text) ~= "string" then return out end
	for word in text:gmatch("[^,;\n]+") do
		word = Loot.Lower(trim(word))
		if word ~= "" and not seen[word] then
			seen[word] = true
			out[#out + 1] = word
		end
	end
	return out
end

-- Matches says the whole message (trimmed, any case) is one of the keywords: "inv" asks, "inv pls" or "sinv" not.
function Core.Matches(msg, keywords)
	if type(msg) ~= "string" then return false end
	msg = Loot.Lower(trim(msg))
	for _, k in ipairs(keywords) do
		if msg == k then return true end
	end
	return false
end

-- Leads says the message's first word (trimmed, any case) is one of the keywords: the raid gathering takes "+ хил" or
-- "инв пж" too, the keyword then a space or a mark; "inv" alone as well, "sinv" or "+1" not.
function Core.Leads(msg, keywords)
	if type(msg) ~= "string" then return false end
	msg = Loot.Lower(trim(msg))
	for _, k in ipairs(keywords) do
		if msg == k then return true end
		if msg:sub(1, #k) == k then
			local after = msg:sub(#k + 1, #k + 1)
			if after:match("[%s%p]") and not (k:match("%p$") and after:match("%p")) then return true end
		end
	end
	return false
end

-- Plan sorts a raid's sign-ups for inviting. opts: maybe (take "maybe" too), me (the player's folded name),
-- present (folded names in the group), online (folded name → true/false from the guild roster; a name not in the
-- roster is unknown and invited anyway). Returns { invite = { names }, offline = { names }, present = n, yes = n,
-- maybe = n }, in sign-up order, one per name.
function Core.Plan(signups, opts)
	opts = opts or {}
	local out = { invite = {}, offline = {}, present = 0, yes = 0, maybe = 0 }
	local seen, present, online = {}, opts.present or {}, opts.online or {}
	for _, su in ipairs(type(signups) == "table" and signups or {}) do
		local key = Loot.Fold(su.name)
		local take = su.status == "yes" or su.status == "maybe" and opts.maybe
		if key ~= "" and not seen[key] and (su.status == "yes" or su.status == "maybe") then
			seen[key] = true
			if su.status == "yes" then out.yes = out.yes + 1 else out.maybe = out.maybe + 1 end
			if take then
				if key == opts.me or present[key] then
					out.present = out.present + 1
				elseif online[key] == false then
					out.offline[#out.offline + 1] = su.name
				else
					out.invite[#out.invite + 1] = su.name
				end
			end
		end
	end
	return out
end

-- State is how a sign-up stands: "me", "group", "online", "offline" or "unknown" (not in the guild roster).
function Core.State(name, opts)
	local key = Loot.Fold(name)
	if key == opts.me then return "me" end
	if (opts.present or {})[key] then return "group" end
	local on = (opts.online or {})[key]
	if on == true then return "online" end
	if on == false then return "offline" end
	return "unknown"
end

-- Room is how many more invites fit: size is the group's members (0 alone), pending the invites sent and not yet
-- answered. A party takes 5; a raid 40.
function Core.Room(size, inRaid, pending)
	local cap = inRaid and 40 or 5
	return math.max(0, cap - math.max(size, 1) - (pending or 0))
end
