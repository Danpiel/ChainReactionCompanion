-- Draws the addon's windows without the game: runs the addon on the tests' mock of the client (tests/client.lua), takes
-- the steps of a scenario and writes what is on screen as JSON, for tools/preview.py to paint. See there for the usage.
--
-- lua5.1 tools/preview.lua <locale> <data.lua> <scenario.lua> <out folder>
-- data.lua is a LootSync.lua (CR Sidekick's or a made up one); scenario.lua returns a function(G, addon, shot), where
-- shot(name) writes <out>/<name>.json.
local locale, data, scenario, out = ...
local G = dofile("tests/client.lua")(locale)
local W = G.W

local function quote(s)
	return '"' .. tostring(s):gsub('[%c"\\]', function(c) return string.format("\\u%04x", c:byte()) end) .. '"'
end
local function json(v)
	if type(v) == "number" then return string.format("%.4g", v) == "nan" and "0" or string.format("%.3f", v) end
	if type(v) == "boolean" then return tostring(v) end
	if type(v) ~= "table" then return quote(v) end
	local parts = {}
	if #v > 0 or next(v) == nil then
		for i, x in ipairs(v) do parts[i] = json(x) end
		return "[" .. table.concat(parts, ",") .. "]"
	end
	for k, x in pairs(v) do parts[#parts + 1] = quote(k) .. ":" .. json(x) end
	return "{" .. table.concat(parts, ",") .. "}"
end

local STRATA = { BACKGROUND = 1, LOW = 2, MEDIUM = 3, HIGH = 4, DIALOG = 5, FULLSCREEN = 6, FULLSCREEN_DIALOG = 7, TOOLTIP = 8 }
local LAYERS = { BACKGROUND = 1, BORDER = 2, ARTWORK = 3, OVERLAY = 4, HIGHLIGHT = 5 }

local function box(w)
	local l, b, r, t = W.Rect(w)
	if not l then return nil end
	return { l, UIParent.h - t, r, UIParent.h - b }
end

local function ops()
	local frames, out_ = {}, {}
	for _, w in ipairs(W.all) do
		if w.frame and w:IsVisible() then
			local alpha, clip, p = 1, nil, w
			while p do
				alpha = alpha * p.alpha
				if p ~= w and p.widget == "ScrollFrame" then
					local c = box(p)
					clip = not clip and c or { math.max(c[1], clip[1]), math.max(c[2], clip[2]), math.min(c[3], clip[3]),
						math.min(c[4], clip[4]) }
				end
				p = rawget(p, "parent")
			end
			frames[#frames + 1] = { w = w, alpha = alpha, clip = clip, strata = STRATA[w:GetFrameStrata()] or 3,
				level = w:GetFrameLevel() }
		end
	end
	table.sort(frames, function(a, b)
		if a.strata ~= b.strata then return a.strata < b.strata end
		if a.level ~= b.level then return a.level < b.level end
		return a.w.serial < b.w.serial
	end)
	for _, f in ipairs(frames) do
		local list = {}
		for _, r in ipairs(f.w.regions) do
			if r.shown and r.widget ~= "MaskTexture" then list[#list + 1] = r end
		end
		table.sort(list, function(a, b)
			local la, lb = LAYERS[a.layer] or 3, LAYERS[b.layer] or 3
			if la ~= lb then return la < lb end
			if a.widget ~= b.widget then return a.widget == "Texture" end
			if a.sub ~= b.sub then return a.sub < b.sub end
			return a.serial < b.serial
		end)
		for _, r in ipairs(list) do
			local at = box(r)
			local color = r.color or { 1, 1, 1, 1 }
			color = { color[1], color[2], color[3], (color[4] or 1) * f.alpha * r.alpha }
			if at and r.widget == "Texture" and r.file then
				local op = { kind = "tex", at = at, file = tostring(r.file), color = color, coords = r.coords or { 0, 1, 0, 1 },
					clip = f.clip or {}, masks = {} }
				if r.gradient then
					local lo, hi = r.gradient[2], r.gradient[3]
					local a = f.alpha * r.alpha
					op.low, op.high = { lo.r, lo.g, lo.b, lo.a * a }, { hi.r, hi.g, hi.b, hi.a * a }
				end
				for _, m in ipairs(r.masks) do
					local mb = box(m)
					if mb then op.masks[#op.masks + 1] = { at = mb, file = m.file } end
				end
				out_[#out_ + 1] = op
			elseif at and r.widget == "FontString" and r.text ~= "" then
				local lines = {}
				for _, line in ipairs(W.Lines(r)) do
					local row = {}
					for _, p in ipairs(W.Pieces(line)) do
						row[#row + 1] = p.icon and { icon = p.icon, w = p.w, spec = p.spec } or { text = p.text, color = p.color or "" }
					end
					lines[#lines + 1] = row
				end
				out_[#out_ + 1] = { kind = "text", at = at, lines = lines, font = r.font or "", size = r.size or 12, color = color,
					justify = r.justify or "CENTER", cut = r:IsTruncated() and true or false, clip = f.clip or {} }
			end
		end
		if f.w.widget == "EditBox" and f.w.text ~= "" then
			local at = box(f.w)
			out_[#out_ + 1] = { kind = "text", at = { at[1] + 11, at[2], at[3] - 11, at[4] }, lines = { { { text = f.w.text, color = "" } } },
				font = f.w.font or "", size = f.w.size or 12, color = f.w.color or { 1, 1, 1, 1 }, justify = "LEFT", cut = false,
				clip = f.clip or {} }
		end
	end
	return out_
end

-- Items the game knows by itself: an icon of its own for each (preview.py makes up the picture), nothing else.
C_Item.GetItemIconByID = function(id) return "item:" .. id end
CLASS_ICON_TCOORDS = {}
RAID_CLASS_COLORS = {}
for class, c in pairs({ WARRIOR = "c69b6d", PALADIN = "f48cba", HUNTER = "aad372", ROGUE = "fff468", PRIEST = "ffffff",
	SHAMAN = "0070dd", MAGE = "3fc7eb", WARLOCK = "8788ee", DRUID = "ff7c0a" }) do
	CLASS_ICON_TCOORDS[class] = { 0, 1, 0, 1 }
	RAID_CLASS_COLORS[class] = { r = tonumber(c:sub(1, 2), 16) / 255, g = tonumber(c:sub(3, 4), 16) / 255,
		b = tonumber(c:sub(5, 6), 16) / 255 }
end

dofile(data)
local sync = ChainReactionLootSync
if sync then G.clock = sync.generated + 600 end
local addon = G.Load()
G.Login()
dofile(scenario)(G, addon, function(name)
	local fh = assert(io.open(out .. "/" .. name .. ".json", "wb"))
	fh:write(json({ w = UIParent.w, h = UIParent.h, ops = ops() }))
	fh:close()
	print(name)
end)
