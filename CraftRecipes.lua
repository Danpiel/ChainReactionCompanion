-- What a recipe of the guild's crafts catalog needs and gives, from LibForeverProfessions (Libs\LibForeverProfessions,
-- embedded by the packager; github.com/Danpiel/LibForeverProfessions): the game's recipe for a catalog entry (by the
-- item it makes, else by its English name), its reagents, how a crafter's skill looks against it (orange, yellow,
-- green, grey: whether making it still gives them a skill point) and where it is learnt. The craft window (CraftUI.lua)
-- colours the crafters' skill with it and adds the reagents and the way to learn it to a recipe's tooltip. Without the
-- library (an older copy of the addon's folder) nothing is added. The texts are Locale.lua's.
local _, addon = ...
local L = addon.L
local R = {}
addon.CraftRecipes = R

-- The game's trade skill colours (TradeSkillTypeColor).
R.COLORS = { orange = "ff8040", yellow = "ffff00", green = "40bf40", grey = "808080", red = "ff2020" }

function R.Lib()
	return LibStub and LibStub("LibForeverProfessions-1.0", true) or nil
end

local found = setmetatable({}, { __mode = "k" }) -- catalog entry -> the library's recipe (false: none)

-- Find is the library's recipe for a catalog entry ({ profession, item, nameEn }, as LootSync.lua and an officer's
-- search results have it): the one of its profession that makes its item, else the one of its English name (an
-- enchantment makes no item); nil when the library is not there or has no such recipe.
function R.Find(r)
	local lib = R.Lib()
	if not lib or type(r) ~= "table" then return nil end
	local hit = found[r]
	if hit ~= nil then return hit or nil end
	local prof = (tonumber(r.profession) or 0) > 0 and r.profession or nil
	hit = false
	if (tonumber(r.item) or 0) > 0 then
		for _, recipe in ipairs(lib:GetRecipesForItem(r.item) or {}) do
			if not prof or lib:GetProfessionOf(recipe).id == prof then
				hit = recipe
				break
			end
		end
	end
	if not hit and type(r.nameEn) == "string" and r.nameEn ~= "" then
		hit = lib:GetRecipesByName(r.nameEn, prof)[1] or false
	end
	found[r] = hit
	return hit or nil
end

-- Color is how a crafter of this skill sees the catalog entry's recipe ("orange", "yellow", "green", "grey"), nil when
-- not known.
function R.Color(r, skill)
	local recipe, lib = R.Find(r), R.Lib()
	if not recipe or (tonumber(skill) or 0) <= 0 then return nil end
	return lib:GetRecipeColor(recipe, skill)
end

-- SkillText is a crafter as the tab shows them: "Name 260", the skill in its colour against the recipe.
function R.SkillText(r, c)
	if (c.skill or 0) <= 0 then return c.name end
	local color = R.COLORS[R.Color(r, c.skill) or ""]
	local skill = color and ("|cff" .. color .. c.skill .. "|r") or tostring(c.skill)
	return string.format("%s %s", c.name, skill)
end

-- Reagents are what a catalog entry's recipe needs: { { id, count }, ... }; empty when it is not known.
function R.Reagents(r)
	local recipe, lib, out = R.Find(r), R.Lib(), {}
	if not recipe then return out end
	for item, count in lib:IterateReagents(recipe) do out[#out + 1] = { id = item, count = count } end
	return out
end

-- The professions' icons in the game's files, by skill line.
local ICONS = { [129] = "Spell_Holy_SealOfSacrifice", [164] = "Trade_BlackSmithing", [165] = "Trade_LeatherWorking",
	[171] = "Trade_Alchemy", [182] = "Spell_Nature_NatureTouchGrow", [185] = "INV_Misc_Food_15", [186] = "Trade_Mining",
	[197] = "Trade_Tailoring", [202] = "Trade_Engineering", [333] = "Trade_Engraving" }

-- ProfessionIcon is a profession's icon file.
function R.ProfessionIcon(id)
	return "Interface\\Icons\\" .. (ICONS[id or 0] or "INV_Misc_Note_01")
end

local function safe(f, ...)
	if type(f) ~= "function" then return nil end
	local ok, a, b, c = pcall(f, ...)
	if ok then return a, b, c end
	return nil
end

local function itemName(id)
	local name = safe(C_Item and C_Item.GetItemInfo or GetItemInfo, id)
	if not name and C_Item and C_Item.RequestLoadItemDataByID then safe(C_Item.RequestLoadItemDataByID, id) end
	return name or string.format(L.CRAFT_TT_ITEM, id)
end

-- a creature's name in the client's language (the game's tooltip of it), else the library's English one
local function npcName(id, english)
	if addon.Locale ~= "enUS" and C_TooltipInfo and C_TooltipInfo.GetHyperlink then
		local data = safe(C_TooltipInfo.GetHyperlink, "unit:Creature-0-0-0-0-" .. id .. "-0")
		local line = type(data) == "table" and type(data.lines) == "table" and data.lines[1]
		if line and type(line.leftText) == "string" and line.leftText ~= "" then return line.leftText end
	end
	return english or string.format(L.CRAFT_TT_NPC, id)
end

local function money(copper)
	if GetCoinTextureString then
		local s = safe(GetCoinTextureString, copper)
		if s then return s end
	end
	local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
	local out = {}
	if g > 0 then out[#out + 1] = g .. L.CRAFT_TT_GOLD end
	if s > 0 then out[#out + 1] = s .. L.CRAFT_TT_SILVER end
	if c > 0 or #out == 0 then out[#out + 1] = c .. L.CRAFT_TT_COPPER end
	return table.concat(out, " ")
end
R.Money = money

local function sourceText(s)
	local chance = s.chance and string.format(" (%s%%)", s.chance >= 1 and string.format("%.0f", s.chance) or string.format("%.1f", s.chance)) or ""
	if s.kind == "vendor" then
		return string.format(L.CRAFT_TT_FROM.vendor, npcName(s.npc, s.name))
	elseif s.kind == "quest" then
		local title = C_QuestLog and safe(C_QuestLog.GetTitleForQuestID, s.quest)
		return string.format(L.CRAFT_TT_FROM.quest, (title and title ~= "") and title or s.name or ("#" .. s.quest))
	elseif s.kind == "drop" then
		return string.format(L.CRAFT_TT_FROM.drop, npcName(s.npc, s.name)) .. chance
	elseif s.kind == "object" then
		return string.format(L.CRAFT_TT_FROM.object, s.name or ("#" .. s.object)) .. chance
	elseif s.kind == "world" then
		return string.format(L.CRAFT_TT_FROM.world, s.count)
	end
	return nil
end

-- Lines is what the tooltip adds for a catalog entry: { { text, r, g, b }, ... }: the skill it is learnt at and its
-- colours, the reagents (with what a vendor asks for them), and how it is learnt (a trainer and the price, with the
-- profession, or the recipe item and where it comes from). Empty without the library or the recipe.
function R.Lines(r)
	local recipe, lib = R.Find(r), R.Lib()
	local out = {}
	if not recipe then return out end
	local function add(text, color)
		local c = color or { 1, 1, 1 }
		out[#out + 1] = { text, c[1], c[2], c[3] }
	end
	local orange, yellow, green, grey = lib:GetSkillColors(recipe)
	local colors = {}
	for _, step in ipairs({ { "yellow", yellow }, { "green", green }, { "grey", grey } }) do
		if step[2] and step[2] > orange then
			colors[#colors + 1] = "|cff" .. R.COLORS[step[1]] .. step[2] .. "|r"
		end
	end
	add(string.format(L.CRAFT_TT_SKILL, orange) .. (#colors > 0 and (" · " .. table.concat(colors, " / ")) or ""), { 1, 0.82, 0 })
	if recipe.reagents then
		add(L.CRAFT_TT_REAGENTS, { 1, 0.82, 0 })
		for item, count in lib:IterateReagents(recipe) do
			local price = lib:GetVendorPrice(item)
			add("  " .. string.format(L.CRAFT_TT_REAGENT, count, itemName(item))
				.. (price and (" · " .. string.format(L.CRAFT_TT_VENDOR, money(price * count))) or ""))
		end
	end
	if (recipe.made or 1) > 1 then
		add(string.format(L.CRAFT_TT_MADE, recipe.made))
	end
	local sources = lib:GetRecipeSources(recipe)
	local learnt
	for _, s in ipairs(sources) do
		if s.kind == "trainer" then
			add(s.cost and string.format(L.CRAFT_TT_TRAINER_COST, money(s.cost)) or L.CRAFT_TT_TRAINER, { 0.5, 0.8, 1 })
			learnt = true
		elseif s.kind == "auto" then
			add(L.CRAFT_TT_AUTO, { 0.5, 0.8, 1 })
			learnt = true
		end
	end
	if recipe.recipeItem then
		add(string.format(L.CRAFT_TT_RECIPE, itemName(recipe.recipeItem)), { 0.5, 0.8, 1 })
		local shown = 0
		for _, s in ipairs(sources) do
			local text = s.recipeItem and sourceText(s)
			if text and shown < 4 then
				add("  " .. text, { 0.8, 0.8, 0.8 })
				shown = shown + 1
			end
		end
		if shown == 0 then add("  " .. L.CRAFT_TT_UNKNOWN, { 0.6, 0.6, 0.6 }) end
		learnt = true
	end
	if not learnt then add(L.CRAFT_TT_UNKNOWN, { 0.6, 0.6, 0.6 }) end
	return out
end

-- AddTooltip adds Lines to a tooltip, after a blank line, without the signs the game's fonts lack (Style.Glyphs).
function R.AddTooltip(tt, r)
	local lines = R.Lines(r)
	if #lines == 0 then return end
	tt:AddLine(" ")
	for _, line in ipairs(lines) do
		tt:AddLine(addon.Style.Glyphs(line[1]), line[2], line[3], line[4], true)
	end
end
