-- Locale.lua: English unless the client is Russian, and the two tables alike: the same keys, and in each text the same
-- format specifiers in the same order, so string.format gets what it expects in both languages.
local function load(locale)
	if locale == false then
		GetLocale = nil
	else
		GetLocale = function() return locale end
	end
	local addon = {}
	assert(loadfile('Locale.lua'))('test', addon)
	return addon
end

local en = load('enUS')
assert(en.Locale == 'enUS' and en.L.TAB_LOOT == 'Loot' and en.L.RAID_STATUS.open == 'SR open')
local ru = load('ruRU')
assert(ru.Locale == 'ruRU' and ru.L.TAB_LOOT == 'Лут' and ru.L.RAID_STATUS.open == 'SR открыт')
-- Any other client, or none to ask, gets English.
for _, other in ipairs({ 'deDE', 'enGB', 'ukUA', '', false }) do
	local a = load(other)
	assert(a.Locale == 'enUS' and a.L.TAB_LOOT == en.L.TAB_LOOT, tostring(other))
end
GetLocale = function() error('no locale') end
local broken = {}
assert(loadfile('Locale.lua'))('test', broken)
assert(broken.Locale == 'enUS')

local function specs(s)
	local out = {}
	for spec in s:gsub('%%%%', ''):gmatch('%%[-+ #0]*%d*%.?%d*[a-zA-Z]') do out[#out + 1] = spec end
	return table.concat(out, ' ')
end
local function check(a, b, path)
	assert(type(a) == type(b), path .. ': types differ')
	if type(a) == 'string' then
		assert(a ~= '', path .. ': empty')
		-- DATE is for date(), not string.format.
		assert(path == 'L.DATE' or specs(a) == specs(b), path .. ': "' .. specs(a) .. '" against "' .. specs(b) .. '"')
		assert(not a:find('\r') and not b:find('\r'), path .. ': CR')
		return
	end
	assert(type(a) == 'table', path .. ': neither text nor table')
	for k, v in pairs(a) do
		assert(b[k] ~= nil, path .. '.' .. tostring(k) .. ': missing in ruRU')
		check(v, b[k], path .. '.' .. tostring(k))
	end
	for k in pairs(b) do assert(a[k] ~= nil, path .. '.' .. tostring(k) .. ': missing in enUS') end
	assert(#a == #b, path .. ': lengths differ')
end
check(en.Locales.enUS, en.Locales.ruRU, 'L')
-- The Russian client's L is the Russian table whole, the English one the English table.
check(ru.L, ru.Locales.ruRU, 'ruRU')
for k, v in pairs(ru.Locales.ruRU) do assert(ru.L[k] == v, k) end
for k, v in pairs(en.Locales.enUS) do assert(en.L[k] == v, k) end
-- Dates keep the time last: the awards list shows date:sub(-5).
for _, locale in ipairs({ 'enUS', 'ruRU' }) do
	local d = os.date('!' .. en.Locales[locale].DATE, 20 * 3600 + 25 * 60)
	assert(d:sub(-5) == '20:25', locale .. ': ' .. d)
end
-- Every key the addon's files use is in the table.
local used = {}
for _, file in ipairs({ 'LootCore.lua', 'LootGame.lua', 'GuildCore.lua', 'GuildGame.lua', 'MinimapButton.lua',
	'ScoutingNearby.lua', 'ScoutingStorage.lua', 'ChainReactionCompanion.lua', 'Style.lua', 'Art.lua', 'Items.lua',
	'Options.lua', 'SyncStatus.lua', 'InviteCore.lua', 'InviteGame.lua', 'OptionsUI.lua', 'SharedSettings.lua',
	'CommCore.lua', 'SignupCore.lua', 'SignupGame.lua', 'UpdateCheck.lua', 'MainUI.lua', 'MemberUI.lua', 'LeadUI.lua',
	'LootPanel.lua', 'RollGame.lua', 'RollUI.lua', 'CraftCore.lua', 'CraftGame.lua', 'CraftUI.lua', 'CraftRecipes.lua',
	'CombatLogPrompt.lua', 'GameDataCore.lua', 'GameDataGame.lua', 'GameDataWindows.lua', 'MapShots.lua', 'KillGame.lua' }) do
	local fh = assert(io.open(file, 'rb'))
	local src = fh:read('*a')
	fh:close()
	for key in src:gmatch('L%.([A-Z][A-Z0-9_]*)') do
		assert(en.Locales.enUS[key] ~= nil, file .. ': L.' .. key .. ' is not in Locale.lua')
		used[key] = true
	end
end
for key in pairs(en.Locales.enUS) do assert(used[key], 'L.' .. key .. ' is not used') end

print('locale tests passed')
