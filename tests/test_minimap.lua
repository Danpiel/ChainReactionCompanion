-- MinimapButton.lua against a mocked client: a LibDataBroker launcher shown by LibDBIcon, so the icon stays where the
-- player or a button collector puts it. Runs in English, then again with a Russian client's GetLocale.
local LOCALE = ... or "enUS"
function GetLocale() return LOCALE end
local logging = false
local messages = {}
SlashCmdList = {}
DEFAULT_CHAT_FRAME = { AddMessage = function(_, message) table.insert(messages, message) end }
function LoggingCombat(...)
	assert(select("#", ...) == 0, "the minimap switches recording only through addon.Logging")
	return logging
end
local shift = false
function IsShiftKeyDown() return shift end
function time() return 1000000 end

local frames, tickers = {}, {}
function CreateFrame()
	local frame = { events = {} }
	function frame:RegisterEvent(event) self.events[event] = true end
	function frame:SetScript(name, fn) self[name] = fn end
	frames[#frames + 1] = frame
	return frame
end
C_Timer = { NewTicker = function(seconds, fn) tickers[#tickers + 1] = { seconds = seconds, fn = fn } end }

-- LibDataBroker and LibDBIcon as far as the addon uses them.
local objects, registered, shown
local LDB, DBIcon = {}, {}
function LDB:NewDataObject(name, object)
	assert(not objects[name], "one broker per name")
	objects[name] = object
	return object
end
function DBIcon:Register(name, object, db)
	assert(not registered[name], "registered once")
	registered[name] = { object = object, db = db }
	shown[name] = not db.hide
end
function DBIcon:IsRegistered(name) return registered[name] ~= nil end
function DBIcon:Show(name) shown[name] = true end
function DBIcon:Hide(name) shown[name] = false end
local libs = { ["LibDataBroker-1.1"] = LDB, ["LibDBIcon-1.0"] = DBIcon }
local function stub()
	LibStub = setmetatable({}, { __call = function(_, name, silent)
		assert(silent, "optional libraries are asked for silently")
		return libs[name]
	end })
end

local ui = { toggled = 0 }
local function loadAddon(saved)
	ChronicleCompanionForeverDB = saved
	objects, registered, shown, frames, tickers = {}, {}, {}, {}, {}
	local addon = {}
	for _, file in ipairs({ "Locale.lua", "Style.lua", "Options.lua", "SyncStatus.lua", "MinimapButton.lua" }) do
		assert(loadfile(file))("ChronicleCompanionForever", addon)
	end
	assert(addon.Locale == LOCALE)
	addon.LootUI = {
		Toggle = function() ui.toggled = ui.toggled + 1 end,
		Show = function(view) ui.view = view end,
		Refresh = function() ui.refreshed = true end,
	}
	local frame = frames[#frames]
	assert(frame.events.PLAYER_LOGIN)
	return addon, frame
end
local function login(frame) frame.OnEvent(frame, "PLAYER_LOGIN") end
local NAME = "Chain Reaction"

stub()
-- 1.2 kept the icon switch in minimapHidden: it moves into LibDBIcon's table.
local addon, frame = loadAddon({ minimapHidden = true })
local L, Style = addon.L, addon.Style
local broker = objects[NAME]
assert(broker and broker.type == "launcher" and broker.icon == Style.ICON and addon.Minimap.broker == broker)
assert(not registered[NAME], "wait for the saved variables before the icon is placed")
login(frame)
local reg = registered[NAME]
assert(reg and reg.object == broker)
assert(reg.db == ChronicleCompanionForeverDB.settings.minimap, "LibDBIcon keeps its position in the settings")
assert(reg.db.hide == true and ChronicleCompanionForeverDB.minimapHidden == nil and shown[NAME] == false)
assert(#tickers == 1 and tickers[1].seconds == 1)

-- The recording dot.
logging = true
tickers[1].fn()
assert(broker.icon == Style.ICON_REC, "actual recording puts the dot on")
logging = false
tickers[1].fn()
assert(broker.icon == Style.ICON)

-- The tooltip: name, recording, what logs by itself, the site data, the clicks.
local tt = { lines = {} }
function tt:AddLine(text) self.lines[#self.lines + 1] = text end
broker.OnTooltipShow(tt)
assert(tt.lines[1] == NAME and tt.lines[3] == L.MM_NOT_RECORDING)
assert(tt.lines[4] == string.format(L.MM_AUTO_KINDS, table.concat({ L.LOG_KINDS.raid, L.LOG_KINDS.dungeon,
	L.LOG_KINDS.other }, ", ")), tt.lines[4])
assert(tt.lines[5] == L.MM_SYNC_NONE)
assert(tt.lines[#tt.lines] == L.MM_DRAG and tt.lines[#tt.lines - 1] == L.MM_SHIFT)
addon.Options.Get().AutoLog = false
tt.lines = {}
broker.OnTooltipShow(tt)
assert(tt.lines[4] == L.MM_AUTO_OFF)
addon.Options.Get().AutoLog = true

-- Click: the window; right-click: its settings.
broker.OnClick(nil, "LeftButton")
assert(ui.toggled == 1)
broker.OnClick(nil, "RightButton")
assert(ui.view == "options" and ui.toggled == 1)

-- Shift-click switches combat logging through addon.Logging (ChronicleCompanionForever.lua, not loaded here), in the
-- click itself; shift-right-click is still the settings. /clog start and stop go there too; /clog alone tells the
-- state, and why it stays off where the player stopped it.
local switched, held = {}, nil
addon.Logging = {
	Toggle = function() switched[#switched + 1] = "toggle" end,
	Set = function(on) switched[#switched + 1] = on end,
	StoppedHere = function() return held end,
}
shift = true
broker.OnClick(nil, "LeftButton")
assert(switched[1] == "toggle" and ui.toggled == 1)
ui.view = nil
broker.OnClick(nil, "RightButton")
assert(#switched == 1 and ui.view == "options")
shift = false
SlashCmdList.CHRONICLEFOREVER("start")
SlashCmdList.CHRONICLEFOREVER(" STOP ")
assert(switched[2] == true and switched[3] == false and #switched == 3)
messages = {}
SlashCmdList.CHRONICLEFOREVER("")
assert(#messages == 2 and messages[1] == L.LOG_STATUS_OFF and messages[2] == L.MM_USAGE)
held = "Upper Blackrock Spire"
messages = {}
SlashCmdList.CHRONICLEFOREVER(nil)
assert(#messages == 3 and messages[2] == string.format(L.LOG_HELD, held) and messages[3] == L.MM_USAGE)
logging = true
messages = {}
SlashCmdList.CHRONICLEFOREVER("  ")
assert(#messages == 2 and messages[1] == L.LOG_STATUS_ON, "running logging is not held")
logging, held = false, nil
SlashCmdList.CHRONICLEFOREVER("begin")
assert(messages[#messages] == L.MM_USAGE and #switched == 3, "unknown words get the usage")
addon.Logging = nil

-- /clog minimap shows and hides it, and remembers.
SlashCmdList.CHRONICLEFOREVER(" MINIMAP ")
assert(shown[NAME] == true and reg.db.hide == false and addon.Minimap.IsShown())
assert(messages[#messages] == L.MM_SHOWN and ui.refreshed)
SlashCmdList.CHRONICLEFOREVER("minimap")
assert(shown[NAME] == false and reg.db.hide == true and messages[#messages] == L.MM_HIDDEN)
SlashCmdList.CHRONICLEFOREVER("help")
assert(shown[NAME] == false and messages[#messages] == L.MM_USAGE, "help should not toggle visibility")
addon.Minimap.SetShown(true)
assert(shown[NAME] == true and reg.db.hide == false)
addon.Minimap.SetShown(false)

-- After a reload the icon stays hidden; a dragged position (minimapPos, LibDBIcon's own) is kept as it was.
local saved = ChronicleCompanionForeverDB
saved.settings.minimap.minimapPos = 200
addon, frame = loadAddon(saved)
login(frame)
assert(registered[NAME].db.hide == true and shown[NAME] == false and registered[NAME].db.minimapPos == 200)

-- Broken saved data: defaults, the icon shown.
addon, frame = loadAddon("invalid saved data")
login(frame)
assert(shown[NAME] == true and type(ChronicleCompanionForeverDB) == "table")

-- Without the libraries nothing breaks, and the switch is still remembered.
LibStub = nil
addon, frame = loadAddon({})
login(frame)
assert(next(objects) == nil and addon.Minimap.broker == nil)
SlashCmdList.CHRONICLEFOREVER("minimap")
assert(ChronicleCompanionForeverDB.settings.minimap.hide == true)
stub()

assert(SLASH_CHRONICLEFOREVER1 == "/clog")
assert(SLASH_CHRONICLEFOREVER2 == "/chronicle")
print("minimap behavior tests passed (" .. LOCALE .. ")")
-- The same tests on a Russian client.
if LOCALE == "enUS" then assert(loadfile(arg[0]))("ruRU") end
