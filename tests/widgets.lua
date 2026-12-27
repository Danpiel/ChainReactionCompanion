-- A mock of the client's widgets that knows where they are: sizes and anchors are resolved to rectangles as the game
-- does it, texts have a width (by the fonts' own advances where W.advances has them, a rough one else), frames have
-- levels, scripts run. test_smoke.lua drives the addon's windows on it and checks their layout (W.Faults), and
-- tools/preview.lua draws them. A method nobody wrote here does nothing: the client's widget API is large.
local W = { all = {}, advances = nil }

local gen = 0 -- counts the changes of geometry: a rectangle is worked out once for each
local methods = {}
W.methods = methods

local function new(kind, name, parent)
	local w = { widget = kind, name = name, parent = parent, shown = true, scripts = {}, events = {}, text = "", points = {},
		alpha = 1, scale = 1, children = {}, regions = {}, masks = {}, serial = #W.all + 1 }
	setmetatable(w, { __index = function(_, k)
		-- (a field the addon has not set is nothing: the client's methods start with a capital)
		return methods[k] or type(k) == "string" and k:find("^%u") and function() end or nil
	end })
	W.all[#W.all + 1] = w
	if name then _G[name] = w end
	return w
end

function W.Frame(kind, name, parent)
	local w = new(kind or "Frame", name, parent)
	w.frame = true
	w.mouse = kind == "Button" or kind == "EditBox" or kind == "CheckButton" or kind == "Slider"
	if parent then table.insert(parent.children, w) end
	gen = gen + 1
	return w
end

local function region(self, kind, layer, sub)
	local w = new(kind, nil, self)
	w.layer, w.sub = layer or "ARTWORK", sub or 0
	table.insert(self.regions, w)
	gen = gen + 1
	return w
end
function methods:CreateTexture(_, layer, _, sub) return region(self, "Texture", layer, sub) end
function methods:CreateFontString(_, layer) return region(self, "FontString", layer or "OVERLAY") end
function methods:CreateMaskTexture() return region(self, "MaskTexture") end
function methods:AddMaskTexture(m) table.insert(self.masks, m) end

-- Scripts and events ---------------------------------------------------------------------------------------------------

-- (a script of the mouse's makes a frame catch the mouse, as in the game)
local MOUSE = { OnMouseDown = true, OnMouseUp = true, OnEnter = true, OnLeave = true }
function methods:SetScript(k, fn)
	self.scripts[k] = fn
	if fn and MOUSE[k] then self.mouse = true end
end
function methods:EnableMouse(on) self.mouse = on and true or false end
function methods:IsMouseEnabled() return self.mouse or false end
function methods:GetScript(k) return self.scripts[k] end
function methods:HasScript() return true end
function methods:HookScript(k, fn)
	local old = self.scripts[k]
	self.scripts[k] = function(...) if old then old(...) end fn(...) end
end
function methods:RegisterEvent(e) self.events[e] = true end
function methods:UnregisterEvent(e) self.events[e] = nil end
function methods:IsEventRegistered(e) return self.events[e] == true end

local function visible(w)
	while w do
		if not w.shown then return false end
		w = rawget(w, "parent")
	end
	return true
end
-- told runs a script on w and what is in it, for those that are on screen.
local function told(w, script)
	if w.scripts[script] then w.scripts[script](w) end
	for _, c in ipairs(w.children) do
		if c.shown then told(c, script) end
	end
end
function methods:Show()
	if self.shown then return end
	self.shown = true
	if self.frame and visible(self) then told(self, "OnShow") end
end
function methods:Hide()
	if not self.shown then return end
	local was = visible(self)
	self.shown = false
	if self.frame and was then told(self, "OnHide") end
end
function methods:SetShown(v) if v then self:Show() else self:Hide() end end
function methods:IsShown() return self.shown end
function methods:IsVisible() return visible(self) end

function methods:IsEnabled() return self.enabled ~= false end
function methods:SetEnabled(v)
	v = v and true or false
	if v == self:IsEnabled() then return end
	self.enabled = v
	local s = self.scripts[v and "OnEnable" or "OnDisable"]
	if s then s(self) end
end
function methods:Enable() self:SetEnabled(true) end
function methods:Disable() self:SetEnabled(false) end
function methods:GetChecked() return self.checked end
function methods:SetChecked(v) self.checked = v end
function methods:IsMouseOver() return false end
function methods:HasFocus() return W.focus == self end
function methods:SetFocus()
	if W.focus == self then return end
	if W.focus then W.focus:ClearFocus() end
	W.focus = self
	if self.scripts.OnEditFocusGained then self.scripts.OnEditFocusGained(self) end
end
function methods:ClearFocus()
	if W.focus ~= self then return end
	W.focus = nil
	if self.scripts.OnEditFocusLost then self.scripts.OnEditFocusLost(self) end
end

-- Tree and look --------------------------------------------------------------------------------------------------------

function methods:GetName() return self.name end
function methods:GetParent() return self.parent end
function methods:SetParent(p)
	self.parent = p
	if p then table.insert(p.children, self) end
	gen = gen + 1
end
function methods:GetObjectType() return self.widget end
function methods:IsObjectType(t) return self.widget == t end
function methods:GetRegions() return unpack(self.regions) end
function methods:GetChildren() return unpack(self.children) end
function methods:GetFrameLevel()
	local p = rawget(self, "parent")
	return (p and p:GetFrameLevel() or 0) + (rawget(self, "above") or p and 1 or 0)
end
function methods:SetFrameLevel(n)
	local p = rawget(self, "parent")
	rawset(self, "above", n - (p and p:GetFrameLevel() or 0))
end
function methods:SetFrameStrata(s) self.strata = s end
function methods:GetFrameStrata()
	local w = self
	while w do
		if rawget(w, "strata") then return w.strata end
		w = rawget(w, "parent")
	end
	return "MEDIUM"
end
function methods:SetAlpha(a) self.alpha = a end
function methods:GetAlpha() return self.alpha end
function methods:SetScale(s) self.scale = s end
function methods:GetScale() return self.scale end
function methods:GetEffectiveScale()
	local s, w = 1, self
	while w do
		s = s * w.scale
		w = rawget(w, "parent")
	end
	return s
end
function methods:SetTexture(file) self.file = file end
function methods:GetTexture() return self.file end
function methods:SetColorTexture(r, g, b, a) self.file, self.color = "WHITE", { r, g, b, a or 1 } end
function methods:SetTexCoord(...) self.coords = { ... } end
function methods:SetVertexColor(r, g, b, a) self.color, self.gradient = { r, g, b, a or 1 }, nil end
function methods:SetGradient(way, low, high) self.gradient = { way, low, high } end

-- Texts ----------------------------------------------------------------------------------------------------------------

function methods:SetText(t)
	self.text = t == nil and "" or tostring(t)
	gen = gen + 1
	if self.scripts.OnTextSet then self.scripts.OnTextSet(self) end
end
function methods:GetText() return self.text end
function methods:SetFormattedText(fmt, ...) self:SetText(string.format(fmt, ...)) end
function methods:GetNumber() return tonumber(self.text) or 0 end
-- A file the game has not read (W.unread) is refused, as in the game. A text in a family (CreateFontFamily) takes the
-- file of its letters' alphabet; one given a file by SetFont stays with it.
W.unread = {}
function methods:SetFont(file, size)
	if W.unread[file] then return false end
	self.font, self.size, self.pinned = file, size, true
	gen = gen + 1
	return true
end
function methods:SetFontObject(object)
	self.object = object
	gen = gen + 1
end
function methods:GetFontObject() return self.object end
-- W.File is the file a text is drawn with.
function W.File(w)
	local family = rawget(w, "object")
	if not family or not family.members or rawget(w, "pinned") then return w.font, w.size end
	local member = family.members[(w.text or ""):find("[\208-\211]") and "russian" or "roman"]
	return member.file, member.size
end
function W.Family(name, members)
	local family = { members = {} }
	for _, m in ipairs(members) do
		assert(m.file and not W.unread[m.file], "a family with a file the game has not read")
		family.members[m.alphabet] = { file = m.file, size = m.height,
			SetFont = function(self, file, size) self.file, self.size = file, size gen = gen + 1 return true end,
			SetTextColor = function() end }
	end
	function family:GetFontObjectForAlphabet(alphabet) return self.members[alphabet] end
	function family:SetFont() return true end
	function family:SetTextColor() end
	_G[name] = family
	return family
end
function methods:GetFont()
	local file, size = W.File(self)
	return file or "Fonts\\FRIZQT__.TTF", size or 12, ""
end
function methods:SetTextColor(r, g, b, a) self.color = { r, g, b, a or 1 } end
function methods:GetTextColor() return unpack(self.color or { 1, 1, 1, 1 }) end
function methods:SetJustifyH(j) self.justify = j end
function methods:SetWordWrap(on) self.wrap = on gen = gen + 1 end
function methods:GetFontString() return self.fontString end
function methods:SetFontString(fs) self.fontString = fs end

-- pieces is a text as what is drawn of it: { text, color } and { icon, w } for the escapes |c, |r and |T.
local function pieces(s)
	local out, color, i = {}, nil, 1
	while i <= #s do
		local two = s:sub(i, i + 1)
		if two == "|c" then
			color, i = s:sub(i + 4, i + 9), i + 10
		elseif two == "|r" then
			color, i = nil, i + 2
		elseif two == "|T" then
			local stop = s:find("|t", i, true) or #s
			local inner = s:sub(i + 2, stop - 1)
			local file, _, w = inner:match("^([^:]*):?(%d*):?(%d*)")
			out[#out + 1] = { icon = file, w = tonumber(w) or 12, spec = inner }
			i = stop + 2
		elseif two == "|H" then
			i = (s:find("|h", i, true) or #s) + 2
		elseif two == "|h" then
			i = i + 2
		else
			local stop = s:find("|", i + 1, true) or #s + 1
			out[#out + 1] = { text = s:sub(i, stop - 1), color = color }
			i = stop
		end
	end
	return out
end
W.Pieces = pieces

local function textWidth(s, font, size)
	local w, adv = 0, W.advances and (W.advances[(font or ""):match("[^\\/]+$") or ""] or W.advances.other)
	for c in s:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
		w = w + (adv and (adv[c] or 0.6) or c == " " and 0.28 or 0.56) * size
	end
	return w
end
local function natural(fs, s)
	local w = 0
	local font, size = W.File(fs)
	for _, p in ipairs(pieces(s or fs.text)) do
		w = w + (p.icon and p.w or textWidth(p.text, font, size or 12))
	end
	return w
end
-- lines is how a text breaks in its width: a list of texts without escapes (colours do not matter to the height).
local function lines(fs)
	local limit = rawget(fs, "w") or 0
	local font, size = W.File(fs)
	local out = {}
	for para in (fs.text .. "\n"):gmatch("(.-)\n") do
		if limit <= 0 or fs.wrap == false then
			out[#out + 1] = para
		else
			local cur = ""
			for word in para:gmatch("%S+") do
				local try = cur == "" and word or cur .. " " .. word
				local plain = try:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
				if cur ~= "" and textWidth(plain, font, size or 12) > limit then
					out[#out + 1] = cur
					cur = word
				else
					cur = try
				end
			end
			out[#out + 1] = cur
		end
	end
	return out
end
W.Lines = lines
function methods:GetUnboundedStringWidth() return natural(self) end
function methods:GetStringWidth()
	local w = rawget(self, "w")
	return w and w > 0 and math.min(w, natural(self)) or natural(self)
end
function methods:GetStringHeight() return self.text == "" and 0 or #lines(self) * (select(2, W.File(self)) or 12) * 1.21 end
function methods:IsTruncated()
	local w = rawget(self, "w")
	return self.wrap == false and w ~= nil and w > 0 and natural(self) > w + 0.5
end

-- Geometry -------------------------------------------------------------------------------------------------------------

function methods:SetSize(w, h) self.w, self.h = w, h gen = gen + 1 end
function methods:SetWidth(w) self.w = w gen = gen + 1 end
function methods:SetHeight(h) self.h = h gen = gen + 1 end
function methods:ClearAllPoints() self.points = {} gen = gen + 1 end
function methods:SetPoint(point, a, b, c, d)
	local rel, relPoint, x, y = self.parent, point, 0, 0
	if type(a) == "number" then
		x, y = a, b or 0
	elseif a ~= nil then
		rel = type(a) == "string" and _G[a] or a
		if type(b) == "number" then
			x, y = b, c or 0
		else
			relPoint, x, y = b or point, c or 0, d or 0
		end
	end
	assert(type(rel) == "table" and rel.points, "SetPoint: no such frame to anchor to")
	local p = { point = point, rel = rel, relPoint = relPoint, x = x, y = y }
	for i, old in ipairs(self.points) do
		if old.point == point then
			self.points[i] = p
			gen = gen + 1
			return
		end
	end
	table.insert(self.points, p)
	gen = gen + 1
end
function methods:SetAllPoints(rel)
	rel = type(rel) == "table" and rel or self.parent
	self.points = { { point = "TOPLEFT", rel = rel, relPoint = "TOPLEFT", x = 0, y = 0 },
		{ point = "BOTTOMRIGHT", rel = rel, relPoint = "BOTTOMRIGHT", x = 0, y = 0 } }
	gen = gen + 1
end
function methods:GetNumPoints() return #self.points end
function methods:GetPoint(i)
	local p = self.points[i or 1]
	if p then return p.point, p.rel, p.relPoint, p.x, p.y end
end
function methods:SetScrollChild(c) self.child_, c.scrolled = c, self gen = gen + 1 end
function methods:SetVerticalScroll(y) self.scroll = y gen = gen + 1 end
function methods:GetVerticalScroll() return self.scroll or 0 end

-- rect is a region's place: left, bottom, right, top (up is more), nil when nothing says where it is.
local function rect(w)
	if rawget(w, "gen") == gen then return unpack(w.rect or {}) end
	assert(not rawget(w, "busy"), "a loop of anchors")
	w.busy = true
	local L, R, X, T, B, Y
	if rawget(w, "scrolled") then
		local l, _, _, t = rect(w.scrolled)
		if l then L, T = l, t + (w.scrolled.scroll or 0) end
	elseif w == UIParent then
		L, R, T, B = 0, w.w, w.h, 0
	end
	for _, p in ipairs(w.points) do
		local l, b, r, t = rect(p.rel)
		if l then
			local q = p.relPoint
			local x = (q:find("LEFT") and l or q:find("RIGHT") and r or (l + r) / 2) + p.x
			local y = (q:find("TOP") and t or q:find("BOTTOM") and b or (t + b) / 2) + p.y
			if p.point:find("LEFT") then L = x elseif p.point:find("RIGHT") then R = x else X = x end
			if p.point:find("TOP") then T = y elseif p.point:find("BOTTOM") then B = y else Y = y end
		end
	end
	w.busy = nil
	local text = w.widget == "FontString"
	local ow = rawget(w, "w")
	if text and (not ow or ow <= 0) then ow = natural(w) end
	local oh = rawget(w, "h")
	if text and (not oh or oh <= 0) then oh = w.text == "" and 0 or #lines(w) * (select(2, W.File(w)) or 12) * 1.21 end
	ow, oh = ow or 0, oh or 0
	if not (L and R) then
		if L then R = L + ow elseif R then L = R - ow elseif X then L, R = X - ow / 2, X + ow / 2 end
	end
	if not (T and B) then
		if T then B = T - oh elseif B then T = B + oh elseif Y then T, B = Y + oh / 2, Y - oh / 2 end
	end
	w.gen, w.rect = gen, L and T and { L, B, R, T } or nil
	return unpack(w.rect or {})
end
W.Rect = rect
function methods:GetRect()
	local l, b, r, t = rect(self)
	if l then return l, b, r - l, t - b end
end
function methods:GetLeft() return (rect(self)) end
function methods:GetBottom() return (select(2, rect(self))) end
function methods:GetRight() return (select(3, rect(self))) end
function methods:GetTop() return (select(4, rect(self))) end
function methods:GetCenter()
	local l, b, r, t = rect(self)
	if l then return (l + r) / 2, (b + t) / 2 end
end
function methods:GetWidth()
	local l, _, r = rect(self)
	return l and r - l or rawget(self, "w") or 0
end
function methods:GetHeight()
	local l, b, _, t = rect(self)
	return l and t - b or rawget(self, "h") or 0
end
function methods:GetSize() return self:GetWidth(), self:GetHeight() end

-- Around ---------------------------------------------------------------------------------------------------------------

-- Install puts the screen, the tooltip and CreateFrame in place.
function W.Install(width, height)
	W.all, W.focus = {}, nil
	UIParent = W.Frame("Frame", "UIParent")
	UIParent.w, UIParent.h = width or 1920, height or 1080
	Minimap = W.Frame("Frame", "Minimap", UIParent)
	GameTooltip = W.Frame("GameTooltip", "GameTooltip", UIParent)
	GameTooltip.shown = false
	function GameTooltip:IsOwned(o) return self.owner == o end
	function GameTooltip:SetOwner(o) self.owner, self.lines = o, {} end
	function GameTooltip:AddLine(t) self.lines = self.lines or {} table.insert(self.lines, t) end
	CreateFrame = function(kind, name, parent) return W.Frame(kind, name, parent) end
	UISpecialFrames = {}
	local font = { GetFont = function() return "Fonts\\FRIZQT__.TTF", 12, "" end }
	GameFontNormal, GameFontHighlight, GameFontHighlightSmall, GameFontNormalLarge, GameFontNormalSmall =
		font, font, font, font, font
	STANDARD_TEXT_FONT, CreateFontFamily = "Fonts\\FRIZQT__.TTF", W.Family
	CreateColor = function(r, g, b, a) return { r = r, g = g, b = b, a = a or 1 } end
end

-- Fire is an event for the frames that asked for it.
function W.Fire(event, ...)
	for i = 1, #W.all do
		local w = W.all[i]
		if w.events[event] and w.scripts.OnEvent then w.scripts.OnEvent(w, event, ...) end
	end
end

-- Visible are the widgets of a kind on screen, in root when it is given.
function W.Visible(kind, root)
	local out = {}
	for i = 1, #W.all do
		local w = W.all[i]
		if w.widget == kind and visible(w) then
			local p = w
			while p and root and p ~= root do p = rawget(p, "parent") end
			if p or not root then out[#out + 1] = w end
		end
	end
	return out
end

-- drawn is where a text's letters stand in its rectangle, cut by the scroll frames around it: left, bottom, right, top;
-- nil when all of it is scrolled away.
local function drawn(fs)
	local l, b, r, t = rect(fs)
	if not l then return end
	local w = 0
	for _, line in ipairs(lines(fs)) do w = math.max(w, natural(fs, line)) end
	w = math.min(w, r - l)
	if fs.justify == "LEFT" then r = l + w elseif fs.justify == "RIGHT" then l = r - w else
		local m = (l + r) / 2
		l, r = m - w / 2, m + w / 2
	end
	local p = rawget(fs, "parent")
	while p do
		if p.widget == "ScrollFrame" then
			local pl, pb, pr, pt = rect(p)
			l, b, r, t = math.max(l, pl), math.max(b, pb), math.min(r, pr), math.min(t, pt)
		end
		p = rawget(p, "parent")
	end
	if r - l > 1 and t - b > 3 then return l, b, r, t end
end

-- Cover is the frame of w's own window that takes the mouse at the middle of w in its place: one over it, or beside it on
-- the same level, where the game may give the click to either; nil when w gets its clicks. The second result says it is
-- meant so: a veil over the whole window, which closes the list or the card on it. Where w is scrolled away nothing is
-- told.
function W.Cover(w)
	local l, b, r, t = rect(w)
	if not l then return end
	local x, y = (l + r) / 2, (b + t) / 2
	local function at(o)
		local ol, ob, or_, ot = rect(o)
		return ol and x >= ol and x <= or_ and y >= ob and y <= ot
	end
	local function inView(o)
		local p = rawget(o, "parent")
		while p do
			if p.widget == "ScrollFrame" and not at(p) then return false end
			p = rawget(p, "parent")
		end
		return true
	end
	if not inView(w) then return end
	local above, root = {}, w
	while rawget(root, "parent") and root.parent ~= UIParent do
		root = root.parent
		above[root] = true
	end
	local rl, rb, rr, rt = rect(root)
	local level = w:GetFrameLevel()
	local function look(o)
		if not o.shown or o == w then return end -- (what stands on w is w's own)
		if o.frame and o.mouse and not above[o] and o:GetFrameLevel() >= level and at(o) and inView(o) then return o end
		for _, c in ipairs(o.children) do
			local hit = look(c)
			if hit then return hit end
		end
	end
	local hit = look(root)
	local p = hit
	while p and p ~= root do
		local pl, pb, pr, pt = rect(p)
		if p.widget == "Button" and pl and pl <= rl and pb <= rb and pr >= rr and pt >= rt then return hit, true end
		p = rawget(p, "parent")
	end
	return hit
end

-- Faults are what is wrong with the texts and buttons of the window root as they stand: out of it, one text on
-- another, a text cut short, a button whose clicks another frame takes. may(fontString) lets a text be cut; except is a frame over the window, not looked into.
function W.Faults(root, may, except)
	local out, seen = {}, {}
	local wl, wb, wr, wt = rect(root)
	local function skip(w)
		while w and w ~= root do
			if except and except[w] then return true end
			w = rawget(w, "parent")
		end
	end
	local function outside(l, b, r, t) return l < wl - 1 or b < wb - 1 or r > wr + 1 or t > wt + 1 end
	for _, w in ipairs(W.Visible("FontString", root)) do
		if w.text ~= "" and not skip(w) then
			local l, b, r, t = drawn(w)
			local s = W.Shown(w.text)
			if l then
				if outside(l, b, r, t) then out[#out + 1] = "out of the window: " .. s end
				if w:IsTruncated() and not (may and may(w)) then out[#out + 1] = "cut: " .. s end
				for _, o in ipairs(seen) do
					if math.min(r, o[3]) - math.max(l, o[1]) > 1 and math.min(t, o[4]) - math.max(b, o[2]) > 4 then
						out[#out + 1] = "over each other: " .. s .. " / " .. o[5]
					end
				end
				seen[#seen + 1] = { l, b, r, t, s }
			end
		end
	end
	for _, w in ipairs(W.Visible("Button", root)) do
		local p, free = rawget(w, "parent"), true
		while p do free = free and p.widget ~= "ScrollFrame" p = rawget(p, "parent") end
		local l, b, r, t = rect(w)
		if free and l and not skip(w) and outside(l, b, r, t) then
			out[#out + 1] = "a button out of the window: " .. W.Shown(w.text)
		end
		local cover, meant = W.Cover(w)
		if cover and not meant and not skip(w) then
			local label = w.text
			for _, r in ipairs(w.regions) do if label == "" and r.widget == "FontString" then label = r.text end end
			out[#out + 1] = string.format("another frame takes the clicks of a button: %s (at %d, %d)", W.Shown(label), l - wl, wt - t)
		end
	end
	return out
end

-- Shown is a text without its escapes, as the player reads it.
function W.Shown(s)
	local out = {}
	for _, p in ipairs(pieces(s or "")) do out[#out + 1] = p.text or "" end
	return table.concat(out)
end

return W
