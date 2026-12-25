-- The prompt for a combat log that will not start. When logging belongs on in this instance and the addon's own
-- switch has not taken for ten seconds (addon.Logging.Stuck), a small window says so and offers the button: its click
-- is the player's, inside a hardware event, which the game takes where it refused the addon. The prompt goes as soon
-- as logging runs; its close button hides it for the rest of the instance visit. Escape leaves it alone, so clearing a
-- target does not lose it. It stands near the top of the screen and stays where the player drags it by its title
-- bar (settings.windows.prompt).
local _, addon = ...
local L, Style, Log = addon.L, addon.Style, addon.Logging
local P = {}
addon.LogPrompt = P

local W, PAD = 380, 18
local TOP = Style.BAR + 16 -- where the text starts, under the title bar
local f -- the prompt, made when first due

local function create()
	f = CreateFrame("Frame", nil, UIParent)
	f:SetSize(W, 170)
	local windows = addon.Options.Get().windows
	Style.Window(f, L.OPT_LOG_HEADER, { strata = "DIALOG", escape = false,
		moved = function(frame) addon.Options.Get().windows.prompt = Style.Position(frame) end })
	Style.Place(f, windows.prompt, { "TOP", 0, -140 })
	f:Hide()
	f.close:SetScript("OnClick", function()
		Log.Dismiss()
		f:Hide()
	end)
	f.text = Style.Text(f, 15, "text", "bold", W - 2 * PAD, true)
	f.text:SetPoint("TOPLEFT", PAD, -TOP)
	f.hint = Style.Text(f, 13, "muted", nil, W - 2 * PAD, true)
	f.hint:SetPoint("TOPLEFT", f.text, "BOTTOMLEFT", 0, -6)
	f.hint:SetText(L.LOG_PROMPT_HINT)
	f.start = Style.Button(f, L.LOG_START, W - 2 * PAD, 42, function() Log.Set(true) end, "gold", "record")
	f.start:SetPoint("TOPLEFT", f.hint, "BOTTOMLEFT", 0, -14)
end

-- Refresh shows the prompt while Log.Stuck() names the instance, and hides it otherwise.
function P.Refresh()
	local name = Log.Stuck()
	if not name then
		if f then f:Hide() end
		return
	end
	if not f then create() end
	f.text:SetText(string.format(L.LOG_PROMPT, name))
	-- Long instance names wrap: the window grows to hold the text, the hint and the button.
	f:SetHeight(TOP + f.text:GetStringHeight() + 6 + f.hint:GetStringHeight() + 14 + 42 + PAD)
	f:Show()
end

-- Frame is the prompt, nil until it was first due.
function P.Frame()
	return f
end

Log.OnChange(P.Refresh)

-- Every second: the prompt comes ten seconds after the first failed try, the watcher starts if logging dropped by
-- itself, and the loot panel's button follows changes the addon did not make.
local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_LOGIN")
frame:SetScript("OnEvent", function()
	if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(1, Log.Refresh) end
end)
