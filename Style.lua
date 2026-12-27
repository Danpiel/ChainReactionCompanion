-- The look of the Chain Reaction windows (2.0): a deep violet ground, the picked raid's art behind it, quiet rounded
-- cards, gold for the one main action. The shapes and icons are the addon's own white textures (Media/Soft, Media/Icons,
-- drawn by tools/make_media.js), tinted where used, and the pictures are Media/Art (tools/make_art.py); no Blizzard
-- templates, so the windows look the same with any UI skin. Every window and widget of the addon comes from here.
local ADDON_NAME, addon = ...
local Style = {}
addon.Style = Style

-- The textures are under the addon's own folder, whatever its name (ChainReactionCompanion; before 1.9.0
-- ChronicleCompanionForever).
local MEDIA = "Interface\\AddOns\\" .. ADDON_NAME .. "\\Media\\"
local WHITE = "Interface\\Buttons\\WHITE8X8"
Style.MEDIA = MEDIA
Style.ICON = MEDIA .. "Guild"
Style.ICON_REC = MEDIA .. "GuildRec"

-- The palette, as hex for |c codes and as 0..1 for textures and fonts: grounds from the window to a raised card, texts
-- from the brightest to a caption, gold with the text on it (ink), what is fine, waits or is wrong, soft reserves, and
-- the items' qualities.
Style.HEX = {
	bg = "0c0a16", bar = "120f20", panel = "17132a", card = "141024", raised = "1b1731", field = "0c0a16",
	text = "f3f0fa", soft = "e3def0", muted = "cfc9e0", dim = "aaa3c2",
	gold = "f2c351", pale = "ffe3a1", ink = "241700",
	good = "5fd6ac", mint = "8be8c6", warn = "ffc46b", bad = "ff6b6b", rose = "ff9c93", sr = "8fd6ff",
	epic = "d3a5ff", rare = "6fb2ff", uncommon = "5fe05f", legendary = "ffb04d",
	white = "ffffff", black = "000000",
}
local C = {}
for name, hex in pairs(Style.HEX) do
	C[name] = { tonumber(hex:sub(1, 2), 16) / 255, tonumber(hex:sub(3, 4), 16) / 255, tonumber(hex:sub(5, 6), 16) / 255 }
end
Style.C = C

local function rgb(c, a)
	if type(c) == "string" then c = C[c] end
	return c[1], c[2], c[3], a or 1
end
Style.RGB = rgb

-- Color wraps s in a palette colour for a FontString or the chat.
function Style.Color(name, s)
	return "|cff" .. (Style.HEX[name] or name) .. tostring(s) .. "|r"
end

-- Hex is a colour (0..1) as six hex digits.
function Style.Hex(c)
	return string.format("%02x%02x%02x", math.floor(c[1] * 255 + 0.5), math.floor(c[2] * 255 + 0.5),
		math.floor(c[3] * 255 + 0.5))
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

-- Fonts -------------------------------------------------------------------------------------------------------------

-- The texts are in Inter (Media/Fonts, OFL), the big titles in the game's own font. Inter has no East Asian letters,
-- so those clients keep the game's font everywhere; so does a client that has not read the files yet (it has just
-- started, or they were copied while it ran), until it has. A font file of the game has its client's letters only, so
-- every text has a file per alphabet (UI:Font of LibDanpielUI.lua): Russian names are no boxes on an English client.
local FILES = { text = MEDIA .. "Fonts\\Inter-Regular.ttf", bold = MEDIA .. "Fonts\\Inter-SemiBold.ttf" }
local GAME = { text = "GameFontHighlight", bold = "GameFontHighlight", title = "GameFontNormalLarge" }
local function ownFile(weight)
	local ok, locale = pcall(GetLocale)
	if ok and (locale == "koKR" or locale == "zhCN" or locale == "zhTW") then return end
	return FILES[weight]
end
-- fontFile is the file of a weight the game can draw with now, or nil: the game's own font stands in.
local function fontFile(weight)
	local file = ownFile(weight)
	return file and addon.DanpielUI:FontLoads(file) and file or nil
end

-- SetFont gives a FontString or an EditBox the size and weight ("text", "bold" or "title").
function Style.SetFont(fs, size, weight)
	weight = weight or "text"
	local file, game = ownFile(weight), nil
	if not file then
		local object = _G[GAME[weight]] or GameFontHighlight
		if object and object.GetFont then game = object:GetFont() end
	end
	addon.DanpielUI:Font(fs, size, "", file or game, file ~= nil)
	if fs.SetShadowColor then
		fs:SetShadowColor(0, 0, 0, 0.55)
		fs:SetShadowOffset(0, -1)
	end
end

-- The game's fonts for a Russian client have no "·", "→" or "…" (they come out as boxes), so where they are used the
-- texts get them as small icons, or three dots.
local GLYPHS = {
	{ "\194\183", Style.Inline("dot", 4, "dim") }, -- ·
	{ "\226\134\146", Style.Inline("arrow", 11, "dim") }, -- →
	{ "\226\128\166", "..." }, -- …
}
function Style.Glyphs(s, weight)
	if type(s) ~= "string" or weight and fontFile(weight) then return s end
	for _, g in ipairs(GLYPHS) do s = s:gsub(g[1], g[2]) end
	return s
end

-- Text is a left-justified FontString: its size, a palette colour ("text" by default), its weight, and a width that
-- cuts it (nil: as wide as it is). It stays on one line unless wrap.
function Style.Text(parent, size, color, weight, width, wrap)
	local fs = parent:CreateFontString(nil, "OVERLAY")
	Style.SetFont(fs, size or 14, weight)
	fs:SetJustifyH("LEFT")
	fs:SetTextColor(rgb(color or "text"))
	fs:SetWordWrap(wrap and true or false)
	if width then fs:SetWidth(width) end
	local set = fs.SetText
	fs.SetText = function(self, s) return set(self, Style.Glyphs(s or "", weight or "text")) end
	function fs:SetColor(c, a) self:SetTextColor(rgb(c, a)) end
	return fs
end

-- Width is how wide fs's text is when nothing holds it in.
local function width(fs)
	return (fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth()) or fs:GetStringWidth() or 0
end
Style.Width = width

-- Shapes -----------------------------------------------------------------------------------------------------------

-- Icon is an icon texture on parent, size square, in a palette colour ("muted" by default).
function Style.Icon(parent, name, size, color, layer)
	local t = parent:CreateTexture(nil, layer or "ARTWORK")
	t:SetTexture(Style.IconPath(name))
	t:SetSize(size, size)
	t:SetVertexColor(rgb(color or "muted"))
	return t
end

-- Fill covers rect (parent by default) with a colour; the texture is returned.
function Style.Fill(parent, color, alpha, layer, sublevel, rect)
	local t = parent:CreateTexture(nil, layer or "BACKGROUND", nil, sublevel or 0)
	t:SetTexture(WHITE)
	t:SetVertexColor(rgb(color, alpha))
	if rect ~= false then t:SetAllPoints(rect or parent) end
	return t
end

-- Gradient makes a texture go from one colour at the top to another at the bottom (a flat one where the client cannot).
function Style.Gradient(t, top, topAlpha, bottom, bottomAlpha)
	t:SetTexture(WHITE)
	if CreateColor and t.SetGradient then
		local b, a = C[bottom] or bottom, C[top] or top
		t:SetVertexColor(1, 1, 1, 1)
		t:SetGradient("VERTICAL", CreateColor(b[1], b[2], b[3], bottomAlpha), CreateColor(a[1], a[2], a[3], topAlpha))
	else
		t:SetVertexColor(rgb(bottom, (topAlpha + bottomAlpha) / 2))
	end
end

-- A disk drawn at about two texels a unit for the radius at hand: a quarter of it is a rounded corner.
local function disk(radius)
	if radius <= 5 then return MEDIA .. "Soft\\disk16" end
	if radius <= 11 then return MEDIA .. "Soft\\disk32" end
	return MEDIA .. "Soft\\disk64"
end

local QUARTERS = {
	TOPLEFT = { 0, 0.5, 0, 0.5 }, TOPRIGHT = { 0.5, 1, 0, 0.5 },
	BOTTOMLEFT = { 0, 0.5, 0.5, 1 }, BOTTOMRIGHT = { 0.5, 1, 0.5, 1 },
}
local POINTS = { "TOPLEFT", "TOPRIGHT", "BOTTOMLEFT", "BOTTOMRIGHT" }
local INWARD = { TOPLEFT = { 1, -1 }, TOPRIGHT = { -1, -1 }, BOTTOMLEFT = { 1, 1 }, BOTTOMRIGHT = { -1, 1 } }

-- shape is a set of textures recoloured and shown together.
local function shape(color, alpha)
	local s = { parts = {} }
	function s:SetColor(c, a)
		for _, t in ipairs(self.parts) do t:SetVertexColor(rgb(c, a)) end
	end
	function s:SetShown(shown)
		for _, t in ipairs(self.parts) do t:SetShown(shown and true or false) end
	end
	function s:Finish()
		self:SetColor(color, alpha)
		return self
	end
	return s
end

-- Round paints a rounded rectangle of one colour over rect (any region), as textures of owner on layer and sublevel:
-- four corners cut from a disk, the bands between them and the middle. inset shrinks it on every side. The shape's
-- SetColor recolours it and SetShown shows or hides it.
function Style.Round(owner, rect, color, alpha, radius, layer, sublevel, inset)
	inset, layer, sublevel = inset or 0, layer or "BACKGROUND", sublevel or 0
	local s, at = shape(color, alpha), {}
	for _, point in ipairs(POINTS) do
		local t, q = owner:CreateTexture(nil, layer, nil, sublevel), QUARTERS[point]
		t:SetTexture(disk(radius))
		t:SetTexCoord(q[1], q[2], q[3], q[4])
		t:SetSize(radius, radius)
		t:SetPoint(point, rect, point, INWARD[point][1] * inset, INWARD[point][2] * inset)
		at[point] = t
		s.parts[#s.parts + 1] = t
	end
	local function band(a, aPoint, b, bPoint)
		local t = owner:CreateTexture(nil, layer, nil, sublevel)
		t:SetTexture(WHITE)
		t:SetPoint("TOPLEFT", a, aPoint)
		t:SetPoint("BOTTOMRIGHT", b, bPoint)
		s.parts[#s.parts + 1] = t
	end
	band(at.TOPLEFT, "TOPRIGHT", at.TOPRIGHT, "BOTTOMLEFT")
	band(at.BOTTOMLEFT, "TOPRIGHT", at.BOTTOMRIGHT, "BOTTOMLEFT")
	band(at.TOPLEFT, "BOTTOMLEFT", at.BOTTOMRIGHT, "TOPRIGHT")
	return s:Finish()
end

-- Ring is a rounded outline of rect, one unit thick, or two when bold: Media/Soft/ring<r> and bold<r> hold its corner at
-- two texels a unit for the radii below.
local RINGS = { ring = { 6, 8, 10, 12, 14 }, bold = { 10, 12, 14 } }
function Style.Ring(owner, rect, color, alpha, radius, layer, sublevel, bold)
	layer, sublevel = layer or "BORDER", sublevel or 0
	local kind, thick = bold and "bold" or "ring", bold and 2 or 1
	local r
	for _, have in ipairs(RINGS[kind]) do
		if not r or math.abs(have - radius) < math.abs(r - radius) then r = have end
	end
	local s, k = shape(color, alpha), 2 * r / 32
	local coords = { TOPLEFT = { 0, k, 0, k }, TOPRIGHT = { k, 0, 0, k }, BOTTOMLEFT = { 0, k, k, 0 },
		BOTTOMRIGHT = { k, 0, k, 0 } }
	for _, point in ipairs(POINTS) do
		local t, q = owner:CreateTexture(nil, layer, nil, sublevel), coords[point]
		t:SetTexture(MEDIA .. "Soft\\" .. kind .. r)
		t:SetTexCoord(q[1], q[2], q[3], q[4])
		t:SetSize(r, r)
		t:SetPoint(point, rect, point)
		s.parts[#s.parts + 1] = t
	end
	local function side(a, b, x1, y1, x2, y2, vertical)
		local t = owner:CreateTexture(nil, layer, nil, sublevel)
		t:SetTexture(WHITE)
		t:SetPoint(a, rect, a, x1, y1)
		t:SetPoint(b, rect, b, x2, y2)
		if vertical then t:SetWidth(thick) else t:SetHeight(thick) end
		s.parts[#s.parts + 1] = t
	end
	side("TOPLEFT", "TOPRIGHT", r, 0, -r, 0)
	side("BOTTOMLEFT", "BOTTOMRIGHT", r, 0, -r, 0)
	side("TOPLEFT", "BOTTOMLEFT", 0, -r, 0, r, true)
	side("TOPRIGHT", "BOTTOMRIGHT", 0, -r, 0, r, true)
	return s:Finish()
end

-- Panel is a rounded fill with a rounded outline. SetColors(fill, fillAlpha, border, borderAlpha) recolours it.
function Style.Panel(owner, rect, fill, fillAlpha, border, borderAlpha, radius, sublevel, bold)
	local p = {}
	p.fill = Style.Round(owner, rect, fill, fillAlpha, radius, "BACKGROUND", sublevel or 0)
	p.ring = Style.Ring(owner, rect, border or "white", border and borderAlpha or 0, radius, "BORDER", sublevel or 0, bold)
	function p:SetColors(f, fa, b, ba)
		self.fill:SetColor(f, fa)
		self.ring:SetColor(b, ba)
	end
	function p:SetShown(shown)
		self.fill:SetShown(shown)
		self.ring:SetShown(shown)
	end
	return p
end

-- Mask rounds a picture's corners (Media/Soft/mask), or makes it round with "disk".
function Style.Mask(owner, t, kind)
	if not owner.CreateMaskTexture or not t.AddMaskTexture then return end
	local m = owner:CreateMaskTexture()
	m:SetTexture(MEDIA .. "Soft\\" .. (kind == "disk" and "disk64" or "mask"), "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
	m:SetAllPoints(t)
	t:AddMaskTexture(m)
	return m
end

-- Cover lays a picture over owner (w by h) with its corners rounded by radius, fading as stops say: { { y, alpha }, ... },
-- y from 0 at the top to 1 at the bottom, so what is under it shows through more where the text stands. SetArt(file,
-- left, right, top, bottom) picks the picture and its part; nil takes it away.
function Style.Cover(owner, w, h, radius, stops, layer, sublevel)
	local c = { parts = {} }
	local function alphaAt(y)
		local before = stops[1]
		for _, s in ipairs(stops) do
			if s[1] >= y then
				if s[1] == before[1] then return s[2] end
				return before[2] + (s[2] - before[2]) * (y - before[1]) / (s[1] - before[1])
			end
			before = s
		end
		return before[2]
	end
	local ys, seen = {}, {}
	local function cut(y)
		if not seen[y] then
			seen[y] = true
			ys[#ys + 1] = y
		end
	end
	for _, y in ipairs({ 0, radius, h - radius, h }) do cut(y) end
	for _, s in ipairs(stops) do cut(math.floor(s[1] * h + 0.5)) end
	table.sort(ys)
	local masks = {}
	local function mask(left, top)
		local key = (top and "TOP" or "BOTTOM") .. (left and "LEFT" or "RIGHT")
		if not masks[key] and owner.CreateMaskTexture then
			local m = owner:CreateMaskTexture()
			m:SetTexture(MEDIA .. "Soft\\disk64", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
			m:SetSize(2 * radius, 2 * radius)
			m:SetPoint(key, owner, key)
			masks[key] = m
		end
		return masks[key]
	end
	local xs = { 0, radius, w - radius, w }
	for i = 1, #ys - 1 do
		local y0, y1 = ys[i], ys[i + 1]
		for j = 1, 3 do
			local t = owner:CreateTexture(nil, layer or "BACKGROUND", nil, sublevel or 0)
			t:SetPoint("TOPLEFT", owner, "TOPLEFT", xs[j], -y0)
			t:SetSize(xs[j + 1] - xs[j], y1 - y0)
			local part = { t = t, x0 = xs[j] / w, x1 = xs[j + 1] / w, y0 = y0 / h, y1 = y1 / h, show = true }
			if j ~= 2 and (y1 <= radius or y0 >= h - radius) then
				local m = mask(j == 1, y1 <= radius)
				if m and t.AddMaskTexture then t:AddMaskTexture(m) else part.show = false end
			end
			c.parts[#c.parts + 1] = part
		end
	end
	function c:SetArt(file, left, right, top, bottom)
		left, right, top, bottom = left or 0, right or 1, top or 0, bottom or 1
		for _, p in ipairs(self.parts) do
			p.t:SetShown(file ~= nil and p.show)
			if file then
				p.t:SetTexture(file)
				p.t:SetTexCoord(left + (right - left) * p.x0, left + (right - left) * p.x1, top + (bottom - top) * p.y0,
					top + (bottom - top) * p.y1)
				local a, b = alphaAt(p.y0), alphaAt(p.y1)
				if CreateColor and p.t.SetGradient then
					p.t:SetGradient("VERTICAL", CreateColor(1, 1, 1, b), CreateColor(1, 1, 1, a))
				else
					p.t:SetVertexColor(1, 1, 1, (a + b) / 2)
				end
			end
		end
	end
	c:SetArt(nil)
	return c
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

-- Tooltips --------------------------------------------------------------------------------------------------------------

-- Tooltip shows what fn(owner, GameTooltip) writes while the mouse is over owner.
function Style.Tooltip(owner, fn)
	owner:HookScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		fn(self, GameTooltip)
		GameTooltip:Show()
	end)
	owner:HookScript("OnLeave", function() GameTooltip:Hide() end)
end

-- Hint is a tooltip of one text (or what the text function gives): a title in white, then an explanation.
function Style.Hint(owner, title, text)
	Style.Tooltip(owner, function(_, tt)
		local head, body = title, text
		if type(head) == "function" then head, body = head() end
		tt:AddLine(Style.Glyphs(head or ""), 1, 1, 1, true)
		if body and body ~= "" then tt:AddLine(Style.Glyphs(body), C.muted[1], C.muted[2], C.muted[3], true) end
	end)
end

-- Buttons ----------------------------------------------------------------------------------------------------------

-- The looks of a button: fill, border and text, idle and under the mouse.
local LOOKS = {
	plain = { fill = "white", fa = 0.07, border = "white", ba = 0.16, text = "text", hfa = 0.13, hba = 0.3 },
	gold = { fill = "gold", fa = 1, border = "gold", ba = 1, text = "ink", hover = "pale", hfa = 1, hba = 1 },
	line = { fill = "gold", fa = 0, border = "gold", ba = 0.6, text = "gold", hfa = 0.12, hba = 1 },
	bad = { fill = "bad", fa = 0.12, border = "bad", ba = 0.6, text = "rose", hfa = 0.22, hba = 1 },
	good = { fill = "good", fa = 0.14, border = "good", ba = 0.35, text = "mint", hfa = 0.14, hba = 0.35 },
	ghost = { fill = "white", fa = 0, border = "white", ba = 0, text = "muted", hfa = 0.08, hba = 0 },
}

-- Button is a rounded button with an optional icon before its text, or after it when iconAfter. kind is one of LOOKS:
-- "gold" is the main action of a page, "line" a smaller one in gold. Without w it is as wide as its text. The game's own
-- SetText, SetEnabled and SetShown work on it; SetLook(kind) and SetIcon(name, after) change it later.
function Style.Button(parent, label, w, h, onClick, kind, icon, iconAfter)
	local b = CreateFrame("Button", nil, parent)
	h = h or 36
	local fit = not w
	b:SetSize(w or 60, h)
	b.panel = Style.Panel(b, b, "white", 0, "white", 0, h >= 32 and 8 or 6)
	local fs = Style.Text(b, h >= 32 and 14 or 13, "text", kind == "plain" and "text" or "bold")
	b:SetFontString(fs)
	b.label = fs
	local isz = h >= 40 and 17 or h >= 30 and 15 or 13
	b.icon = Style.Icon(b, icon or "dot", isz, "text", "OVERLAY")
	b.icon:SetShown(icon ~= nil)
	local look = LOOKS[kind or "plain"]
	b.kind, b.after = kind or "plain", iconAfter
	local pressed, over = 0, false
	local pad = h >= 32 and 14 or 10

	-- layout centres the icon and the text together; a text too long for the button is cut.
	local function layout()
		local iw = b.icon:IsShown() and isz or 0
		local gap = iw > 0 and fs.text ~= "" and 7 or 0
		local tw = math.ceil(width(fs))
		if fit then b:SetWidth(tw + iw + gap + 2 * pad) end
		local bw = b:GetWidth() or 0
		tw = math.min(tw, math.max(8, bw - iw - gap - 10))
		local x = math.floor((bw - tw - iw - gap) / 2 + 0.5)
		fs:ClearAllPoints()
		b.icon:ClearAllPoints()
		if b.after then
			fs:SetPoint("LEFT", b, "LEFT", x, -pressed)
			b.icon:SetPoint("LEFT", b, "LEFT", x + tw + gap, -pressed)
		else
			b.icon:SetPoint("LEFT", b, "LEFT", x, -pressed)
			fs:SetPoint("LEFT", b, "LEFT", x + iw + gap, -pressed)
		end
		fs:SetWidth(tw + 2)
	end
	b.Layout = layout

	local function paint()
		local on = b:IsEnabled()
		local fill = over and on and look.hover or look.fill
		b.panel:SetColors(fill, (over and on and look.hfa or look.fa) * (on and 1 or 0.35), look.border,
			(over and on and look.hba or look.ba) * (on and 1 or 0.35))
		fs:SetTextColor(rgb(on and look.text or look.text == "ink" and "ink" or "dim", on and 1 or 0.6))
		b.icon:SetVertexColor(rgb(on and look.text or look.text == "ink" and "ink" or "dim", on and 1 or 0.5))
	end

	function b:SetText(s)
		fs.text = s or ""
		fs:SetText(fs.text)
		layout()
	end
	function b:GetText() return fs.text end
	function b:SetLook(k)
		self.kind = LOOKS[k] and k or "plain"
		if look == LOOKS[self.kind] then return end
		look = LOOKS[self.kind]
		paint()
	end
	function b:SetIcon(name, after)
		if after ~= nil then self.after = after end
		if name then self.icon:SetTexture(Style.IconPath(name)) end
		self.icon:SetShown(name ~= nil)
		layout()
	end
	b:SetScript("OnEnter", function() over = true paint() end)
	b:SetScript("OnLeave", function() over = false paint() end)
	b:SetScript("OnHide", function() over = false pressed = 0 paint() end)
	b:SetScript("OnEnable", paint)
	b:SetScript("OnDisable", paint)
	b:SetScript("OnMouseDown", function()
		if b:IsEnabled() then pressed = 1 layout() end
	end)
	b:SetScript("OnMouseUp", function() pressed = 0 layout() end)
	if onClick then b:SetScript("OnClick", function(self, ...) onClick(self, ...) end) end
	b:SetText(label or "")
	paint()
	return b
end

-- IconButton shows only an icon: on a card of its own (boxed), or bare until the mouse is over it. SetIcon changes it,
-- SetTint gives it a palette colour.
function Style.IconButton(parent, icon, size, onClick, title, boxed)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(size, size)
	b.panel = Style.Panel(b, b, boxed and "bg" or "white", boxed and 0.55 or 0, "white", boxed and 0.16 or 0, 8)
	b.icon = Style.Icon(b, icon, math.floor(size * 0.48 + 0.5), "muted", "OVERLAY")
	b.icon:SetPoint("CENTER")
	local tint, over = "muted", false
	local function paint()
		local on = b:IsEnabled()
		b.panel:SetColors(boxed and not over and "bg" or "white", over and on and 0.12 or boxed and 0.55 or 0, "white",
			boxed and (over and 0.3 or 0.16) or 0)
		b.icon:SetVertexColor(rgb(over and on and tint == "muted" and "text" or tint, on and 1 or 0.4))
	end
	function b:SetIcon(name) self.icon:SetTexture(Style.IconPath(name)) end
	function b:SetTint(color)
		tint = color or "muted"
		paint()
	end
	b:SetScript("OnEnter", function() over = true paint() end)
	b:SetScript("OnLeave", function() over = false paint() end)
	b:SetScript("OnHide", function() over = false paint() end)
	b:SetScript("OnEnable", paint)
	b:SetScript("OnDisable", paint)
	if onClick then b:SetScript("OnClick", onClick) end
	if title then Style.Hint(b, title) end
	paint()
	return b
end

-- Pick is a card that is picked by a click: quiet, lit under the mouse, gold-edged while SetPicked(true). What it shows
-- is made on it by the caller. bold gives it the thicker edge.
function Style.Pick(parent, w, h, onClick, radius, bold)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(w, h)
	b.panel = Style.Panel(b, b, "white", 0.04, "white", 0.1, radius or 10, 0, bold)
	b.rest, b.edge = 0.04, 0.1
	local over = false
	local function paint()
		if b.picked then
			b.panel:SetColors("gold", 0.13, "gold", 1)
		else
			b.panel:SetColors(b.ground or "white", b.rest + (over and b:IsEnabled() and 0.06 or 0), "white",
				b.edge + (over and b:IsEnabled() and 0.15 or 0))
		end
	end
	function b:SetPicked(on)
		self.picked = on and true or false
		paint()
	end
	-- SetGround is the card's own colour while it is not picked.
	function b:SetGround(color, alpha, edge)
		self.ground, self.rest, self.edge = color, alpha, edge or self.edge
		paint()
	end
	b:SetScript("OnEnter", function() over = true paint() end)
	b:SetScript("OnLeave", function() over = false paint() end)
	b:SetScript("OnHide", function() over = false paint() end)
	if onClick then b:SetScript("OnClick", onClick) end
	paint()
	return b
end

-- Switch is a sliding switch: get() reads the value, set(v) stores it. Refresh() redraws it. small is the size beside a
-- text; label (then) is that text, part of what is clicked.
function Style.Switch(parent, get, set, small, label)
	local w, h = small and 32 or 42, small and 18 or 24
	local c = CreateFrame("Button", nil, parent)
	c:SetSize(w, h)
	local pill = CreateFrame("Frame", nil, c)
	pill:SetSize(w, h)
	pill:SetPoint("LEFT")
	local ground = Style.Round(pill, pill, "white", 0.2, h / 2, "BACKGROUND")
	local knob = pill:CreateTexture(nil, "ARTWORK")
	knob:SetTexture(MEDIA .. "Soft\\disk64")
	knob:SetSize(h - 6, h - 6)
	if label then
		c.label = Style.Text(c, 13, "muted")
		c.label:SetPoint("LEFT", pill, "RIGHT", 8, 0)
		c.label:SetText(label)
		c:SetWidth(w + 10 + math.ceil(width(c.label)))
	end
	function c:Refresh()
		local on = get() and true or false
		self.on = on
		ground:SetColor(on and (self:IsEnabled() and "gold" or "dim") or "white", on and 0.9 or 0.2)
		knob:ClearAllPoints()
		knob:SetPoint(on and "RIGHT" or "LEFT", on and -3 or 3, 0)
		self:SetAlpha(self:IsEnabled() and 1 or 0.5)
	end
	c:SetScript("OnClick", function(self)
		set(not get())
		self:Refresh()
	end)
	c:SetScript("OnEnable", c.Refresh)
	c:SetScript("OnDisable", c.Refresh)
	c:Refresh()
	return c
end

-- Chip is a small button that is on or off: gold while on.
function Style.Chip(parent, label, get, set, h)
	local c
	c = Style.Button(parent, label, nil, h or 32, function()
		set(not get())
		c:Refresh()
	end, "plain")
	function c:Refresh()
		self.on = get() and true or false
		self:SetLook(self.on and "gold" or "plain")
	end
	c:Refresh()
	return c
end

-- Edit is a one-line text field. commit(text) runs on Enter and when the field loses focus; Escape puts back what
-- reset() gives. ghost is the text shown while it is empty.
function Style.Edit(parent, w, h, commit, reset, ghost)
	local e = CreateFrame("EditBox", nil, parent)
	e:SetSize(w, h or 34)
	e:SetAutoFocus(false)
	Style.SetFont(e, 14)
	e:SetTextColor(rgb("text"))
	e:SetTextInsets(11, 11, 0, 0)
	e:SetMaxLetters(200)
	local panel = Style.Panel(e, e, "field", 1, "white", 0.18, 8)
	local hint = Style.Text(e, 13, "dim", nil, w - 22)
	hint:SetPoint("LEFT", 11, 0)
	hint:SetText(ghost or "")
	e.ghost = hint
	local function ghosts() hint:SetShown((e:GetText() or "") == "" and not e:HasFocus()) end
	e.Ghost = ghosts
	e:SetScript("OnEditFocusGained", function()
		panel:SetColors("field", 1, "gold", 1)
		hint:Hide()
	end)
	e:SetScript("OnEditFocusLost", function(self)
		panel:SetColors("field", 1, "white", 0.18)
		ghosts()
		if commit then commit(self:GetText()) end
	end)
	e:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
	e:SetScript("OnEscapePressed", function(self)
		if reset then self:SetText(reset()) end
		self:ClearFocus()
	end)
	e:SetScript("OnTextSet", ghosts)
	ghosts()
	return e
end

-- Blocks ----------------------------------------------------------------------------------------------------------------

-- Card is a frame on a rounded ground dark enough to read on over the art.
function Style.Card(parent, w, h, alpha, radius)
	local f = CreateFrame("Frame", nil, parent)
	f:SetSize(w or 100, h or 100)
	f.panel = Style.Panel(f, f, "card", alpha or 0.88, "white", 0.1, radius or 12)
	return f
end

-- Rule is a one pixel line across parent; the caller places it.
function Style.Rule(parent, alpha)
	local t = parent:CreateTexture(nil, "BORDER")
	t:SetTexture(WHITE)
	t:SetVertexColor(rgb("white", alpha or 0.09))
	t:SetHeight(1)
	return t
end

-- Scroll is an area whose content (.child, as wide as the area less the bar's place) is moved by the mouse wheel. The
-- caller sizes the area and says how high the content is: SetContent(h). A slim bar shows where it stands while the
-- content is higher than the area; dragging is not needed for lists this long.
local WHEEL = 48
function Style.Scroll(parent, w, h)
	local s = CreateFrame("ScrollFrame", nil, parent)
	s:SetSize(w, h)
	s.child = CreateFrame("Frame", nil, s)
	s.child:SetSize(w - 8, h)
	s:SetScrollChild(s.child)
	s:EnableMouseWheel(true)
	s.bar = CreateFrame("Frame", nil, s)
	s.bar:SetWidth(3)
	s.bar:SetPoint("TOPRIGHT", 0, 0)
	s.bar:SetPoint("BOTTOMRIGHT", 0, 0)
	Style.Fill(s.bar, "white", 0.08)
	s.thumb = Style.Fill(s.bar, "white", 0.35, "ARTWORK", 0, false)
	s.thumb:SetWidth(3)
	s.at, s.content, s.high = 0, h, h
	function s:Go(y)
		local most = math.max(0, self.content - self.high)
		self.at = math.max(0, math.min(most, y))
		self:SetVerticalScroll(self.at)
		self.bar:SetShown(most > 0)
		if most > 0 then
			local th = math.max(18, self.high * self.high / self.content)
			self.thumb:SetHeight(th)
			self.thumb:ClearAllPoints()
			self.thumb:SetPoint("TOP", self.bar, "TOP", 0, -(self.high - th) * self.at / most)
		end
	end
	function s:SetContent(content)
		self.content = content
		self.child:SetHeight(math.max(1, content))
		self:Go(self.at)
	end
	function s:Resize(nw, nh)
		self:SetSize(nw, nh)
		self.high = nh
		self.child:SetWidth(nw - 8)
		self:Go(self.at)
	end
	s:SetScript("OnMouseWheel", function(self, delta) self:Go(self.at - delta * WHEEL) end)
	s:Go(0)
	return s
end

-- Pool gives the i-th widget of a list, made by make(i) when it is first needed; Rest(n) hides those after n.
function Style.Pool(make)
	local p = { all = {} }
	function p:Get(i)
		if not self.all[i] then self.all[i] = make(i) end
		self.all[i]:Show()
		return self.all[i]
	end
	function p:Rest(n)
		for i = n + 1, #self.all do self.all[i]:Hide() end
	end
	return p
end

-- Characters and items -----------------------------------------------------------------------------------------------

-- ClassColor is a class's colour (0..1) by its file name; the text's colour for an unknown one.
function Style.ClassColor(class)
	local c = class and (CUSTOM_CLASS_COLORS or RAID_CLASS_COLORS or {})[class]
	if type(c) == "table" and type(c.r) == "number" then return { c.r, c.g, c.b } end
	return C.text
end

function Style.ClassText(name, class)
	return "|cff" .. Style.Hex(Style.ClassColor(class)) .. tostring(name) .. "|r"
end

-- ClassIcon is a class's icon from the game's sheet, size square; Set(class) picks it.
local CLASSES = "Interface\\GLUES\\CHARACTERCREATE\\UI-CHARACTERCREATE-CLASSES"
function Style.ClassIcon(parent, size)
	local t = parent:CreateTexture(nil, "ARTWORK")
	t:SetSize(size, size)
	Style.Mask(parent, t)
	function t:Set(class)
		local q = class and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[class]
		self:SetShown(q ~= nil)
		if q then
			self:SetTexture(CLASSES)
			-- A little inside: the sheet's cells have borders.
			local dx, dy = (q[2] - q[1]) * 0.07, (q[4] - q[3]) * 0.07
			self:SetTexCoord(q[1] + dx, q[2] - dx, q[3] + dy, q[4] - dy)
		end
	end
	return t
end

-- Person is a row for a character, w wide: the class's icon, the name in the class's colour, a note after it. Set takes
-- { name, class, note, noteColor }; what stands at the right (a button) takes room from the note: right is its width.
function Style.Person(parent, w, h, right)
	local r = CreateFrame("Frame", nil, parent)
	h = h or 28
	r:SetSize(w, h)
	r.icon = Style.ClassIcon(r, math.min(22, h - 6))
	r.icon:SetPoint("LEFT", 0, 0)
	r.name = Style.Text(r, 14, "text", "bold")
	r.name:SetPoint("LEFT", 30, 0)
	r.note = Style.Text(r, 12, "dim")
	function r:Set(p)
		self.icon:Set(p.class)
		local room = self:GetWidth() - 30 - (right or 0)
		self.name:SetText(p.name or "")
		self.name:SetTextColor(rgb(Style.ClassColor(p.class)))
		local nw = math.min(room, math.ceil(width(self.name)) + 1)
		self.name:SetWidth(nw)
		self.note:ClearAllPoints()
		self.note:SetPoint("LEFT", self, "LEFT", 30 + nw + 8, 0)
		-- A note that does not fit whole is left out; one of weight (in a colour of its own) is cut short.
		local left = math.max(1, room - nw - 8)
		self.note:SetWidth(0)
		self.note:SetText(p.note or "")
		if left < 24 or width(self.note) > left and (p.noteColor or "dim") == "dim" then self.note:SetText("") end
		self.note:SetWidth(left)
		self.note:SetTextColor(rgb(p.noteColor or "dim"))
		self.person = p
	end
	return r
end

local QUALITY = { [0] = "dim", [1] = "text", [2] = "uncommon", [3] = "rare", [4] = "epic", [5] = "legendary" }
-- QualityColor names the palette's colour of an item quality (epic when it is not known: raid loot).
function Style.QualityColor(q)
	return QUALITY[q or 4] or "epic"
end

-- ItemIcon is an item's icon, size square with rounded corners. Set(id) picks it.
function Style.ItemIcon(parent, size)
	local t = parent:CreateTexture(nil, "ARTWORK")
	t:SetSize(size, size)
	Style.Mask(parent, t)
	function t:Set(id)
		local get = C_Item and C_Item.GetItemIconByID or GetItemIcon
		local ok, icon = pcall(get, id)
		self:SetTexture(ok and icon or "Interface\\Icons\\INV_Misc_QuestionMark")
		self:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	end
	return t
end

-- ItemHover shows an item's tooltip while the mouse is over b, and lets a shift- or ctrl-click on it link or try on the
-- item: get() gives { id, link }. It returns whether a click was such a one: HandleModifiedItemClick took it.
function Style.ItemHover(b, get)
	b:HookScript("OnEnter", function(self)
		local it = get()
		if not it or not it.id then return end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		pcall(GameTooltip.SetHyperlink, GameTooltip, it.link or "item:" .. it.id)
		GameTooltip:Show()
	end)
	b:HookScript("OnLeave", function() GameTooltip:Hide() end)
	function b:ModifiedClick()
		local it = get()
		if not it or not it.link or not IsModifiedClick or not IsModifiedClick() then return false end
		if HandleModifiedItemClick then HandleModifiedItemClick(it.link) end
		return true
	end
	return b
end

-- Windows ----------------------------------------------------------------------------------------------------------

-- Frame makes frame a window: its place in front, dragging by .bar (a strip on top, barHeight high), the shadow, the
-- rounded ground, and Escape closing it unless opts.escape is false. opts.moved(frame) is told when it was dragged. The
-- bar catches the mouse: buttons on it have to be its children, or it takes their clicks.
function Style.Frame(frame, barHeight, opts)
	opts = opts or {}
	frame:SetFrameStrata(opts.strata or "HIGH")
	frame:SetClampedToScreen(true)
	frame:SetMovable(true)
	frame:EnableMouse(true)
	if frame.SetToplevel then frame:SetToplevel(true) end
	if frame.SetDontSavePosition then frame:SetDontSavePosition(true) end
	Style.Shadow(frame)
	frame.ground = Style.Round(frame, frame, "bg", 1, 14, "BACKGROUND", -7)
	frame.edge = Style.Ring(frame, frame, "white", 0.15, 14, "BORDER", 7)
	local bar = CreateFrame("Frame", nil, frame)
	bar:SetPoint("TOPLEFT")
	bar:SetPoint("TOPRIGHT")
	bar:SetHeight(barHeight)
	bar:EnableMouse(true)
	bar:RegisterForDrag("LeftButton")
	bar:SetScript("OnDragStart", function() frame:StartMoving() end)
	bar:SetScript("OnDragStop", function()
		frame:StopMovingOrSizing()
		if opts.moved then opts.moved(frame) end
	end)
	frame.bar = bar
	local name = frame:GetName()
	if opts.escape ~= false and name and UISpecialFrames then table.insert(UISpecialFrames, name) end
	return frame
end

-- Window is a Frame with the common title bar: the guild's icon, the title (.title) and a close button (.close). The
-- buttons the caller adds stand left of it, from .tools (their right end) on.
Style.BAR = 48
function Style.Window(frame, title, opts)
	Style.Frame(frame, Style.BAR, opts)
	local bar = frame.bar
	local ground = CreateFrame("Frame", nil, frame)
	ground:SetPoint("TOPLEFT", 1, -1)
	ground:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", -1, 14)
	-- The bar's ground is round at the top only: the strip under it is square.
	Style.Round(frame, ground, "bar", 1, 13, "BACKGROUND", -6)
	local low = Style.Fill(frame, "bar", 1, "BACKGROUND", -5, false)
	low:SetPoint("TOPLEFT", ground, "BOTTOMLEFT", 0, 14)
	low:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", -1, 0)
	local rule = Style.Rule(bar)
	rule:SetPoint("BOTTOMLEFT", 1, 0)
	rule:SetPoint("BOTTOMRIGHT", -1, 0)
	local icon = bar:CreateTexture(nil, "ARTWORK")
	icon:SetTexture(Style.ICON)
	icon:SetSize(26, 26)
	icon:SetPoint("LEFT", 14, 0)
	frame.icon = icon
	frame.title = Style.Text(bar, 20, "text", "title")
	frame.title:SetPoint("LEFT", icon, "RIGHT", 10, 0)
	frame.title:SetText(title or "")
	frame.close = Style.IconButton(bar, "close", 30, function() frame:Hide() end, addon.L.CLOSE)
	frame.close:SetPoint("RIGHT", -10, 0)
	return frame
end

-- Dialog is a card over a window, w by h, with a title and a close button; the window behind it is dimmed and a click
-- there closes it. .body is where the caller builds: its top left is the content's.
function Style.Dialog(parent, w, h, title)
	local d = CreateFrame("Button", nil, parent)
	d:SetAllPoints(parent)
	d:SetFrameLevel((parent:GetFrameLevel() or 0) + 40)
	Style.Round(d, d, "black", 0.6, 14, "BACKGROUND")
	d:SetScript("OnClick", function(self) self:Hide() end)
	local card = CreateFrame("Frame", nil, d)
	card:SetSize(w, h)
	card:SetPoint("CENTER")
	card:EnableMouse(true)
	Style.Shadow(card)
	Style.Panel(card, card, "panel", 1, "white", 0.18, 14)
	d.card = card
	d.title = Style.Text(card, 24, "text", "title", w - 80)
	d.title:SetPoint("TOPLEFT", 20, -16)
	d.title:SetText(title or "")
	d.close = Style.IconButton(card, "close", 30, function() d:Hide() end, addon.L.CLOSE)
	d.close:SetPoint("TOPRIGHT", -12, -12)
	d.body = CreateFrame("Frame", nil, card)
	d.body:SetPoint("TOPLEFT", 20, -58)
	d.body:SetPoint("BOTTOMRIGHT", -20, 18)
	d:Hide()
	return d
end

-- Menu is a list that opens under a button of window (one of a time each): Open(anchor, choices, picked, pick) shows
-- the choices ({ value, label, sub }), the picked one in gold, and calls pick(value) for a click on one; a click
-- anywhere else in the window closes it.
function Style.Menu(window, w)
	local veil = CreateFrame("Button", nil, window)
	veil:SetAllPoints(window)
	veil:SetFrameLevel((window:GetFrameLevel() or 0) + 60)
	veil:SetScript("OnClick", function(self) self:Hide() end)
	veil:Hide()
	local box = CreateFrame("Frame", nil, veil)
	box:EnableMouse(true)
	Style.Shadow(box)
	Style.Panel(box, box, "panel", 1, "white", 0.2, 10)
	box.scroll = Style.Scroll(box, w - 12, 10)
	box.scroll:SetPoint("TOPLEFT", 6, -6)
	local rows = Style.Pool(function()
		local b = Style.Pick(box.scroll.child, w - 20, 42, function(self)
			veil:Hide()
			veil.pick(self.value)
		end, 8)
		b:SetGround("white", 0, 0)
		b.label = Style.Text(b, 14, "text", "bold", w - 44)
		b.sub = Style.Text(b, 12, "dim", nil, w - 44)
		return b
	end)
	function veil:Open(anchor, choices, picked, pick)
		if self:IsShown() then return self:Hide() end
		self.pick = pick
		for i, c in ipairs(choices) do
			local b = rows:Get(i)
			b.value = c.value
			b.label:SetText(c.label)
			b.sub:SetText(c.sub or "")
			b.label:ClearAllPoints()
			b.sub:ClearAllPoints()
			b.label:SetPoint("LEFT", 12, c.sub and 8 or 0)
			b.sub:SetPoint("LEFT", 12, -9)
			b:SetPicked(c.value == picked)
			b:ClearAllPoints()
			b:SetPoint("TOPLEFT", 0, -(i - 1) * 44)
		end
		rows:Rest(#choices)
		local h = math.min(8, #choices) * 44 - 2
		box:SetSize(w, h + 12)
		box.scroll:Resize(w - 12, h)
		box.scroll:SetContent(#choices * 44 - 2)
		box:ClearAllPoints()
		box:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -6)
		self:Show()
	end
	veil.rows = rows
	return veil
end

-- Confirm makes a button ask before it acts: the first click turns its text into ask for three seconds, a second one in
-- that time runs act.
function Style.Confirm(b, ask, act)
	local label, look, armed
	local function rest()
		if not armed then return end
		armed = nil
		b:SetText(label)
		b:SetLook(look)
	end
	b:SetScript("OnClick", function()
		if armed then
			rest()
			return act()
		end
		label, look = b:GetText(), b.kind or "plain"
		armed = {}
		local mine = armed
		b:SetText(ask)
		b:SetLook("bad")
		if C_Timer and C_Timer.After then
			C_Timer.After(3, function() if armed == mine then rest() end end)
		end
	end)
	b:HookScript("OnHide", rest)
	return b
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
