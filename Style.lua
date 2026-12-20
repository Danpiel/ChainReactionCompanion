-- The soft look of the Chain Reaction windows, after EllesmereUI's "Soft" theme (rounded corners, a soft drop
-- shadow, quiet fills, cards) in the colours of cr.danpiel.net (its style.css): a deep violet ground, violet lines,
-- gold for what matters. The shapes and icons are the addon's own white textures (Media/Soft, Media/Icons, drawn by
-- tools/make_media.js), tinted where used; no Blizzard templates, so the windows look the same with any UI skin.
-- Every window and widget of the addon comes from here.
local ADDON_NAME, addon = ...
local Style = {}
addon.Style = Style

-- The textures are under the addon's own folder, whatever its name (ChainReactionCompanion; before 1.9.0
-- ChronicleCompanionForever).
local MEDIA = "Interface\\AddOns\\" .. ADDON_NAME .. "\\Media\\"
local WHITE = "Interface\\Buttons\\WHITE8X8"
Style.ICON = MEDIA .. "Guild"
Style.ICON_REC = MEDIA .. "GuildRec"

-- The /cr window and its layout. The window is wide: a title bar (BAR high) on top, a column of tabs (NAV wide) on
-- the left, a status strip (FOOT high) at the bottom, and the tab's view in the body between them (BW by BH). A view
-- is either a list beside its details (the list's column LW wide, the details RW wide inside their margins) or two
-- columns of cards (each COL wide, its content CW). M is the margin around a view's content, PAD and PADY the
-- content's distance from a card's edge, GAP the space between cards; NEXT puts a card's header under the last line of
-- the card above. EXTRA is how much taller the body is than it was before 1.17.0 (448): the views give it to their lists
-- (Style.Rows).
Style.W, Style.H = 960, 620
Style.BAR, Style.FOOT, Style.NAV = 42, 30, 120
Style.BW, Style.BH = Style.W - Style.NAV, Style.H - Style.BAR - Style.FOOT
Style.EXTRA = Style.BH - 448
Style.M, Style.PAD, Style.PADY, Style.GAP = 12, 12, 9, 8
Style.LW = 240
Style.RW = Style.BW - Style.LW - 2 * 14
Style.COL = math.floor((Style.BW - 3 * Style.M) / 2)
Style.CW = Style.COL - 2 * Style.PAD
Style.NEXT = -(2 * Style.PADY + Style.GAP)

-- The site's palette (style.css :root) and a few shades of it for hover, as hex for |c codes and as 0..1 for
-- textures and fonts.
Style.HEX = {
	bg = "0d0a1c", panel = "141027", line = "2a2350", chip = "231c44", glow = "2a1a5e", hover = "30275a",
	edge = "463c7a", lift = "3a2582",
	text = "ece8f5", muted = "a69fbf", dim = "908aaf",
	gold = "f2c351", good = "3fd0a0", warn = "ffb648", bad = "ff6b6b", info = "5cc8ff",
}
local C = {}
for name, hex in pairs(Style.HEX) do
	C[name] = { tonumber(hex:sub(1, 2), 16) / 255, tonumber(hex:sub(3, 4), 16) / 255, tonumber(hex:sub(5, 6), 16) / 255 }
end
Style.C = C

local function rgb(c, a)
	return c[1], c[2], c[3], a or 1
end

-- Color wraps s in a palette colour for a FontString or the chat.
function Style.Color(name, s)
	return "|cff" .. Style.HEX[name] .. tostring(s) .. "|r"
end

-- IconPath is the file of an icon of Media/Icons (tools/make_media.js names them).
function Style.IconPath(name)
	return MEDIA .. "Icons\\" .. name
end

-- Inline is an icon inside a text, size high, tinted with a palette colour ("muted" by default).
function Style.Inline(name, size, color)
	local c = C[color or "muted"]
	local px = name == "dot" and 16 or 32
	return string.format("|T%s:%d:%d:0:0:%d:%d:0:%d:0:%d:%d:%d:%d|t", Style.IconPath(name), size, size, px, px, px, px,
		math.floor(c[1] * 255 + 0.5), math.floor(c[2] * 255 + 0.5), math.floor(c[3] * 255 + 0.5))
end

-- The game's fonts for a Russian client have no "·", "→" or "…" (they come out as boxes), so the texts of the
-- addon's widgets get them as small icons, or three dots.
local GLYPHS = {
	{ "\194\183", Style.Inline("dot", 4, "dim") }, -- ·
	{ "\226\134\146", Style.Inline("arrow", 11, "dim") }, -- →
	{ "\226\128\166", "..." }, -- …
}
function Style.Glyphs(s)
	if type(s) ~= "string" then return s end
	for _, g in ipairs(GLYPHS) do s = s:gsub(g[1], g[2]) end
	return s
end

-- glyphs makes widget's SetText and SetFormattedText draw the glyphs above.
local function glyphs(widget)
	local set = widget.SetText
	widget.SetText = function(self, s) return set(self, Style.Glyphs(s)) end
	widget.SetFormattedText = function(self, fmt, ...) return set(self, Style.Glyphs(string.format(fmt, ...))) end
end

-- Icon is an icon texture on parent, size square, in a palette colour ("muted" by default).
function Style.Icon(parent, name, size, color, layer)
	local t = parent:CreateTexture(nil, layer or "ARTWORK")
	t:SetTexture(Style.IconPath(name))
	t:SetSize(size, size)
	t:SetVertexColor(rgb(C[color or "muted"]))
	return t
end

-- Fill covers frame with a colour; the texture is returned.
function Style.Fill(frame, color, alpha, layer)
	local t = frame:CreateTexture(nil, layer or "BACKGROUND")
	t:SetTexture(WHITE)
	t:SetVertexColor(rgb(color, alpha))
	t:SetAllPoints(frame)
	return t
end

-- Shapes -----------------------------------------------------------------------------------------------------------

-- A disk drawn at about two texels a unit for the radius at hand: a quarter of it is a rounded corner.
local function disk(radius)
	if radius <= 5 then return MEDIA .. "Soft\\disk16" end
	if radius <= 11 then return MEDIA .. "Soft\\disk32" end
	return MEDIA .. "Soft\\disk64"
end

-- corner is the rounded corner at point of a shape of the given radius: a quarter of the disk.
local QUARTERS = {
	TOPLEFT = { 0, 0.5, 0, 0.5 }, TOPRIGHT = { 0.5, 1, 0, 0.5 },
	BOTTOMLEFT = { 0, 0.5, 0.5, 1 }, BOTTOMRIGHT = { 0.5, 1, 0.5, 1 },
}
local function corner(owner, point, radius, layer, sublevel)
	local t = owner:CreateTexture(nil, layer, nil, sublevel)
	t:SetTexture(disk(radius))
	local q = QUARTERS[point]
	t:SetTexCoord(q[1], q[2], q[3], q[4])
	t:SetSize(radius, radius)
	return t
end

local INWARD = { TOPLEFT = { 1, -1 }, TOPRIGHT = { -1, -1 }, BOTTOMLEFT = { 1, 1 }, BOTTOMRIGHT = { -1, 1 } }

-- Round paints a rounded rectangle of one colour over rect (any region), as textures of owner on layer and sublevel:
-- four corners cut from a disk, the bands between them and the middle. inset shrinks it on every side. The shape's
-- SetColor recolours it and SetShown shows or hides it.
function Style.Round(owner, rect, color, alpha, radius, layer, sublevel, inset)
	inset, layer, sublevel = inset or 0, layer or "BACKGROUND", sublevel or 0
	local shape, at = { parts = {} }, {}
	for _, point in ipairs({ "TOPLEFT", "TOPRIGHT", "BOTTOMLEFT", "BOTTOMRIGHT" }) do
		local t = corner(owner, point, radius, layer, sublevel)
		t:SetPoint(point, rect, point, INWARD[point][1] * inset, INWARD[point][2] * inset)
		at[point] = t
		shape.parts[#shape.parts + 1] = t
	end
	local function band(a, aPoint, b, bPoint)
		local t = owner:CreateTexture(nil, layer, nil, sublevel)
		t:SetTexture(WHITE)
		t:SetPoint("TOPLEFT", a, aPoint)
		t:SetPoint("BOTTOMRIGHT", b, bPoint)
		shape.parts[#shape.parts + 1] = t
	end
	band(at.TOPLEFT, "TOPRIGHT", at.TOPRIGHT, "BOTTOMLEFT")
	band(at.BOTTOMLEFT, "TOPRIGHT", at.BOTTOMRIGHT, "BOTTOMLEFT")
	band(at.TOPLEFT, "BOTTOMLEFT", at.BOTTOMRIGHT, "TOPRIGHT")
	function shape:SetColor(c, a)
		for _, t in ipairs(self.parts) do t:SetVertexColor(rgb(c, a)) end
	end
	function shape:SetShown(shown)
		for _, t in ipairs(self.parts) do t:SetShown(shown and true or false) end
	end
	shape:SetColor(color, alpha)
	return shape
end

-- Panel is a rounded fill with a 1 px rounded border (border nil: none): the border's shape under the fill's, inset
-- by one, so the fill should be opaque where there is a border. SetColors(fill, fillAlpha, border, borderAlpha)
-- recolours it.
function Style.Panel(owner, rect, fill, border, radius, layer, sublevel, fillAlpha, borderAlpha)
	local p = {}
	sublevel = sublevel or 0
	if border then p.border = Style.Round(owner, rect, border, borderAlpha, radius, layer, sublevel) end
	p.fill = Style.Round(owner, rect, fill, fillAlpha, border and radius - 1 or radius, layer, sublevel + 1,
		border and 1 or 0)
	function p:SetColors(f, fa, b, ba)
		self.fill:SetColor(f, fa)
		if self.border and b then self.border:SetColor(b, ba) end
	end
	function p:SetShown(shown)
		self.fill:SetShown(shown)
		if self.border then self.border:SetShown(shown) end
	end
	return p
end

-- Shadow is a window's soft drop shadow, a little below it, from Media/Soft/shadow: drawn for a radius of 10 and a
-- spread of 16 (SHADOW_R, SHADOW_S in tools/make_media.js). Its middle is left out: the window covers it.
local SHADOW_R, SHADOW_S, SHADOW_DY = 10, 16, -3
function Style.Shadow(frame, alpha)
	local k = SHADOW_R + SHADOW_S
	local function piece(l, r, t, b)
		local tex = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
		tex:SetTexture(MEDIA .. "Soft\\shadow")
		tex:SetTexCoord(l, r, t, b)
		tex:SetVertexColor(0, 0, 0, alpha or 0.6)
		return tex
	end
	local s, dy = SHADOW_S, SHADOW_DY
	local tl, tr = piece(0, 0.5, 0, 0.5), piece(0.5, 1, 0, 0.5)
	local bl, br = piece(0, 0.5, 0.5, 1), piece(0.5, 1, 0.5, 1)
	for _, t in ipairs({ tl, tr, bl, br }) do t:SetSize(k, k) end
	tl:SetPoint("TOPLEFT", frame, "TOPLEFT", -s, s + dy)
	tr:SetPoint("TOPRIGHT", frame, "TOPRIGHT", s, s + dy)
	bl:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", -s, -s + dy)
	br:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", s, -s + dy)
	local function edge(a, aPoint, b, bPoint, l, r, t, bt)
		local tex = piece(l, r, t, bt)
		tex:SetPoint("TOPLEFT", a, aPoint)
		tex:SetPoint("BOTTOMRIGHT", b, bPoint)
	end
	edge(tl, "TOPRIGHT", tr, "BOTTOMLEFT", 0.5, 0.5, 0, 0.5)
	edge(bl, "TOPRIGHT", br, "BOTTOMLEFT", 0.5, 0.5, 0.5, 1)
	edge(tl, "BOTTOMLEFT", bl, "TOPRIGHT", 0, 0.5, 0.5, 0.5)
	edge(tr, "BOTTOMLEFT", br, "TOPRIGHT", 0.5, 1, 0.5, 0.5)
end

-- Glow is the violet glow under a window's title bar: round at the top like the window, then fading into the
-- ground (where the client can draw a gradient; a flat tint elsewhere).
local function glow(frame, bar, radius)
	local layer, sub, a = "BACKGROUND", -5, 0.6
	local tl, tr = corner(frame, "TOPLEFT", radius, layer, sub), corner(frame, "TOPRIGHT", radius, layer, sub)
	tl:SetPoint("TOPLEFT", bar, "TOPLEFT")
	tr:SetPoint("TOPRIGHT", bar, "TOPRIGHT")
	local top = frame:CreateTexture(nil, layer, nil, sub)
	top:SetTexture(WHITE)
	top:SetPoint("TOPLEFT", tl, "TOPRIGHT")
	top:SetPoint("BOTTOMRIGHT", tr, "BOTTOMLEFT")
	for _, t in ipairs({ tl, tr, top }) do t:SetVertexColor(rgb(C.glow, a)) end
	local fade = frame:CreateTexture(nil, layer, nil, sub)
	fade:SetTexture(WHITE)
	fade:SetPoint("TOPLEFT", tl, "BOTTOMLEFT")
	fade:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT")
	if CreateColor and fade.SetGradient then
		fade:SetVertexColor(1, 1, 1, 1)
		fade:SetGradient("VERTICAL", CreateColor(C.glow[1], C.glow[2], C.glow[3], 0),
			CreateColor(C.glow[1], C.glow[2], C.glow[3], a))
	else
		fade:SetVertexColor(rgb(C.glow, a / 2))
	end
end

-- Text -------------------------------------------------------------------------------------------------------------

-- Text is a left-justified FontString in a palette colour ("text" by default) that draws the glyphs the font lacks.
function Style.Text(parent, font, width, color)
	local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
	fs:SetJustifyH("LEFT")
	fs:SetTextColor(rgb(C[color or "text"]))
	if width then fs:SetWidth(width) end
	glyphs(fs)
	return fs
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

-- width is how wide fs's text is when nothing holds it in.
local function width(fs)
	return (fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth()) or fs:GetStringWidth() or 0
end

-- Buttons ----------------------------------------------------------------------------------------------------------

-- The looks of a button: fill, border, text and icon colours, idle and under the mouse.
local LOOKS = {
	normal = { fill = C.chip, border = C.line, text = C.text, hoverFill = C.hover, hoverBorder = C.edge,
		hoverText = C.gold },
	primary = { fill = C.glow, border = C.gold, borderAlpha = 0.5, text = C.gold, hoverFill = C.lift,
		hoverBorder = C.gold, hoverText = C.gold },
	recording = { fill = { 0.24, 0.08, 0.16 }, border = C.bad, borderAlpha = 0.55, text = { 1, 0.84, 0.84 },
		hoverFill = { 0.33, 0.1, 0.2 }, hoverBorder = C.bad, hoverText = { 1, 0.92, 0.92 } },
}

-- Button is a soft rounded button with an optional icon (a name of Media/Icons) before its text, or after it when
-- iconAfter. kind "primary" is the gold-edged main action of a view. The game's own SetText, SetEnabled and SetShown
-- work on it; SetLook(kind) and SetIcon(name, color) change it later.
function Style.Button(parent, label, w, onClick, kind, height, icon, iconAfter)
	local b = CreateFrame("Button", nil, parent)
	height = height or 22
	b:SetSize(w, height)
	b.panel = Style.Panel(b, b, C.chip, C.line, math.min(6, math.floor(height / 2)), "BACKGROUND", 0)
	local fs = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	fs:SetWordWrap(false)
	b:SetFontString(fs)
	local isz = height >= 22 and 13 or 11
	b.icon = Style.Icon(b, icon or "dot", isz, nil, "OVERLAY")
	b.icon:SetShown(icon ~= nil)
	local look = LOOKS[kind or "normal"] or LOOKS.normal
	local pressed, iconColor = 0, nil -- how far the press moves the label; the icon's own colour, SetIcon's

	-- layout centres the icon and the text together; a text too long for the button is cut.
	local function layout(self)
		local bw = self:GetWidth()
		local iw = self.icon:IsShown() and (isz + 5) or 0
		local tw = math.min(width(fs), math.max(10, bw - 16 - iw))
		local x = math.floor((bw - tw - iw) / 2 + 0.5)
		fs:ClearAllPoints()
		self.icon:ClearAllPoints()
		if iconAfter then
			fs:SetPoint("LEFT", self, "LEFT", x, -pressed)
			self.icon:SetPoint("LEFT", self, "LEFT", x + tw + 5, -pressed)
		else
			self.icon:SetPoint("LEFT", self, "LEFT", x, -pressed)
			fs:SetPoint("LEFT", self, "LEFT", x + iw, -pressed)
		end
		fs:SetWidth(tw + 1)
	end

	local function paint(self)
		local over = self:IsMouseOver()
		if not self:IsEnabled() then
			self.panel:SetColors(C.panel, 1, C.line, 0.6)
			fs:SetTextColor(rgb(C.dim, 0.7))
			self.icon:SetVertexColor(rgb(C.dim, 0.5))
		elseif over then
			self.panel:SetColors(look.hoverFill, 1, look.hoverBorder, 1)
			fs:SetTextColor(rgb(look.hoverText))
			self.icon:SetVertexColor(rgb(iconColor or look.hoverText))
		else
			self.panel:SetColors(look.fill, 1, look.border, look.borderAlpha or 1)
			fs:SetTextColor(rgb(look.text))
			self.icon:SetVertexColor(rgb(iconColor or look.text))
		end
	end

	local setText = b.SetText
	function b:SetText(s)
		setText(self, Style.Glyphs(s or ""))
		layout(self)
	end
	function b:SetLook(k)
		look = LOOKS[k or "normal"] or LOOKS.normal
		paint(self)
	end
	function b:SetIcon(name, color)
		if name then self.icon:SetTexture(Style.IconPath(name)) end
		self.icon:SetShown(name ~= nil)
		iconColor = color and C[color] or nil
		layout(self)
		paint(self)
	end
	b:SetScript("OnEnter", paint)
	b:SetScript("OnLeave", paint)
	b:SetScript("OnEnable", paint)
	b:SetScript("OnDisable", paint)
	b:SetScript("OnSizeChanged", layout)
	b:SetScript("OnMouseDown", function(self)
		if self:IsEnabled() then
			pressed = 1
			layout(self)
		end
	end)
	b:SetScript("OnMouseUp", function(self)
		pressed = 0
		layout(self)
	end)
	if onClick then b:SetScript("OnClick", onClick) end
	b:SetText(label or "")
	paint(b)
	return b
end

-- Dropdown is a button that opens a list under it to pick one value: items() gives the choices at each opening
-- ({ { value, label, short (the button's text; label when nil), sub (a dim note on the right) }, … }), current() the
-- value picked, pick(value) takes a choice. Refresh shows the current value's text on the button. A second click, a
-- click elsewhere, Escape or hiding the button closes the list.
local menus = 0
function Style.Dropdown(parent, w, items, current, pick, height)
	local b = Style.Button(parent, "", w, nil, nil, height or 20, "chevron", true)
	menus = menus + 1
	local list = CreateFrame("Frame", "CRMenu" .. menus, UIParent)
	list:SetFrameStrata("FULLSCREEN_DIALOG")
	list:SetClampedToScreen(true)
	list:EnableMouse(true)
	list:Hide()
	Style.Shadow(list, 0.5)
	list.ground = Style.Panel(list, list, C.bg, C.edge, 8, "BACKGROUND", 0)
	if UISpecialFrames then table.insert(UISpecialFrames, list:GetName()) end
	-- A click anywhere else closes the list.
	local catcher = CreateFrame("Button", nil, UIParent)
	catcher:SetAllPoints(UIParent)
	catcher:SetFrameStrata("FULLSCREEN")
	catcher:Hide()
	catcher:SetScript("OnClick", function() list:Hide() end)
	list:SetScript("OnHide", function() catcher:Hide() end)
	b:HookScript("OnHide", function() list:Hide() end)

	local ROW, rows = 22, {}
	local function row(i)
		if rows[i] then return rows[i] end
		local r = CreateFrame("Button", nil, list)
		r:SetHeight(ROW)
		r:SetPoint("TOPLEFT", 6, -6 - (i - 1) * ROW)
		r:SetPoint("TOPRIGHT", -6, -6 - (i - 1) * ROW)
		r.hl = Style.Fill(r, C.hover, 1, "BACKGROUND")
		r.hl:Hide()
		r.mark = Style.Icon(r, "check", 11, "gold")
		r.mark:SetPoint("LEFT", 5, 0)
		r.text = Style.Text(r, "GameFontHighlightSmall", nil, "text")
		r.text:SetPoint("LEFT", 22, 0)
		r.text:SetWordWrap(false)
		r.sub = Style.Text(r, "GameFontHighlightSmall", nil, "dim")
		r.sub:SetPoint("RIGHT", -6, 0)
		r.sub:SetJustifyH("RIGHT")
		r:SetScript("OnEnter", function(self) self.hl:Show() end)
		r:SetScript("OnLeave", function(self) self.hl:Hide() end)
		r:SetScript("OnClick", function(self)
			list:Hide()
			pick(self.value)
			b:Refresh()
		end)
		rows[i] = r
		return r
	end
	local function open()
		local all, cur = items(), current()
		local lw = math.max(w, 280)
		list:SetWidth(lw)
		for i, it in ipairs(all) do
			local r = row(i)
			r.value = it.value
			r.sub:SetText(it.sub or "")
			r.text:SetWidth(math.max(40, lw - 12 - 28 - width(r.sub) - 8))
			r.text:SetText(it.label or "")
			r.mark:SetShown(it.value == cur)
			r:Show()
		end
		for i = #all + 1, #rows do rows[i]:Hide() end
		list:SetHeight(12 + #all * ROW)
		list:ClearAllPoints()
		list:SetPoint("TOPRIGHT", b, "BOTTOMRIGHT", 0, -4)
		catcher:Show()
		list:Show()
	end
	b:SetScript("OnClick", function()
		if list:IsShown() then list:Hide() else open() end
	end)
	function b:Refresh()
		local cur, text = current(), nil
		for _, it in ipairs(items()) do
			if it.value == cur then text = it.short or it.label end
		end
		self:SetText(text or "")
	end
	b.list = list
	return b
end

-- IconButton is a round button showing only an icon, muted (or its tint, SetTint) until the mouse is over it (then
-- hoverColor, "text" by default, on a soft round ground).
function Style.IconButton(parent, icon, size, onClick, hoverColor, iconSize)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(size, size)
	b.ground = Style.Round(b, b, C.hover, 1, math.floor(size / 2), "BACKGROUND", 0)
	b.icon = Style.Icon(b, icon, iconSize or math.floor(size * 0.55), "muted", "ARTWORK")
	b.icon:SetPoint("CENTER")
	local tint
	local function paint(self)
		local on = self:IsEnabled()
		local over = on and self:IsMouseOver()
		self.ground:SetShown(over)
		self.icon:SetVertexColor(rgb(over and C[hoverColor or "text"] or C[tint or "muted"], on and 1 or 0.4))
	end
	-- SetIcon changes the icon; SetTint keeps it in a palette colour instead of muted (nil: muted again).
	function b:SetIcon(name)
		self.icon:SetTexture(Style.IconPath(name))
	end
	function b:SetTint(color)
		tint = color
		paint(self)
	end
	b:SetScript("OnEnter", paint)
	b:SetScript("OnLeave", paint)
	b:SetScript("OnEnable", paint)
	b:SetScript("OnDisable", paint)
	if onClick then b:SetScript("OnClick", onClick) end
	paint(b)
	return b
end

-- OverIcon makes an item's icon (a texture) answer the mouse as the button with the item's name does: the same tooltip,
-- the same shift-click.
function Style.OverIcon(icon, link)
	local b = CreateFrame("Button", nil, link:GetParent())
	b:SetAllPoints(icon)
	for _, script in ipairs({ "OnEnter", "OnLeave", "OnClick" }) do
		b:SetScript(script, function(_, ...) link:GetScript(script)(link, ...) end)
	end
	return b
end

-- Tab is a tab of a segmented strip: an icon and a label, muted until SetActive(true) lifts it onto a soft pill in
-- gold.
function Style.Tab(parent, label, w, onClick, icon)
	local t = CreateFrame("Button", nil, parent)
	t:SetSize(w, 26)
	t.pill = Style.Panel(t, t, C.glow, C.gold, 7, "BACKGROUND", 0, 1, 0.35)
	t.hover = Style.Round(t, t, C.hover, 0.7, 7, "BACKGROUND", 2)
	local fs = t:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	fs:SetWordWrap(false)
	t:SetFontString(fs)
	t.icon = Style.Icon(t, icon or "dot", 15, "muted", "OVERLAY")
	-- layout centres the icon and the label together; a label too long for both keeps the tab alone, without the icon.
	local function layout(self)
		local w, full = self:GetWidth(), width(fs)
		local roomy = full <= w - 30
		self.icon:SetShown(roomy)
		local iw = roomy and 21 or 0
		local tw = math.min(full, w - (roomy and 30 or 10))
		local x = math.floor((w - tw - iw) / 2 + 0.5)
		self.icon:ClearAllPoints()
		self.icon:SetPoint("LEFT", self, "LEFT", x, 0)
		fs:ClearAllPoints()
		fs:SetPoint("LEFT", self, "LEFT", x + iw, 0)
		fs:SetWidth(tw + 1)
	end
	local function paint(self)
		local color = self.active and C.gold or (self:IsMouseOver() and C.text or C.muted)
		fs:SetTextColor(rgb(color))
		self.icon:SetVertexColor(rgb(color))
		self.pill:SetShown(self.active and true or false)
		self.hover:SetShown(not self.active and self:IsMouseOver())
	end
	local setText = t.SetText
	function t:SetText(s)
		setText(self, Style.Glyphs(s or ""))
		layout(self)
	end
	function t:SetActive(active)
		self.active = active
		paint(self)
	end
	t:SetScript("OnEnter", paint)
	t:SetScript("OnLeave", paint)
	t:SetScript("OnClick", onClick)
	t:SetText(label)
	t:SetActive(false)
	return t
end

-- Check is a soft checkbox with its label: get() reads the value, set(v) stores it. Refresh() redraws it from get();
-- SetEnabled greys it out.
function Style.Check(parent, label, get, set, w)
	local c = CreateFrame("Button", nil, parent)
	c:SetSize(w or 300, 18)
	local box = CreateFrame("Frame", nil, c)
	box:SetSize(16, 16)
	box:SetPoint("LEFT", 0, 0)
	local panel = Style.Panel(box, box, C.bg, C.edge, 4, "BACKGROUND", 0)
	local mark = Style.Icon(box, "check", 12, "gold", "ARTWORK")
	mark:SetPoint("CENTER", 0, 0)
	local fs = Style.Text(c, "GameFontHighlightSmall")
	fs:SetPoint("LEFT", box, "RIGHT", 8, 0)
	fs:SetPoint("RIGHT", c, "RIGHT", 0, 0)
	fs:SetWordWrap(false)
	fs:SetText(label)
	-- A label too long for one line takes two.
	if width(fs) > (w or 300) - 24 then
		c:SetHeight(28)
		fs:SetWordWrap(true)
		if fs.SetMaxLines then fs:SetMaxLines(2) end
	end
	c.label = fs
	local function paint(self)
		local on, over = self:IsEnabled(), self:IsMouseOver()
		fs:SetTextColor(rgb(on and (over and C.gold or C.text) or C.dim))
		if get() then
			panel:SetColors(C.glow, 1, on and C.gold or C.edge, on and (over and 1 or 0.7) or 0.5)
		else
			panel:SetColors(C.bg, 1, on and over and C.gold or C.edge, on and 1 or 0.5)
		end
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

-- Edit is a soft one-line text field. commit(text) runs on Enter and when the field loses focus; Escape puts back
-- what reset() gives.
function Style.Edit(parent, w, commit, reset)
	local e = CreateFrame("EditBox", nil, parent)
	e:SetSize(w, 24)
	e:SetAutoFocus(false)
	-- The interface's font, not the chat's: a big chat font would not fit the fields.
	e:SetFontObject(GameFontHighlight or GameFontHighlightSmall)
	e:SetTextInsets(9, 9, 0, 0)
	e:SetMaxLetters(200)
	local panel = Style.Panel(e, e, C.bg, C.edge, 6, "BACKGROUND", 0)
	e:SetScript("OnEditFocusGained", function() panel:SetColors(C.bg, 1, C.gold, 1) end)
	e:SetScript("OnEditFocusLost", function(self)
		panel:SetColors(C.bg, 1, C.edge, 1)
		commit(self:GetText())
	end)
	e:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
	e:SetScript("OnEscapePressed", function(self)
		if reset then self:SetText(reset()) end
		self:ClearFocus()
	end)
	return e
end

-- Cards -------------------------------------------------------------------------------------------------------------

-- Info is a small "i" at the right end of a header, or left of anchor, whose tooltip holds a hint.
function Style.Info(header, text, anchor)
	local b = Style.IconButton(header, "info", 18, nil, "gold", 13)
	if anchor then b:SetPoint("RIGHT", anchor, "LEFT", -4, 0) else b:SetPoint("RIGHT", header, "RIGHT", 3, 0) end
	b.text = text
	tooltip(b, function(self, tt)
		tt:AddLine(Style.Glyphs(self.text), C.text[1], C.text[2], C.text[3], true)
	end)
	return b
end

-- Head is a header row w wide: an icon and a gold title, cut where it would run into .right, a muted text at the
-- row's right end. SetText changes the title.
function Style.Head(parent, icon, label, w)
	local h = CreateFrame("Frame", nil, parent)
	h:SetSize(w or Style.CW, 18)
	h.icon = Style.Icon(h, icon, 15, "gold")
	h.icon:SetPoint("LEFT", 0, 0)
	h.right = Style.Text(h, "GameFontHighlightSmall", nil, "muted")
	h.right:SetPoint("RIGHT", 0, 0)
	h.right:SetJustifyH("RIGHT")
	h.label = Style.Text(h, "GameFontNormal", nil, "gold")
	h.label:SetPoint("LEFT", h.icon, "RIGHT", 7, 0)
	h.label:SetPoint("RIGHT", h.right, "LEFT", -6, 0)
	h.label:SetWordWrap(false)
	function h:SetText(s) self.label:SetText(s) end
	function h:GetText() return self.label:GetText() end
	h:SetText(label)
	return h
end

-- Section is a card's header (Head) under anchor (y below it, the next card's place by default; dx when anchor stands
-- that far right of the content's edge), w wide (a column's content by default).
function Style.Section(parent, icon, label, anchor, y, dx, w)
	local h = Style.Head(parent, icon, label, w)
	h:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", -(dx or 0), y or Style.NEXT)
	return h
end

-- Box is a card of a set size: a frame with the card's rounded ground, to hold what is made on it.
function Style.Box(parent, w, h, fill, border, radius)
	local b = CreateFrame("Frame", nil, parent)
	b:SetSize(w, h)
	b.panel = Style.Panel(b, b, fill or C.panel, border or C.line, radius or 8, "BACKGROUND", 1)
	return b
end

-- Label is a muted caption w wide and h high (a form row's name), its text centred vertically.
function Style.Label(parent, s, w, h)
	local fs = Style.Text(parent, "GameFontHighlightSmall", w, "dim")
	fs:SetHeight(h or 24)
	fs:SetJustifyV("MIDDLE")
	fs:SetWordWrap(false)
	fs:SetText(s or "")
	return fs
end

-- Rule is a one pixel line of the cards' border colour across (or, vertical, down) parent; the caller places it.
function Style.Rule(parent, vertical)
	local t = parent:CreateTexture(nil, "BORDER")
	t:SetTexture(WHITE)
	t:SetVertexColor(rgb(C.line))
	if vertical then t:SetWidth(1) else t:SetHeight(1) end
	return t
end

-- Item is an entry of a list to pick from: a soft card that lights up under the mouse and stands gold-edged while
-- SetSelected(true). What it shows is made on it by the caller.
function Style.Item(parent, w, h, onClick)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(w, h)
	b.panel = Style.Panel(b, b, C.panel, C.line, 7, "BACKGROUND", 0)
	local function paint(self)
		if self.selected then
			self.panel:SetColors(C.glow, 1, C.gold, 0.6)
		elseif self:IsMouseOver() then
			self.panel:SetColors(C.hover, 1, C.edge, 1)
		else
			self.panel:SetColors(C.panel, 1, C.line, 1)
		end
	end
	function b:SetSelected(on)
		self.selected = on and true or false
		paint(self)
	end
	b:SetScript("OnEnter", paint)
	b:SetScript("OnLeave", paint)
	if onClick then b:SetScript("OnClick", onClick) end
	paint(b)
	return b
end

-- Entry is an Item of a list column (w wide, 52 high) with three lines: .top (the date, gold) and .tag (a small
-- coloured word at the right), .title, and .sub (a dim line). Set(top, tag, title, sub) fills them.
function Style.Entry(parent, w, onClick)
	local e = Style.Item(parent, w, 52, onClick)
	e.top = Style.Text(e, "GameFontHighlightSmall", nil, "gold")
	e.top:SetPoint("TOPLEFT", 9, -6)
	e.top:SetWordWrap(false)
	e.tag = Style.Text(e, "GameFontHighlightSmall", nil, "muted")
	e.tag:SetPoint("TOPRIGHT", -8, -6)
	e.tag:SetJustifyH("RIGHT")
	e.tag:SetWordWrap(false)
	e.title = Style.Text(e, "GameFontHighlightSmall", w - 18, "text")
	e.title:SetPoint("TOPLEFT", e.top, "BOTTOMLEFT", 0, -3)
	e.title:SetWordWrap(false)
	e.sub = Style.Text(e, "GameFontHighlightSmall", w - 18, "dim")
	e.sub:SetPoint("TOPLEFT", e.title, "BOTTOMLEFT", 0, -3)
	e.sub:SetWordWrap(false)
	function e:Set(top, tag, title, sub)
		self.top:SetText(top or "")
		self.tag:SetText(tag or "")
		self.title:SetText(title or "")
		self.sub:SetText(sub or "")
	end
	return e
end

-- Pane is the head of a view's details, w wide at the top of parent (x, y from its top left): .title (large, gold),
-- under it .info (muted) and a .badge right after the info.
function Style.Pane(parent, w, x, y)
	local p = CreateFrame("Frame", nil, parent)
	p:SetSize(w, 38)
	p:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
	p.title = Style.Text(p, "GameFontNormalLarge", w, "gold")
	p.title:SetPoint("TOPLEFT", 0, 0)
	p.title:SetWordWrap(false)
	p.info = Style.Text(p, "GameFontHighlightSmall", nil, "muted")
	p.info:SetPoint("TOPLEFT", p.title, "BOTTOMLEFT", 0, -5)
	p.info:SetWordWrap(false)
	p.badge = Style.Badge(p)
	p.badge:SetPoint("LEFT", p.info, "RIGHT", 8, 0)
	return p
end

-- Nav is a tab of the window's left column: an icon and a label, muted until SetActive(true) puts it on a soft
-- gold-edged ground.
function Style.Nav(parent, label, w, onClick, icon)
	local t = CreateFrame("Button", nil, parent)
	t:SetSize(w, 28)
	t.pill = Style.Panel(t, t, C.glow, C.gold, 7, "BACKGROUND", 0, 1, 0.35)
	t.hover = Style.Round(t, t, C.hover, 0.7, 7, "BACKGROUND", 2)
	t.icon = Style.Icon(t, icon or "dot", 15, "muted", "OVERLAY")
	t.icon:SetPoint("LEFT", 9, 0)
	local fs = t:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	fs:SetWordWrap(false)
	fs:SetJustifyH("LEFT")
	fs:SetPoint("LEFT", t.icon, "RIGHT", 7, 0)
	fs:SetPoint("RIGHT", t, "RIGHT", -4, 0)
	t:SetFontString(fs)
	local function paint(self)
		local color = self.active and C.gold or (self:IsMouseOver() and C.text or C.muted)
		fs:SetTextColor(rgb(color))
		self.icon:SetVertexColor(rgb(color))
		self.pill:SetShown(self.active and true or false)
		self.hover:SetShown(not self.active and self:IsMouseOver())
	end
	function t:SetActive(active)
		self.active = active
		paint(self)
	end
	t:SetScript("OnEnter", paint)
	t:SetScript("OnLeave", paint)
	t:SetScript("OnClick", onClick)
	t:SetText(Style.Glyphs(label))
	t:SetActive(false)
	return t
end

-- Scroll is a slim mark of where a list scrolled by the mouse wheel stands: a track h high with a thumb.
-- Set(offset, shown, total) moves it; it hides while everything fits.
function Style.Scroll(parent, h)
	local s = CreateFrame("Frame", nil, parent)
	s:SetSize(3, h)
	Style.Fill(s, C.line, 0.6)
	s.thumb = s:CreateTexture(nil, "ARTWORK")
	s.thumb:SetTexture(WHITE)
	s.thumb:SetVertexColor(rgb(C.edge))
	s.thumb:SetWidth(3)
	function s:Set(offset, shown, total)
		if (total or 0) <= (shown or 0) then
			self:Hide()
			return
		end
		local th = math.max(14, math.floor(h * shown / total))
		local y = math.floor((h - th) * math.max(0, math.min(1, offset / (total - shown))))
		self.thumb:SetHeight(th)
		self.thumb:ClearAllPoints()
		self.thumb:SetPoint("TOP", self, "TOP", 0, -y)
		self:Show()
	end
	s:Hide()
	return s
end

-- Card puts a rounded card behind the content from header down to last, whose left edge stands dx right of the
-- header's. The card's textures belong to parent (under its texts; its buttons are frames above them), placed on a
-- frame that follows header and last, so the card grows with what it holds.
function Style.Card(parent, header, last, dx)
	local box = CreateFrame("Frame", nil, parent)
	local px, py = Style.PAD, Style.PADY
	box:SetPoint("TOPLEFT", header, "TOPLEFT", -px, py)
	box:SetPoint("TOPRIGHT", header, "TOPRIGHT", px, py)
	box:SetPoint("BOTTOMLEFT", last, "BOTTOMLEFT", -(dx or 0) - px, -py)
	box.panel = Style.Panel(parent, box, C.panel, C.line, 8, "BACKGROUND", 1)
	return box
end

-- Badge is a soft pill with a dot and a word in a palette colour; Set(color, text) changes it, Set(nil) hides it.
function Style.Badge(parent)
	local b = CreateFrame("Frame", nil, parent)
	b:SetSize(60, 18)
	b.ground = Style.Round(b, b, C.good, 0.14, 9, "BACKGROUND", 3)
	b.dot = Style.Icon(b, "dot", 6, "good", "ARTWORK")
	b.dot:SetPoint("LEFT", 8, 0)
	b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	b.text:SetPoint("LEFT", b.dot, "RIGHT", 5, 0)
	b.text:SetWordWrap(false)
	function b:Set(color, text)
		if not color or not text or text == "" then
			self:Hide()
			return
		end
		local c = C[color] or C.muted
		self.ground:SetColor(c, 0.14)
		self.dot:SetVertexColor(rgb(c))
		self.text:SetTextColor(rgb(c))
		self.text:SetText(text)
		self:SetWidth(math.floor(width(self.text) + 27))
		self:Show()
	end
	b:Hide()
	return b
end

-- Windows ----------------------------------------------------------------------------------------------------------

-- Window makes frame a soft window: a shadow, the rounded ground and border, a title bar with a violet glow, the
-- guild's icon, the title and a muted subtitle (frame.subtitle), a close button, and dragging by the title bar.
-- Escape closes it unless opts.escape is false; opts.moved(frame) is told when the player has dragged it.
function Style.Window(frame, title, opts)
	opts = opts or {}
	frame:SetFrameStrata(opts.strata or "HIGH")
	frame:SetClampedToScreen(true)
	frame:SetMovable(true)
	frame:EnableMouse(true)
	if frame.SetDontSavePosition then frame:SetDontSavePosition(true) end
	Style.Shadow(frame)
	frame.ground = Style.Panel(frame, frame, C.bg, C.line, 10, "BACKGROUND", -7)

	local bar = CreateFrame("Frame", nil, frame)
	bar:SetPoint("TOPLEFT", 1, -1)
	bar:SetPoint("TOPRIGHT", -1, -1)
	bar:SetHeight(Style.BAR)
	bar:EnableMouse(true)
	bar:RegisterForDrag("LeftButton")
	bar:SetScript("OnDragStart", function() frame:StartMoving() end)
	bar:SetScript("OnDragStop", function()
		frame:StopMovingOrSizing()
		if opts.moved then opts.moved(frame) end
	end)
	glow(frame, bar, 9)

	local icon = bar:CreateTexture(nil, "ARTWORK")
	icon:SetTexture(Style.ICON)
	icon:SetSize(24, 24)
	icon:SetPoint("LEFT", 11, 0)
	frame.icon = icon
	local t = Style.Text(bar, "GameFontNormalLarge", nil, "gold")
	t:SetPoint("LEFT", icon, "RIGHT", 9, 0)
	t:SetWordWrap(false)
	t:SetText(title or "")
	frame.title = t
	local sep = Style.Icon(bar, "dot", 4, "dim")
	sep:SetPoint("LEFT", t, "RIGHT", 8, 0)
	local sub = Style.Text(bar, "GameFontHighlight", nil, "muted")
	sub:SetPoint("LEFT", sep, "RIGHT", 8, 0)
	sub:SetWordWrap(false)
	frame.subtitle = sub
	local setSub = sub.SetText
	sub.SetText = function(self, s)
		setSub(self, s)
		sep:SetShown(s ~= nil and s ~= "")
	end
	sub:SetText("")

	local close = Style.IconButton(bar, "close", 24, function() frame:Hide() end, "bad", 12)
	close:SetPoint("RIGHT", -9, 0)
	frame.close = close
	frame.bar = bar
	local name = frame:GetName()
	if opts.escape ~= false and name and UISpecialFrames then table.insert(UISpecialFrames, name) end
	return frame
end

-- Rows is how many rows of a list fit: n as the list had them before 1.17.0, and as many more of rowH as the taller
-- body (Style.EXTRA) holds.
function Style.Rows(n, rowH)
	return n + math.max(0, math.floor(Style.EXTRA / rowH))
end

-- Resizer puts a grip in frame's bottom right corner: dragging it scales the whole window, which keeps its top left
-- corner, from opts.min (0.7) of its size up to opts.max (1.6) or the screen; the window's layout stays as it is, only
-- bigger or smaller. A double-click goes back to its own size. opts.scaled(frame) is told when the size is set.
function Style.Resizer(frame, opts)
	opts = opts or {}
	local g = CreateFrame("Button", nil, frame)
	g:SetSize(20, 20)
	g:SetPoint("BOTTOMRIGHT", -2, 2)
	g:SetFrameLevel((frame:GetFrameLevel() or 0) + 30)
	g.dots = {}
	-- Six dots in a triangle, the corner's grip.
	for _, d in ipairs({ { 4, 4 }, { 9, 4 }, { 14, 4 }, { 4, 9 }, { 9, 9 }, { 4, 14 } }) do
		local t = g:CreateTexture(nil, "OVERLAY")
		t:SetTexture(WHITE)
		t:SetSize(2, 2)
		t:SetPoint("BOTTOMRIGHT", -d[1] + 2, d[2] - 2)
		g.dots[#g.dots + 1] = t
	end
	local function paint(color)
		for _, t in ipairs(g.dots) do t:SetVertexColor(rgb(C[color])) end
	end
	paint("dim")
	local function bounds()
		local w, h = frame:GetWidth(), frame:GetHeight()
		local max = opts.max or 1.6
		if UIParent and UIParent.GetWidth and type(w) == "number" and w > 0 and type(h) == "number" and h > 0 then
			local sw, sh = UIParent:GetWidth(), UIParent:GetHeight()
			if type(sw) == "number" and sw > 0 and type(sh) == "number" and sh > 0 then
				max = math.min(max, sw / w, sh / h)
			end
		end
		return opts.min or 0.7, math.max(opts.min or 0.7, max)
	end
	-- set gives frame the scale, its top left corner where it was on the screen (left, top in pixels).
	local function set(scale, left, top)
		local lo, hi = bounds()
		scale = math.max(lo, math.min(hi, scale))
		frame:SetScale(scale)
		local eff = frame:GetEffectiveScale()
		if type(left) == "number" and type(top) == "number" and type(eff) == "number" and eff > 0 then
			frame:ClearAllPoints()
			frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left / eff, top / eff)
		end
	end
	local function corner()
		local eff, l, t = frame:GetEffectiveScale(), frame:GetLeft(), frame:GetTop()
		if type(eff) ~= "number" or type(l) ~= "number" or type(t) ~= "number" then return nil end
		return l * eff, t * eff
	end
	g:SetScript("OnMouseDown", function(self)
		local x, y = GetCursorPosition()
		local left, top = corner()
		local eff, w, h = frame:GetEffectiveScale(), frame:GetWidth(), frame:GetHeight()
		if type(x) ~= "number" or not left or type(w) ~= "number" or w <= 0 or type(h) ~= "number" or h <= 0 then return end
		local from = { x = x, y = y, left = left, top = top, scale = frame:GetScale() or 1, w = w * eff, h = h * eff }
		self:SetScript("OnUpdate", function()
			local cx, cy = GetCursorPosition()
			if type(cx) ~= "number" then return end
			-- How far the corner went, right and down, as a share of the window's size on the screen.
			local grow = ((from.w + cx - from.x) / from.w + (from.h + from.y - cy) / from.h) / 2
			set(from.scale * grow, from.left, from.top)
		end)
	end)
	local function done(self)
		self:SetScript("OnUpdate", nil)
		if opts.scaled then opts.scaled(frame) end
	end
	g:SetScript("OnMouseUp", done)
	g:SetScript("OnDoubleClick", function(self)
		local left, top = corner()
		set(1, left, top)
		done(self)
	end)
	g:SetScript("OnEnter", function(self)
		paint("gold")
		if opts.tooltip then
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			opts.tooltip(GameTooltip)
			GameTooltip:Show()
		end
	end)
	g:SetScript("OnLeave", function()
		paint("dim")
		GameTooltip:Hide()
	end)
	frame.resizer = g
	return g
end

-- Position is where frame stands, to save: { point, relative, x, y } against UIParent, or nil.
function Style.Position(frame)
	local point, _, relative, x, y = frame:GetPoint(1)
	if type(point) ~= "string" or type(x) ~= "number" or type(y) ~= "number" then return nil end
	return { point = point, relative = type(relative) == "string" and relative or point, x = math.floor(x + 0.5),
		y = math.floor(y + 0.5) }
end

-- Place puts frame where saved (Position's table) says, or at default ({ point, x, y } against UIParent's same point)
-- when nothing usable is saved.
function Style.Place(frame, saved, default)
	frame:ClearAllPoints()
	if type(saved) == "table" and type(saved.point) == "string" and type(saved.x) == "number"
		and type(saved.y) == "number" then
		frame:SetPoint(saved.point, UIParent, type(saved.relative) == "string" and saved.relative or saved.point,
			saved.x, saved.y)
	else
		frame:SetPoint(default[1], UIParent, default[1], default[2], default[3])
	end
end
