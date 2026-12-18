-- Chain Reaction game data in the game, the windows (docs/gamedata.md): the NPCs and objects the player opens a window
-- at (gossip, quest windows, vendors, trainers, flight masters, bankers), what vendors sell and trainers teach and at
-- what price, and the recipes of the profession window. The gate, the bucket and the game-call helpers are
-- GameDataGame.lua's; the rules GameDataCore.lua's.
local _, addon = ...
local Core, GD = addon.GameDataCore, addon.GameData
local safe, secret, int, str, bool = GD.Safe, GD.Secret, GD.Int, GD.Str, GD.Bool

local VISIT = 60 -- seconds: windows at the same NPC this close together are one visit, counted once
local RECIPES_EVERY = 60 -- seconds between two reads of a profession's recipes

-- NPCs -----------------------------------------------------------------------------------------------------------------

local visit -- { key (the GUID), at, kinds, offers, takes }: what this visit counted already

local function visitOf(key, at)
	local new = not visit or visit.key ~= key or at - visit.at > VISIT
	if new then visit = { key = key, kinds = {}, offers = {}, takes = {} } end
	visit.at = at
	return visit, new
end

-- open counts a window at the unit "npc" of a kind (Gossip, QuestGiver, Merchant, Trainer, TaxiNode, Banker) and the
-- quests it shows ({ { list = "offers" or "takes", id, title, level } }), each once a visit. Inside an instance where
-- the game hides who it is (no GUID), only the quests count, by instance. Returns the bucket, the NPC's ID, its
-- collection, the time and whether this kind is new in the visit.
local function open(kind, quests)
	local b = GD.Bucket()
	if not b then return end
	local t, at = GD.Now(), GD.Uptime()
	local raw = safe(UnitGUID, "npc")
	local guid = str(raw)
	local k, id = Core.ParseGUID(guid)
	local collection = (k == "Creature" or k == "Vehicle") and "npcs" or k == "GameObject" and "objects" or nil
	if not (collection and id) then
		if (raw == nil or secret(raw)) and quests and #quests > 0 and bool(safe(IsInInstance)) then
			local instance = int((select(8, safe(GetInstanceInfo))))
			local v = visitOf("hidden:" .. tostring(instance), at)
			for _, q in ipairs(quests) do
				if not v[q.list][q.id] then
					v[q.list][q.id] = true
					Core.Hidden(b, q.id, q.list, instance, t)
				end
			end
		end
		return
	end
	local v, new = visitOf(guid, at)
	local rec = Core.Npc(b, collection, id, { name = str(safe(UnitName, "npc")), side = GD.Side("npc") }, t)
	if not rec then return end
	if new then Core.NpcVisit(rec, int(safe(UnitLevel, "npc")), GD.Position()) end
	local fresh = not v.kinds[kind]
	if fresh then
		v.kinds[kind] = true
		Core.Interaction(rec, kind)
	end
	for _, q in ipairs(quests or {}) do
		if not v[q.list][q.id] then
			v[q.list][q.id] = true
			Core.NpcQuest(rec, q.list, q.id, q.title, q.level)
		end
	end
	return b, id, collection, t, fresh
end

-- gossipQuests are the quests a gossip window offers and takes (C_GossipInfo).
local function gossipQuests()
	local out = {}
	local G = type(C_GossipInfo) == "table" and C_GossipInfo or {}
	for _, x in ipairs({ { "offers", G.GetAvailableQuests }, { "takes", G.GetActiveQuests } }) do
		local qs = safe(x[2])
		for _, q in ipairs(type(qs) == "table" and qs or {}) do
			local id = type(q) == "table" and int(q.questID)
			if id and id > 0 then
				out[#out + 1] = { list = x[1], id = id, title = str(q.title), level = int(q.questLevel) }
			end
		end
	end
	return out
end

-- greetingQuests are the quests of a quest giver's greeting (QUEST_GREETING).
local function greetingQuests()
	local out = {}
	for i = 1, int(safe(GetNumAvailableQuests)) or 0 do
		local id = int((select(5, safe(GetAvailableQuestInfo, i))))
		if id and id > 0 then
			out[#out + 1] = { list = "offers", id = id, title = str(safe(GetAvailableTitle, i)),
				level = int(safe(GetAvailableLevel, i)) }
		end
	end
	for i = 1, int(safe(GetNumActiveQuests)) or 0 do
		local id = int(safe(GetActiveQuestID, i))
		if id and id > 0 then
			out[#out + 1] = { list = "takes", id = id, title = str(safe(GetActiveTitle, i)),
				level = int(safe(GetActiveLevel, i)) }
		end
	end
	return out
end

-- thisQuest is the quest of the quest window open now (QUEST_DETAIL offers it, QUEST_PROGRESS and QUEST_COMPLETE
-- take it).
local function thisQuest(list)
	local id = int(safe(GetQuestID))
	if not id or id <= 0 then return nil end
	local level = type(C_QuestLog) == "table" and int(safe(C_QuestLog.GetQuestDifficultyLevel, id)) or nil
	return { { list = list, id = id, title = str(safe(GetTitleText)), level = level } }
end

-- Vendors ----------------------------------------------------------------------------------------------------------------

local function linkName(link)
	link = str(link)
	return link and link:match("%[(.-)%]") or nil
end

-- costs is what a vendor's entry costs besides money (GetMerchantItemCostItem): { { itemId or currencyId, name,
-- amount } }.
local function costs(i)
	local out = {}
	for j = 1, int(safe(GetMerchantItemCostInfo, i)) or 0 do
		local _, amount, link, name = safe(GetMerchantItemCostItem, i, j)
		local itemId = GD.ItemId(link)
		local currencyId = not itemId and GD.CurrencyId(link) or nil
		amount = int(amount)
		if (itemId or currencyId) and amount then
			out[#out + 1] = { itemId = itemId, currencyId = currencyId, name = str(name) or linkName(link), amount = amount }
		end
	end
	return out
end

-- scanVendor reads the vendor's list (C_MerchantFrame.GetItemInfo, the client's retail-shaped table): each entry's
-- item or currency, price at the player's standing with the vendor, stack, stock and costs.
local function scanVendor(b, id, t)
	local M = type(C_MerchantFrame) == "table" and C_MerchantFrame or {}
	local entries, times, items = {}, {}, {}
	for i = 1, int(safe(GetMerchantNumItems)) or 0 do
		local info = safe(M.GetItemInfo, i)
		if type(info) ~= "table" then info = {} end
		local link = safe(GetMerchantItemLink, i)
		local itemId = int(safe(GetMerchantItemID, i))
		if not itemId or itemId <= 0 then itemId = GD.ItemId(link) end
		local currencyId = not itemId and (int(info.currencyID) or GD.CurrencyId(link)) or nil
		if currencyId and currencyId <= 0 then currencyId = nil end
		local base = itemId and ("item:" .. itemId) or currencyId and ("currency:" .. currencyId) or nil
		if base then
			times[base] = (times[base] or 0) + 1
			local e = { key = times[base] > 1 and (base .. "#" .. times[base]) or base, itemId = itemId,
				currencyId = currencyId, name = str(info.name) or linkName(link), stack = int(info.stackCount),
				price = int(info.price), usable = bool(info.isUsable), costItems = costs(i) }
			local stock = int(info.numAvailable)
			if stock then e.limited, e.stock = stock >= 0, stock >= 0 and stock or nil end
			entries[#entries + 1] = e
			if itemId then items[#items + 1] = itemId end
			for _, c in ipairs(e.costItems) do
				if c.itemId then items[#items + 1] = c.itemId end
			end
		end
	end
	Core.Vendor(b, id, { name = str(safe(UnitName, "npc")), repairs = bool(safe(CanMerchantRepair)),
		standing = int(safe(UnitReaction, "npc", "player")), position = GD.Position(), entries = entries }, t)
	for _, item in ipairs(items) do GD.Item(b, item, t) end
end

-- Trainers ---------------------------------------------------------------------------------------------------------------

-- scanTrainer reads the trainer's services the window lists (its filter and collapsed headers hide the rest): each
-- one's spell from its tooltip (C_TooltipInfo.GetTrainerService; a service whose spell cannot be told is left out),
-- level and skill required, what it makes and its price at the player's standing.
local function scanTrainer(b, id, t)
	local T = type(C_TooltipInfo) == "table" and C_TooltipInfo or {}
	local services, items = {}, {}
	for i = 1, int(safe(GetNumTrainerServices)) or 0 do
		local name, rankText, category = safe(GetTrainerServiceInfo, i)
		if str(category) ~= "header" then
			local tip = safe(T.GetTrainerService, i)
			local spellId = type(tip) == "table" and int(tip.id) or nil
			if spellId and spellId > 0 then
				local skillName, skillRank = safe(GetTrainerServiceSkillReq, i)
				local icon = safe(GetTrainerServiceIcon, i)
				skillName = str(skillName)
				local s = { spellId = spellId, name = str(name), rankText = str(rankText), icon = int(icon) or str(icon),
					level = int(safe(GetTrainerServiceLevelReq, i)), skillName = skillName,
					skillRank = skillName and int(skillRank) or nil, itemId = GD.ItemId(safe(GetTrainerServiceItemLink, i)),
					price = int((safe(GetTrainerServiceCost, i))) }
				services[#services + 1] = s
				if s.itemId then items[#items + 1] = s.itemId end
			end
		end
	end
	Core.Trainer(b, id, { name = str(safe(UnitName, "npc")), standing = int(safe(UnitReaction, "npc", "player")),
		position = GD.Position(), services = services }, t)
	for _, item in ipairs(items) do GD.Item(b, item, t) end
end

-- Recipes ----------------------------------------------------------------------------------------------------------------

local readAt = {} -- profession → when its recipes were read (GetTime)
local RELATIVE = { [0] = "optimal", [1] = "medium", [2] = "easy", [3] = "trivial" }

-- colourOf is a recipe's colour at the character's skill: the difficulty the game names, or its relative difficulty
-- (Enum.TradeskillRelativeDifficulty: 0 optimal, 1 medium, 2 easy, 3 trivial).
local function colourOf(info)
	local d = str(info.difficulty)
	if d and Core.COLOURS[d:lower()] then return d:lower() end
	local r = int(info.relativeDifficulty)
	if r == nil then return nil end
	local E = type(Enum) == "table" and Enum.TradeskillRelativeDifficulty
	if type(E) == "table" then
		for k, v in pairs(E) do
			local name = tostring(k):lower()
			if v == r and Core.COLOURS[name] then return name end
		end
	end
	return RELATIVE[r]
end

-- basic says a reagent slot is a required, basic one (not an optional or finishing reagent).
local function basic(slot)
	local kind = int(slot.reagentType)
	if kind == nil then return true end
	local E = type(Enum) == "table" and Enum.CraftingReagentType
	return kind == (type(E) == "table" and int(E.Basic) or 1)
end

-- readRecipes reads the open profession's recipes, at most once a minute a profession: name, what it makes and how
-- many, its reagents, its colour at the character's skill and whether the character knows it. Another player's or
-- the guild's profession window, or an NPC's crafting, is not read.
local function readRecipes()
	local b = GD.Bucket()
	local T = type(C_TradeSkillUI) == "table" and C_TradeSkillUI or nil
	if not b or not T then return end
	if bool(safe(T.IsTradeSkillLinked)) or bool(safe(T.IsTradeSkillGuild)) or bool(safe(T.IsNPCCrafting)) then return end
	if bool(safe(T.IsTradeSkillReady)) == false or bool(safe(T.IsDataSourceChanging)) then return end
	local prof = safe(T.GetBaseProfessionInfo)
	prof = type(prof) == "table" and prof or {}
	local profession, rank = int(prof.professionID), int(prof.skillLevel)
	if not rank or rank <= 0 then
		local child = safe(T.GetChildProfessionInfo)
		rank = type(child) == "table" and int(child.skillLevel) or rank
	end
	local key, at = profession or 0, GD.Uptime()
	if readAt[key] and at - readAt[key] < RECIPES_EVERY then return end
	local ids = safe(T.GetAllRecipeIDs)
	if type(ids) ~= "table" or #ids == 0 then return end
	readAt[key] = at
	local t = GD.Now()
	for _, rid in ipairs(ids) do
		rid = int(rid)
		local info = rid and safe(T.GetRecipeInfo, rid)
		if type(info) == "table" and not bool(info.isDummyRecipe) then
			local r = { name = str(info.name), learned = bool(info.learned), colour = colourOf(info), rank = rank,
				skillLine = int(safe(T.GetTradeSkillLineForRecipe, rid)) or profession, reagents = {} }
			local s = safe(T.GetRecipeSchematic, rid, false)
			if type(s) == "table" then
				r.item = int(s.outputItemID)
				local lo, hi = int(s.quantityMin), int(s.quantityMax)
				if lo or hi then r.made = { min = lo, max = hi } end
				for _, slot in ipairs(type(s.reagentSlotSchematics) == "table" and s.reagentSlotSchematics or {}) do
					if type(slot) == "table" and basic(slot) then
						local first = type(slot.reagents) == "table" and slot.reagents[1]
						local item = type(first) == "table" and int(first.itemID) or nil
						local count = int(slot.quantityRequired)
						if item and count and count > 0 then r.reagents[#r.reagents + 1] = { itemId = item, count = count } end
					end
				end
			end
			if Core.Recipe(b, rid, r, t) then
				if r.item then GD.Item(b, r.item, t) end
				for _, x in ipairs(r.reagents) do GD.Item(b, x.itemId, t) end
			end
		end
	end
end

-- Events -----------------------------------------------------------------------------------------------------------------

local frame = CreateFrame("Frame")
local handlers = {
	GOSSIP_SHOW = function() open("Gossip", gossipQuests()) end,
	QUEST_GREETING = function() open("QuestGiver", greetingQuests()) end,
	QUEST_DETAIL = function() open("QuestGiver", thisQuest("offers")) end,
	QUEST_PROGRESS = function() open("QuestGiver", thisQuest("takes")) end,
	QUEST_COMPLETE = function() open("QuestGiver", thisQuest("takes")) end,
	MERCHANT_SHOW = function()
		local b, id, collection, t, fresh = open("Merchant")
		if fresh and collection == "npcs" then scanVendor(b, id, t) end
	end,
	TRAINER_SHOW = function()
		local b, id, collection, t, fresh = open("Trainer")
		if fresh and collection == "npcs" then scanTrainer(b, id, t) end
	end,
	TAXIMAP_OPENED = function() open("TaxiNode") end,
	BANKFRAME_OPENED = function() open("Banker") end,
	TRADE_SKILL_SHOW = readRecipes,
	TRADE_SKILL_LIST_UPDATE = readRecipes,
	TRADE_SKILL_DATA_SOURCE_CHANGED = readRecipes,
}
for event in pairs(handlers) do pcall(frame.RegisterEvent, frame, event) end
frame:SetScript("OnEvent", function(_, event) GD.Run(handlers[event]) end)
