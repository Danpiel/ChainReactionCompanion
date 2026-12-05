-- The flat look of the Chain Reaction windows, in the colours of cr.danpiel.net (its style.css): a deep violet
-- ground, thin violet lines, gold for what matters. Plain colour textures only, no Blizzard templates, so the windows
-- look the same with any UI skin. Every window and widget of the addon comes from here.
local _, addon = ...
local Style = {}
addon.Style = Style

local WHITE = "Interface\\Buttons\\WHITE8X8"
Style.ICON = "Interface\\AddOns\\ChronicleCompanionForever\\Media\\Guild"
Style.ICON_REC = "Interface\\AddOns\\ChronicleCompanionForever\\Media\\GuildRec"

-- The site's palette (style.css :root), as hex for |c codes and as 0..1 for textures and fonts.
Style.HEX = {
	bg = "0d0a1c", panel = "141027", line = "2a2350", chip = "231c44", glow = "2a1a5e",
	text = "ece8f5", muted = "a69fbf", dim = "908aaf",
	gold = "f2c351", good = "3fd0a0", warn = "ffb648", bad = "ff6b6b", info = "5cc8ff",
}
local C = {}
for name, hex in pairs(Style.HEX) do
	C[name] = { tonumber(hex:sub(1, 2), 16) / 255, tonumber(hex:sub(3, 4), 16) / 255, tonumber(hex:sub(5, 6), 16) / 255 }
end
Style.C = C

-- Color wraps s in a palette colour for a FontString or the chat.
function Style.Color(name, s)
	return "|cff" .. Style.HEX[name] .. tostring(s) .. "|r"
end

local function rgb(c, a)
	return c[1], c[2], c[3], a or 1
end

-- Fill covers frame with a colour; the texture is returned.
function Style.Fill(frame, color, alpha, layer)
	local t = frame:CreateTexture(nil, layer or "BACKGROUND")
	t:SetTexture(WHITE)
	t:SetVertexColor(rgb(color, alpha))
	t:SetAllPoints(frame)
	return t
end

-- Border draws a 1 px line around frame; SetBorderColor on the returned table recolours it.
function Style.Border(frame, color, alpha)
	local b = {}
	for i, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
		local t = frame:CreateTexture(nil, "BORDER")
		t:SetTexture(WHITE)
		if i <= 2 then
			t:SetPoint(side .. "LEFT")
			t:SetPoint(side .. "RIGHT")
			t:SetHeight(1)
		else
			t:SetPoint("TOP" .. side)
			t:SetPoint("BOTTOM" .. side)
			t:SetWidth(1)
		end
		b[i] = t
	end
	function b:SetColor(c, a)
		for i = 1, 4 do self[i]:SetVertexColor(rgb(c, a)) end
	end
	b:SetColor(color, alpha)
	return b
end

-- Line is a 1 px horizontal rule under anchor, width wide.
function Style.Line(parent, anchor, width, y)
	local t = parent:CreateTexture(nil, "ARTWORK")
	t:SetTexture(WHITE)
	t:SetVertexColor(rgb(C.line))
	t:SetSize(width, 1)
	t:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, y or -3)
	return t
end

-- Text is a left-justified FontString in a palette colour ("text" by default).
function Style.Text(parent, font, width, color)
	local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
	fs:SetJustifyH("LEFT")
	fs:SetTextColor(rgb(C[color or "text"]))
	if width then fs:SetWidth(width) end
	return fs
end

-- Header is a gold section title under anchor, with a rule beneath it as wide as width.
function Style.Header(parent, label, anchor, y, width)
	local h = Style.Text(parent, "GameFontNormal", nil, "gold")
	h:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, y or -12)
	h:SetText(label)
	if width then h.rule = Style.Line(parent, h, width, -3) end
	return h
end

local function tooltip(owner, fn)
	owner:HookScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		fn(self, GameTooltip)
		GameTooltip:Show()
	end)
	owner:HookScript("OnLeave", function() GameTooltip:Hide() end)
end
Style.Tooltip = tooltip

-- Button is a flat button. kind "primary" is gold-edged for the main action of a view. The game's own
-- SetText, SetEnabled and SetShown work on it.
function Style.Button(parent, label, width, onClick, kind, height)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(width, height or 22)
	local primary = kind == "primary"
	b.bg = Style.Fill(b, primary and C.glow or C.chip)
	b.border = Style.Border(b, primary and C.gold or C.line, primary and 0.7 or 1)
	local fs = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	fs:SetPoint("LEFT", 6, 0)
	fs:SetPoint("RIGHT", -6, 0)
	fs:SetWordWrap(false)
	b:SetFontString(fs)
	local idle = primary and C.gold or C.text
	local function paint(self)
		if not self:IsEnabled() then
			fs:SetTextColor(rgb(C.dim, 0.7))
			self.border:SetColor(C.line, 0.6)
			self.bg:SetVertexColor(rgb(C.panel))
		elseif self:IsMouseOver() then
			fs:SetTextColor(rgb(C.gold))
			self.border:SetColor(C.gold)
			self.bg:SetVertexColor(rgb(primary and C.glow or C.line))
		else
			fs:SetTextColor(rgb(idle))
			self.border:SetColor(primary and C.gold or C.line, primary and 0.7 or 1)
			self.bg:SetVertexColor(rgb(primary and C.glow or C.chip))
		end
	end
	b:SetScript("OnEnter", paint)
	b:SetScript("OnLeave", paint)
	b:SetScript("OnEnable", paint)
	b:SetScript("OnDisable", paint)
	b:SetScript("OnMouseDown", function(self) if self:IsEnabled() then fs:SetPoint("LEFT", 7, -1) end end)
	b:SetScript("OnMouseUp", function() fs:SetPoint("LEFT", 6, 0) end)
	if onClick then b:SetScript("OnClick", onClick) end
	b:SetText(label or "")
	paint(b)
	return b
end

-- Tab is a header tab: muted until SetActive(true) makes it gold with a gold bar under it.
function Style.Tab(parent, label, width, onClick)
	local t = CreateFrame("Button", nil, parent)
	t:SetSize(width, 24)
	local fs = t:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	fs:SetAllPoints(t)
	t:SetFontString(fs)
	t:SetText(label)
	t.bar = t:CreateTexture(nil, "ARTWORK")
	t.bar:SetTexture(WHITE)
	t.bar:SetVertexColor(rgb(C.gold))
	t.bar:SetHeight(2)
	t.bar:SetPoint("BOTTOMLEFT", 6, 0)
	t.bar:SetPoint("BOTTOMRIGHT", -6, 0)
	local function paint(self)
		if self.active then
			fs:SetTextColor(rgb(C.gold))
		elseif self:IsMouseOver() then
			fs:SetTextColor(rgb(C.text))
		else
			fs:SetTextColor(rgb(C.muted))
		end
		self.bar:SetShown(self.active and true or false)
	end
	function t:SetActive(active)
		self.active = active
		paint(self)
	end
	t:SetScript("OnEnter", paint)
	t:SetScript("OnLeave", paint)
	t:SetScript("OnClick", onClick)
	t:SetActive(false)
	return t
end

-- Check is a flat checkbox with its label: get() reads the value, set(v) stores it. Refresh() redraws it from
-- get(); SetEnabled greys it out.
function Style.Check(parent, label, get, set, width)
	local c = CreateFrame("Button", nil, parent)
	c:SetSize(width or 300, 18)
	local box = CreateFrame("Frame", nil, c)
	box:SetSize(14, 14)
	box:SetPoint("LEFT", 0, 0)
	Style.Fill(box, C.chip)
	local border = Style.Border(box, C.line)
	local mark = box:CreateTexture(nil, "ARTWORK")
	mark:SetTexture(WHITE)
	mark:SetVertexColor(rgb(C.gold))
	mark:SetPoint("TOPLEFT", 3, -3)
	mark:SetPoint("BOTTOMRIGHT", -3, 3)
	local fs = Style.Text(c, "GameFontHighlightSmall")
	fs:SetPoint("LEFT", box, "RIGHT", 7, 0)
	fs:SetPoint("RIGHT", c, "RIGHT", 0, 0)
	fs:SetWordWrap(false)
	fs:SetText(label)
	c.label = fs
	local function paint(self)
		local on = self:IsEnabled()
		fs:SetTextColor(rgb(on and (self:IsMouseOver() and C.gold or C.text) or C.dim))
		border:SetColor(on and self:IsMouseOver() and C.gold or C.line)
		mark:SetAlpha(on and 1 or 0.4)
	end
	function c:Refresh()
		mark:SetShown(get() and true or false)
		paint(self)
	end
	c:SetScript("OnClick", function(self)
		set(not get())
		self:Refresh()
	end)
	c:SetScript("OnEnter", paint)
	c:SetScript("OnLeave", paint)
	c:SetScript("OnEnable", paint)
	c:SetScript("OnDisable", paint)
	c:Refresh()
	return c
end

-- Edit is a flat one-line text field. commit(text) runs on Enter and when the field loses focus; Escape puts back
-- what reset() gives.
function Style.Edit(parent, width, commit, reset)
	local e = CreateFrame("EditBox", nil, parent)
	e:SetSize(width, 22)
	e:SetAutoFocus(false)
	e:SetFontObject(ChatFontNormal or GameFontHighlightSmall)
	e:SetTextInsets(7, 7, 0, 0)
	e:SetMaxLetters(200)
	Style.Fill(e, C.panel)
	local border = Style.Border(e, C.line)
	e:SetScript("OnEditFocusGained", function() border:SetColor(C.gold) end)
	e:SetScript("OnEditFocusLost", function(self)
		border:SetColor(C.line)
		commit(self:GetText())
	end)
	e:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
	e:SetScript("OnEscapePressed", function(self)
		if reset then self:SetText(reset()) end
		self:ClearFocus()
	end)
	return e
end

-- Window makes frame a flat window: the ground, a border, a title bar with the guild's icon and title, a close
-- button, and dragging by the title bar. Escape closes it.
function Style.Window(frame, title)
	frame:SetFrameStrata("HIGH")
	frame:SetClampedToScreen(true)
	frame:SetMovable(true)
	frame:EnableMouse(true)
	Style.Fill(frame, C.bg, 0.97)
	Style.Border(frame, C.line)
	local bar = CreateFrame("Frame", nil, frame)
	bar:SetPoint("TOPLEFT", 1, -1)
	bar:SetPoint("TOPRIGHT", -1, -1)
	bar:SetHeight(34)
	Style.Fill(bar, C.panel)
	bar:EnableMouse(true)
	bar:RegisterForDrag("LeftButton")
	bar:SetScript("OnDragStart", function() frame:StartMoving() end)
	bar:SetScript("OnDragStop", function() frame:StopMovingOrSizing() end)
	local icon = bar:CreateTexture(nil, "ARTWORK")
	icon:SetTexture(Style.ICON)
	icon:SetSize(24, 24)
	icon:SetPoint("LEFT", 8, 0)
	frame.icon = icon
	local t = Style.Text(bar, "GameFontNormalLarge", nil, "gold")
	t:SetPoint("LEFT", icon, "RIGHT", 8, 0)
	t:SetText(title or "")
	frame.title = t
	local close = Style.Button(bar, "×", 24, function() frame:Hide() end, nil, 22)
	close:SetPoint("RIGHT", -6, 0)
	frame.close = close
	frame.bar = bar
	local name = frame:GetName()
	if name and UISpecialFrames then table.insert(UISpecialFrames, name) end
	return frame
end
