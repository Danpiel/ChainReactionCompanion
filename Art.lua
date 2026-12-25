-- The pictures of the raids, their bosses and the specs (Media/Art, packed by tools/make_art.py). A raid, a boss or a
-- spec without a picture gets none: the windows are drawn to look right on their plain ground too.
local _, addon = ...
local Art = {}
addon.Art = Art

local DIR = addon.Style.MEDIA .. "Art\\"

-- The raids by instance map, with how many players each takes, and the names the site gives them: a member's addon is
-- told the name only.
local RAIDS = {
	[3052] = { key = "barrow", size = 10, "Обитель", "Barrow Deeps", "The Barrow Deeps" },
	[2981] = { key = "hyjal", size = 20, "Вершина Хиджала", "Hyjal Summit" },
	[249] = { key = "onyxia", size = 40, "Логово Ониксии", "Onyxia's Lair" },
	[409] = { key = "mc", size = 40, "Огненные Недра", "Molten Core" },
	[469] = { key = "bwl", size = 40, "Логово Крыла Тьмы", "Blackwing Lair" },
	[509] = { key = "aq20", size = 20, "Руины Ан'Киража", "Ruins of Ahn'Qiraj" },
	[531] = { key = "aq40", size = 40, "Храм Ан'Киража", "Temple of Ahn'Qiraj" },
	[309] = { key = "zg", size = 20, "Зул'Гуруб", "Zul'Gurub" },
	[533] = { key = "naxx", size = 40, "Наксрамас", "Naxxramas" },
}
local byName = {}
for map, r in pairs(RAIDS) do
	r.map = map
	for _, name in ipairs(r) do byName[name] = r end
end

local function known(raid)
	return raid and (RAIDS[raid.instance or 0] or byName[raid.zoneName or ""]) or nil
end

-- Map is the instance's map id of a raid ({ instance =, zoneName = }), found by its name where the raid does not tell it.
function Art.Map(raid)
	local r = known(raid)
	return r and r.map or raid and (raid.instance or 0) > 0 and raid.instance or nil
end

-- Raid is the picture behind the window for a raid of the site's (512x512, the window's shape), Thumb the small one for
-- a list (128x64), Size how many players it takes. All are nil for a raid not known here.
function Art.Raid(raid)
	local r = known(raid)
	return r and DIR .. "raid-" .. r.key
end

function Art.Thumb(raid)
	local r = known(raid)
	return r and DIR .. "thumb-" .. r.key
end

function Art.Size(raid)
	local r = known(raid)
	return r and r.size
end

-- The faces lie in Media/Art/bosses in cells of 64, eight in a row, in this order (BOSSES in tools/make_art.py). The
-- loot of a raid names its bosses, in English or in Russian, so they are found by name.
local COLUMNS, ROWS = 8, 4
local BOSSES = {
	{ "Onyxia", "Ониксия" },
	{ "Bandalar", "Бандалар", "Bandalar, Summit Guardian", "Бандалар Страж Пика" },
	{ "Old Gloomlurker", "Старый мглистый скрытень" },
	{ "Time-Lost Battalion", "Затерянный во времени батальон" },
	{ "Sylvestris Dusksong", "Сильвестра Сумрачная Песня", "Sylvestris and Stormwraith", "Сильвестра и Гиблошторм" },
	{ "Anara Chillwind", "Анара Холодный Ветер", "Priestess of the Eclipse", "Жрица Затмения" },
	{ "Elder Minderel", "Старейшина Миндерел", "The Restoration of Ala'ro", "Восстановление Ала'ро" },
	{ "Tracker Stillwind", "Следопыт Штиль" },
	{ "Ancient of Decay", "Древо Гниения" },
	{ "Gharalis the Abyssal", "Гаралис Пучинный" },
	{ "Kathris the Haunted", "Катрис Одержимая" },
	{ "Council of Thorns", "Совет Шипов" },
	{ "Nythus the Dreambound", "Нифий Грань Сна" },
	{ "The Wild King", "Дикий Король" },
	{ "Well of Sorrow", "Купель скорби" },
	{ "Amethrax", "Аметракс" },
	{ "Ravus and Darlissa", "Равий и Дарлисса", "Torment of the Sayaad", "Мучения сайаадов" },
	{ "Elder Tangleclaw", "Старейшина Чащекоготь" },
	{ "Del'lynar Songwood", "Дел'линар Поющее Древо", "Дел'линар Лесная Песнь" },
	{ "Umbrinoth", "Мраконот" },
	{ "Khalith the Dreadspinner", "Кхалит Ткачиха Ужаса" },
	{ "Sonya Darkhallow", "Соня Священная Тьма" },
	{ "Chillhowl", "Хладовой" },
}

-- plain makes two spellings of a name one: the typographic apostrophe is the plain one. The case stays, as Lua 5.1
-- lowers no Cyrillic.
local function plain(name)
	return (tostring(name):gsub("\226\128\153", "'"):gsub("^%s+", ""):gsub("%s+$", ""))
end

local cells = {}
for i, names in ipairs(BOSSES) do
	for _, name in ipairs(names) do cells[name] = i - 1 end
end

-- Boss is a boss's face: the file and its texture coordinates, or nil when there is none.
function Art.Boss(name)
	local cell = name and cells[plain(name)]
	if not cell then return nil end
	local x, y = cell % COLUMNS, math.floor(cell / COLUMNS)
	return DIR .. "bosses", x / COLUMNS, (x + 1) / COLUMNS, y / ROWS, (y + 1) / ROWS
end

-- Same says two names are of one boss: the game, its lockouts and the site each have their own for some.
function Art.Same(a, b)
	if type(a) ~= "string" or type(b) ~= "string" then return false end
	a, b = plain(a), plain(b)
	return a == b or cells[a] ~= nil and cells[a] == cells[b]
end

-- The specs with a picture, by the site's keys (SignupCore.SPECS).
local SPECS = {
	warrior_dps = true, warrior_protection = true, paladin_holy = true, paladin_protection = true,
	paladin_retribution = true, priest_healer = true, priest_dps = true, shaman_elemental = true,
	shaman_enhancement = true, shaman_restoration = true, druid_balance = true, druid_feralcat = true,
	druid_feralbear = true, druid_restoration = true, hunter_dps = true, rogue_dps = true, mage_dps = true,
	warlock_dps = true,
}

-- Spec is the picture of a spec (256x256), or nil.
function Art.Spec(spec)
	return SPECS[spec or ""] and DIR .. "spec-" .. spec or nil
end
