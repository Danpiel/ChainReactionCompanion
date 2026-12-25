-- UpdateCheck.lua: the addons of the guild tell each other their versions, and a player without Sidekick hears of a
-- newer one, once a session, until it is installed.
local clock = 1000
local timers, sent, printed = {}, {}, {}
math.random = function() return 0.5 end

local function client(version, opts)
	opts = opts or {}
	local c = { chat = {}, sent = {}, settings = opts.settings or {}, timers = {} }
	local handler, parser, onEvent
	local addon = {
		L = { UPDATE_CHAT = "new %s, yours %s, %s" },
		Options = { Get = function() return c.settings end },
		Loot = { OwnSync = function() return opts.sidekick and {} or nil end, Refresh = function() end },
		Signup = {
			On = function(kind, channels, fn, parse)
				assert(kind == "v" and channels.GUILD and not channels.WHISPER)
				handler, parser = fn, parse
			end,
			Send = function(payload, channel)
				assert(channel == "GUILD")
				c.sent[#c.sent + 1] = payload
			end,
		},
	}
	local env = setmetatable({
		time = function() return clock end, IsInGuild = function() return opts.guild ~= false end,
		C_AddOns = { GetAddOnMetadata = function(name, field)
			assert(name == "ChainReactionCompanion" and field == "Version")
			return version
		end },
		C_Timer = { After = function(sec, fn) c.timers[#c.timers + 1] = { at = clock + sec, fn = fn } end },
		DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) c.chat[#c.chat + 1] = m end },
		CreateFrame = function()
			return { RegisterEvent = function() end, SetScript = function(_, _, fn) onEvent = fn end }
		end,
	}, { __index = _G })
	local chunk = assert(loadfile("UpdateCheck.lua"))
	setfenv(chunk, env)
	chunk("ChainReactionCompanion", addon)
	c.U = addon.Update
	assert(c.U.dev, "a working copy says so")
	c.U.dev = opts.dev or nil -- the packager takes the line out of a release
	function c.hear(text)
		local kind, v = text:match("^(%w+),(.*)$")
		local msg = parser({ { kind, v } })
		if msg then handler("X", msg) end
	end
	function c.login() onEvent() end
	function c.advance(sec)
		local till = clock + sec
		for _ = 1, 20 do
			for i = #c.timers, 1, -1 do
				if c.timers[i].at <= till then table.remove(c.timers, i).fn() end
			end
		end
	end
	return c
end

local U = client("2.0.0").U
assert(U.Newer("2.0.1", "2.0.0") and U.Newer("2.10.0", "2.9.9") and U.Newer("3.0", "2.9.9") and not U.Newer("2.0", "2.0.0"))
assert(not U.Newer("x", "1.0.0") and not U.Newer("1.0.0", nil) and U.Parse("2.0.0-beta") == nil and U.Parse("1234.0.0") == nil)

-- After a login the addon says its version in the guild channel.
local c = client("1.9.0")
c.login()
assert(#c.sent == 0, "not at once")
c.advance(30)
assert(#c.sent == 1 and c.sent[1] == "v,1.9.0" and #c.chat == 0)
-- A newer one is told once in the chat and kept for the next login; an even newer one is told again.
c.hear("v,2.0.0")
c.hear("v,2.0.0")
assert(#c.chat == 1 and c.chat[1] == "new 2.0.0, yours 1.9.0, cr.danpiel.net/downloads", c.chat[1])
assert(c.settings.NewVersion == "2.0.0" and c.U.Available() == "2.0.0")
c.hear("v,1.9.5")
assert(#c.chat == 1 and c.settings.NewVersion == "2.0.0", "an older one in between says nothing new")
c.hear("v,2.1.0")
assert(#c.chat == 2 and c.settings.NewVersion == "2.1.0")
c.hear("v,junk")
c.hear("v,")
assert(#c.chat == 2 and c.settings.NewVersion == "2.1.0")
-- At the next login the player hears of it with nobody online; once it is installed, no more.
local again = client("1.9.0", { settings = c.settings })
again.login()
again.advance(30)
assert(#again.chat == 1)
local new = client("2.1.0", { settings = c.settings })
new.login()
new.advance(30)
assert(#new.chat == 0 and c.settings.NewVersion == nil and new.U.Available() == nil)
-- With Sidekick, which installs the addon itself, nothing is said.
local kick = client("1.9.0", { sidekick = true })
kick.hear("v,2.0.0")
assert(#kick.chat == 0 and kick.U.Available() == nil)

-- A newer addon answers an older one in a moment, unless somebody does before it; and not again within a minute.
local a = client("2.0.0")
a.hear("v,1.9.0")
a.hear("v,1.8.0")
assert(#a.sent == 0)
a.advance(10)
assert(#a.sent == 1 and a.sent[1] == "v,2.0.0")
a.hear("v,1.9.0")
a.advance(10)
assert(#a.sent == 1, "at most once a minute")
a.advance(60)
assert(#a.sent == 2, "then for those who came since")
local b = client("2.0.0")
b.hear("v,1.9.0")
b.hear("v,2.0.0")
b.advance(100)
assert(#b.sent == 0, "somebody answered")
-- A working copy tells nobody of a version that is not out; nor does an addon outside a guild.
local dev = client("9.0.0", { dev = true })
dev.login()
dev.hear("v,1.0.0")
dev.advance(100)
assert(#dev.sent == 0)
local alone = client("2.0.0", { guild = false })
alone.login()
alone.advance(100)
assert(#alone.sent == 0)

print("update check tests passed")
