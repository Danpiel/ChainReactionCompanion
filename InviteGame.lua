-- Group invites in the game: accepting invites from guild members, inviting whoever writes a keyword (whisper or,
-- if set, guild chat), inviting a site raid's sign-ups from the officers' pages or /cr invite, and the raid gathering
-- (a call in guild chat, then keyword invites from there for some minutes). The rules are InviteCore.lua's, the
-- settings Options.lua's, the texts Locale.lua's.
local _, addon = ...
local Core, Loot, Options, L = addon.InviteCore, addon.LootCore, addon.Options, addon.L
local Invite = {}
addon.Invite = Invite

local QUEUE_FOR = 120 -- seconds a sign-up invite run keeps going
local PENDING_FOR = 60 -- seconds an invite counts as unanswered
local AGAIN_AFTER = 10 -- seconds before the same name is invited again for a keyword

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
local function say(msg)
	if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage(L.INV_PREFIX .. msg) end
end
local function refresh()
	if addon.Main then addon.Main.Refresh() end
end
local function list(names, n)
	return addon.LootCore.List(names, n or 8)
end

-- The group --------------------------------------------------------------------------------------------------------

local function inGroup() return safe(IsInGroup) == true end
local function inRaid() return safe(IsInRaid) == true end
local function size() return safe(GetNumGroupMembers) or 0 end
local function leader() return safe(UnitIsGroupLeader, "player") == true end
local function assistant() return safe(UnitIsGroupAssistant, "player") == true end

-- CanInvite: alone, the leader, or a raid assistant.
function Invite.CanInvite()
	return not inGroup() or leader() or inRaid() and assistant()
end

local function me()
	return Loot.Fold(safe(UnitName, "player"))
end

-- Present maps the folded names in the group (addon.Loot keeps the list).
local function present()
	return addon.Loot and addon.Loot.Present() or {}
end

local function inviteUnit(name)
	if C_PartyInfo and type(C_PartyInfo.InviteUnit) == "function" then
		return pcall(C_PartyInfo.InviteUnit, name)
	end
	return pcall(InviteUnit, name)
end

local function convertToRaid()
	if C_PartyInfo and type(C_PartyInfo.ConvertToRaid) == "function" then
		return pcall(C_PartyInfo.ConvertToRaid)
	end
	return pcall(ConvertToRaid)
end

-- The guild roster ---------------------------------------------------------------------------------------------------

local roster = { online = {}, at = 0 }

-- ReadRoster maps the guild's folded names to whether they are online (GetGuildRosterInfo's 9th value).
function Invite.ReadRoster()
	local online = {}
	for i = 1, safe(GetNumGuildMembers) or 0 do
		local name, _, _, _, _, _, _, _, isOnline = safe(GetGuildRosterInfo, i)
		if type(name) == "string" and not secret(name) then online[Loot.Fold(name)] = isOnline and true or false end
	end
	roster.online, roster.at = online, now()
	return online
end

-- AskRoster asks the server for a fresh guild roster (GUILD_ROSTER_UPDATE follows).
function Invite.AskRoster()
	if not safe(IsInGuild) then return end
	if C_GuildInfo and type(C_GuildInfo.GuildRoster) == "function" then
		safe(C_GuildInfo.GuildRoster)
	else
		safe(GuildRoster)
	end
end

function Invite.Online()
	return roster.online
end

-- IsGuildMember asks the client by GUID where it can, else the roster by name.
local function isGuildMember(name, guid)
	if type(guid) == "string" and guid ~= "" and not secret(guid) and type(IsGuildMember) == "function" then
		local ok, yes = pcall(IsGuildMember, guid)
		if ok and yes ~= nil then return yes == true end
	end
	if C_GuildInfo and type(C_GuildInfo.MemberExistsByName) == "function" and type(name) == "string" then
		local ok, yes = pcall(C_GuildInfo.MemberExistsByName, name)
		if ok and yes ~= nil then return yes == true end
	end
	return roster.online[Loot.Fold(name)] ~= nil
end
Invite.IsGuildMember = isGuildMember

-- Opts is what InviteCore.Plan and State need to know about the group and the guild.
function Invite.Opts(maybe)
	return { maybe = maybe, me = me(), present = present(), online = roster.online }
end

-- Sign-ups -------------------------------------------------------------------------------------------------------------

local queue, queueUntil, sent = {}, 0, {}

local function pending()
	local n, t, here = 0, now(), present()
	for key, at in pairs(sent) do
		if t - at > PENDING_FOR or here[key] then sent[key] = nil else n = n + 1 end
	end
	return n
end

local function send(name)
	local key = Loot.Fold(name)
	sent[key] = now()
	local ok, err = inviteUnit(name)
	if not ok then say(string.format(L.INV_FAILED, name, tostring(err))) end
end

-- Pump sends what of the queue fits the group: a party that cannot take the rest becomes a raid first (the leader
-- only), and the rest follows on GROUP_ROSTER_UPDATE.
function Invite.Pump()
	if now() > queueUntil then queue = {} end
	if #queue == 0 then return end
	if not Invite.CanInvite() then return end
	local n, raid = size(), inRaid()
	if not raid and n >= 2 and #queue > Core.Room(n, false, pending()) and leader() then
		if convertToRaid() then say(L.INV_CONVERTED) end
		return
	end
	local room = Core.Room(n, raid, pending())
	while room > 0 and #queue > 0 do
		send(table.remove(queue, 1))
		room = room - 1
	end
	if raid and #queue > 0 and Core.Room(n, true, 0) == 0 then
		say(string.format(L.INV_FULL, list(queue)))
		queue = {}
	end
end

-- InviteSignups invites the sign-ups of a site raid (the one chosen in the window; by default the one the loot is
-- for, Loot.Raid), those online or not in the roster; "maybe" too when the setting says so.
function Invite.InviteSignups(raid)
	raid = raid or (addon.Loot and addon.Loot.Raid())
	if not raid then
		say(L.INV_NO_RAID)
		return
	end
	if type(raid.signups) ~= "table" then
		say(L.INV_NO_SIGNUPS_DATA)
		return
	end
	if not Invite.CanInvite() then
		say(L.INV_NOT_LEADER)
		return
	end
	Invite.ReadRoster()
	local plan = Core.Plan(raid.signups, Invite.Opts(Options.Get().InviteMaybe))
	if #plan.offline > 0 then say(string.format(L.INV_OFFLINE, list(plan.offline))) end
	if #plan.invite == 0 then
		say(L.INV_NOBODY)
		return
	end
	say(string.format(L.INV_START, #plan.invite, list(plan.invite)))
	queue, queueUntil = plan.invite, now() + QUEUE_FOR
	Invite.Pump()
	refresh()
end

-- InviteOne invites one character, whatever the roster says of them (a button beside their name).
function Invite.InviteOne(name)
	if not Invite.CanInvite() then return say(L.INV_NOT_LEADER) end
	if now() > queueUntil then queue = {} end
	queue[#queue + 1] = name
	queueUntil = now() + QUEUE_FOR
	Invite.Pump()
	refresh()
end

-- Asked says an invite was sent to the character a moment ago and has no answer yet.
function Invite.Asked(name)
	local t = sent[Loot.Fold(name)]
	return t ~= nil and now() - t <= PENDING_FOR
end

-- The raid gathering ---------------------------------------------------------------------------------------------------

-- A gathering calls the guild to a raid in guild chat and, for the minutes set (GatherMinutes), invites whoever
-- answers there with a keyword ("+", "инв", "+ хил" too), whatever the keyword settings say. It closes by itself; the
-- Gather page's button and /cr gather open and close it. It lives in memory only: a /reload closes it.
local gathering -- { ends = time, title, names = { folded name → true }, ticker }
local GATHER_MIN, GATHER_MAX = 1, 120

local function minutesOf(n)
	n = tonumber(n)
	if not n then return nil end
	return math.max(GATHER_MIN, math.min(GATHER_MAX, math.floor(n)))
end

-- GatherMinutes is the gathering's length from the settings, 1–120 minutes.
function Invite.GatherMinutes()
	return minutesOf(Options.Get().GatherMinutes) or Options.DEFAULTS.GatherMinutes
end

-- Gathering is the open gathering, or nil; one past its end closes here.
function Invite.Gathering()
	if gathering and now() >= gathering.ends then Invite.StopGather() end
	return gathering
end

-- GatherLeft is the seconds the open gathering has left, 0 with none open.
function Invite.GatherLeft()
	local g = Invite.Gathering()
	return g and math.max(0, g.ends - now()) or 0
end

-- GatherInvited is how many the open gathering has invited.
function Invite.GatherInvited()
	local n = 0
	for _ in pairs(gathering and gathering.names or {}) do n = n + 1 end
	return n
end

local function sendChat(msg, channel)
	if C_ChatInfo and type(C_ChatInfo.SendChatMessage) == "function" then
		return pcall(C_ChatInfo.SendChatMessage, msg, channel)
	end
	return pcall(SendChatMessage, msg, channel)
end

-- GatherText is the call in guild chat: the raid's title, if there is one, and the first three keywords.
function Invite.GatherText(title, words)
	local shown = {}
	for i = 1, math.min(3, #words) do shown[i] = words[i] end
	local asks = table.concat(shown, " / ")
	if type(title) == "string" and title ~= "" then return string.format(L.GATHER_MSG, title, asks) end
	return string.format(L.GATHER_MSG_ANY, asks)
end

-- Gather opens a gathering for a site raid (the one chosen in the window; by default the loot's, Loot.Raid; none
-- will do) for minutes (the setting by default). Called with one open, it calls again and starts the time over.
function Invite.Gather(raid, minutes)
	if not safe(IsInGuild) then return say(L.GATHER_NO_GUILD) end
	if not Invite.CanInvite() then return say(L.INV_NOT_LEADER) end
	local words = Core.Keywords(Options.Get().Keywords)
	if #words == 0 then return say(L.GATHER_NO_KEYWORDS) end
	raid = raid or (addon.Loot and addon.Loot.Raid())
	minutes = minutesOf(minutes) or Invite.GatherMinutes()
	local title = raid and raid.title
	local ok, err = sendChat(Invite.GatherText(title, words), "GUILD")
	if not ok then return say(string.format(L.GATHER_FAILED, tostring(err))) end
	local names = gathering and gathering.names or {}
	if gathering and gathering.ticker then gathering.ticker:Cancel() end
	gathering = { ends = now() + minutes * 60, title = title, names = names }
	-- The ticker counts down on the Gather page and closes the gathering on time even when nobody writes.
	if C_Timer and type(C_Timer.NewTicker) == "function" then
		gathering.ticker = C_Timer.NewTicker(1, function()
			if Invite.Gathering() then refresh() end
		end)
	end
	say(string.format(L.GATHER_STARTED, minutes, table.concat(words, ", ")))
	refresh()
end

-- StopGather closes the open gathering (the Gather page's button, /cr gather, the end of its time) and says how many it
-- invited.
function Invite.StopGather()
	local g = gathering
	if not g then return end
	gathering = nil
	if g.ticker then g.ticker:Cancel() end
	local n = 0
	for _ in pairs(g.names) do n = n + 1 end
	say(string.format(L.GATHER_CLOSED, n))
	refresh()
end

-- ToggleGather opens a gathering, or closes the open one.
function Invite.ToggleGather(raid, minutes)
	if Invite.Gathering() then Invite.StopGather() else Invite.Gather(raid, minutes) end
end

-- Keywords and accepting ---------------------------------------------------------------------------------------------

local asked = {}

-- OnChat handles a whisper ("whisper") or guild chat line ("guild") that may ask for an invite. While a gathering is
-- open, guild chat invites whatever the settings say, and the keyword may lead a longer line ("+ хил").
function Invite.OnChat(channel, text, sender, guid)
	local s = Options.Get()
	local gather = channel == "guild" and Invite.Gathering() ~= nil
	if not gather then
		if not Options.AutoInvite(s, addon.Loot and addon.Loot.IsOfficer()) then return end
		if channel == "whisper" and not s.InviteWhisper or channel == "guild" and not s.InviteGuild then return end
	end
	-- In combat in an instance the client may hide chat from addons: nothing to read then.
	if secret(text) or secret(sender) or type(sender) ~= "string" or sender == "" then return end
	local words = Core.Keywords(s.Keywords)
	if not (Core.Matches(text, words) or gather and Core.Leads(text, words)) then return end
	local key = Loot.Fold(sender)
	if key == me() or present()[key] then return end
	if s.InviteGuildOnly and not isGuildMember(sender, guid) then return end
	if now() - (asked[key] or -AGAIN_AFTER) < AGAIN_AFTER then return end
	asked[key] = now()
	if not Invite.CanInvite() then
		say(string.format(L.INV_CANNOT, sender))
		return
	end
	say(string.format(L.INV_KEYWORD, sender, text))
	if gather then gathering.names[key] = true end
	if not inRaid() and inGroup() and Core.Room(size(), false, pending()) == 0 then
		-- A full party: the raid comes first, the invite with the next roster update.
		table.insert(queue, sender)
		queueUntil = now() + QUEUE_FOR
		if leader() and convertToRaid() then say(L.INV_CONVERTED) end
		return
	end
	send(sender)
end

local function hidePopup()
	if type(StaticPopup_Hide) == "function" then
		safe(StaticPopup_Hide, "PARTY_INVITE")
		safe(StaticPopup_Hide, "PARTY_INVITE_XREALM")
	end
end

-- OnInvite accepts a group invite from a guild member when the setting says so.
function Invite.OnInvite(name, guid)
	if not Options.Get().AcceptGuild then return end
	if secret(name) or type(name) ~= "string" or inGroup() then return end
	if not isGuildMember(name, guid) then return end
	if type(AcceptGroup) ~= "function" or not pcall(AcceptGroup) then return end
	hidePopup()
	if C_Timer then C_Timer.After(0, hidePopup) end
	say(string.format(L.INV_ACCEPTED, name))
end

-- Events ---------------------------------------------------------------------------------------------------------------

local frame = CreateFrame("Frame")
local handlers = {
	PLAYER_LOGIN = function() Invite.AskRoster() end,
	GUILD_ROSTER_UPDATE = function()
		Invite.ReadRoster()
		refresh()
	end,
	GROUP_ROSTER_UPDATE = function() Invite.Pump() end,
	-- name, isTank, isHealer, isDamage, isNativeRealm, allowMultipleRoles, inviterGUID
	PARTY_INVITE_REQUEST = function(name, _, _, _, _, _, guid) Invite.OnInvite(name, guid) end,
	-- text, sender, …, the 12th is the sender's GUID
	CHAT_MSG_WHISPER = function(text, sender, ...) Invite.OnChat("whisper", text, sender, (select(10, ...))) end,
	CHAT_MSG_GUILD = function(text, sender, ...) Invite.OnChat("guild", text, sender, (select(10, ...))) end,
}
for event in pairs(handlers) do pcall(frame.RegisterEvent, frame, event) end
frame:SetScript("OnEvent", function(_, event, ...) handlers[event](...) end)
