-- The question to the master looter about an item given outside the rolls (Loot.asks, LootGame.lua): from the game's own
-- loot window, with No roll, or with Give to… when nobody rolled. What was it for: MS, OS or disenchant? A button logs
-- the award so; the close button leaves it out of the log. Several wait in turn, the subtitle says how many more. Escape
-- does not close it: it closes the loot, and the question would go with it. It stays where it is dragged
-- (settings.windows.ask).
local _, addon = ...
local Loot, L, Style, Popup = addon.Loot, addon.L, addon.Style, addon.LootPopup
local A = {}
addon.LootAsk = A

local W, PAD, TOP, GAP = 400, 14, Style.BAR + 10, 6
local CW = W - 2 * PAD
local ICON, BUTTON_H = 34, 30
local KINDS = { "ms", "os", "de" }
local f

local function windows()
	return addon.Options.Get().windows
end

local function create()
	f = CreateFrame("Frame", "ChainReactionLootAsk", UIParent)
	f:SetSize(W, TOP + ICON + 12 + BUTTON_H + PAD)
	-- Above the loot window, which it comes from.
	Style.Window(f, L.ASK_TITLE, { strata = "DIALOG", escape = false,
		moved = function(frame) windows().ask = Style.Position(frame) end })
	Style.Place(f, windows().ask, { "CENTER", 0, 140 })
	f:Hide()
	f.close:SetScript("OnClick", Loot.DropAsk)
	Style.Tooltip(f.close, function(_, tt) tt:SetText(L.ASK_DROP_TT) end)

	f.itemIcon = f:CreateTexture(nil, "ARTWORK")
	f.itemIcon:SetSize(ICON, ICON)
	f.itemIcon:SetPoint("TOPLEFT", PAD, -TOP)
	f.itemIcon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	Style.Round(f, f.itemIcon, Style.C.edge, 1, 4, "BORDER", 0, -1)
	f.link = Popup.LinkButton(f, CW - ICON - 10)
	f.link:SetPoint("TOPLEFT", f.itemIcon, "TOPRIGHT", 10, 0)
	f.over = Style.OverIcon(f.itemIcon, f.link)
	f.who = Style.Text(f, "GameFontHighlight", CW - ICON - 10, "gold")
	f.who:SetPoint("BOTTOMLEFT", f.itemIcon, "BOTTOMRIGHT", 10, 1)
	f.who:SetWordWrap(false)

	f.buttons = {}
	local bw = math.floor((CW - (#KINDS - 1) * GAP) / #KINDS)
	for i, kind in ipairs(KINDS) do
		local b = Style.Button(f, L.ASK_KINDS[kind], bw, function() Loot.Answer(kind) end, nil, BUTTON_H)
		b:SetPoint("TOPLEFT", PAD + (i - 1) * (bw + GAP), -TOP - ICON - 12)
		f.buttons[kind] = b
	end
end

-- Refresh shows the oldest question, or hides the window when none waits.
function A.Refresh()
	local q = Loot.asks[1]
	if not q then
		if f then f:Hide() end
		return
	end
	if not f then create() end
	local more = #Loot.asks - 1
	f.subtitle:SetText(more > 0 and string.format(L.ASK_MORE, more) or "")
	f.itemIcon:SetTexture(Popup.Icon(q.item.id))
	f.link.link = q.item.link
	f.link.text:SetText(q.item.link)
	f.who:SetText("→ " .. q.name)
	f:Show()
end

-- Frame is the window, nil before it is first shown.
function A.Frame()
	return f
end
