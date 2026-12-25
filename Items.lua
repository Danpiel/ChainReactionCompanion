-- Items as the windows show them: the name and quality, the icon, what kind of a thing one is ("Head, plate"), and
-- whether a class can wear or wield it at all. The names come from the site's data of the raid, else from the game.
local _, addon = ...
local L, Style = addon.L, addon.Style
local I = {}
addon.Items = I

local function safe(fn, ...)
	if type(fn) ~= "function" then return nil end
	return (function(ok, ...) if ok then return ... end end)(pcall(fn, ...))
end

-- Of is an item's name, quality and link: as the raid's data names it (raid.items), else as the client knows it (a
-- link in the client's language when it is in its cache).
function I.Of(raid, id)
	local it = raid and type(raid.items) == "table" and raid.items[id]
	local name = type(it) == "table" and type(it.name) == "string" and it.name ~= "" and it.name or nil
	local quality = type(it) == "table" and type(it.quality) == "number" and it.quality or nil
	local n, link, q = safe(C_Item and C_Item.GetItemInfo or GetItemInfo, id)
	return n or name or string.format(L.ITEM, id), q or quality or 4, link
end

-- Label is an item's name in its quality's colour.
function I.Label(raid, id)
	local name, quality = I.Of(raid, id)
	return Style.Color(Style.QualityColor(quality), name)
end

local ARMOR, WEAPON = 4, 2 -- the game's item classes
local MATERIAL = { [1] = true, [2] = true, [3] = true, [4] = true }
-- The places whose armour kind says nothing: a cloak is cloth for everybody.
local PLAIN = { INVTYPE_CLOAK = true, INVTYPE_NECK = true, INVTYPE_FINGER = true, INVTYPE_TRINKET = true,
	INVTYPE_HOLDABLE = true, INVTYPE_BODY = true, INVTYPE_TABARD = true }

local function instant(id)
	local _, _, sub, loc, _, class, subclass = safe(C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant, id)
	return class, subclass, loc, sub
end

-- Kind is what an item is, in the game's words: its place and, where it tells, its material or weapon ("Head, Plate").
-- "" when the client does not say.
function I.Kind(id)
	local class, subclass, loc, sub = instant(id)
	local place = type(loc) == "string" and loc ~= "" and _G[loc]
	place = type(place) == "string" and place or nil
	local kind = type(sub) == "string" and sub ~= "" and sub or nil
	if class == WEAPON then return kind or place or "" end
	if class == ARMOR and place then
		return kind and MATERIAL[subclass] and not PLAIN[loc] and place .. ", " .. kind or place
	end
	return place or kind or ""
end

-- What each class can wear and wield at the raids' level: the armour's and the weapons' subclasses.
local WEARS = {
	WARRIOR = { 1, 2, 3, 4, 6 }, PALADIN = { 1, 2, 3, 4, 6, 7 }, HUNTER = { 1, 2, 3 }, ROGUE = { 1, 2 }, PRIEST = { 1 },
	SHAMAN = { 1, 2, 3, 6, 9 }, MAGE = { 1 }, WARLOCK = { 1 }, DRUID = { 1, 2, 8 },
}
local WIELDS = {
	WARRIOR = { 0, 1, 2, 3, 4, 5, 6, 7, 8, 10, 13, 15, 16, 18 }, PALADIN = { 0, 1, 4, 5, 6, 7, 8 },
	HUNTER = { 0, 1, 2, 3, 6, 7, 8, 10, 13, 15, 16, 18 }, ROGUE = { 2, 3, 4, 7, 13, 15, 16, 18 }, PRIEST = { 4, 10, 15, 19 },
	SHAMAN = { 0, 1, 4, 5, 10, 13, 15 }, MAGE = { 7, 10, 15, 19 }, WARLOCK = { 7, 10, 15, 19 },
	DRUID = { 4, 5, 10, 13, 15 },
}

local function has(list, x)
	for _, v in ipairs(list or {}) do
		if v == x then return true end
	end
	return false
end

-- Fits says the class can wear or wield an item. What is neither (a token, a recipe) and what the client does not know
-- fits everybody.
function I.Fits(id, class)
	local kind, subclass, loc = instant(id)
	if not class or not WEARS[class] then return true end
	if kind == WEAPON then return has(WIELDS[class], subclass) end
	if kind == ARMOR and subclass ~= 0 and not PLAIN[loc] then return has(WEARS[class], subclass) end
	return true
end
