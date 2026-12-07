-- Group invites in the game: accepting invites from guild members, inviting whoever writes a keyword (whisper or,
-- if set, guild chat), and inviting a site raid's sign-ups from the Raid tab or /crl invite. The rules are
-- InviteCore.lua's, the settings Options.lua's, the texts Locale.lua's.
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
	if addon.LootUI then addon.LootUI.Refresh() end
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

-- InviteSignups invites the sign-ups of a site raid (the one open in the Raid tab; by default the one the loot is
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

-- ConvertToRaid makes the player's party a raid.
function Invite.ConvertToRaid()
	if not inGroup() or inRaid() or not leader() then
		say(L.INV_NOT_PARTY)
		return
	end
	convertToRaid()
end

-- Keywords and accepting ---------------------------------------------------------------------------------------------

local asked = {}

-- OnChat handles a whisper ("whisper") or guild chat line ("guild") that may ask for an invite.
function Invite.OnChat(channel, text, sender, guid)
	local s = Options.Get()
	if not s.AutoInvite then return end
	if channel == "whisper" and not s.InviteWhisper or channel == "guild" and not s.InviteGuild then return end
	-- In combat in an instance the client may hide chat from addons: nothing to read then.
	if secret(text) or secret(sender) or type(sender) ~= "string" or sender == "" then return end
	if not Core.Matches(text, Core.Keywords(s.Keywords)) then return end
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
