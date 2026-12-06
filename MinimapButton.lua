-- The minimap icon: a LibDataBroker launcher shown by LibDBIcon, so it sits on the minimap rim where the player
-- drags it and button collectors (EllesmereUI's minimap button box and the like) can take it into their box; the
-- addon never moves it back. The guild's icon, with a green dot while combat logging runs. Click: the /crl window;
-- right-click: its Settings tab; shift-click: combat logging on or off. /clog minimap or the Settings tab show and hide
-- it; /clog start and /clog stop switch combat logging, /clog alone tells whether it runs.
local _, addon = ...
local L, Style = addon.L, addon.Style
local NAME = "Chain Reaction" -- the broker's name; LibDBIcon calls the button "LibDBIcon10_Chain Reaction"

local M = {}
addon.Minimap = M

local function lib(name)
	return LibStub and LibStub(name, true)
end
local LDB, DBIcon = lib("LibDataBroker-1.1"), lib("LibDBIcon-1.0")

-- logging asks addon.Logging, which knows the state where the game does not say it (WoW Forever).
local function logging()
	if addon.Logging and addon.Logging.IsLogging then return addon.Logging.IsLogging() == true end
	local ok, on = pcall(LoggingCombat)
	return ok and on == true
end

local function settings()
	return addon.Options.Get()
end

function M.Tooltip(tt)
	tt:AddLine(NAME, Style.C.gold[1], Style.C.gold[2], Style.C.gold[3])
	tt:AddLine("Chronicle Companion Forever", Style.C.muted[1], Style.C.muted[2], Style.C.muted[3])
	tt:AddLine(logging() and L.MM_RECORDING or L.MM_NOT_RECORDING)
	local kinds = {}
	for _, k in ipairs(addon.Options.LogKinds(settings())) do kinds[#kinds + 1] = L.LOG_KINDS[k] end
	tt:AddLine(#kinds > 0 and string.format(L.MM_AUTO_KINDS, table.concat(kinds, ", ")) or L.MM_AUTO_OFF, 1, 1, 1, true)
	if addon.SyncStatus then
		tt:AddLine(addon.SyncStatus.Summary(L, addon.SyncStatus.Now()), 1, 1, 1, true)
	end
	tt:AddLine(L.MM_LEFT, 0.7, 0.7, 0.7)
	tt:AddLine(L.MM_RIGHT, 0.7, 0.7, 0.7)
	tt:AddLine(L.MM_SHIFT, 0.7, 0.7, 0.7)
	tt:AddLine(L.MM_DRAG, 0.7, 0.7, 0.7)
end

-- Click opens the window or its settings; shift-click switches combat logging in the click itself (addon.Logging).
function M.Click(button)
	if button ~= "RightButton" and IsShiftKeyDown and IsShiftKeyDown() then
		if addon.Logging then addon.Logging.Toggle() end
		return
	end
	local ui = addon.LootUI
	if not ui then return end
	if button == "RightButton" then ui.Show("options") else ui.Toggle() end
end

local broker = LDB and LDB:NewDataObject(NAME, {
	type = "launcher",
	label = NAME,
	icon = Style.ICON,
	OnClick = function(_, button) M.Click(button) end,
	OnTooltipShow = M.Tooltip,
})
M.broker = broker

-- Refresh puts the recording dot on or off.
function M.Refresh()
	if not broker then return end
	local icon = logging() and Style.ICON_REC or Style.ICON
	if broker.icon ~= icon then broker.icon = icon end
end
if addon.Logging then addon.Logging.OnChange(M.Refresh) end

function M.IsShown()
	return not settings().minimap.hide
end

-- SetShown shows or hides the icon and remembers it.
function M.SetShown(shown)
	settings().minimap.hide = not shown
	if not DBIcon then return end
	if shown then DBIcon:Show(NAME) else DBIcon:Hide(NAME) end
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_LOGIN")
frame:SetScript("OnEvent", function()
	-- Saved variables are in by now; LibDBIcon keeps the position (minimapPos) and hide in settings.minimap.
	if broker and DBIcon and not DBIcon:IsRegistered(NAME) then DBIcon:Register(NAME, broker, settings().minimap) end
	M.Refresh()
	if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(1, M.Refresh) end
end)

SLASH_CHRONICLEFOREVER1 = "/clog"
SLASH_CHRONICLEFOREVER2 = "/chronicle"
-- status tells in chat whether combat logging runs, and why it stays off where the player stopped it.
local function status()
	local on = logging()
	DEFAULT_CHAT_FRAME:AddMessage(on and L.LOG_STATUS_ON or L.LOG_STATUS_OFF)
	local held = not on and addon.Logging and addon.Logging.StoppedHere()
	if held then DEFAULT_CHAT_FRAME:AddMessage(string.format(L.LOG_HELD, held)) end
end

SlashCmdList.CHRONICLEFOREVER = function(message)
	local command = (message or ""):lower():match("^%s*(.-)%s*$")
	if command == "minimap" then
		local shown = not M.IsShown()
		M.SetShown(shown)
		DEFAULT_CHAT_FRAME:AddMessage(shown and L.MM_SHOWN or L.MM_HIDDEN)
		if addon.LootUI then addon.LootUI.Refresh() end
	elseif (command == "start" or command == "stop") and addon.Logging then
		addon.Logging.Set(command == "start")
	elseif command == "" then
		status()
		DEFAULT_CHAT_FRAME:AddMessage(L.MM_USAGE)
	else
		DEFAULT_CHAT_FRAME:AddMessage(L.MM_USAGE)
	end
end
