-- News of a newer version of the addon, for players without CR Sidekick (Sidekick installs the addon by itself). The
-- game lets an addon reach nothing but other players, so the addons in the guild tell each other their version: after
-- a login each says its own in the guild channel (v,<version>), and one that is newer answers there, once for everybody
-- and only if nobody else did meanwhile. The newest version heard is kept in the settings (NewVersion), so the player
-- is told at the next login too, until the addon is that new. The rules here run without the game.
local ADDON_NAME, addon = ...
local G, Loot, L = addon.Signup, addon.Loot, addon.L
local U = {}
addon.Update = U

U.URL = "cr.danpiel.net/downloads"
local HELLO, SPREAD = 20, 10 -- seconds after login (and up to SPREAD more) before the addon says its version
local ANSWER_MIN, ANSWER_SPREAD = 2, 6 -- seconds a newer addon waits for another's answer before its own
local ANSWER_EVERY = 60 -- and answers at most this often

--@debug@
U.dev = true -- a working copy: its version is not out yet, so nobody is told of it
--@end-debug@

-- Parse reads a version "1.22.1" (or "1.22") into its three numbers; nil when it is not one.
function U.Parse(s)
	if type(s) ~= "string" then return nil end
	local a, b, c = s:match("^(%d%d?%d?)%.(%d%d?%d?)%.?(%d?%d?%d?)$")
	if not a then return nil end
	return { tonumber(a), tonumber(b), tonumber(c) or 0 }
end

-- Newer says version a is newer than b; false when either does not read.
function U.Newer(a, b)
	local x, y = U.Parse(a), U.Parse(b)
	if not x or not y then return false end
	for i = 1, 3 do
		if x[i] ~= y[i] then return x[i] > y[i] end
	end
	return false
end

local function safe(fn, ...)
	if type(fn) ~= "function" then return nil end
	local ok, v = pcall(fn, ...)
	if ok then return v end
end
local function now()
	return safe(time) or 0
end
local function after(sec, fn)
	if C_Timer and C_Timer.After then C_Timer.After(sec, fn) end
end

-- Own is this addon's version by its toc.
function U.Own()
	if not U.own then
		U.own = safe(C_AddOns and C_AddOns.GetAddOnMetadata or GetAddOnMetadata, ADDON_NAME, "Version")
	end
	return U.Parse(U.own) and U.own or nil
end

-- HasSidekick says Sidekick keeps this computer's addon: it has written the site's data (LootSync.lua).
function U.HasSidekick()
	return Loot.OwnSync() ~= nil
end

-- Available is the newer version the player should install; nil without one, or with Sidekick, which does it itself.
function U.Available()
	local seen = addon.Options.Get().NewVersion
	if seen == nil then return nil end
	if not U.Newer(seen, U.Own()) then
		addon.Options.Get().NewVersion = nil -- installed since
		return nil
	end
	return not U.HasSidekick() and seen or nil
end

-- tell says once a session and version in the chat that there is a newer one.
local function tell()
	local v = U.Available()
	if not v or U.told == v then return end
	U.told = v
	if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage(string.format(L.UPDATE_CHAT, v, U.Own(), U.URL)) end
	Loot.Refresh()
end

local function say()
	if U.dev or not U.Own() or not safe(IsInGuild) then return end
	U.said = now()
	G.Send("v," .. U.Own(), "GUILD")
end

-- answer says the newer version in the guild channel in a moment, unless somebody says one as new before.
local function answer()
	if U.due or U.dev then return end
	U.due = true
	local wait = ANSWER_MIN + math.random() * ANSWER_SPREAD
	after(math.max(wait, (U.said or 0) + ANSWER_EVERY - now()), function()
		if U.due then say() end
		U.due = nil
	end)
end

local function onVersion(_, msg)
	local own = U.Own()
	if not own then return end
	if U.Newer(own, msg.version) then return answer() end
	U.due = nil -- as new or newer: said already
	if U.Newer(msg.version, own) then
		local s = addon.Options.Get()
		if s.NewVersion == nil or U.Newer(msg.version, s.NewVersion) then s.NewVersion = msg.version end
		tell()
	end
end

G.On("v", { GUILD = true }, onVersion, function(records)
	local version = records[1] and records[1][2]
	return U.Parse(version) and { kind = "v", version = version } or nil
end)

local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_LOGIN")
frame:SetScript("OnEvent", function()
	after(HELLO + math.random() * SPREAD, function()
		tell()
		say()
	end)
end)
