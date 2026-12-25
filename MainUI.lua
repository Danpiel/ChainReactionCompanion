-- The Chain Reaction window (/cr): a raid of the guild's, picked in the list at the top left, over the raid's own art.
-- It has two faces. "mine" is everyone's: the player's own answer to the raid in four tabs (MemberUI.lua: the answer,
-- the spec, the soft reserves, the outcome with the line-up). The first time through a raid the tabs are steps taken
-- in order (the wizard); once the raid is answered every tab is free. "lead" is the guild master's and the officers'
-- (LeadUI.lua: the sign-ups, the gathering, the loot, what was given out), and its loot tab is a narrow panel at the
-- edge of the screen (LootPanel.lua) in the window's place. The orders to crafters (CraftUI.lua) and the settings
-- (OptionsUI.lua) are windows of their own, behind the buttons at the top right.
--
-- This file owns the frame, the raid shown, the tabs and the bottom strip; the faces give it their pages (M.Pages). The
-- window stays where the player drags it (settings.windows.main) at the size they dragged its corner to (mainScale).
local _, addon = ...
local L, Style, Art = addon.L, addon.Style, addon.Art
local LootCore, Loot, Core = addon.LootCore, addon.Loot, addon.SignupCore
local M = {}
addon.Main = M

local W, H = 760, 620
local HEAD, TABS, FOOT, PAD, TOP = 62, 54, 64, 22, 16
M.W, M.H, M.PW, M.PH = W, H, W - 2 * PAD, H - HEAD - TABS - FOOT - TOP - 8
local LIST_W, LIST_ROW, LIST_MAX = 430, 64, 6
local f -- the window, made when first shown
local pages = { mine = {}, lead = {} } -- the faces' pages, by M.Pages
local at = { mine = 1, lead = 1 } -- the tab shown of each face
local mode, raidID = "mine", nil
local flow = {} -- raid id → { step, max }: the raids whose wizard is under way in this session

local function windows() return addon.Options.Get().windows end
local function Signup() return addon.Signup end

-- Words of time ------------------------------------------------------------------------------------------------------

local function parts(t)
	return date("*t", t or 0)
end

-- days is how many calendar days t is from today (0 today, 1 tomorrow, negative for the past).
local function days(t)
	local function noon(x)
		local d = parts(x)
		return time({ year = d.year, month = d.month, day = d.day, hour = 12 })
	end
	return math.floor((noon(t) - noon(time())) / 86400 + 0.5)
end

local function clock(t)
	local d = parts(t)
	return string.format("%02d:%02d", d.hour, d.min)
end
M.Clock = clock

-- When is a time in short, "tomorrow, 20:00" or "Tue 29.12, 20:00".
function M.When(t)
	if not t or t == 0 then return "?" end
	local n, d = days(t), parts(t)
	local day = n == 0 and L.DAY_TODAY or n == 1 and L.DAY_TOMORROW or n == -1 and L.DAY_YESTERDAY
		or string.format("%s %02d.%02d", L.WEEKDAYS[d.wday], d.day, d.month)
	return day .. ", " .. clock(t)
end

-- Long is a time in full: "Saturday, 26 December, 20:00".
function M.Long(t)
	if not t or t == 0 then return "?" end
	local d = parts(t)
	return string.format(L.WHEN_LONG, L.WEEKDAYS_FULL[d.wday], d.day, L.MONTHS[d.month], clock(t))
end

-- Name is a raid's place, the title officers gave it where the place is not known.
function M.Name(raid)
	return raid.zoneName and raid.zoneName ~= "" and raid.zoneName or raid.title or "?"
end

-- Question asks about a raid as people do: "Tomorrow Hyjal Summit. Going?"
function M.Question(raid)
	local n, d = days(raid.starts), parts(raid.starts)
	local day = n == 0 and L.ASK_TODAY or n == 1 and L.ASK_TOMORROW or n > 1 and n < 7 and L.ASK_DAYS[d.wday]
		or string.format("%d %s", d.day, L.MONTHS[d.month])
	return string.format(L.ASK_GOING, day, M.Name(raid))
end

-- Countdown says when a raid starts, for its officers: "Starts in 25 min", "Starts tomorrow at 20:00".
function M.Countdown(raid)
	local left = math.ceil(((raid.starts or 0) - time()) / 60)
	if left <= 0 then return string.format(L.STARTED_AT, M.When(raid.starts)) end
	if left < 60 then return string.format(L.STARTS_IN, left) end
	local n, d = days(raid.starts), parts(raid.starts)
	local day = n == 0 and L.ON_TODAY or n == 1 and L.ON_TOMORROW or n < 7 and L.ON_DAYS[d.wday]
		or string.format("%d %s", d.day, L.MONTHS[d.month])
	return string.format(L.STARTS_AT, day, clock(raid.starts))
end

-- What is shown --------------------------------------------------------------------------------------------------------

-- Pages gives a face its pages, in the tabs' order. Each page: icon, title, value(c) → the tab's second line and,
-- maybe, off (the tab is not for now), build(parent) → a frame M.PW by M.PH, fill(c), and foot(c) → the bottom strip
-- (M.Foot's). c is Context's.
function M.Pages(face, list)
	pages[face] = list
end

function M.PagesOf(face)
	return pages[face]
end

-- raids are the ones the face shows, as the drop-down lists them: the coming ones soonest first, then (for officers)
-- the past ones, the latest first.
local function raids(face)
	if face == "mine" then
		local view = Signup().View()
		return view.raids, view
	end
	local coming, past = {}, {}
	for _, r in ipairs(LootCore.SortedRaids(Loot.Sync())) do
		if r.status == "done" or (r.starts or 0) < time() - 8 * 3600 then table.insert(past, 1, r) else coming[#coming + 1] = r end
	end
	for _, r in ipairs(past) do coming[#coming + 1] = r end
	return coming
end

local function byID(list, id)
	for _, r in ipairs(list) do
		if r.id == id then return r end
	end
end

-- Context is what the window shows now: mode, raids, raid (nil without any), and for the player's own face view
-- (SignupGame's), shown (SignupCore.Shown), can and why (CanSignUp), wizard (the raid's steps are under way).
function M.Context()
	local c = { mode = mode }
	c.raids, c.view = raids(mode)
	c.raid = byID(c.raids, raidID)
	if not c.raid and mode == "lead" then
		local now = Loot.Raid()
		c.raid = now and byID(c.raids, now.id)
	end
	c.raid = c.raid or c.raids[1]
	c.picked = c.raid and c.raid.id
	if mode == "mine" then
		c.can, c.why = Signup().CanSignUp()
		if c.raid then
			c.shown = Core.Shown(c.view.member, c.raid)
			if not c.can then flow[c.raid.id] = nil end
			local fl = flow[c.raid.id]
			if not fl and c.can and c.shown.status == nil then
				fl = { step = 1, max = 1 }
				flow[c.raid.id] = fl
			end
			c.wizard = fl
			if fl then at.mine = fl.step end
		end
	end
	c.page = at[mode]
	return c
end

-- Land puts the player's own face on the tab a raid opens at: its step while the wizard runs, else the outcome.
local function land(id)
	raidID = id
	local view = Signup().View()
	local raid = byID(view.raids, id) or view.raids[1]
	if not raid then return end
	local answered = Core.Shown(view.member, raid).status ~= nil
	if not flow[raid.id] then at.mine = answered and 4 or 1 end
end

-- PickRaid shows another raid in the face shown.
function M.PickRaid(id)
	if mode == "mine" then land(id) else raidID = id end
	M.CloseList()
	M.Refresh()
end

-- Go shows a tab of the face: in the wizard it is the step, and the last one ends it.
function M.Go(i)
	if mode == "lead" then
		if pages.lead[i] and pages.lead[i].panel then
			if f then f:Hide() end
			addon.LootPanel.Show(true)
			return
		end
		at.lead = i
	else
		local c = M.Context()
		at.mine = i
		if c.wizard then
			c.wizard.step, c.wizard.max = i, math.max(c.wizard.max, i)
			if i == #pages.mine then flow[c.raid.id] = nil end
		end
	end
	M.Refresh()
end

-- SetMode shows the player's own face ("mine") or, for the guild master and officers, the raid's ("lead").
function M.SetMode(m)
	if m == "lead" and not Loot.IsOfficer() then m = "mine" end
	if m == mode then return end
	mode = m
	if m == "mine" then land(raidID) end
	M.CloseList()
	M.Refresh()
end

function M.Mode() return mode end
function M.Raid() return raidID end

-- Lists of people ------------------------------------------------------------------------------------------------------

local function rosterClass(name)
	local e = Signup() and Signup().RosterEntry(name)
	return e and e.class
end

-- People are a raid's signups (its team, or the officers' signups) by role: { tank = {}, healer = {}, dps = {} }, each
-- person { name, class, note, noteColor, role, spec, status, guest }; and how many they are. Those without a spec go
-- by the role the site has, else as damage. The third result is how many of them said they are coming for sure.
function M.People(list)
	local out, n, sure = { tank = {}, healer = {}, dps = {} }, 0, 0
	for _, s in ipairs(type(list) == "table" and list or {}) do
		if type(s.name) == "string" and s.name ~= "" and s.status ~= "no" then
			local spec = type(s.spec) == "string" and s.spec ~= "" and s.spec or nil
			local role = Core.RoleOf(spec) or s.role
			if not out[role] then role = "dps" end
			local maybe = s.status == "maybe"
			local class = Core.ClassOf(spec) or rosterClass(s.name)
				or s.guest and Signup().GuestClass(s.name) or nil
			local note = maybe and L.ANSWERS.maybe or s.guest and L.GUEST_NOTE or spec and L.SPECS[spec] or ""
			table.insert(out[role], { name = s.name, class = class, spec = spec, role = role, status = s.status,
				guest = s.guest, note = note, noteColor = maybe and "warn" or "dim" })
			n, sure = n + 1, sure + (maybe and 0 or 1)
		end
	end
	for _, list_ in pairs(out) do
		table.sort(list_, function(a, b)
			if (a.status == "maybe") ~= (b.status == "maybe") then return b.status == "maybe" end
			return a.name < b.name
		end)
	end
	return out, n, sure
end

-- RoleList is a column of people under role headings, w wide, in an area h high scrolled by the wheel. Set(groups):
-- { { icon, title, people }, ... }; a heading shows how many it has. right(row, person), if given, dresses a row's end.
function M.RoleList(parent, w, h, rowH)
	local s = Style.Scroll(parent, w, h)
	rowH = rowH or 27
	local heads = Style.Pool(function()
		local r = CreateFrame("Frame", nil, s.child)
		r:SetSize(w - 8, 26)
		r.icon = Style.Icon(r, "dps", 14, "dim")
		r.icon:SetPoint("LEFT", 3, 0)
		r.title = Style.Text(r, 12, "dim", "bold")
		r.title:SetPoint("LEFT", 24, 0)
		r.count = Style.Text(r, 12, "dim", "bold")
		r.count:SetPoint("RIGHT", 0, 0)
		return r
	end)
	local rows = Style.Pool(function() return Style.Person(s.child, w - 8, rowH) end)
	function s:Set(groups)
		local y, nh, nr = 0, 0, 0
		for _, g in ipairs(groups) do
			nh = nh + 1
			local head = heads:Get(nh)
			head.icon:SetTexture(Style.IconPath(g.icon))
			head.title:SetText(g.title)
			head.count:SetText(tostring(#g.people))
			head:ClearAllPoints()
			head:SetPoint("TOPLEFT", 0, -y)
			y = y + 26
			for _, p in ipairs(g.people) do
				nr = nr + 1
				local r = rows:Get(nr)
				r:Set(p)
				r:ClearAllPoints()
				r:SetPoint("TOPLEFT", 0, -y)
				y = y + rowH
			end
			y = y + 6
		end
		heads:Rest(nh)
		rows:Rest(nr)
		self:SetContent(y)
	end
	return s
end

-- The frame ------------------------------------------------------------------------------------------------------------
-- What stands in the title bar is the bar's own (f.bar): beside it, the bar, which drags the window, takes the clicks.

local function buildPicker()
	local b = CreateFrame("Button", nil, f.bar)
	b:SetSize(258, 46)
	b:SetPoint("TOPLEFT", 14, -8)
	b.panel = Style.Panel(b, b, "bg", 0.72, "white", 0.2, 10)
	b.thumb = b:CreateTexture(nil, "ARTWORK")
	b.thumb:SetSize(46, 34)
	b.thumb:SetPoint("LEFT", 5, 0)
	Style.Mask(b, b.thumb)
	b.mark = Style.Icon(b, "raid", 20, "dim")
	b.mark:SetPoint("CENTER", b, "LEFT", 28, 0)
	b.name = Style.Text(b, 18, "text", "title", 166)
	b.name:SetPoint("TOPLEFT", 62, -3)
	b.when = Style.Text(b, 12, "muted", nil, 166)
	b.when:SetPoint("BOTTOMLEFT", 62, 5)
	b.arrow = Style.Icon(b, "down", 16, "text")
	b.arrow:SetPoint("RIGHT", -10, 0)
	local over = false
	function b:Paint()
		local open = f.list and f.list:IsShown()
		self.panel:SetColors("bg", 0.72, (open or over) and "gold" or "white", open and 1 or over and 0.6 or 0.2)
	end
	b:SetScript("OnEnter", function() over = true b:Paint() end)
	b:SetScript("OnLeave", function() over = false b:Paint() end)
	b:SetScript("OnClick", function()
		if f.list:IsShown() then M.CloseList() else M.OpenList() end
	end)
	f.picker = b
end

local function buildList()
	-- The veil under the list takes the click that closes it.
	local veil = CreateFrame("Button", nil, f)
	veil:SetAllPoints(f)
	veil:SetFrameLevel(f:GetFrameLevel() + 30)
	Style.Round(veil, veil, "black", 0.5, 14, "BACKGROUND")
	veil:SetScript("OnClick", function() M.CloseList() end)
	veil:Hide()
	local box = CreateFrame("Frame", nil, veil)
	box:SetPoint("TOPLEFT", 14, -58)
	box:EnableMouse(true)
	Style.Shadow(box)
	Style.Panel(box, box, "panel", 1, "white", 0.18, 12)
	box.scroll = Style.Scroll(box, LIST_W - 12, 10)
	box.scroll:SetPoint("TOPLEFT", 6, -6)
	box.rows = Style.Pool(function()
		local w = LIST_W - 20
		local b = Style.Pick(box.scroll.child, w, LIST_ROW - 4, function(self) M.PickRaid(self.id) end)
		b.thumb = b:CreateTexture(nil, "ARTWORK")
		b.thumb:SetSize(74, 46)
		b.thumb:SetPoint("LEFT", 7, 0)
		Style.Mask(b, b.thumb)
		b.name = Style.Text(b, 15, "text", "bold", w - 210)
		b.name:SetPoint("TOPLEFT", 93, -11)
		b.when = Style.Text(b, 13, "muted", nil, w - 210)
		b.when:SetPoint("BOTTOMLEFT", 93, 11)
		b.state = Style.Text(b, 13, "muted", "bold")
		b.state:SetPoint("RIGHT", -13, 0)
		return b
	end)
	veil.box = box
	f.list = veil
end

-- ownState is how the player stands with a raid, for the list: a word and its colour.
local function ownState(view, raid)
	local s = Core.Shown(view.member, raid).status
	if s == "yes" then return L.OWN_STATES.yes, "good" end
	if s == "maybe" then return L.OWN_STATES.maybe, "warn" end
	if s == "no" then return L.OWN_STATES.no, "dim" end
	return L.OWN_STATES.none, "warn"
end

-- Of is a count of people out of the places a raid has: "9 of 10", and "14 for 10 places" when there are more.
function M.Of(n, size)
	return size and string.format(n > size and L.OF_OVER or L.OF, n, size) or tostring(n)
end

-- Signed is how many go to a raid, of how many it takes: "9 of 10".
function M.Signed(raid)
	local _, n = M.People(raid.signups or raid.team)
	local size = Art.Size(raid)
	return M.Of(n, size), n
end

-- Titled is a raid's text s with the title officers gave it, when that says more than the place.
function M.Titled(s, raid)
	local title = raid.title
	return title and title ~= "" and title ~= M.Name(raid) and s .. " · " .. title or s
end

local function sub(raid)
	return M.Titled(M.When(raid.starts), raid)
end

function M.OpenList()
	local c = M.Context()
	local box = f.list.box
	for i, r in ipairs(c.raids) do
		local b = box.rows:Get(i)
		b.id = r.id
		b.thumb:SetTexture(Art.Thumb(r))
		b.thumb:SetShown(Art.Thumb(r) ~= nil)
		b.name:SetText(M.Name(r))
		b.when:SetText(sub(r))
		if mode == "mine" then
			local word, color = ownState(c.view, r)
			b.state:SetText(word)
			b.state:SetColor(color)
		else
			b.state:SetText(r.status == "done" and L.RAID_OVER or (M.Signed(r)))
			b.state:SetColor(r.status == "done" and "dim" or "soft")
		end
		b:SetPicked(r.id == c.picked)
		b:ClearAllPoints()
		b:SetPoint("TOPLEFT", 0, -(i - 1) * LIST_ROW)
	end
	box.rows:Rest(#c.raids)
	local shown = math.max(1, math.min(LIST_MAX, #c.raids))
	box:SetSize(LIST_W, shown * LIST_ROW + 8)
	box.scroll:Resize(LIST_W - 12, shown * LIST_ROW - 4)
	box.scroll:SetContent(#c.raids * LIST_ROW - 4)
	f.list:Show()
	f.picker:Paint()
end

function M.CloseList()
	if not f or not f.list then return end
	f.list:Hide()
	f.picker:Paint()
end

local function buildTabs()
	f.tabs = {}
	local w = (W - 32 - 18) / 4
	for i = 1, 4 do
		local b = CreateFrame("Button", nil, f)
		b:SetSize(w, TABS)
		b:SetPoint("TOPLEFT", 16 + (i - 1) * (w + 6), -HEAD)
		b.ground = Style.Fill(b, "gold", 0, "BACKGROUND", 1)
		b.line = Style.Fill(b, "gold", 1, "ARTWORK", 0, false)
		b.line:SetHeight(3)
		b.line:SetPoint("BOTTOMLEFT")
		b.line:SetPoint("BOTTOMRIGHT")
		b.disc = CreateFrame("Frame", nil, b)
		b.disc:SetSize(26, 26)
		b.disc:SetPoint("LEFT", 10, 1)
		b.round = Style.Round(b.disc, b.disc, "white", 0.13, 13, "BACKGROUND")
		b.num = Style.Text(b.disc, 13, "soft", "bold")
		b.num:SetPoint("CENTER", 0, 0)
		b.icon = Style.Icon(b.disc, "check", 15, "soft", "OVERLAY")
		b.icon:SetPoint("CENTER")
		b.name = Style.Text(b, 14, "text", "bold", w - 54)
		b.name:SetPoint("TOPLEFT", 46, -10)
		b.value = Style.Text(b, 12, "dim", nil, w - 54)
		b.value:SetPoint("BOTTOMLEFT", 46, 11)
		b:SetScript("OnClick", function() M.Go(i) end)
		b:SetScript("OnEnter", function(self) self.over = true self:Paint() end)
		b:SetScript("OnLeave", function(self) self.over = false self:Paint() end)
		-- state: here, past (a wizard's step done), wizard, off
		function b:Paint()
			local s = self.state or {}
			self.ground:SetVertexColor(Style.RGB(s.here and "gold" or "white", s.here and 0.13 or self.over and not s.off and 0.06 or 0))
			self.line:SetShown(s.here)
			self.round:SetColor(s.here and "gold" or s.past and "good" or "white", s.here and 1 or s.past and 0.24 or 0.13)
			self.icon:SetVertexColor(Style.RGB(s.here and "ink" or s.past and "mint" or "soft"))
			self.num:SetColor(s.here and "ink" or "soft")
			self.name:SetColor(s.here and "pale" or "text")
			self.value:SetColor(s.here and "pale" or "dim")
			self:SetAlpha(s.off and 0.5 or 1)
		end
		f.tabs[i] = b
	end
	local rule = Style.Rule(f, 0.12)
	rule:SetPoint("TOPLEFT", 1, -(HEAD + TABS))
	rule:SetPoint("TOPRIGHT", -1, -(HEAD + TABS))
end

local function buildFoot()
	local bar = CreateFrame("Frame", nil, f)
	bar:SetPoint("BOTTOMLEFT", PAD, 0)
	bar:SetPoint("BOTTOMRIGHT", -PAD, 0)
	bar:SetHeight(FOOT)
	f.foot = bar
	bar.back = Style.Button(bar, L.BACK, nil, 42, function() if bar.spec.back then bar.spec.back() end end, "plain", "left")
	bar.gold = Style.Button(bar, "", nil, 42, function() if bar.spec.gold then bar.spec.gold[3]() end end, "gold")
	bar.gold:SetPoint("RIGHT", 0, 0)
	bar.plain = Style.Button(bar, "", nil, 42, function() if bar.spec.plain then bar.spec.plain[2]() end end, "plain")
	bar.icon = Style.Icon(bar, "check", 15, "mint")
	bar.text = Style.Text(bar, 13, "muted")
	-- What this addon keeps for the site waits for a reload of the interface: the click is one.
	bar.send = Style.Button(bar, L.SEND, nil, 30, function() Loot.Reload() end, "line")
	Style.Hint(bar.send, L.SEND, L.SEND_TT)
end

-- setFoot fills the bottom strip: spec = { back = fn, text, icon, color, send = bool, plain = { text, fn }, gold =
-- { text, icon, fn, off } }: a chevron stands after the text, any other icon before it.
local function setFoot(spec)
	local bar = f.foot
	bar.spec = spec
	local x = 0
	bar.back:SetShown(spec.back ~= nil)
	if spec.back then
		bar.back:ClearAllPoints()
		bar.back:SetPoint("LEFT", 0, 0)
		x = bar.back:GetWidth() + 14
	end
	local right = 0
	bar.gold:SetShown(spec.gold ~= nil)
	if spec.gold then
		bar.gold:SetIcon(spec.gold[2], spec.gold[2] == "chevron")
		bar.gold:SetText(spec.gold[1])
		bar.gold:SetEnabled(not spec.gold.off)
		right = bar.gold:GetWidth() + 14
	end
	bar.plain:SetShown(spec.plain ~= nil)
	if spec.plain then
		bar.plain:SetText(spec.plain[1])
		bar.plain:ClearAllPoints()
		bar.plain:SetPoint("RIGHT", -right, 0)
		right = right + bar.plain:GetWidth() + 14
	end
	bar.icon:SetShown(spec.icon ~= nil)
	if spec.icon then
		bar.icon:SetTexture(Style.IconPath(spec.icon))
		bar.icon:SetVertexColor(Style.RGB(spec.color or "muted"))
		bar.icon:ClearAllPoints()
		bar.icon:SetPoint("LEFT", x, 0)
		x = x + 23
	end
	bar.text:SetText(spec.text or "")
	bar.text:SetColor(spec.color or "muted")
	bar.text:ClearAllPoints()
	bar.text:SetPoint("LEFT", x, 0)
	local room = M.PW - x - right - (spec.send and bar.send:GetWidth() + 10 or 0)
	local tw = math.min(room, math.ceil(Style.Width(bar.text)) + 2)
	bar.text:SetWidth(math.max(1, tw))
	bar.send:SetShown(spec.send and true or false)
	if spec.send then
		bar.send:ClearAllPoints()
		bar.send:SetPoint("LEFT", x + tw + 10, 0)
	end
end

-- Waiting is how much of what this addon keeps for the site is not there yet: the raids' changes, the signups taken
-- here, the loot given out and the rest of the guild's data, the craft orders. Only with this computer's CR Sidekick,
-- which takes them after a reload of the interface.
function M.Waiting()
	if not Loot.OwnSync() then return 0 end
	return Loot.PendingEdits() + Loot.PendingSignups() + (addon.SyncStatus and addon.SyncStatus.Now().pending or 0)
		+ (addon.Craft and addon.Craft.Pending() or 0)
end

-- SyncFoot is the bottom strip's word on it for the officers: all on the site, or how much is not, with the button.
function M.SyncFoot()
	if not Loot.OwnSync() then return { text = L.FOOT_NO_SIDEKICK, color = "muted" } end
	local n = M.Waiting()
	if n == 0 then return { text = L.FOOT_SYNCED, icon = "check", color = "mint" } end
	return { text = string.format(L.FOOT_WAITING, n), color = "soft", send = true }
end

-- segment is the officers' switch between the window's two faces.
local function buildSegment()
	local s = CreateFrame("Frame", nil, f.bar)
	s:SetHeight(34)
	Style.Panel(s, s, "bg", 0.7, "white", 0.14, 10)
	local x = 3
	s.sides = {}
	for _, side in ipairs({ { "mine", L.FACE_MINE }, { "lead", L.FACE_LEAD } }) do
		local b = CreateFrame("Button", nil, s)
		b.ground = Style.Round(b, b, "white", 0, 6, "BACKGROUND")
		b.label = Style.Text(b, 13, "muted", "bold")
		b.label:SetPoint("CENTER")
		b.label:SetText(side[2])
		local w = math.ceil(Style.Width(b.label)) + 22
		b:SetSize(w, 28)
		b:SetPoint("LEFT", x, 0)
		x = x + w
		b:SetScript("OnClick", function() M.SetMode(side[1]) end)
		s.sides[side[1]] = b
	end
	s:SetWidth(x + 3)
	function s:Refresh()
		for key, b in pairs(self.sides) do
			b.ground:SetColor("white", key == mode and 0.18 or 0)
			b.label:SetColor(key == mode and "white" or "muted")
		end
	end
	f.segment = s
end

-- The notice of a newer version, for a player without CR Sidekick (UpdateCheck.lua): a button in the title bar, and a
-- card with the address to copy: the game opens no links.
local function buildUpdate()
	f.update = Style.Button(f.bar, "", nil, 34, function() f.updateCard:Show() end, "line", "down")
	Style.Hint(f.update, function() return f.update.tip end)
	local d = Style.Dialog(f, 460, 236, L.UPDATE_TITLE)
	d.line = Style.Text(d.body, 14, "soft", nil, 420, true)
	d.line:SetPoint("TOPLEFT")
	d.url = Style.Edit(d.body, 420, 38, nil, function() return addon.Update.URL end)
	d.url:SetPoint("TOPLEFT", 0, -62)
	d.tip = Style.Text(d.body, 13, "dim", nil, 420, true)
	d.tip:SetPoint("TOPLEFT", 0, -110)
	d.tip:SetText(L.UPDATE_COPY)
	d:SetScript("OnShow", function()
		d.line:SetText(string.format(L.UPDATE_LINE, addon.Update.Available() or "?", addon.Update.Own() or "?"))
		d.url:SetText(addon.Update.URL)
		d.url:SetFocus()
		d.url:HighlightText()
	end)
	f.updateCard = d
end

local function create()
	f = CreateFrame("Frame", "CRLootFrame", UIParent)
	f:SetSize(W, H)
	Style.Frame(f, HEAD, { moved = function(frame) windows().main = Style.Position(frame) end })
	local scale = tonumber(windows().mainScale)
	if scale and scale >= 0.5 and scale <= 2 then f:SetScale(scale) end
	Style.Place(f, windows().main, { "CENTER", 0, 40 })
	f:Hide()
	f:SetScript("OnShow", function()
		M.Refresh()
		-- Each opening asks for newer raids (at most every half minute).
		if Signup() then Signup().Opened() end
		-- And for the bosses killed this week: the game knows them once it is asked.
		if addon.Kill then addon.Kill.Ask() end
	end)
	f:SetScript("OnHide", function() M.CloseList() end)
	-- The raid's picture, let through less and less toward the bottom, where the texts are.
	f.art = Style.Cover(f, W, H, 14, { { 0, 0.38 }, { 0.45, 0.18 }, { 1, 0.06 } }, "BACKGROUND", -5)
	buildPicker()
	f.close = Style.IconButton(f.bar, "close", 34, function() f:Hide() end, L.CLOSE, true)
	f.close:SetPoint("TOPRIGHT", -14, -14)
	f.options = Style.IconButton(f.bar, "options", 34, function() addon.OptionsUI.Toggle() end, L.TAB_OPTIONS, true)
	f.options:SetPoint("RIGHT", f.close, "LEFT", -9, 0)
	f.craft = Style.IconButton(f.bar, "craft", 34, function() addon.CraftUI.Toggle() end, L.TAB_CRAFT, true)
	f.craft:SetPoint("RIGHT", f.options, "LEFT", -9, 0)
	local badge = CreateFrame("Frame", nil, f.craft)
	badge:SetSize(17, 17)
	badge:SetPoint("CENTER", f.craft, "TOPRIGHT", -3, -3)
	badge:SetFrameLevel(f.craft:GetFrameLevel() + 3)
	Style.Round(badge, badge, "gold", 1, 8, "ARTWORK")
	badge.n = Style.Text(badge, 11, "ink", "bold")
	badge.n:SetPoint("CENTER")
	f.badge = badge
	buildSegment()
	buildTabs()
	-- The page's place.
	f.page = CreateFrame("Frame", nil, f)
	f.page:SetPoint("TOPLEFT", PAD, -(HEAD + TABS + TOP))
	f.page:SetSize(M.PW, M.PH)
	f.none = CreateFrame("Frame", nil, f.page)
	f.none:SetAllPoints()
	f.none.title = Style.Text(f.none, 30, "text", "title")
	f.none.title:SetPoint("CENTER", 0, 34)
	f.none.text = Style.Text(f.none, 15, "muted", nil, 460, true)
	f.none.text:SetPoint("TOP", f.none.title, "BOTTOM", 0, -12)
	f.none.text:SetJustifyH("CENTER")
	f.none.ask = Style.Button(f.none, L.ASK_AGAIN, nil, 40, function()
		Signup().Refresh()
		M.Refresh()
	end, "plain", "sync")
	f.none.ask:SetPoint("TOP", f.none.text, "BOTTOM", 0, -20)
	buildFoot()
	buildUpdate()
	buildList()
	Style.Resizer(f, {
		min = 0.7, max = 1.6,
		scaled = function(frame)
			windows().mainScale = frame:GetScale()
			windows().main = Style.Position(frame)
		end,
		tooltip = function(tt)
			tt:AddLine(L.RESIZE_TT)
			tt:AddLine(L.RESIZE_TT_HINT, 0.7, 0.7, 0.7)
		end,
	})
end

-- Refreshing -------------------------------------------------------------------------------------------------------------

local function refreshHead(c)
	local raid = c.raid
	f.art:SetArt(raid and Art.Raid(raid) or nil)
	local thumb = raid and Art.Thumb(raid)
	f.picker.thumb:SetTexture(thumb)
	f.picker.thumb:SetShown(thumb ~= nil)
	f.picker.mark:SetShown(thumb == nil)
	f.picker.name:SetText(raid and M.Name(raid) or L.RAIDS_NONE_SHORT)
	f.picker.when:SetText(raid and sub(raid) or "")
	-- With no raid there is one line, in the middle, and nothing to open.
	f.picker.name:ClearAllPoints()
	f.picker.name:SetPoint(raid and "TOPLEFT" or "LEFT", 62, raid and -3 or 0)
	f.picker.arrow:SetShown(#c.raids > 0)
	f.picker:SetEnabled(#c.raids > 0)
	f.segment:SetShown(Loot.IsOfficer())
	f.segment:Refresh()
	f.segment:ClearAllPoints()
	f.segment:SetPoint("RIGHT", f.craft, "LEFT", -9, 0)
	local orders = addon.CraftUI and addon.CraftUI.ToAnswer() or 0
	f.badge:SetShown(orders > 0)
	f.badge.n:SetText(orders > 9 and "9+" or tostring(orders))
	local new = addon.Update and addon.Update.Available()
	f.update:SetShown(new ~= nil)
	if new then
		f.update.tip = string.format(L.UPDATE_LINE, new, addon.Update.Own() or "?")
		-- Beside the officers' switch there is room for the mark alone.
		f.update:SetText(Loot.IsOfficer() and "" or L.UPDATE_BUTTON)
		f.update:ClearAllPoints()
		f.update:SetPoint("RIGHT", Loot.IsOfficer() and f.segment or f.craft, "LEFT", -9, 0)
	end
end

local function refreshTabs(c)
	for i, b in ipairs(f.tabs) do
		local p = pages[mode][i]
		b:SetShown(p ~= nil and c.raid ~= nil)
		if p and c.raid then
			local value, off = p.value(c)
			local wizard, here = c.wizard, i == c.page
			local past = wizard and not here and i < wizard.max or false
			b.state = { here = here, past = past, off = off or wizard and i > wizard.max or false }
			b.name:SetText(p.title)
			b.value:SetText(value)
			b.num:SetText(tostring(i))
			b.num:SetShown(wizard ~= nil and not past)
			b.icon:SetShown(not wizard or past)
			b.icon:SetTexture(Style.IconPath(past and "check" or p.icon))
			b:SetEnabled(not b.state.off)
			b:Paint()
		end
	end
end

-- Refresh fills the window anew, when it is on screen, and the windows beside it.
function M.Refresh()
	if not f or not f:IsShown() then return end
	if mode == "lead" and not Loot.IsOfficer() then mode = "mine" end
	local c = M.Context()
	refreshHead(c)
	refreshTabs(c)
	for face, list in pairs(pages) do
		for i, p in ipairs(list) do
			local here = face == mode and i == c.page and c.raid ~= nil
			if here and not p.frame and p.build then
				p.frame = p.build(f.page)
				p.frame:SetPoint("TOPLEFT")
				p.frame:SetSize(M.PW, M.PH)
			end
			if p.frame then p.frame:SetShown(here) end
			if here and p.fill then p.fill(c) end
		end
	end
	f.none:SetShown(c.raid == nil)
	if c.raid then
		setFoot(pages[mode][c.page].foot(c))
	else
		local view = c.view or {}
		f.none.title:SetText(L.RAIDS_NONE_TITLE)
		f.none.text:SetText(mode == "lead" and (Loot.SiteSync() and L.RAIDS_NONE_LEAD or L.RAIDS_NO_DATA_LEAD)
			or view.asking and L.RAIDS_ASKING or (view.relay or view.at) and L.RAIDS_NONE_MINE or L.RAIDS_NO_DATA)
		f.none.ask:SetShown(mode == "mine" and not view.relay)
		setFoot(mode == "lead" and M.SyncFoot() or { plain = { L.CLOSE, function() f:Hide() end } })
	end
	if addon.LeadUI then addon.LeadUI.Refresh() end
end

-- Opening ----------------------------------------------------------------------------------------------------------------

-- Frame is the window, made if needed.
function M.Frame()
	if not f then create() end
	return f
end

function M.IsShown()
	return f ~= nil and f:IsShown() and true or false
end

function M.Hide()
	if f then f:Hide() end
end

-- Show opens the window: m its face (nil: as it was), i the tab, id the raid.
function M.Show(m, i, id)
	M.Frame()
	if m == "lead" and not Loot.IsOfficer() then m, i = "mine", nil end
	mode = m or mode
	if id then raidID = id end
	if mode == "mine" then land(raidID) end
	if i then at[mode] = i end
	if addon.LootPanel and mode == "lead" then addon.LootPanel.Hide() end
	if f:IsShown() then M.Refresh() else f:Show() end
	f:Raise()
end

function M.Toggle()
	if M.IsShown() then f:Hide() else M.Show() end
end

-- OpenSignup shows the player's own face at a raid: at its first step when it is not answered.
function M.OpenSignup(id)
	M.Show("mine", nil, id)
	return true
end
