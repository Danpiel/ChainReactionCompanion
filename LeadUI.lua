-- A raid as its officers run it: the four tabs of the window's "lead" face (MainUI.lua). Who signed up and what they
-- reserved, with the reserves' lock, the randoms' reserves, the raid's title and time and its place in the calendar;
-- the gathering, who is in the group, who can be called in and who is offline; the loot, which is a panel of its own
-- (LootPanel.lua); and what was given out. The raids' changes and the randoms go to the site with CR Sidekick
-- (Loot.EditRaid, SignupGame.Guest). Here too: /cr guest.
local _, addon = ...
local L, Style, Art, Items = addon.L, addon.Style, addon.Art, addon.Items
local LootCore, Loot, Core, M = addon.LootCore, addon.Loot, addon.SignupCore, addon.Main
local Invite, InviteCore, Options = addon.Invite, addon.InviteCore, addon.Options
local UI = {}
addon.LeadUI = UI

local PW, PH = M.PW, M.PH
local SIGNED, GATHER, LOOT, GIVEN = 1, 2, 3, 4
local TITLE_MAX, SR_MIN, SR_MAX = 60, 1, 3
local guests, edit -- the cards over the window: the randoms and the raid's title and time

local function Signup() return addon.Signup end

-- edits says this computer can change the site's raids: its CR Sidekick takes the changes there.
local function edits()
	return Loot.OwnSync() ~= nil
end

local function current()
	local c = M.Context()
	return c.mode == "lead" and c.raid or nil
end

local function names(list)
	return table.concat(list, ", ")
end

-- 1. The sign-ups ---------------------------------------------------------------------------------------------------------

local signed = { icon = "raid", title = L.TAB_SIGNED }

function signed.value(c)
	return (M.Signed(c.raid))
end

-- reserved is what the raid's people reserved, in the loot list's order: { { item, names } }, one per item.
local function reserved(raid)
	local out, by = {}, {}
	for _, r in ipairs(type(raid.reserves) == "table" and raid.reserves or {}) do
		if not by[r.item] then
			by[r.item] = { item = r.item, names = {}, at = 1e6 + #out }
			out[#out + 1] = by[r.item]
		end
		table.insert(by[r.item].names, r.name)
	end
	local n = 0
	for _, x in ipairs(type(raid.loot) == "table" and raid.loot or {}) do
		for _, id in ipairs(x.items or {}) do
			n = n + 1
			if by[id] then by[id].at = math.min(by[id].at, n) end
		end
	end
	table.sort(out, function(a, b) return a.at < b.at end)
	return out
end

local COL = (PW - 20) / 3.18

function signed.build(parent)
	local p = CreateFrame("Frame", nil, parent)
	p.title = Style.Text(p, 30, "text", "title")
	p.title:SetPoint("TOPLEFT")
	local h = PH - 46 - 52
	p.cards = {}
	local x = 0
	for i, w in ipairs({ COL, COL, COL * 1.18 }) do
		local card = Style.Card(p, w, h)
		card:SetPoint("TOPLEFT", x, -46)
		x = x + w + 10
		p.cards[i] = card
	end
	p.left = M.RoleList(p.cards[1], COL - 26, h - 16)
	p.left:SetPoint("TOPLEFT", 13, -8)
	p.right = M.RoleList(p.cards[2], COL - 26, h - 16)
	p.right:SetPoint("TOPLEFT", 13, -8)
	local sr, w = p.cards[3], COL * 1.18
	p.sr = sr
	sr.head = Style.Text(sr, 12, "dim", "bold")
	sr.head:SetPoint("TOPLEFT", 13, -14)
	sr.head:SetText(L.TAB_RESERVES)
	sr.state = Style.Text(sr, 12, "mint", "bold")
	sr.state:SetPoint("TOPRIGHT", -13, -14)
	sr.scroll = Style.Scroll(sr, w - 24, h - 46)
	sr.scroll:SetPoint("TOPLEFT", 13, -36)
	sr.none = Style.Text(sr, 13, "muted", nil, w - 28, true)
	sr.none:SetPoint("TOPLEFT", 13, -40)
	sr.none:SetText(L.NOBODY_RESERVED)
	sr.rows = Style.Pool(function()
		local b = CreateFrame("Button", nil, sr.scroll.child)
		b:SetSize(w - 34, 36)
		b.icon = Style.ItemIcon(b, 28)
		b.icon:SetPoint("LEFT")
		b.name = Style.Text(b, 13, "epic", "bold", w - 72)
		b.name:SetPoint("TOPLEFT", 37, -3)
		b.who = Style.Text(b, 12, "soft", nil, w - 72)
		b.who:SetPoint("BOTTOMLEFT", 37, 3)
		Style.ItemHover(b, function() return b.id and { id = b.id, link = b.link } end)
		b:SetScript("OnClick", function(self) self:ModifiedClick() end)
		return b
	end)
	p.lock = Style.Button(p, L.RESERVES_CLOSE, nil, 36, function()
		local raid = current()
		if raid then Loot.EditRaid(raid.id, { Status = raid.status == "open" and "locked" or "open" }) end
	end, "plain", "lock")
	p.guest = Style.Button(p, L.GUEST_BUTTON, nil, 36, function()
		local raid = current()
		if raid then UI.OpenGuests(raid.id) end
	end, "plain", "plus")
	p.edit = Style.Button(p, L.EDIT_BUTTON, nil, 36, function() UI.OpenEdit() end, "plain", "pencil")
	p.calendar = Style.Button(p, L.CALENDAR_BUTTON, nil, 36, function()
		if p.event then addon.Guild.AddToCalendar(p.event) end
	end, "plain", "calendar")
	local last
	for _, b in ipairs({ p.lock, p.guest, p.edit, p.calendar }) do
		if last then b:SetPoint("LEFT", last, "RIGHT", 8, 0) else b:SetPoint("BOTTOMLEFT", 0, 4) end
		last = b
	end
	-- What a button does not do without CR Sidekick, or for a raid that is over.
	for _, b in ipairs({ p.lock, p.guest, p.edit }) do
		if b.SetMotionScriptsWhileDisabled then b:SetMotionScriptsWhileDisabled(true) end
		b:HookScript("OnEnter", function(self)
			if self:IsEnabled() or edits() then return end
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:AddLine(L.RAID_NEED_SIDEKICK_UI, 1, 1, 1, true)
			GameTooltip:Show()
		end)
		b:HookScript("OnLeave", function() GameTooltip:Hide() end)
	end
	return p
end

function signed.fill(c)
	local p, raid = signed.frame, c.raid
	local groups, n = M.People(raid.signups)
	local size = Art.Size(raid)
	p.title:SetText(size and string.format(n > size and L.SIGNED_TITLE_OVER or L.SIGNED_TITLE_OF, n, size)
		or string.format(L.SIGNED_TITLE, n))
	p.left:Set({ { icon = "tank", title = L.ROLE_GROUPS.tank, people = groups.tank },
		{ icon = "healer", title = L.ROLE_GROUPS.healer, people = groups.healer } })
	p.right:Set({ { icon = "dps", title = L.ROLE_GROUPS.dps, people = groups.dps } })
	local open, sr = raid.status == "open", p.sr
	sr.state:SetText(open and L.RESERVES_ARE_OPEN or L.RESERVES_ARE_CLOSED)
	sr.state:SetColor(open and "mint" or "warn")
	local list = reserved(raid)
	for i, r in ipairs(list) do
		local b = sr.rows:Get(i)
		local name, quality, link = Items.Of(raid, r.item)
		b.id, b.link = r.item, link
		b.icon:Set(r.item)
		b.name:SetText(name)
		b.name:SetColor(Style.QualityColor(quality))
		b.who:SetText(names(r.names))
		b:ClearAllPoints()
		b:SetPoint("TOPLEFT", 0, -(i - 1) * 37)
	end
	sr.rows:Rest(#list)
	sr.scroll:SetContent(#list * 37)
	sr.none:SetShown(#list == 0)
	p.lock:SetText(open and L.RESERVES_CLOSE or raid.status == "done" and L.RAID_REOPEN or L.RESERVES_OPEN)
	p.lock:SetEnabled(edits())
	p.guest:SetEnabled(edits() and raid.status ~= "done")
	p.edit:SetEnabled(edits())
	-- The guild calendar: the site's event of this raid, when the player may add it.
	p.event = nil
	local state = nil
	if addon.Guild and addon.Guild.Upcoming and addon.Guild.CanAdd() then
		for _, e in ipairs(addon.Guild.Upcoming()) do
			if e.id == "raid-" .. tostring(raid.id) then
				state = (e.calendar or e.added or e.inGame) and "in" or e.missing and "out" or nil
				p.event = state == "out" and e or nil
			end
		end
	end
	p.calendar:SetShown(state ~= nil)
	p.calendar:SetText(state == "in" and L.CALENDAR_DONE or L.CALENDAR_BUTTON)
	p.calendar:SetIcon(state == "in" and "check" or "calendar")
	p.calendar:SetEnabled(state == "out")
end

function signed.foot()
	local spec = M.SyncFoot()
	spec.gold = { L.TO_GATHER, "chevron", function() M.Go(GATHER) end }
	return spec
end

-- 2. The gathering ------------------------------------------------------------------------------------------------------

local gather = { icon = "horn", title = L.TAB_GATHER }

-- sorted parts a raid's people by where they are: { group, online, offline }, those in the group who did not sign up
-- last in it; and the invites' plan.
local function sorted(raid)
	local opts = Invite.Opts(Options.Get().InviteMaybe)
	local out, seen = { group = {}, online = {}, offline = {} }, {}
	local groups = M.People(raid.signups)
	for _, role in ipairs({ "tank", "healer", "dps" }) do
		for _, p in ipairs(groups[role]) do
			local key = LootCore.Fold(p.name)
			if not seen[key] then
				seen[key] = true
				local state = InviteCore.State(p.name, opts)
				local list = (state == "me" or state == "group") and out.group or state == "offline" and out.offline or out.online
				if state == "unknown" and next(opts.online or {}) ~= nil and not p.guest then p.note = L.INV_STATE.unknown end
				list[#list + 1] = p
			end
		end
	end
	local strangers = {}
	for key, name in pairs(opts.present) do
		if not seen[key] then
			local e = Signup().RosterEntry(name)
			strangers[#strangers + 1] = { name = name, class = e and e.class or Signup().GuestClass(name), note = L.NOT_SIGNED,
				noteColor = "warn" }
		end
	end
	table.sort(strangers, function(a, b) return a.name < b.name end)
	for _, p in ipairs(strangers) do out.group[#out.group + 1] = p end
	return out, InviteCore.Plan(raid.signups or {}, opts), #strangers
end

function gather.value(c)
	local n = 0
	for _ in pairs(Loot.Present()) do n = n + 1 end
	-- Alone the player is in no group.
	if n <= 1 then return L.GATHER_NOT_YET end
	local out, _, strangers = sorted(c.raid)
	return string.format(L.IN_GROUP, #out.group - strangers)
end

-- column is a card of people with its count, w by h; rows with a button at the right when act is given.
local function column(parent, w, h, title, color, act)
	local card = Style.Card(parent, w, h)
	card.title = Style.Text(card, 14, color, "bold")
	card.title:SetPoint("TOPLEFT", 13, -13)
	card.title:SetText(title)
	card.count = Style.Text(card, 19, "text", "bold")
	card.count:SetPoint("TOPRIGHT", -14, -10)
	card.scroll = Style.Scroll(card, w - 22, h - 48)
	card.scroll:SetPoint("TOPLEFT", 13, -40)
	card.rows = Style.Pool(function()
		local r = Style.Person(card.scroll.child, w - 32, 30, act and 84 or 0)
		if act then
			r.act = Style.Button(r, L.CALL_IN, 76, 26, function() act(r.person.name) end, "line")
			r.act:SetPoint("RIGHT", 0, 0)
		end
		return r
	end)
	function card:Set(list)
		self.count:SetText(tostring(#list))
		for i, p in ipairs(list) do
			local r = self.rows:Get(i)
			r:Set(p)
			if r.act then
				local asked = Invite.Asked(p.name)
				r.act:SetText(asked and L.CALLED or L.CALL_IN)
				r.act:SetEnabled(not asked and Invite.CanInvite())
			end
			r:ClearAllPoints()
			r:SetPoint("TOPLEFT", 0, -(i - 1) * 31)
		end
		self.rows:Rest(#list)
		self.scroll:SetContent(#list * 31)
	end
	return card
end

function gather.build(parent)
	local p = CreateFrame("Frame", nil, parent)
	p.title = Style.Text(p, 30, "text", "title")
	p.title:SetPoint("TOPLEFT")
	p.count = Style.Text(p, 15, "soft")
	p.count:SetPoint("TOPRIGHT", 0, -10)
	local h, unit = PH - 46 - 52, (PW - 20) / 3.08
	p.online = column(p, unit * 1.28, h, L.GATHER_ONLINE, "pale", function(name) Invite.InviteOne(name) end)
	p.online:SetPoint("TOPLEFT", 0, -46)
	p.group = column(p, unit, h, L.GATHER_GROUP, "mint")
	p.group:SetPoint("LEFT", p.online, "RIGHT", 10, 0)
	p.offline = column(p, unit * 0.8, h, L.GATHER_OFFLINE, "muted")
	p.offline:SetPoint("LEFT", p.group, "RIGHT", 10, 0)
	p.call = Style.Button(p, L.GATHER_CALL, nil, 36, function() Invite.ToggleGather(current()) end, "plain", "horn")
	p.call:SetPoint("BOTTOMLEFT", 0, 4)
	p.hint = Style.Text(p, 13, "muted", nil, 360)
	p.hint:SetPoint("LEFT", p.call, "RIGHT", 12, 0)
	p:SetScript("OnShow", Invite.AskRoster)
	-- The clock to the start moves by itself.
	p:SetScript("OnUpdate", function(self, elapsed)
		self.tick = (self.tick or 0) + elapsed
		if self.tick < 15 then return end
		self.tick = 0
		M.Refresh()
	end)
	Invite.AskRoster()
	return p
end

function gather.fill(c)
	local p, raid = gather.frame, c.raid
	local out, plan, strangers = sorted(raid)
	p.plan = plan
	p.title:SetText(raid.status == "done" and L.RAID_OVER_TITLE or M.Countdown(raid))
	local _, n = M.People(raid.signups)
	p.count:SetText(string.format(L.IN_GROUP_OF, #out.group - strangers, n))
	p.online:Set(out.online)
	p.group:Set(out.group)
	p.offline:Set(out.offline)
	local g = Invite.Gathering()
	if g then
		local left = Invite.GatherLeft()
		p.call:SetText(string.format(L.GATHER_END, math.floor(left / 60), left % 60))
		p.call:SetLook("line")
		p.hint:SetText(string.format(L.GATHER_CAME, Invite.GatherInvited()))
	else
		p.call:SetText(L.GATHER_CALL)
		p.call:SetLook("plain")
		p.hint:SetText(Invite.CanInvite() and L.GATHER_CALL_HINT or L.GATHER_NOT_LEADER)
	end
	p.call:SetEnabled(g ~= nil or Invite.CanInvite())
end

function gather.foot(c)
	local spec = M.SyncFoot()
	local n = #gather.frame.plan.invite
	if n > 0 then
		spec.gold = { string.format(L.INVITE_ALL, n), "raid", function() Invite.InviteSignups(c.raid) end,
			off = not Invite.CanInvite() }
	else
		spec.gold = { #gather.frame.plan.offline == 0 and L.ALL_IN_TO_LOOT or L.TO_LOOT, "chevron", function() M.Go(LOOT) end }
	end
	return spec
end

-- 3. The loot is LootPanel's.
local loot = { icon = "bag", title = L.TAB_LOOT, panel = true }

function loot.value()
	return addon.LootPanel.Value()
end

-- 4. What was given out ----------------------------------------------------------------------------------------------------

local given = { icon = "flag", title = L.TAB_GIVEN }

local function awards(raid)
	return LootCore.RaidAwards(Loot.DB(), raid, time())
end

function given.value(c)
	return string.format(L.GIVEN_VALUE, #awards(c.raid))
end

-- LogRows is the list of what was given out, the latest on top: parent and w as wide, wide rows with the time. It
-- returns a function that fills it for a raid and gives its height; the arrow at a row's end takes the award back after
-- a second click.
function UI.LogRows(parent, w)
	local rowH = 46
	local rows = Style.Pool(function()
		local r = CreateFrame("Button", nil, parent)
		r:SetSize(w, rowH)
		r.icon = Style.ItemIcon(r, 32)
		r.icon:SetPoint("LEFT")
		r.name = Style.Text(r, 14, "epic", "bold", w - 140)
		r.name:SetPoint("TOPLEFT", 42, -6)
		r.who = Style.Text(r, 13, "soft", nil, w - 140)
		r.who:SetPoint("BOTTOMLEFT", 42, 6)
		r.at = Style.Text(r, 12, "dim")
		r.at:SetPoint("RIGHT", -84, 0)
		r.undo = Style.Button(r, L.UNDO, 76, 26, nil, "ghost")
		r.undo:SetPoint("RIGHT", 0, 0)
		Style.Confirm(r.undo, L.UNDO_SURE, function() Loot.Undo(r.uid, r.raid) end)
		r.rule = Style.Rule(r)
		r.rule:SetPoint("BOTTOMLEFT")
		r.rule:SetPoint("BOTTOMRIGHT")
		Style.ItemHover(r, function() return r.id and { id = r.id, link = r.link } end)
		r:SetScript("OnClick", function(self) self:ModifiedClick() end)
		return r
	end)
	return function(raid, y)
		local list = awards(raid)
		for i = #list, 1, -1 do
			local a, k = list[i], #list - i + 1
			local r = rows:Get(k)
			local name, quality, link = Items.Of(raid, a.item)
			local e = Signup().RosterEntry(a.name)
			r.uid, r.raid, r.id, r.link = a.uid, raid, a.item, link
			r.icon:Set(a.item)
			r.name:SetText(name)
			r.name:SetColor(Style.QualityColor(a.quality or quality))
			r.who:SetText(Style.ClassText(a.name, e and e.class) .. Style.Color("dim", ", " .. (L.AWARD_KINDS[a.kind] or a.kind)))
			r.at:SetText(M.Clock(a.at))
			r:ClearAllPoints()
			r:SetPoint("TOPLEFT", 0, -(y + (k - 1) * rowH))
			r.rule:SetShown(k < #list)
		end
		rows:Rest(#list)
		return #list * rowH, #list
	end
end

function given.build(parent)
	local p = CreateFrame("Frame", nil, parent)
	p.title = Style.Text(p, 30, "text", "title")
	p.title:SetPoint("TOPLEFT")
	p.none = Style.Text(p, 15, "muted", nil, PW, true)
	p.none:SetPoint("TOPLEFT", 0, -46)
	p.none:SetText(L.GIVEN_NONE)
	p.card = Style.Card(p, PW, PH - 46)
	p.card:SetPoint("TOPLEFT", 0, -46)
	p.scroll = Style.Scroll(p.card, PW - 22, PH - 46 - 12)
	p.scroll:SetPoint("TOPLEFT", 14, -6)
	p.log = UI.LogRows(p.scroll.child, PW - 36)
	return p
end

function given.fill(c)
	local p = given.frame
	local h, n = p.log(c.raid, 0)
	p.title:SetText(string.format(L.GIVEN_TITLE, n))
	p.none:SetShown(n == 0)
	p.card:SetShown(n > 0)
	p.scroll:SetContent(h)
end

local sure -- the raid id "Finish" was clicked for once: a second click finishes it
function given.foot(c)
	local spec, raid = M.SyncFoot(), c.raid
	-- Not days before it: a raid called off is taken away on the site.
	if raid.status ~= "done" and edits() and (raid.starts or 0) < time() + 3600 then
		spec.gold = { sure == raid.id and L.FINISH_SURE or L.RAID_FINISH, "flag", function()
			if sure == raid.id then
				sure = nil
				return Loot.EditRaid(raid.id, { Status = "done" })
			end
			sure = raid.id
			M.Refresh()
			if C_Timer and C_Timer.After then
				C_Timer.After(4, function()
					if sure == raid.id then
						sure = nil
						M.Refresh()
					end
				end)
			end
		end }
	end
	return spec
end

M.Pages("lead", { signed, gather, loot, given })

-- The raid's title, time and reserves --------------------------------------------------------------------------------------

-- typed is a time as the field shows it and takes it back (LootCore.ParseWhen).
local function typed(t)
	return Loot.Safe(date, "%d.%m %H:%M", t) or ""
end

local function buildEdit()
	local d = Style.Dialog(M.Frame(), 460, 330, L.EDIT_BUTTON)
	local b = d.body
	local function label(s, y)
		local fs = Style.Text(b, 13, "muted")
		fs:SetPoint("TOPLEFT", 0, y)
		fs:SetText(s)
		return fs
	end
	label(L.RAID_TITLE, 0)
	d.name = Style.Edit(b, 420, 36)
	d.name:SetMaxLetters(TITLE_MAX)
	d.name:SetPoint("TOPLEFT", 0, -20)
	label(L.RAID_STARTS, -70)
	d.starts = Style.Edit(b, 200, 36)
	d.starts:SetMaxLetters(16)
	d.starts:SetPoint("TOPLEFT", 0, -90)
	label(L.RAID_SR_LABEL, -70):SetPoint("TOPLEFT", 220, -70)
	d.less = Style.IconButton(b, "minus", 36, function() d:SetSR(d.sr - 1) end, nil, true)
	d.less:SetPoint("TOPLEFT", 220, -90)
	d.count = Style.Text(b, 18, "text", "bold", 40)
	d.count:SetJustifyH("CENTER")
	d.count:SetPoint("LEFT", d.less, "RIGHT", 2, 0)
	d.more = Style.IconButton(b, "plus", 36, function() d:SetSR(d.sr + 1) end, nil, true)
	d.more:SetPoint("LEFT", d.count, "RIGHT", 2, 0)
	d.error = Style.Text(b, 13, "warn", nil, 420, true)
	d.error:SetPoint("TOPLEFT", 0, -140)
	function d:SetSR(n)
		self.sr = math.max(SR_MIN, math.min(SR_MAX, n))
		self.count:SetText(tostring(self.sr))
		self.less:SetEnabled(self.sr > SR_MIN)
		self.more:SetEnabled(self.sr < SR_MAX)
	end
	d.save = Style.Button(b, L.SAVE, nil, 40, function()
		local raid = current()
		if not raid then return d:Hide() end
		local fields, s = {}, (d.name:GetText() or ""):gsub("^%s+", ""):gsub("%s+$", "")
		if s ~= "" and s ~= raid.title then fields.Title = s end
		local when = d.starts:GetText()
		if when ~= typed(raid.starts) then
			fields.Starts = LootCore.ParseWhen(when, time(), date, time)
			if not fields.Starts then return d.error:SetText(L.RAID_STARTS_WRONG) end
		end
		if d.sr ~= raid.sr then fields.SR = d.sr end
		if next(fields) then Loot.EditRaid(raid.id, fields) end
		d:Hide()
	end, "gold", "check")
	d.save:SetPoint("BOTTOMRIGHT")
	-- The changes the site does not have yet can still be dropped.
	d.undo = Style.Button(b, L.RAID_AS_ON_SITE, nil, 40, function()
		local raid = current()
		local list = Loot.DB().RaidEdits
		for i, rec in ipairs(raid and raid.edit and list or {}) do
			if rec == raid.edit then table.remove(list, i) break end
		end
		d:Hide()
		Loot.Refresh()
	end, "plain", "undo")
	d.undo:SetPoint("BOTTOMLEFT")
	edit = d
end

function UI.OpenEdit()
	local raid = current()
	if not raid then return end
	if not edit then buildEdit() end
	edit.name:SetText(raid.title or "")
	edit.starts:SetText(typed(raid.starts))
	edit:SetSR(raid.sr or 1)
	edit.error:SetText("")
	edit.undo:SetShown(raid.edit ~= nil)
	edit:Show()
end

-- The randoms ----------------------------------------------------------------------------------------------------------------

-- A random from outside the guild tells the officer the items: the officer names them (or takes the target) and picks
-- the items in the raid's loot list. The reserve counts in the rolls at once.

local function fillGuests()
	local d = guests
	if not d or not d:IsShown() then return end
	local raid = LootCore.RaidByID(Loot.Sync(), d.raid)
	if not raid then return d:Hide() end
	local list, live = Core.Guests(raid), raid.status ~= "done"
	local chosen = d.chosen
	local x, here = 0, false
	for i, g in ipairs(list) do
		local b = d.chips:Get(i)
		local on = chosen ~= nil and LootCore.Fold(g.name) == LootCore.Fold(chosen)
		here = here or on
		b.guest = g.name
		b:SetText(string.format("%s  %d/%d", g.name, #g.reserves, raid.sr or 0))
		b:SetLook(on and "gold" or "plain")
		b:ClearAllPoints()
		b:SetPoint("TOPLEFT", x, -48)
		x = x + b:GetWidth() + 6
		-- As many as the card is wide.
		b:SetShown(x <= d.body:GetWidth())
	end
	d.chips:Rest(#list)
	d.none:SetShown(#list == 0)
	d.remove:SetShown(here and live)
	local held = {}
	for _, id in ipairs(chosen and Core.Answer(raid, chosen).reserves or {}) do held[id] = true end
	local note, color
	if d.why then
		note, color = string.format(L.GUEST_CANNOT[d.why] or tostring(d.why), d.whyName or "?"), "warn"
	elseif not chosen then
		note = L.GUEST_FIRST
	else
		note = string.format(L.GUEST_PICKS, chosen, raid.sr or 0)
	end
	d.note:SetText(note)
	d.note:SetColor(color or "muted")
	local listed = #(raid.loot or {}) > 0
	d.picker:SetShown(listed)
	d.unlisted:SetShown(not listed)
	if listed then
		d.picker:Set(raid, held, { live = live and chosen ~= nil, class = chosen and Signup().GuestClass(chosen) or nil,
			wants = function(id)
				local out = {}
				for _, r in ipairs(LootCore.Reserves(raid, id)) do
					if not chosen or LootCore.Fold(r.name) ~= LootCore.Fold(chosen) then out[#out + 1] = r.name end
				end
				return out
			end })
	end
end

local function choose(name)
	local kept = Core.GuestName(name)
	guests.why, guests.whyName = nil, name
	if kept then
		guests.chosen = kept
		guests.name:SetText(kept)
	elseif name and name ~= "" then
		guests.why = "name"
	end
	fillGuests()
end

local function changeGuest(fields)
	local d = guests
	if not d.chosen then return end
	local kept, why = Signup().Guest(d.raid, d.chosen, fields)
	d.why, d.whyName = not kept and why or nil, d.chosen
	if kept and fields.remove then
		d.chosen = nil
		d.name:SetText("")
	end
	fillGuests()
end

local function buildGuests()
	local d = Style.Dialog(M.Frame(), 640, 560, L.GUESTS_TITLE)
	guests = d
	local b, w = d.body, 600
	d.name = Style.Edit(b, 240, 36, function(s)
		if s ~= "" and s ~= d.chosen then choose(s) end
	end, function() return d.chosen or "" end, L.GUEST_NAME_GHOST)
	d.name:SetPoint("TOPLEFT")
	d.target = Style.Button(b, L.GUEST_TAKE_TARGET, nil, 36, function()
		local name = Signup().TargetName()
		if name then return choose(name) end
		d.why, d.whyName = "target", nil
		fillGuests()
	end, "plain")
	d.target:SetPoint("LEFT", d.name, "RIGHT", 8, 0)
	d.remove = Style.Button(b, L.GUEST_REMOVE, nil, 36, function() changeGuest({ remove = true }) end, "ghost", "close")
	d.remove:SetPoint("LEFT", d.target, "RIGHT", 8, 0)
	d.chips = Style.Pool(function()
		return Style.Button(b, "", nil, 30, function(self) choose(self.guest) end, "plain")
	end)
	d.none = Style.Text(b, 13, "dim")
	d.none:SetPoint("TOPLEFT", 0, -54)
	d.none:SetText(L.GUESTS_NONE)
	d.note = Style.Text(b, 14, "muted", nil, w)
	d.note:SetPoint("TOPLEFT", 0, -90)
	d.picker = addon.MemberUI.Picker(b, w, 560 - 58 - 18 - 114, function(id) changeGuest({ item = id }) end, fillGuests)
	d.picker:SetPoint("TOPLEFT", 0, -114)
	d.unlisted = Style.Text(b, 14, "muted", nil, w, true)
	d.unlisted:SetPoint("TOPLEFT", 0, -124)
	d.unlisted:SetText(L.GUESTS_NO_LOOT)
	d:SetScript("OnShow", fillGuests)
end

-- OpenGuests shows the randoms' card for a raid, with name chosen when it is given.
function UI.OpenGuests(id, name)
	M.Show("lead", SIGNED, id)
	if not M.IsShown() or M.Mode() ~= "lead" then return end
	if not guests then buildGuests() end
	if guests.raid ~= id then guests.chosen = nil end
	guests.raid, guests.why = id, nil
	guests.name:SetText(guests.chosen or "")
	if guests:IsShown() then fillGuests() else guests:Show() end
	if name then choose(name) end
end

-- Guests is the randoms' card and Edit the raid's, nil before they are first shown.
function UI.Guests() return guests end
function UI.Edit() return edit end

-- Command is /cr guest (rest: what follows it), for the raid the loot is for (Loot.Raid): alone it opens the card;
-- "Name" opens it with the random chosen; "Name [item]" (a shift-clicked link or an item id) takes the item for the
-- random, or gives it back when held; "Name -" takes the random out of the raid. The chat says what came of it.
function UI.Command(rest)
	local r = Loot.Raid()
	if not r then return Loot.Print(L.RAID_NONE) end
	local name, arg = (rest or ""):match("^%s*(%S*)%s*(.-)%s*$")
	if name == "" or arg == "" then return UI.OpenGuests(r.id, name ~= "" and name or nil) end
	local fields, it
	if arg == "-" then
		fields = { remove = true }
	else
		it = Loot.ItemOf(arg)
		local id = it and it.id or tonumber(arg)
		if not id then return Loot.Print(L.GUEST_USAGE) end
		fields = { item = id }
	end
	local kept, why = Signup().Guest(r.id, name, fields)
	if not kept then
		return Loot.Print(string.format(L.GUEST_CANNOT[why] or tostring(why), Core.GuestName(name) or name))
	end
	if fields.remove then return Loot.Print(string.format(L.GUEST_REMOVED, kept)) end
	local after = LootCore.RaidByID(Loot.Sync(), r.id) or r
	local held, has = Core.Answer(after, kept).reserves, false
	for _, id in ipairs(held) do
		if id == fields.item then has = true end
	end
	local item = it and it.link or LootCore.ItemName(after, fields.item) or string.format(L.ITEM, fields.item)
	Loot.Print(string.format(has and L.GUEST_TAKEN or L.GUEST_GIVEN_BACK, kept, item, #held, after.sr or 0))
end

-- Refresh keeps the card open over the window up to date (MainUI refreshes the pages).
UI.Refresh = fillGuests
