-- The whole addon on a mock of the client (client.lua, on the widgets of widgets.lua): it loads, logs in, and every
-- window is opened, clicked through and looked at: nothing may stick out of a window, stand on another text or be cut
-- short. A call to a game function the mock does not have fails. Runs in English, then again as a Russian client, then
-- as an English one that has not read the addon's fonts (UNREAD): the game's own stand in.
local LOCALE, UNREAD = ...
LOCALE = LOCALE or "enUS"
local G = dofile("tests/client.lua")(LOCALE)
local W = G.W
local printed, sent = G.printed, G.sent
local INTER = "Interface\\AddOns\\ChainReactionCompanion\\Media\\Fonts\\Inter-"
if UNREAD then W.unread[INTER .. "Regular.ttf"], W.unread[INTER .. "SemiBold.ttf"] = true, true end
local addon = G.Load()
local L, Style, Main, Loot = addon.L, addon.Style, addon.Main, addon.Loot
local fire = W.Fire

-- What a test looks at -------------------------------------------------------------------------------------------------

local function texts(root)
	local out = {}
	for _, fs in ipairs(W.Visible("FontString", root)) do out[#out + 1] = W.Shown(fs.text) end
	return table.concat(out, "\n")
end
local function has(s, root)
	return texts(root):find(W.Shown(Style.Glyphs(s)), 1, true) ~= nil
end
-- button is the button on screen whose text, or a label of whose, is label.
local function button(label, root)
	for _, fs in ipairs(W.Visible("FontString", root)) do
		if W.Shown(fs.text) == label then
			local w = fs
			while w and not (w.widget == "Button" and w.scripts.OnClick) do w = rawget(w, "parent") end
			if w then return w end
		end
	end
end
local function click(w, what)
	assert(w, "no button: " .. tostring(what))
	assert(w:IsVisible() and w:IsEnabled(), "not to be clicked: " .. tostring(what or W.Shown(w.text)))
	assert(not W.Cover(w), "another frame takes the click: " .. tostring(what or W.Shown(w.text)))
	w.scripts.OnClick(w, "LeftButton")
end
local function type_(box, s)
	box:SetText(s)
	box.scripts.OnEditFocusLost(box)
end
local shots = 0
-- tidy checks the layout of a window as it stands. A raid's own title, an item's name and people's notes may be cut.
local function tidy(root, what, except)
	local function may(fs)
		return fs.mayCut or fs.text:find("…", 1, true) or fs.text:find("...", 1, true)
	end
	local faults = W.Faults(root, may, except)
	assert(#faults == 0, what .. ":\n  " .. table.concat(faults, "\n  "))
	-- A Russian name on an English client is in a file with its letters: the game's western one has none (boxes).
	for _, fs in ipairs(LOCALE == "enUS" and W.Visible("FontString", root) or {}) do
		local file = W.File(fs)
		assert(not fs.text:find("[\208-\211]") or file == "Fonts\\FRIZQT___CYR.TTF" or file:find("Inter-", 1, true),
			what .. ": boxes for " .. W.Shown(fs.text) .. " in " .. tostring(file))
	end
	shots = shots + 1
end
local function minutes(n) G.clock = G.clock + n * 60 end

-- The data ---------------------------------------------------------------------------------------------------------------

-- SavedVariables and Sidekick's data come in before ADDON_LOADED.
local clock = G.clock
local function hyjal()
	return { id = 43, title = "Hyjal", zone = 90001, instance = 2981, zoneName = LOCALE == "ruRU" and "Вершина Хиджала" or "Hyjal Summit",
		starts = clock + 3 * 86400, status = "open", sr = 2, reserves = {}, hard = {}, items = {}, awards = {}, signups = {},
		loot = { { boss = "Ragnaros", items = { 18815 } } } }
end
ChronicleCompanionForeverDB = { minimapHidden = false }
ChronicleLootSync = {
	version = 1, generated = clock - 600, site = "https://cr.danpiel.net", guild = "Chain Reaction",
	features = { loot = true, roster = true, bank = true, calendar = true },
	uploaded = { awards = clock - 3600, roster = 0, bank = 0, calendar = 0, orders = clock - 3600 },
	-- The crafts catalog and the orders: the player asked Тошка for a cloak, Коля asked the player for one.
	crafts = {
		professions = { { id = 197, name = "Портняжное дело" } },
		crafters = {
			{ slug = "данпиэль-а", name = "Данпиэль", skills = { { profession = 197, skill = 300, max = 300 } } },
			{ slug = "тошка-а", name = "Тошка", skills = { { profession = 197, skill = 260, max = 300 } } },
		},
		recipes = { { id = 99903, profession = 197, name = "Плащ из рунной ткани", nameEn = "Runecloth Cloak",
			item = 13860, search = "плащ из рунной ткани runecloth cloak", crafters = { "данпиэль-а", "тошка-а" } } },
	},
	orders = {
		{ id = 8, recipe = 99903, name = "Плащ из рунной ткани", profession = 197, crafter = "данпиэль-а",
			crafterName = "Данпиэль", forSlug = "коля-в", forName = "Коля", note = "", status = "open", at = clock - 3600,
			updated = clock - 3600 },
		{ id = 7, recipe = 99903, name = "Плащ из рунной ткани", profession = 197, crafter = "тошка-а",
			crafterName = "Тошка", forSlug = "данпиэль-а", forName = "Данпиэль", note = "к пятнице", status = "open",
			at = clock - 7200, updated = clock - 7200 },
	},
	raids = { {
		id = 42, title = "MC", zone = 2717, instance = 409, starts = clock + 1800, status = "open", sr = 1,
		reserves = { { item = 18814, name = "Тошка", slug = "тошка-а" } }, hard = { { item = 17076, note = "" } },
		items = { [18814] = { name = "Choker of the Fire Lord", quality = 4 } }, awards = {},
		loot = { { boss = "Ragnaros", items = { 18814, 17076, 17204 } } }, locks = clock + 1200,
		signups = {
			{ name = "Тошка", slug = "тошка-а", status = "yes", role = "tank", group = 1 },
			{ name = "Вася", slug = "вася-б", status = "yes", role = "healer", group = 0 },
			{ name = "Коля", slug = "коля-в", status = "maybe", role = "dps", group = 0 },
			{ name = "Петя", slug = "петя-г", status = "yes", role = "dps", group = 0 },
		},
	}, hyjal() },
	events = { {
		id = 7, title = "MC", starts = clock + 86400, ends = clock + 86400 + 10800, kind = "raid",
		description = "SR on the site", url = "https://cr.danpiel.net/raids/7",
	} },
}

-- Loading and logging ----------------------------------------------------------------------------------------------------

G.where = { true, "raid" }
G.Login()
assert(G.logging, "a raid logs by default")
local announced = 0
for _, m in ipairs(printed) do
	if m == string.format(L.LOG_AUTO_STARTED, "Molten Core") then announced = announced + 1 end
end
assert(announced == 1, "one chat line for the instance, not one per retry")
assert(#G.categories == 0, "no page in the game's options")
local icon = LibStub("LibDBIcon-1.0").objects["Chain Reaction"]
assert(icon and icon.db == ChainReactionCompanionDB.settings.minimap and not icon.db.hide)
local loot = ChainReactionCompanionDB.loot
local s = addon.Options.Get()
local Signups = addon.SignupCore
local function own(id) return Signups.Find(loot, id or 42, "Данпиэль") end

local function enter(kind)
	G.where = kind and { true, kind } or { false, "none" }
	fire("PLAYER_ENTERING_WORLD", false, false)
	G.Timers()
end

-- The signup opens by itself on MC, which the player has not answered: not in the instance, not in a fight, a few
-- quiet seconds after either, then at the first step of its wizard; once a session.
do
	local Signup = addon.Signup
	assert(not Main.IsShown(), "not in an instance")
	enter(nil)
	assert(not Main.IsShown(), "a few quiet seconds first")
	G.combat = true
	G.clock = G.clock + 6
	Signup.Tick()
	assert(not Main.IsShown(), "not in a fight")
	G.combat = false
	fire("PLAYER_REGEN_ENABLED")
	G.Timers()
	G.clock = G.clock + 4
	Signup.Tick()
	assert(not Main.IsShown(), "a few quiet seconds after the fight")
	G.clock = G.clock + 2
	Signup.Tick()
	assert(Main.IsShown() and Main.Mode() == "mine" and has(Main.Question(Loot.Raid())), "the raid's question")
	assert(button(L.ANSWERS.yes) and button(L.ANSWERS.maybe) and button(L.ANSWERS.no), "the answers to pick")
	assert(printed[#printed] == L.SIGNUP_PREFIX .. string.format(L.SIGNUP_AUTO, "MC"))
	assert(Signup.Member().Prompted[42])
	tidy(Main.Frame(), "the answer")
	Main.Toggle()
	minutes(1)
	Signup.Tick()
	assert(not Main.IsShown(), "once a session")
end

-- The player's own answer ------------------------------------------------------------------------------------------------

local f = Main.Frame()
local over = { [f.list] = true }
local mine, lead = Main.PagesOf("mine"), Main.PagesOf("lead")

-- The wizard: the steps come in order, the ones ahead wait; the class's only spec is taken with the answer and its step
-- passed over; then the reserves (one swaps for another in one click where a raid lets one), and the outcome, after
-- which every tab is free.
do
	Main.Show()
	assert(f.tabs[1].num:IsShown() and f.tabs[2].state.off and not f.tabs[3]:IsEnabled(), "the steps ahead wait")
	assert(not f.foot.gold:IsShown() and not f.foot.back:IsShown() and f.foot.text:GetText() == L.WIZARD_FIRST)
	click(button(L.ANSWERS.maybe), "maybe")
	assert(own().Status == "maybe" and own().By == "Данпиэль" and own().Uid == "42:Данпиэль" and own().Spec == "mage_dps",
		"a mage's answer takes the class's only spec")
	assert(mine[3].frame:IsShown() and f.tabs[1].state.past and f.tabs[3].state.here, "on to the reserves")
	tidy(f, "the reserves", over)
	local picker = mine[3].frame.list.picker
	local function cell(id)
		for _, b in ipairs(picker.cells.all) do
			if b:IsShown() and b.id == id then return b end
		end
	end
	assert(f.foot.gold.label:GetText() == L.NEXT_NO_RESERVES, "one may go on without a reserve")
	assert(cell(18814).name:GetText() == "Choker of the Fire Lord" and cell(18814).meta:GetText():find("Тошка", 1, true),
		"who else wants it")
	assert(cell(17204).name:GetText() == string.format(L.ITEM, 17204), "an item without a name yet")
	click(cell(17076), "a hard reserve")
	assert(own().Reserves == nil or #own().Reserves == 0, "the officers' own is not to be picked")
	click(cell(18814), "a reserve")
	assert(#own().Reserves == 1 and own().Reserves[1] == 18814 and cell(18814).check:IsShown())
	click(cell(17204), "another one at once")
	assert(own().Reserves[1] == 18814 and has(string.format(L.SIGNUP_COOLDOWN_LEFT, "0:30")), "a swap waits half a minute")
	tidy(f, "the wait", over)
	G.clock = G.clock + 31
	click(cell(17204), "another one")
	assert(#own().Reserves == 1 and own().Reserves[1] == 17204 and not cell(18814).check:IsShown(), "one swaps for the other")
	assert(picker.faces.all[1].badge:IsShown(), "the boss with a reserve is marked")
	click(f.foot.back, "back")
	assert(mine[1].frame:IsShown() and mine[1].frame.buttons.maybe.picked, "back past the only spec to the answer")
	click(f.foot.gold, "next")
	click(f.foot.gold, "done")
	assert(mine[4].frame:IsShown() and not f.tabs[1].num:IsShown() and has(L.OUTCOME_TITLES.maybe), "the outcome ends the walk")
	assert(has(L.STATE_SAVED) and f.foot.send:IsShown(), "an officer's own answer waits for a reload")
	assert(has("Тошка") and has("Петя") and has(L.WHO_GOES), "everyone sees who goes")
	assert(has(string.format(L.NEXT_RAID, Main.When(clock + 3 * 86400))), "the next raid not answered yet")
	tidy(f, "the outcome", over)
	for i = 1, 4 do
		click(f.tabs[i], "a free tab")
		assert(mine[i].frame:IsShown())
		tidy(f, "my tab " .. i, over)
	end
	click(f.tabs[1], "the answer again")
	click(button(L.ANSWERS.yes), "yes after all")
	assert(own().Status == "yes" and mine[1].frame:IsShown(), "no wizard the second time: the tab stays")
end

-- The bosses the character killed already this week, by the game's own saved instances: asked for when the window opens,
-- crossed out on the reserves' page once the game answers, a boss alive shown first.
do
	local asked, answered = 0, false
	function RequestRaidInfo() asked = asked + 1 end
	function GetNumSavedInstances() return answered and 1 or 0 end
	function GetSavedInstanceInfo()
		return "Molten Core", 1, 3 * 86400, 9, true, false, 0, true, 40, "Normal", 2, 1, false, 409
	end
	function GetSavedInstanceEncounterInfo(_, j) return ({ "Lucifron", "Ragnaros" })[j], 0, j == 2 end
	local raid = addon.Loot.Sync().raids[1]
	table.insert(raid.loot, { boss = "Lucifron", items = { 16800 } })
	f:Hide()
	Main.Show()
	assert(asked == 1, "the game is asked")
	click(f.tabs[3], "the reserves")
	local list = mine[3].frame.list
	local faces = list.picker.faces.all
	assert(list.dead:GetText() == "" and not faces[1].cross:IsShown())
	answered = true
	fire("UPDATE_INSTANCE_INFO")
	assert(list.dead:GetText() == string.format(L.BOSSES_DEAD, 1, 2) and faces[1].cross:IsShown()
		and not faces[2].cross:IsShown(), "the answer comes while the window is open")
	assert(list.picker.boss:GetText() == "Lucifron" and list.picker.dead:GetText() == "", "the first one alive")
	assert(list.picker.note:GetText() == L.RESERVE_LOST, "the reserve held is on the dead one")
	tidy(f, "a boss killed", over)
	click(faces[1], "the dead one")
	assert(list.picker.dead:GetText() == string.format(L.BOSS_DEAD, Main.When(G.clock + 3 * 86400)))
	tidy(f, "the killed boss", over)
	table.remove(raid.loot)
	RequestRaidInfo, GetNumSavedInstances, GetSavedInstanceInfo, GetSavedInstanceEncounterInfo = nil, nil, nil, nil
	Main.Refresh()
	assert(list.dead:GetText() == "" and not faces[1].cross:IsShown())
	click(f.tabs[1], "back to the answer")
end

-- The raids are picked in a list; another one starts its own wizard, and "can't come" ends it at once.
do
	click(f.picker, "the raids")
	assert(f.list:IsShown() and f.list.box.rows.all[1].id == 42 and f.list.box.rows.all[2].id == 43)
	assert(has(L.OWN_STATES.yes, f.list) and has(L.OWN_STATES.none, f.list))
	tidy(f.list.box, "the list")
	click(f.list, "beside the list")
	assert(not f.list:IsShown())
	click(f.picker, "the raids")
	click(f.list.box.rows.all[2], "the second raid")
	assert(not f.list:IsShown() and Main.Raid() == 43 and mine[1].frame:IsShown() and f.tabs[2].state.off)
	tidy(f, "another raid", over)
	click(button(L.ANSWERS.no), "no")
	assert(own(43).Status == "no" and mine[4].frame:IsShown() and has(L.OUTCOME_TITLES.no))
	assert(not f.tabs[2]:IsEnabled() and not f.tabs[3]:IsEnabled(), "no spec, no reserves")
	tidy(f, "not coming", over)
	click(button(L.COME_AFTER_ALL), "come after all")
	assert(own(43).Status == "yes")
	Main.PickRaid(42)
	assert(Main.Raid() == 42 and mine[4].frame:IsShown(), "an answered raid opens at its outcome")
end

-- The specs of a class with several: a click on one goes on with the steps.
do
	local was = G.class
	loot.Signups = {}
	mine[2].frame = nil -- built for the mage above
	G.class = "SHAMAN"
	Main.Show("mine", nil, 43)
	Main.Go(1)
	click(button(L.ANSWERS.yes), "yes")
	assert(mine[2].frame:IsShown() and not f.foot.gold:IsEnabled(), "a spec first")
	tidy(f, "the specs", over)
	assert(#mine[2].frame.cards == #Signups.SPECS.SHAMAN)
	click(mine[2].frame.cards[2], "a spec")
	assert(own(43).Spec == Signups.SPECS.SHAMAN[2] and mine[3].frame:IsShown())
	for class in pairs(Signups.SPECS) do
		mine[2].frame:Hide()
		G.class, mine[2].frame = class, nil
		Main.Go(2)
		tidy(f, "the specs of " .. class, over)
	end
	mine[2].frame:Hide()
	Main.Go(4)
	G.class, mine[2].frame = was, nil
	loot.Signups = {}
end

-- The window -------------------------------------------------------------------------------------------------------------

-- The corner's grip scales the window: a drag right and down grows it, kept with its place, up to 1.6 or the screen;
-- a double-click resets it.
do
	local cx, cy = 500, 500
	GetCursorPosition = function() return cx, cy end
	local g = f.resizer
	g.scripts.OnMouseDown(g)
	cx, cy = 500 + f:GetWidth() / 5, 500 - f:GetHeight() / 5
	g.scripts.OnUpdate(g)
	g.scripts.OnMouseUp(g)
	assert(math.abs(f:GetScale() - 1.2) < 0.01 and math.abs(s.windows.mainScale - 1.2) < 0.01, "the grip scales the window")
	g.scripts.OnMouseDown(g)
	cx, cy = 5000, -5000
	g.scripts.OnUpdate(g)
	g.scripts.OnMouseUp(g)
	assert(f:GetScale() > 1.5 and f:GetScale() <= 1.6, "at most 1.6")
	g.scripts.OnDoubleClick(g)
	assert(f:GetScale() == 1 and s.windows.mainScale == 1, "a double-click resets")
end

-- An officer's switch to the raid's own face, and a member's window without it.
Main.Show("mine")
assert(f.segment:IsShown())
click(f.segment.sides.lead, "the raid I run")
assert(Main.Mode() == "lead" and lead[1].frame:IsShown())
G.rank = 2
Main.Refresh()
assert(Main.Mode() == "mine" and not f.segment:IsShown() and not has(L.TAB_GATHER), "a member has their own face only")
Main.Show("lead", 1)
assert(Main.Mode() == "mine")
G.rank = 1

-- The notice of a newer version: for a player without CR Sidekick, from another player's addon.
do
	local available = addon.Update.Available
	addon.Update.Available = function() return "99.0" end
	Main.Refresh()
	assert(f.update:IsShown() and f.update.label:GetText() == "", "the mark alone beside the officers' switch")
	tidy(f, "the officer's title bar", over)
	G.rank = 2
	Main.Refresh()
	assert(f.update.label:GetText() == L.UPDATE_BUTTON)
	tidy(f, "a member's title bar", over)
	click(f.update, "the notice")
	assert(f.updateCard:IsShown() and has("99.0", f.updateCard) and f.updateCard.url:GetText() == addon.Update.URL)
	tidy(f.updateCard, "the notice's card")
	f.updateCard:Hide()
	addon.Update.Available, G.rank = available, 1
	Main.Refresh()
	assert(not f.update:IsShown())
end

-- Running the raid -------------------------------------------------------------------------------------------------------

-- The sign-ups, their reserves, and the changes made here. They wait in the SavedVariables for a reload, which the
-- bottom strip counts and does; "as on the site" drops them.
do
	Main.Show("lead", 1, 42)
	local p = lead[1].frame
	assert(has("Тошка") and has("Choker of the Fire Lord", p.sr) and has(L.RESERVES_ARE_OPEN, p.sr))
	assert(not button(L.SEND) and has(L.FOOT_SYNCED), "nothing waits")
	tidy(f, "the sign-ups", over)
	click(p.lock, "close the reserves")
	assert(#loot.RaidEdits == 1 and loot.RaidEdits[1].Raid == 42 and loot.RaidEdits[1].Status == "locked")
	assert(p.lock.label:GetText() == L.RESERVES_OPEN and has(L.RESERVES_ARE_CLOSED, p.sr), "the button follows")
	assert(button(L.SEND) and has(string.format(L.FOOT_WAITING, 1)), "the strip counts it")
	click(p.edit, "the title and the time")
	local e = addon.LeadUI.Edit()
	assert(e:IsShown() and e.name:GetText() == "MC" and e.undo:IsShown())
	tidy(e, "the raid's card")
	e.name:SetText("MC: Ragnaros")
	click(e.more, "SR +")
	e.starts:SetText("soon")
	click(e.save, "save")
	assert(e:IsShown() and has(L.RAID_STARTS_WRONG, e) and loot.RaidEdits[1].SR == nil, "a time nobody understands")
	tidy(e, "the raid's card with a word on the time")
	e.starts:SetText(os.date("!%d.%m %H:%M", clock + 3600))
	click(e.save, "save")
	assert(not e:IsShown() and #loot.RaidEdits == 1)
	local rec = loot.RaidEdits[1]
	assert(rec.Title == "MC: Ragnaros" and rec.SR == 2 and rec.Starts and rec.Starts ~= clock + 1800, "all of it kept")
	assert(Loot.Raid().title == "MC: Ragnaros" and ChainReactionLootSync.raids[1].title == "MC")
	click(p.edit, "again")
	click(e.undo, "as on the site")
	assert(#loot.RaidEdits == 0 and Loot.Raid().title == "MC")
	-- The signup taken here counts for the site too.
	click(f.segment.sides.mine, "my own")
	Main.Go(1)
	click(button(L.ANSWERS.maybe), "maybe")
	click(f.segment.sides.lead, "the raid")
	assert(has("Данпиэль", p) and has(string.format(L.FOOT_WAITING, 1)))
	loot.Signups = {}
	SlashCmdList.CRLOOT("signup")
	assert(Main.Mode() == "mine")
	SlashCmdList.CRLOOT("raids")
	assert(Main.Mode() == "lead" and lead[1].frame:IsShown())
end

-- The randoms: the name typed, taken from the target or picked among the raid's randoms, then the reserves ticked in the
-- loot list (within the SR, no hard reserves); a guild member is refused. The reserve counts in the rolls at once;
-- /cr guest does the same from the chat.
do
	click(lead[1].frame.guest, "the randoms")
	local d = addon.LeadUI.Guests()
	local function cell(id)
		for _, b in ipairs(d.picker.cells.all) do
			if b:IsShown() and b.id == id then return b end
		end
	end
	assert(d:IsShown() and has(L.GUESTS_NONE, d) and has(L.GUEST_FIRST, d))
	tidy(d, "the randoms' card")
	cell(17204).scripts.OnClick(cell(17204), "LeftButton")
	assert(#loot.Signups == 0, "an item before a name")
	type_(d.name, "тошка")
	click(cell(17204), "a member's name")
	assert(#loot.Signups == 0 and has(string.format(L.GUEST_CANNOT.guild, "Тошка"), d))
	type_(d.name, "рандом-Forever")
	assert(d.name:GetText() == "Рандом", "the name as the site keeps it")
	click(cell(17204), "a reserve")
	local g = Signups.Find(loot, 42, "Рандом")
	assert(g and g.Guest and g.Status == "yes" and #g.Reserves == 1 and g.Reserves[1] == 17204 and g.By == "Данпиэль")
	assert(#addon.LootCore.Reserves(Loot.Raid(), 17204) == 1, "the rolls count it at once")
	click(cell(18814), "past the SR")
	assert(has(L.GUEST_CANNOT.full, d) and #Signups.Find(loot, 42, "Рандом").Reserves == 1)
	-- From the target, with its class.
	G.target = "Пуг-Forever"
	click(d.target, "from the target")
	assert(d.name:GetText() == "Пуг")
	click(cell(18814), "the target's reserve")
	assert(Signups.Find(loot, 42, "Пуг").Class == "MAGE" and Signups.Find(loot, 42, "Пуг").Reserves[1] == 18814)
	G.target = nil
	tidy(d, "the randoms' card with two")
	-- The raid's randoms choose one; Remove takes back one the site does not have yet.
	click(button("Рандом  1/1", d), "a random of the raid")
	assert(d.name:GetText() == "Рандом")
	click(d.remove, "remove")
	assert(not Signups.Find(loot, 42, "Рандом") and Signups.Find(loot, 42, "Пуг"))
	d:Hide()
	assert(has("Пуг", lead[1].frame) and has(L.GUEST_NOTE, lead[1].frame), "among the sign-ups")
	-- The chat command, for the raid the loot is for.
	SlashCmdList.CRLOOT("guest рандом 17204")
	assert(Signups.Find(loot, 42, "Рандом").Reserves[1] == 17204)
	assert(printed[#printed]:find(string.format(L.GUEST_TAKEN, "Рандом", string.format(L.ITEM, 17204), 1, 1), 1, true))
	SlashCmdList.CRLOOT("guest Рандом 17204")
	assert(#Signups.Find(loot, 42, "Рандом").Reserves == 0 and printed[#printed]:find("17204", 1, true), "given back")
	SlashCmdList.CRLOOT("guest Коля 17204")
	assert(printed[#printed]:find(string.format(L.GUEST_CANNOT.guild, "Коля"), 1, true))
	SlashCmdList.CRLOOT("guest Рандом -")
	assert(printed[#printed]:find(string.format(L.GUEST_REMOVED, "Рандом"), 1, true) and not Signups.Find(loot, 42, "Рандом"))
	SlashCmdList.CRLOOT("guest Пуг")
	assert(d:IsShown() and d.name:GetText() == "Пуг", "/cr guest Name opens the card")
	d:Hide()
	loot.Signups = {}
end

-- The gathering's page: who is online, in the group and away, with an invite for one or for all. The invites: online and
-- not in the roster, never offline ones; a party that cannot take everyone becomes a raid first.
do
	Main.Show("lead", 2, 42)
	local p = lead[2].frame
	assert(has("Тошка", p.online) and has("Петя", p.online) and has("Вася", p.offline) and has("Данпиэль", p.group))
	tidy(f, "the gathering", over)
	local row
	for _, r in ipairs(p.online.rows.all) do if r:IsShown() and r.person.name == "Тошка" then row = r end end
	click(row.act, "invite one")
	assert(table.concat(G.invited, ",") == "Тошка" and row.act.label:GetText() == L.CALLED and not row.act:IsEnabled())
	G.invited = {}
	addon.Invite.InviteSignups()
	assert(table.concat(G.invited, ",") == "Тошка,Петя", table.concat(G.invited, ","))
	assert(printed[#printed - 1]:find("Вася", 1, true), "offline sign-ups are named")
	G.invited = {}
	G.group.inGroup, G.group.members = true, { "Данпиэль", "A", "B", "C" }
	s.InviteMaybe = true
	Main.Refresh()
	click(f.foot.gold, "invite everyone")
	assert(G.converted == 1 and #G.invited == 0, "converted before inviting")
	fire("GROUP_ROSTER_UPDATE")
	assert(table.concat(G.invited, ",") == "Тошка,Коля,Петя", table.concat(G.invited, ","))
	Main.Refresh()
	assert(has(L.NOT_SIGNED, p.group), "the strangers in the group are told")
	tidy(f, "the gathering with a group", over)
end

-- Keywords in whispers: the whole message, once per 10 seconds; guild chat only when switched on.
do
	G.invited = {}
	fire("CHAT_MSG_WHISPER", "инв", "Гость-Realm", "", "", "", "", 0, 0, "", 0, 1, "Player-2-X")
	assert(G.invited[1] == "Гость-Realm")
	fire("CHAT_MSG_WHISPER", "инв", "Гость-Realm", "", "", "", "", 0, 0, "", 0, 2, "Player-2-X")
	fire("CHAT_MSG_WHISPER", "inv please", "Другой-Realm", "", "", "", "", 0, 0, "", 0, 3, "Player-2-Y")
	fire("CHAT_MSG_GUILD", "+", "Коля-Forever", "", "", "", "", 0, 0, "", 0, 4, "Player-1-4")
	assert(#G.invited == 1)
	s.InviteGuild = true
	fire("CHAT_MSG_GUILD", "+", "Коля-Forever", "", "", "", "", 0, 0, "", 0, 5, "Player-1-4")
	assert(G.invited[2] == "Коля-Forever")
	s.InviteGuildOnly = true
	G.clock = G.clock + 30
	fire("CHAT_MSG_WHISPER", "inv", "Чужой-Realm", "", "", "", "", 0, 0, "", 0, 6, "Player-2-Z")
	assert(#G.invited == 2, "guild members only")
	s.InviteGuild, s.InviteGuildOnly = false, false

	-- Invites from guild members are accepted when alone.
	G.group.inGroup, G.group.raid, G.group.members = false, false, { "Данпиэль" }
	fire("PARTY_INVITE_REQUEST", "Чужой", false, false, false, true, false, "Player-2-Z")
	assert(G.accepted == 0)
	fire("PARTY_INVITE_REQUEST", "Тошка", false, false, false, true, false, "Player-1-2")
	G.Timers()
	assert(G.accepted == 1)
	s.AcceptGuild = false
	fire("PARTY_INVITE_REQUEST", "Тошка", false, false, false, true, false, "Player-1-2")
	assert(G.accepted == 1)
	s.AcceptGuild = true
end

-- The raid gathering: the call in guild chat, then invites for a keyword there ("+ хил" too, whatever the settings
-- say: guild chat invites are off) until its minutes are up; the ticker closes it on time.
do
	local Invite = addon.Invite
	local p = lead[2].frame
	Main.Refresh()
	s.GatherMinutes = 20
	local said, before = #sent, #G.invited
	click(p.call, "gather")
	assert(#sent == said + 1 and sent[#sent].channel == "GUILD", "the call")
	assert(sent[#sent].msg == string.format(L.GATHER_MSG, "MC", "inv / инв / +"), sent[#sent].msg)
	assert(Invite.Gathering() and Invite.GatherLeft() == 1200)
	assert(p.call.label:GetText() == string.format(L.GATHER_END, 20, 0), "the button counts down")
	tidy(f, "the gathering under way", over)
	fire("CHAT_MSG_GUILD", "+ хил", "Тошка-Forever")
	assert(#G.invited == before + 1 and G.invited[#G.invited] == "Тошка-Forever", "a keyword leading the line")
	fire("CHAT_MSG_GUILD", "+1", "Коля-Forever")
	fire("CHAT_MSG_GUILD", "инв", "Данпиэль-Forever")
	assert(#G.invited == before + 1, "not a keyword; not the player")
	assert(Invite.GatherInvited() == 1)
	G.clock = G.clock + 1200
	G.Timers()
	assert(not Invite.Gathering() and printed[#printed]:find(string.format(L.GATHER_CLOSED, 1), 1, true), "closed on time")
	assert(p.call.label:GetText() == L.GATHER_CALL, "the button opens it again")
	fire("CHAT_MSG_GUILD", "+", "Коля-Forever")
	assert(#G.invited == before + 1, "no guild chat invites after the gathering")
	SlashCmdList.CRLOOT("gather 5")
	assert(Invite.GatherLeft() == 300 and #sent == said + 2)
	SlashCmdList.CRLOOT("gather")
	assert(not Invite.Gathering(), "/cr gather closes the open one")
end

-- A raid is finished with two clicks, from the page of what was given out.
do
	Main.Show("lead", 4, 42)
	assert(has(L.GIVEN_NONE))
	tidy(f, "nothing given out", over)
	click(f.foot.gold, "finish")
	assert(#loot.RaidEdits == 0 and f.foot.gold.label:GetText() == L.FINISH_SURE, "asked first")
	click(f.foot.gold, "sure")
	assert(#loot.RaidEdits == 1 and loot.RaidEdits[1].Status == "done" and not f.foot.gold:IsShown())
	click(f.picker, "the raids")
	assert(has(L.RAID_OVER, f.list), "over, in the list")
	Main.CloseList()
	loot.RaidEdits = {}
	Main.Show("lead", 4, 43)
	assert(not f.foot.gold:IsShown(), "not days before the raid")
end

-- Only the guild master and officers run raids: a change that gets through anyway is refused with a line in the chat.
G.rank = 2
Loot.EditRaid(42, { Title = "Onyxia" })
assert(#loot.RaidEdits == 0 and printed[#printed]:find(L.RAID_OFFICERS_ONLY, 1, true))
-- An officer's other character goes by the site's data on this computer, without the officers' face.
Main.Show("mine", 1, 42)
assert(not has(L.RAIDS_NONE_TITLE) and f.tabs[1]:IsShown() and not f.segment:IsShown())
tidy(f, "an officer's other character", over)
-- A member's addon does not keep signups, even with a Sidekick of their own (it uploads none): the raids come from an
-- officer online (none in this test).
local officersFeatures = ChainReactionLootSync.features
local membersFeatures = { loot = true, roster = false, bank = false, calendar = false }
ChainReactionLootSync.features = membersFeatures
Main.Show("mine")
assert(has(L.RAIDS_NONE_TITLE) and f.foot.plain:IsShown() and f.none.ask:IsShown() and not f.tabs[1]:IsShown())
tidy(f, "no raids", over)
click(f.none.ask, "ask again")
G.rank, ChainReactionLootSync.features = 1, officersFeatures
-- Below level 60 the character cannot sign up.
G.level = 58
Main.Show("mine", 1, 42)
assert(has(L.SIGNUP_CANNOT.level) and not mine[1].frame.buttons.yes:IsEnabled())
tidy(f, "too low a level", over)
G.level = nil
Main.Hide()

-- The craft orders -------------------------------------------------------------------------------------------------------

-- The search of the catalog (as the player types, Enter, a shift-clicked item while the field is active, /cr craft), a
-- recipe picked and ordered from the crafter chosen (not the player), the order in "My orders" until taken back, an
-- order made to the player taken. An officer's addon with Sidekick keeps both at once. A member with no officer online
-- is told the orders go through one.
do
	local CraftCore = addon.CraftCore
	Main.Show("mine")
	assert(f.badge:IsShown() and f.badge.n:GetText() == "1", "an order waits for the player's answer")
	click(f.craft, "the craft orders")
	local c = addon.CraftUI.Frame()
	assert(c:IsShown() and has(L.CRAFT_SEARCH_HINT, c) and has("Тошка", c.lists) and has("Коля", c.lists),
		"the hint, the player's order, the one to them")
	tidy(c, "the craft window")
	local box = c.box
	local function typing(text)
		box:SetText(text)
		box.scripts.OnTextChanged(box, true)
	end
	-- As the player types: one letter waits for more; two search once the typing pauses; an emptied field drops it.
	typing("р")
	G.Timers()
	assert(not addon.Craft.View().search, "one letter is not a search")
	typing("ру")
	typing("рун")
	G.Timers()
	assert(addon.Craft.View().search.text == "рун" and has(string.format(L.CRAFT_FOUND, 1), c), "the last text once the typing paused")
	typing("")
	G.Timers()
	assert(not addon.Craft.View().search, "an emptied field drops the results")
	box:SetText("ПЛАЩ")
	box.scripts.OnEnterPressed(box)
	assert(has(string.format(L.CRAFT_FOUND, 1), c), "found by any case")
	local row = c.rows.all[1]
	-- Its tooltip: the item, then the recipe from LibForeverProfessions (CraftRecipes.lua): the skill it is learnt at,
	-- the reagents, how it is learnt.
	local recipe = addon.CraftRecipes.Find(row.result)
	assert(recipe and recipe.spell == 18409, "the library's recipe of the catalog's entry")
	row.scripts.OnEnter(row)
	local tip = table.concat(GameTooltip.lines, "\n")
	assert(tip:find(string.format(L.CRAFT_TT_SKILL, recipe.skill), 1, true) and tip:find(L.CRAFT_TT_REAGENTS, 1, true)
		and tip:find(string.format(L.CRAFT_TT_RECIPE, ""), 1, true), tip)
	assert(not tip:find("·", 1, true), "a sign the game's fonts lack on a Russian client")
	row.scripts.OnLeave(row)
	click(row, "the recipe found")
	assert(#addon.CraftRecipes.Reagents(row.result) > 0 and has(L.CRAFT_NEEDS, c.order))
	assert(has("Тошка", c.order.makers) and has(string.format(L.CRAFT_SKILL, 260), c.order.makers) and not has("Данпиэль", c.order.makers),
		"the crafters but the player")
	tidy(c, "a recipe picked")
	c.order.note:SetText("к пятнице")
	click(c.order.go, "order")
	local made = CraftCore.Find(loot, "o:Данпиэль:" .. G.clock)
	assert(made and made.Crafter == "тошка-а" and made.Note == "к пятнице" and made.By == "Данпиэль" and made.Recipe == 99903)
	assert(has(string.format(L.CRAFT_ORDERED, "Плащ из рунной ткани", "Тошка"), c.none))
	tidy(c, "ordered")
	local card
	for _, x in ipairs(c.lists.mineCards.all) do
		if x:IsShown() and x.line:GetText():find(L.CRAFT_STATUS.open, 1, true) then card = card or x end
	end
	click(card.a, "take it back")
	assert(not CraftCore.Find(loot, "o:Данпиэль:" .. G.clock))
	click(button(L.CRAFT_ACCEPT, c.lists), "take the order made to the player")
	assert(CraftCore.Find(loot, "m:8:Данпиэль").Status == "accepted")
	assert(not button(L.CRAFT_ACCEPT, c.lists) and button(L.CRAFT_DECLINE, c.lists) and button(L.CRAFT_DONE, c.lists), "taken")
	tidy(c, "an order taken")
	loot.Orders = {}
	-- A shift-click on an item while the field is active searches by it; the chat gets the link as before.
	local cloak = "|cff1eff00|Hitem:13860::::::::60:::::|h[Runecloth Cloak]|h|r"
	box:SetFocus()
	ChatEdit_InsertLink(cloak)
	assert(G.linked[#G.linked] == cloak and box:GetText() == "Runecloth Cloak")
	assert(addon.Craft.View().search.item == 13860 and has(string.format(L.CRAFT_FOUND, 1), c))
	SlashCmdList.CRLOOT("craft рунной")
	assert(c:IsShown() and box:GetText() == "рунной" and addon.Craft.View().search.text == "рунной")
	ChatEdit_InsertLink(cloak)
	assert(box:GetText() == "рунной", "not without the field")
	-- An officer's other character searches the site's data on this computer.
	G.rank = 2
	SlashCmdList.CRLOOT("craft плащ")
	assert(has(string.format(L.CRAFT_FOUND, 1), c) and not has(L.CRAFT_NO_OFFICER, c) and not has(L.CRAFT_UNKNOWN, c))
	-- A member searches through an officer with Sidekick; none is online here.
	ChainReactionLootSync.features = membersFeatures
	SlashCmdList.CRLOOT("craft плащ")
	assert(has(L.CRAFT_NO_OFFICER, c) and has(L.CRAFT_UNKNOWN, c))
	tidy(c, "a member's craft window")
	G.rank, ChainReactionLootSync.features = 1, officersFeatures
	c:Hide()
end

-- The settings -----------------------------------------------------------------------------------------------------------

do
	click(f.options, "the settings")
	local o = addon.OptionsUI.Frame()
	assert(o:IsShown())
	tidy(o, "the settings")
	-- Every switch goes over and back.
	for _, name in ipairs({ "autoSignup", "rollWindow", "accept", "autoInvite", "guildOnly", "whisper", "guildChat", "logRaid",
		"logDungeon", "logOther", "icon", "autoOpen", "hideGame" }) do
		local c = o[name]
		local was = c.on
		click(c, name)
		assert(c.on ~= was, name .. " goes over")
		click(c, name)
		assert(c.on == was, name .. " comes back")
	end
	for k, v in pairs(addon.Options.DEFAULTS) do assert(type(s[k]) == type(v), k) end
	assert(Loot.DB().Settings.AutoSignup == true, "the signup opens by itself")
	-- With no kind of instance left, automatic logging is off; one on, it is on.
	click(o.logRaid, "raids off")
	assert(not s.AutoLog and not s.LogRaid)
	click(o.logRaid, "raids on")
	assert(s.AutoLog and s.LogRaid)
	-- The keywords are tidied, an emptied field gives the usual ones; the roll length keeps to 5…60 s.
	type_(o.keywords, " ИНВ ; inv ;; ")
	assert(s.Keywords == "инв, inv" and o.keywords:GetText() == "инв, inv", s.Keywords)
	type_(o.keywords, "")
	assert(s.Keywords == addon.Options.DEFAULT_KEYWORDS)
	local was = Loot.Seconds()
	click(o.more, "longer")
	assert(Loot.Seconds() == was + 5 and o.seconds:GetText() == string.format(L.SECONDS, was + 5))
	for _ = 1, 20 do if o.less:IsEnabled() then click(o.less, "shorter") end end
	assert(Loot.Seconds() == 5)
	Loot.DB().Settings.Seconds = was
	-- A member's: keyword invites off until set, no loot part.
	s.AutoInvite, G.rank = nil, 2
	addon.OptionsUI.Refresh()
	assert(not has(L.OPT_LOOT_HEADER, o) and has(L.OPT_AUTOSIGNUP, o))
	assert(not o.autoInvite.on and not o.whisper:IsEnabled(), "keyword invites are an officer's by default")
	tidy(o, "a member's settings")
	G.rank = 1
	addon.OptionsUI.Refresh()
	assert(has(L.OPT_LOOT_HEADER, o) and o.whisper:IsEnabled())
	addon.OptionsUI.Toggle()
	assert(not o:IsShown())
end

-- The page in the settings window Danpiel's addons share (/daddons): every switch of every tab goes over and back,
-- the text boxes store what the settings window would, and the loot part is the officers' only.
do
	local shared = LibDanpielUI_1
	SlashCmdList.LIBFOREVERUI()
	assert(shared.active == "ChainReactionCompanion" and shared.frame:IsShown())
	local host = shared.frame.hosts.ChainReactionCompanion
	local n = 0
	for _, tab in ipairs(host.tabs.buttons) do
		tab.scripts.OnClick(tab)
		assert(host.pages[tab.key]:IsShown())
		for _, w in ipairs(W.Visible("CheckButton", host)) do
			local was = w:GetChecked()
			w.scripts.OnClick(w)
			assert(w:GetChecked() ~= was, "switch " .. n .. " of " .. tab.key)
			w.scripts.OnClick(w)
			assert(w:GetChecked() == was)
			n = n + 1
		end
	end
	assert(n == 14, "every switch: " .. n)
	local boxes = {}
	for _, w in ipairs(W.all) do
		local p = w
		while w.widget == "EditBox" and p and p ~= host do p = rawget(p, "parent") end
		if w.widget == "EditBox" and p then boxes[#boxes + 1] = w end
	end
	local kept, seconds = s.Keywords, Loot.Seconds()
	type_(boxes[1], "raid ,  +")
	assert(s.Keywords == "raid, +" and boxes[1]:GetText() == "raid, +")
	type_(boxes[1], kept)
	type_(boxes[2], "99")
	assert(Loot.Seconds() == seconds and boxes[2]:GetText() == tostring(seconds), "out of range: not taken")
	type_(boxes[2], "12")
	assert(Loot.Seconds() == 12)
	type_(boxes[2], tostring(seconds))
	assert(host.pages.raid.officers:IsShown())
	G.rank = 2
	shared:Menu("ChainReactionCompanion")
	assert(not host.pages.raid.officers:IsShown(), "the loot part is the officers'")
	G.rank = 1
	host.open.scripts.OnClick(host.open)
	assert(not shared.frame:IsShown() and addon.OptionsUI.Frame():IsShown(), "the button opens the addon's own settings")
	addon.OptionsUI.Toggle()
	G.Timers()
end

-- The commands -----------------------------------------------------------------------------------------------------------

assert(SLASH_CRLOOT1 == "/cr" and SLASH_CRLOOT2 == "/crl")
Main.Hide()
SlashCmdList.CRLOOT("")
assert(Main.IsShown(), "/cr opens the window")
SlashCmdList.CRLOOT("")
assert(not Main.IsShown(), "and closes it")
for _, cmd in ipairs({ "help", "guild", "invite", "config", "raid", "raids", "awards", "log", "auto", "auto", "gamedata" }) do
	SlashCmdList.CRLOOT(cmd)
end
SlashCmdList.CRCLOG("minimap")
SlashCmdList.CRCLOG("minimap")
addon.OptionsUI.Frame():Hide()
Main.Hide()

-- The combat log ---------------------------------------------------------------------------------------------------------

-- The loot panel's button switches it in the click; a stop there holds in the instance.
do
	enter("raid")
	assert(G.logging)
	SlashCmdList.CRLOOT("loot")
	local p = addon.LootPanel.Frame()
	click(p.log, "stop logging")
	assert(not G.logging and printed[#printed] == string.format(L.LOG_HELD, "Molten Core"))
	fire("PLAYER_REGEN_DISABLED")
	fire("ZONE_CHANGED_NEW_AREA")
	G.Timers()
	assert(not G.logging, "a stop by the button holds in the instance")
	click(p.log, "start logging")
	assert(G.logging and printed[#printed] == L.LOG_STARTED)
	SlashCmdList.CRLOOT("loot")
	assert(not p:IsShown())
	-- Leaving the raid stops the addon's logging.
	enter(nil)
	assert(not G.logging)
end

-- A raid where the game ignores the addon's switch-on: ten seconds on, the prompt offers the button, whose click
-- starts logging and takes the prompt away. Its close button hides it for the rest of the visit.
do
	G.refuse = true
	enter("raid")
	assert(not G.logging and addon.LogPrompt.Frame() == nil, "no prompt before ten seconds")
	G.clock = G.clock + 10
	addon.Logging.Refresh()
	local prompt = addon.LogPrompt.Frame()
	assert(prompt and prompt:IsShown() and prompt.text:GetText() == string.format(L.LOG_PROMPT, "Molten Core"))
	tidy(prompt, "the log's prompt")
	G.refuse = false
	click(prompt.start, "start")
	assert(G.logging and not prompt:IsShown() and printed[#printed] == L.LOG_STARTED)
	G.where = { false, "none" }
	fire("PLAYER_ENTERING_WORLD", false, false)
	assert(not G.logging, "the prompt's start ends with the instance")
	G.refuse = true
	G.where = { true, "raid" }
	fire("PLAYER_ENTERING_WORLD", false, false)
	G.clock = G.clock + 10
	addon.Logging.Refresh()
	assert(prompt:IsShown())
	click(prompt.close, "not now")
	minutes(1)
	addon.Logging.Refresh()
	assert(not prompt:IsShown() and not G.logging, "closed for the rest of the visit")
	G.refuse = false
	G.Timers()
	assert(G.logging, "the tries go on behind a closed prompt")
end

-- The loot ----------------------------------------------------------------------------------------------------------------

local choker = "|cffa335ee|Hitem:18814::::::::60:::::|h[Choker of the Fire Lord]|h|r"
local eye = "|cffa335ee|Hitem:17204::::::::60:::::|h[Eye of Sulfuras]|h|r"
local slots = { choker }
function GetNumLootItems() return #slots end
function GetLootSlotLink(i) return slots[i] or nil end
function GetLootSlotInfo(i) return "icon", slots[i] and slots[i]:match("%[(.-)%]") or "Coins", 1, nil, slots[i] and 4 or 0 end
local function plainFrame(children)
	local fr = { alpha = 1, mouse = true, children = children or {} }
	function fr:SetAlpha(a) self.alpha = a end
	function fr:GetAlpha() return self.alpha end
	function fr:EnableMouse(on) self.mouse = on end
	function fr:IsMouseEnabled() return self.mouse end
	function fr:GetChildren() return unpack(self.children) end
	return fr
end
local slotButton = plainFrame()
LootFrame = plainFrame({ slotButton })
G.group.inGroup, G.group.raid, G.group.members = true, true, { "Данпиэль", "Тошка", "Коля", "Гость" }
local Panel = addon.LootPanel
local function card(i) return Panel.Frame().cards.all[i] end
local function lastAward() return loot.Awards[#loot.Awards] end
loot.Awards = {}
-- candidates says whom the game lets the open loot go to: the group, or nobody (off).
local function candidates(off)
	function GetMasterLootCandidate(_, i) return not off and ({ "Тошка", "Данпиэль", "Коля", "Гость" })[i] or nil end
end

-- The panel opens with a boss's loot in the guild's raid; the master looter's own loot window is see-through and lets
-- the mouse pass meanwhile, and the line under the cards brings it back.
do
	Main.Show("lead", 1)
	fire("LOOT_OPENED")
	local p = Panel.Frame()
	assert(p:IsShown() and not Main.IsShown() and card(1):IsShown() and not (card(2) and card(2):IsShown()), "in the window's place")
	assert(card(1).name:GetText() == "Choker of the Fire Lord" and card(1).line:GetText():find("Тошка", 1, true))
	assert(has("Ragnaros", p) and p.tabs[3].value:GetText() == string.format(L.LOOT_LEFT, 1))
	assert(LootFrame.alpha == 0 and not LootFrame.mouse and not slotButton.mouse and Panel.GameLootVeiled())
	tidy(p, "the loot")
	assert(p.game.label:GetText() == L.GAME_LOOT_SHOW, "nothing beyond the cards")
	click(p.game, "the game's window")
	assert(LootFrame.alpha == 1 and LootFrame.mouse and slotButton.mouse and not Panel.GameLootVeiled())
	click(p.game, "away with it")
	assert(LootFrame.alpha == 0 and not slotButton.mouse)
	MasterLooterFrame_Show()
	assert(LootFrame.alpha == 1 and slotButton.mouse, "the game's own list of the group is in its window")
	click(p.game, "away with it again")
	assert(LootFrame.alpha == 0 and not slotButton.mouse)
	slots = { choker, false, false } -- money and a grey item besides
	fire("LOOT_SLOT_CLEARED")
	assert(p.game.label:GetText() == string.format(L.GAME_LOOT_REST, 2), "money and an item more")
	slots = { choker, eye }
	fire("LOOT_SLOT_CLEARED")
	assert(card(2):IsShown() and card(2).line:GetText() == L.LOOT_FREE)
	-- The item's tooltip comes under the mouse on it.
	local tipped
	function GameTooltip:SetHyperlink(link) tipped = link end
	card(1).over.scripts.OnEnter(card(1).over)
	assert(tipped == choker and GameTooltip:IsShown())
	card(1).over.scripts.OnLeave(card(1).over)
	assert(not GameTooltip:IsShown())
	GameTooltip.SetHyperlink = nil
end

-- A roll: the card shows who rolled as they do and how long is left, then who won and the button that gives the item.
-- Another item waits meanwhile, and is free again once this one is given.
do
	local p = Panel.Frame()
	click(card(2).main, "roll for the Eye")
	assert(Loot.session and card(2).main.label:GetText() == L.ROLL_STOP and card(2).time:IsShown() and has(L.POPUP_NO_ROLLS, card(2)))
	assert(not card(1).main:IsEnabled(), "one roll at a time")
	fire("CHAT_MSG_SYSTEM", string.format(RANDOM_ROLL_RESULT, "Тошка", 87, 1, 100))
	fire("CHAT_MSG_SYSTEM", string.format(RANDOM_ROLL_RESULT, "Коля", 99, 1, 99))
	assert(has("87", card(2)) and has(L.AWARD_KINDS.os, card(2)))
	tidy(p, "the rolls")
	click(card(2).main, "enough")
	assert(Loot.result and card(2).main.label:GetText() == string.format(L.GIVE_WINNER, "Тошка"), "main spec before off spec")
	tidy(p, "the winner")
	fire("LOOT_CLOSED")
	assert(p:IsShown() and LootFrame.alpha == 1 and slotButton.mouse, "a result waits; the game's window is itself again")
	fire("LOOT_OPENED")
	candidates()
	click(card(2).main, "give it")
	assert(#loot.Awards == 0 and Loot.result and card(2).main:IsShown(), "the game may refuse: it can be given again")
	slots = { choker }
	fire("LOOT_SLOT_CLEARED", 2)
	assert(lastAward().Name == "Тошка" and lastAward().Kind == "ms" and lastAward().Item == 17204 and lastAward().Roll == 87)
	assert(not Loot.session and not Loot.result and card(1).main:IsEnabled(), "the next one is free")
	assert(not card(2):IsShown() and has(string.format(L.LOOT_GIVEN, 1), p), "given: its card goes, the list below has it")
	tidy(p, "one given")
end

-- "Give...": what for and to whom, without a roll; one who reserved the item gets it as the reserve.
do
	local p = Panel.Frame()
	local n = #loot.Awards
	click(card(1).side, "give")
	assert(has(L.GIVE_WHY, card(1)) and has(L.RESERVE_TAG, card(1)))
	tidy(p, "to whom")
	local function person(name)
		for _, b in ipairs(card(1).people.all) do if b:IsShown() and b.name == name then return b end end
	end
	assert(card(1).people.all[1].name == "Тошка", "the reserver first")
	click(card(1).kinds[2], "off spec")
	click(person("Данпиэль"), "to me")
	assert(#loot.Awards == n)
	fire("LOOT_SLOT_CLEARED", 1)
	assert(#loot.Awards == n + 1 and lastAward().Name == "Данпиэль" and lastAward().Kind == "os" and lastAward().Item == 18814
		and lastAward().Quality == 4, "given without a roll")
	table.remove(loot.Awards)
	click(card(1).side, "give")
	click(person("Тошка"), "to the reserver")
	fire("LOOT_SLOT_CLEARED", 1)
	assert(lastAward().Kind == "sr")
	table.remove(loot.Awards)
	click(card(1).side, "give")
	click(card(1).side, "cancel")
	assert(not has(L.GIVE_WHY, p) and #loot.Awards == n)
	-- Rolls called off (a main spec roll made by mistake): the item's reason is asked, not taken for main spec, so it
	-- adds no +1 by itself; the reserver still gets it as the reserve. Once it is given, main spec is the first guess again.
	for _, ended in ipairs({ false, true }) do
		Loot.Start({ id = 17204, link = eye, name = "Eye of Sulfuras" })
		local c
		for _, x in ipairs(p.cards.all) do if x:IsShown() and x.item.id == 17204 then c = x end end
		fire("CHAT_MSG_SYSTEM", string.format(RANDOM_ROLL_RESULT, "Данпиэль", 87, 1, 100))
		if ended then click(c.main, "enough") end
		slots = { choker, eye }
		Loot.ScanLoot()
		Panel.Refresh()
		c = card(2)
		assert(c.item.id == 17204 and (Loot.result ~= nil) == ended)
		click(c.side, "cancel")
		click(c.side, "give")
		assert(has(L.GIVE_WHY_OFF, c) and not has(L.GIVE_WHY, c))
		tidy(p, "called off")
		local me
		for _, b in ipairs(c.people.all) do if b:IsShown() and b.name == "Данпиэль" then me = b end end
		assert(not me:IsEnabled())
		me.scripts.OnClick(me)
		assert(#loot.Awards == n, "not before it is said what for")
		click(c.kinds[2], "off spec")
		assert(has(L.GIVE_WHY, c) and me:IsEnabled())
		click(me, "to me")
		fire("LOOT_SLOT_CLEARED", 2)
		assert(#loot.Awards == n + 1 and lastAward().Kind == "os" and lastAward().Item == 17204 and not Loot.Plus()["данпиэль"])
		table.remove(loot.Awards)
		click(c.side, "give")
		assert(has(L.GIVE_WHY, c), "given: as before")
		click(c.side, "cancel")
		slots = { choker }
		Loot.ScanLoot()
		Panel.Refresh()
	end
end

-- "Take it": there when the item can go to the player, at a second click, and a click on one item does not count for
-- the next one in its card.
do
	local p = Panel.Frame()
	local n = #loot.Awards
	G.given = {}
	candidates(true)
	Panel.Refresh()
	assert(not card(1).take:IsShown(), "it cannot go to the player")
	function GetMasterLootCandidate(_, i) return ({ "Тошка", "Данпиэль" })[i] end
	slots = { choker, eye }
	Loot.ScanLoot()
	Panel.Refresh()
	assert(card(1).main:IsShown() and card(1).side:IsShown() and card(1).take:IsShown())
	tidy(p, "to take")
	click(card(1).take, "take it")
	assert(#G.given == 0 and card(1).take.label:GetText() == L.UNDO_SURE, "asked first")
	tidy(p, "sure to take")
	Panel.Refresh()
	assert(card(1).take.label:GetText() == L.UNDO_SURE, "a refresh does not take the question back")
	slots = { eye }
	fire("LOOT_SLOT_CLEARED", 1)
	assert(card(1).item.id == 17204 and card(1).take.label:GetText() == L.TAKE, "another item's card now")
	click(card(1).take, "take the Eye")
	click(card(1).take, "sure")
	assert(#G.given == 1 and G.given[1].slot == 1 and G.given[1].cand == 2 and #loot.Awards == n)
	slots = { choker }
	fire("LOOT_SLOT_CLEARED", 1)
	assert(p.ask:IsShown() and has("Данпиэль", p.ask) and Loot.asks[1].item.id == 17204, "then what for")
	click(p.ask.kinds.os, "off spec")
	assert(#loot.Awards == n + 1 and lastAward().Name == "Данпиэль" and lastAward().Kind == "os" and lastAward().Item == 17204)
	table.remove(loot.Awards)
	function GetMasterLootCandidate() end
	Panel.Refresh()
	assert(not card(1).take:IsShown())
end

-- Given from the game's own window, an item waits for what it went for. Two wait in turn; a disenchant is logged as one;
-- "do not log" leaves the item out and says so. A panel closed meanwhile comes up for a new question.
do
	local p = Panel.Frame()
	local n = #loot.Awards
	p:Hide()
	candidates()
	GiveMasterLoot(1, 2)
	fire("LOOT_SLOT_CLEARED", 1)
	assert(p:IsShown() and p.ask:IsShown() and has(L.ASK_TITLE, p.ask) and has("Данпиэль", p.ask) and #loot.Awards == n)
	GiveMasterLoot(1, 3)
	fire("LOOT_SLOT_CLEARED", 1)
	candidates(true)
	Panel.Refresh()
	assert(p.ask.title:GetText():find(W.Shown(string.format(L.ASK_MORE, 1)), 1, true))
	tidy(p, "a question")
	click(p.ask.kinds.de, "disenchant")
	assert(#loot.Awards == n + 1 and lastAward().Kind == "de" and lastAward().Name == "Данпиэль" and p.ask:IsShown())
	click(p.ask.drop, "do not log")
	assert(not p.ask:IsShown() and #loot.Awards == n + 1)
	assert(printed[#printed] == L.LOOT_PREFIX .. string.format(L.ASK_DROPPED, choker, "Коля", "Коля"))
	assert(has(L.AWARD_KINDS.de, p.given), "the list has the disenchant")
	-- Taken back with two clicks.
	local row = button(L.UNDO, p.given)
	click(row, "undo")
	assert(#Loot.Awards() == n + 1, "asked first")
	click(row, "sure")
	assert(#Loot.Awards() == n and printed[#printed]:find(L.AWARD_UNDONE, 1, true))
end

-- A random: the group numbered in the chat, the master looter's own /roll 1-N picks; the cards wait meanwhile, and the
-- result is awarded as off spec. One that waits can be cancelled; its roll coming after that picks nobody.
do
	local p = Panel.Frame()
	local rolled
	function RandomRoll(low, high) rolled = { low, high } end
	click(card(1).side, "give")
	click(card(1).main, "a random")
	local rr = Loot.random
	assert(rr and rolled and rolled[1] == 1 and rolled[2] == #rr.names and #rr.names >= 1, "the server's roll over the group")
	assert(has(string.format(L.RANDOM_WAIT, #rr.names), card(1)) and card(1).side:IsShown() and not card(1).main:IsShown())
	tidy(p, "a random")
	local n = #rr.names
	fire("CHAT_MSG_SYSTEM", string.format(RANDOM_ROLL_RESULT, "Кто-то", 1, 1, n))
	assert(Loot.random == rr, "someone else's roll does not pick")
	fire("CHAT_MSG_SYSTEM", string.format(RANDOM_ROLL_RESULT, "Данпиэль", n, 1, n))
	local r = Loot.result
	assert(not Loot.random and r and r.random and r.kind == "os" and r.winners[1] == rr.names[n] and r.roll == n)
	assert(has(string.format(L.RANDOM_PICKED, n, rr.names[n]), card(1)))
	-- It cannot go from the loot to the winner: it waits under the cards until it is handed over, "Given" logs it.
	local logged = #loot.Awards
	click(card(1).main, "give it")
	local row = p.wait.rows.all[1]
	assert(p.wait:IsShown() and row:IsShown() and has(string.format(L.WAIT_TITLE, 1), p.wait) and has(rr.names[n], p.wait)
		and #loot.Awards == logged and not Loot.result)
	tidy(p, "to hand over")
	fire("LOOT_CLOSED")
	assert(p:IsShown(), "it still waits")
	fire("LOOT_OPENED")
	click(row.done, "given")
	assert(lastAward().Name == rr.names[n] and lastAward().Kind == "os" and lastAward().Roll == n, "the random's award")
	assert(not p.wait:IsShown() and #loot.Awards == logged + 1)
	-- Two wait, one is not given after all.
	Loot.Award({ id = 17204, link = eye, name = "Eye of Sulfuras" }, "Коля", "ms", 5)
	Loot.Award({ id = 17204, link = eye, name = "Eye of Sulfuras" }, "Гость", "de", 0)
	assert(#Loot.Waiting() == 2 and p.wait.rows.all[2]:IsShown() and has(L.AWARD_KINDS.de, p.wait))
	tidy(p, "two to hand over")
	click(p.wait.rows.all[1].drop, "not given")
	assert(#Loot.Waiting() == 1 and Loot.Waiting()[1].Name == "Гость" and not p.wait.rows.all[2]:IsShown())
	click(p.wait.rows.all[1].drop, "nor that one")
	assert(not p.wait:IsShown() and #loot.Awards == logged + 1)
	click(card(1).side, "give")
	click(card(1).main, "again")
	click(card(1).side, "cancel")
	assert(not Loot.random and not Loot.result)
	local before = #loot.Awards
	fire("CHAT_MSG_SYSTEM", string.format(RANDOM_ROLL_RESULT, "Данпиэль", 1, 1, n))
	assert(not Loot.result and #loot.Awards == before)
	RandomRoll = nil
	fire("LOOT_CLOSED")
	assert(not p:IsShown(), "nothing waits: the panel goes with the loot")
end

-- /cr loot opens the panel by hand, with nothing in it; its tabs lead back to the window, where the loot tab leads here.
do
	slots = {}
	Loot.ScanLoot()
	SlashCmdList.CRLOOT("loot")
	local p = Panel.Frame()
	assert(p:IsShown() and p.empty:IsShown())
	tidy(p, "no loot")
	click(p.raid, "the raid the loot is for")
	assert(has(L.RAID_AUTO, p.menu))
	tidy(p.menu, "the raids for the loot")
	click(button(Style.Glyphs(Main.Name(ChainReactionLootSync.raids[2])), p.menu), "another raid")
	assert(loot.ActiveRaid == 43)
	Panel.PickRaid(0)
	assert(loot.ActiveRaid == nil)
	click(p.tabs[4], "what was given out")
	assert(not p:IsShown() and Main.IsShown() and lead[4].frame:IsShown() and has("Eye of Sulfuras", lead[4].frame) or
		has(string.format(L.ITEM, 17204), lead[4].frame))
	tidy(f, "what was given out", over)
	click(f.tabs[3], "the loot")
	assert(p:IsShown() and not Main.IsShown())
	SlashCmdList.CRLOOT("loot")
	assert(not p:IsShown())
end

-- The panel is the guild master's and the officers' (rank 0 or 1). A member who is master looter gets one line in the
-- chat instead of it.
do
	slots = { choker }
	local p = Panel.Frame()
	G.rank = 2
	local lines = #printed
	fire("LOOT_OPENED")
	assert(not p:IsShown() and #printed == lines + 1 and printed[#printed]:find(L.OFFICERS_ONLY, 1, true))
	fire("LOOT_OPENED")
	assert(#printed == lines + 1, "once a session")
	SlashCmdList.CRLOOT("loot")
	assert(not p:IsShown() and #printed == lines + 2, "/cr loot answers in the chat")
	G.rank = 0
	fire("LOOT_OPENED")
	assert(p:IsShown(), "the guild master has it")
	G.rank = 1
	fire("LOOT_CLOSED")
	slots = {}
end

-- The rolls as the raid sees them --------------------------------------------------------------------------------------------

-- Another officer gives the loot out: their addon's messages open the window, with the player's buttons in it.
do
	G.echo, G.roster[2][4] = "Тошка-Forever", 1
	fire("GUILD_ROSTER_UPDATE")
	local R = addon.RollUI
	SlashCmdList.CRLOOT("rolls")
	assert(R.Shown())
	tidy(R.Frame(), "no rolls")
	SlashCmdList.CRLOOT("rolls")
	assert(not R.Shown())
	slots = { eye, choker }
	fire("LOOT_OPENED")
	-- The messages go out at the pace the game allows.
	local function pass()
		for _ = 1, 8 do
			G.clock = G.clock + 1
			G.Timers()
		end
	end
	pass()
	click(card(1).main, "roll for the Eye")
	pass()
	assert(R.Shown() and has(string.format(L.ITEM, 17204), R.Frame()), "the raid's window")
	tidy(R.Frame(), "the raid's rolls")
	fire("CHAT_MSG_SYSTEM", string.format(RANDOM_ROLL_RESULT, "Тошка", 42, 1, 100))
	R.Refresh()
	tidy(R.Frame(), "a roll came")
	local rolled
	function RandomRoll(low, high) rolled = high end
	click(R.Frame().card.buttons.ms, "main spec")
	assert(rolled == 100)
	RandomRoll = nil
	tidy(R.Frame(), "the player rolled")
	Loot.Stop()
	pass()
	R.Refresh()
	tidy(R.Frame(), "how it ended")
	Loot.Cancel()
	R.Frame():Hide()
	fire("LOOT_CLOSED")
	slots, G.echo, G.roster[2][4] = {}, nil, nil
end

-- Around it --------------------------------------------------------------------------------------------------------------

-- A boss killed in the guild raid: the officer's addon records it once and asks for the saved instances, whose
-- answer gives the lockout (KillGame.lua).
do
	local raidInfo = 0
	function RequestRaidInfo() raidInfo = raidInfo + 1 end
	function GetNumSavedInstances() return 1 end
	function GetSavedInstanceInfo()
		return "Molten Core", 1, 3 * 86400, 9, true, false, 0, true, 40, "Normal", 10, 1, false, 409
	end
	function GetSavedInstanceEncounterInfo(_, j) return ({ "Lucifron" })[j], 0, j == 1 end
	fire("ENCOUNTER_END", 663, "Lucifron", 9, 40, 1)
	fire("ENCOUNTER_END", 663, "Lucifron", 9, 40, 1)
	local kills = loot.Kills
	assert(#kills == 1 and kills[1].Uid == "k:42:663" and kills[1].By == "Данпиэль" and raidInfo == 2)
	fire("UPDATE_INSTANCE_INFO")
	assert(kills[1].Index == 1 and kills[1].Count == 10 and kills[1].Resets == G.clock + 3 * 86400)
	RequestRaidInfo, GetNumSavedInstances, GetSavedInstanceInfo, GetSavedInstanceEncounterInfo = nil, nil, nil, nil
end

-- The old folder beside the new one: switched off, with a line in the chat; alone, nothing happens.
do
	local disabled = {}
	C_AddOns = {
		GetAddOnInfo = function(name)
			if name == "ChronicleCompanionForever" then return name, "Chain Reaction Companion", "", true, nil end
			return name, nil, nil, false, "MISSING"
		end,
		DisableAddOn = function(name) disabled[#disabled + 1] = name end,
	}
	assert(addon.OldFolder() and disabled[1] == "ChronicleCompanionForever" and printed[#printed] == L.OLD_FOLDER)
	C_AddOns.GetAddOnInfo = function(name) return name, nil, nil, false, "MISSING" end
	assert(not addon.OldFolder() and #disabled == 1)
	C_AddOns = nil
end

-- The game data recorded along, without an error: the boss killed above (its event came twice), in this client's
-- bucket.
assert(addon.GameData.errors == 0, addon.GameData.lastError)
local gamedata = addon.GameDataCore.FindBucket(ChainReactionCompanionGameData,
	{ build = "1.60.1.71542", locale = LOCALE, realm = addon.GameDataCore.REALM })
assert(gamedata and gamedata.encounters.encounters[663].kills == 1, "the game data's bucket: the event twice is one kill")

-- Nothing in the chat with a sign its font lacks on a Russian client (Style.Glyphs).
for _, sign in ipairs({ "→", "·", "…" }) do
	for _, m in ipairs(sent) do assert(not m.msg:find(sign, 1, true), m.msg) end
	for _, m in ipairs(printed) do assert(not m:find(sign, 1, true), m) end
end

-- The fonts read after all: the texts there are take them, without a reload.
if UNREAD then
	Main.Show("mine", 1, 42)
	local function inter()
		local n = 0
		for _, fs in ipairs(W.Visible("FontString", Main.Frame())) do
			if W.File(fs):find("Inter-", 1, true) then n = n + 1 end
		end
		return n
	end
	assert(inter() == 0)
	W.unread, G.clock = {}, G.clock + 2
	Main.Show("mine", 1, 42)
	assert(inter() > 10, "Inter once the game has read it")
end

print("smoke tests passed (" .. LOCALE .. (UNREAD and ", the fonts not read" or "") .. "), " .. shots .. " views looked at")
if LOCALE == "enUS" and not UNREAD then
	assert(loadfile(arg[0]))("ruRU")
	assert(loadfile(arg[0]))("enUS", true)
end
