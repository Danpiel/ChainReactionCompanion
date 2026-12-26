-- CraftRecipes.lua against LibForeverProfessions (Libs\LibForeverProfessions: CI checks it out, a local copy is a
-- junction to its repository): a catalog entry finds the game's recipe by its item and profession, else by its English
-- name; a crafter's skill takes the recipe's colour; the tooltip lines tell the skill, the reagents and how the recipe
-- is learnt, in both languages. Without the library nothing is added and the skill stays plain.
strmatch = string.match

local function load(locale, withLib)
	GetLocale = function() return locale end
	LibStub = nil
	local addon = { Style = { Glyphs = function(s) return (s:gsub("·", "*")) end } }
	assert(loadfile("Libs/LibStub/LibStub.lua"))()
	if withLib then
		local dir = "Libs/LibForeverProfessions/"
		local fh = assert(io.open(dir .. "lib.xml", "rb"))
		for script in fh:read("*a"):gmatch('<Script%s+file="([^"]+)"') do
			assert(loadfile(dir .. (script:gsub("\\", "/"))))()
		end
		fh:close()
	end
	assert(loadfile("Locale.lua"))("ChainReactionCompanion", addon)
	assert(loadfile("CraftRecipes.lua"))("ChainReactionCompanion", addon)
	return addon.CraftRecipes, addon.L, LibStub and LibStub("LibForeverProfessions-1.0", true)
end

local function has(lines, text)
	for _, line in ipairs(lines) do
		if line[1]:find(text, 1, true) then return true end
	end
	return false
end

local cloak = { profession = 197, item = 13860, nameEn = "Runecloth Cloak" }

-- No library: nothing to add.
do
	local R, L = load("enUS", false)
	assert(R.Lib() == nil and R.Find(cloak) == nil and R.Color(cloak, 260) == nil)
	assert(R.SkillText(cloak, { name = "Тошка", skill = 260 }) == "Тошка 260")
	assert(#R.Lines(cloak) == 0)
	local added = 0
	R.AddTooltip({ AddLine = function() added = added + 1 end }, cloak)
	assert(added == 0, "no tooltip lines without the library")
end

for _, locale in ipairs({ "enUS", "ruRU" }) do
	C_Item, C_TooltipInfo, GetCoinTextureString = nil, nil, nil
	local R, L, lib = load(locale, true)
	assert(lib and R.Lib() == lib, "the library")

	-- By the item it makes, of the entry's profession.
	local recipe = R.Find(cloak)
	assert(recipe and recipe.spell == 18409 and recipe.item == 13860, "by its item")
	assert(R.Find(cloak) == recipe, "cached")
	assert(R.Find({ profession = 171, item = 13860, nameEn = "Runecloth Cloak" }) == nil, "not of another profession")
	assert(R.Find({ item = 13860 }) == recipe, "an entry without a profession: any")
	-- An enchantment makes no item: by its English name.
	local enchant = R.Find({ profession = 333, item = 0, nameEn = "enchant bracer - stamina" })
	assert(enchant and lib:GetProfessionOf(enchant).id == 333 and not enchant.item, "by its English name")
	assert(R.Find({ profession = 333, nameEn = "No Such Recipe" }) == nil and R.Find("x") == nil)

	-- A crafter's skill against it: what the game's trade skill window would show.
	local orange, yellow, green, grey = lib:GetSkillColors(recipe)
	assert(R.Color(cloak, grey) == "grey" and R.Color(cloak, green) == "green" and R.Color(cloak, yellow) == "yellow")
	assert(R.Color(cloak, orange) == "orange" and R.Color(cloak, orange - 1) == "red" and R.Color(cloak, 0) == nil)
	assert(R.SkillText(cloak, { name = "Тошка", skill = green }) == "Тошка |cff" .. R.COLORS.green .. green .. "|r")
	assert(R.SkillText(cloak, { name = "Данпиэль", skill = 300 }) == "Данпиэль |cff" .. R.COLORS.grey .. "300|r")
	assert(R.SkillText(cloak, { name = "Вася", skill = 0 }) == "Вася")
	assert(R.SkillText({ profession = 197, nameEn = "No Such Recipe" }, { name = "Вася", skill = 120 }) == "Вася 120")

	-- The tooltip: the skill and its colours, the reagents, the pattern and where it comes from.
	local lines = R.Lines(cloak)
	assert(lines[1][1]:find(string.format(L.CRAFT_TT_SKILL, orange), 1, true) == 1, lines[1][1])
	assert(lines[1][1]:find("|cff" .. R.COLORS.grey .. grey .. "|r", 1, true), "the colours' steps")
	assert(has(lines, L.CRAFT_TT_REAGENTS))
	for item, count in lib:IterateReagents(recipe) do
		assert(has(lines, string.format(L.CRAFT_TT_REAGENT, count, string.format(L.CRAFT_TT_ITEM, item))), item)
	end
	assert(has(lines, string.format(L.CRAFT_TT_RECIPE, string.format(L.CRAFT_TT_ITEM, recipe.recipeItem))))
	assert(not has(lines, L.CRAFT_TT_UNKNOWN), "the pattern's sources")
	for _, line in ipairs(lines) do
		assert(type(line[1]) == "string" and line[1] ~= "" and type(line[2]) == "number" and type(line[4]) == "number")
	end

	-- Money in the client's coins, its own texture string when it has one.
	assert(R.Money(12345) == "1" .. L.CRAFT_TT_GOLD .. " 23" .. L.CRAFT_TT_SILVER .. " 45" .. L.CRAFT_TT_COPPER)
	assert(R.Money(10000) == "1" .. L.CRAFT_TT_GOLD and R.Money(0) == "0" .. L.CRAFT_TT_COPPER)
	GetCoinTextureString = function(copper) return "coins:" .. copper end
	assert(R.Money(12345) == "coins:12345", "the game's coins when it has them")
	GetCoinTextureString = nil

	-- A trainer's recipe: its price.
	local trained = lib:GetRecipe(2329)
	assert(trained and (trained.trainer or 0) > 0, "Elixir of Lion's Strength, from a trainer")
	local entry = { profession = lib:GetProfessionOf(trained).id, item = trained.item }
	assert(R.Find(entry) == trained)
	assert(has(R.Lines(entry), string.format(L.CRAFT_TT_TRAINER_COST, R.Money(trained.trainer))), "the trainer's price")
	assert(not has(R.Lines(entry), L.CRAFT_TT_UNKNOWN))

	-- Recipes that make more than one.
	local many
	for _, prof in ipairs(lib:GetProfessions()) do
		for _, r in ipairs(prof.recipes) do
			if not many and (r.made or 1) > 1 and r.item then many = { r = r, prof = prof.id } end
		end
	end
	assert(many, "a recipe that makes more than one")
	local manyEntry = { profession = many.prof, item = many.r.item }
	assert(R.Find(manyEntry) == many.r and has(R.Lines(manyEntry), string.format(L.CRAFT_TT_MADE, many.r.made)))

	-- The items' names from the client when it has them; creatures' in the client's language from the game's tooltip.
	C_Item = { GetItemInfo = function(id) return "Item" .. id end }
	C_TooltipInfo = { GetHyperlink = function(link)
		local id = link:match("^unit:Creature%-0%-0%-0%-0%-(%d+)%-0$")
		return id and { lines = { { leftText = "Существо" .. id } } }
	end }
	local named = R.Lines(cloak)
	assert(has(named, string.format(L.CRAFT_TT_RECIPE, "Item" .. recipe.recipeItem)))
	local sources, vendor = lib:GetRecipeSources(recipe)
	for _, src in ipairs(sources) do
		if src.kind == "vendor" or src.kind == "drop" then vendor = src end
	end
	assert(vendor, "the pattern is sold (Darnall)")
	local expect = locale == "enUS" and (vendor.name or string.format(L.CRAFT_TT_NPC, vendor.npc)) or ("Существо" .. vendor.npc)
	assert(has(named, expect), expect)

	-- AddTooltip: a blank line, then the lines, wrapped.
	local added = {}
	R.AddTooltip({ AddLine = function(_, text, r, g, b, wrap) added[#added + 1] = { text, wrap } end }, cloak)
	assert(added[1][1] == " " and #added == #named + 1 and added[2][2] == true)
	assert(named[1][1]:find("·", 1, true) and added[2][1] == named[1][1]:gsub("·", "*"), "no sign the font lacks")
	print("craft recipes tests passed (" .. locale .. ")")
end
