-- How the addon's data stands with cr.danpiel.net: whether CR Sidekick has written the site's data
-- (LootSync.lua) and when, and of what the addon recorded for the site (loot awards, roster changes, the bank and
-- calendar snapshots) how much is still waiting for an upload. Sidekick reports in LootSync.lua's `uploaded` when it
-- last uploaded each part; whatever was recorded after that waits for a /reload (the game writes SavedVariables only
-- then) and Sidekick. No game calls here: tests load the file alone.
local _, addon = ...
local S = {}
addon.SyncStatus = S

S.PARTS = { "awards", "roster", "bank", "calendar" }
-- The Sidekick switch of each part.
S.FEATURE = { awards = "loot", roster = "roster", bank = "bank", calendar = "calendar" }

local function feature(data, name)
	if type(data) ~= "table" or type(data.features) ~= "table" then return true end
	return data.features[name] ~= false
end

local function list(t)
	return type(t) == "table" and t or {}
end

-- Compute takes ChainReactionLootSync (data), ChainReactionCompanionDB (saved) and the time, and returns
-- { site = bool, generated = t, guild = name, known = bool (Sidekick reports uploads), pending = n,
--   parts = { awards = { count, off, uploaded, pending }, roster = …, bank = …, calendar = … } }.
-- pending is nil for a part when Sidekick does not report its uploads; switched-off parts are not counted in the
-- total, Sidekick never uploads them.
function S.Compute(data, saved, now)
	local out = { site = false, known = false, pending = 0, parts = {} }
	if type(data) == "table" and data.version == 1 then
		out.site = true
		out.generated = tonumber(data.generated)
		out.guild = type(data.guild) == "string" and data.guild or nil
	end
	local up = out.site and type(data.uploaded) == "table" and data.uploaded or nil
	out.known = up ~= nil
	saved = list(saved)
	local loot, guild = list(saved.loot), list(saved.guild)

	local function part(name, entries, timeOf)
		local p = { count = 0, off = not feature(data, S.FEATURE[name]) }
		if up then
			p.uploaded = tonumber(up[name]) or 0
			p.pending = 0
		end
		for _, e in ipairs(entries) do
			if type(e) == "table" then
				p.count = p.count + 1
				local t = tonumber(timeOf(e))
				if up and t and t > p.uploaded then p.pending = p.pending + 1 end
			end
		end
		if p.pending and not p.off then out.pending = out.pending + p.pending end
		out.parts[name] = p
	end
	part("awards", list(loot.Awards), function(a) return a.Changed or a.At end)
	part("roster", list(guild.Roster), function(r) return r.Seen or r.At end) -- the log's: when it was read
	local bank, cal = list(guild.Bank), list(guild.Calendar)
	part("bank", bank.At and { bank } or {}, function(b) return b.At end)
	part("calendar", cal.At and { cal } or {}, function(c) return c.At end)
	if out.generated and now then out.age = math.max(0, now - out.generated) end
	return out
end

-- Ago says how long ago `seconds` was in L's words ("12 min ago").
function S.Ago(L, seconds)
	seconds = math.max(0, math.floor(tonumber(seconds) or 0))
	if seconds < 60 then return L.AGO_NOW end
	if seconds < 3600 then return string.format(L.AGO_MIN, math.floor(seconds / 60)) end
	if seconds < 86400 then return string.format(L.AGO_HOUR, math.floor(seconds / 3600)) end
	return string.format(L.AGO_DAY, math.floor(seconds / 86400))
end

-- State is a part's badge in the Guild tab, its word and palette colour: on the site ("good"), waiting ("warn"), or
-- "" when there is nothing to say (nothing recorded, switched off, or Sidekick does not report its uploads).
function S.State(L, p)
	if not p or p.off or p.pending == nil or p.count == 0 then return "" end
	if p.pending == 0 then return L.UP_DONE, "good" end
	if p.count == 1 and p.pending == 1 then return L.UP_SNAP_PENDING, "warn" end
	return string.format(L.UP_PENDING, p.pending), "warn"
end

-- Summary is the minimap tooltip's line about the site.
function S.Summary(L, st)
	if not st.site then return L.MM_SYNC_NONE end
	local s = string.format(L.MM_SYNC, st.age and S.Ago(L, st.age) or "?")
	if st.known then
		s = s .. (st.pending > 0 and string.format(L.MM_SYNC_PENDING, st.pending) or L.MM_SYNC_DONE)
	end
	return s
end

-- Now is the status of the running game.
function S.Now()
	local ok, t = pcall(time)
	return S.Compute(_G.ChainReactionLootSync, _G.ChainReactionCompanionDB, ok and t or nil)
end
