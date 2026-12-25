-- CommCore.lua without the game: the addon messages written and read, cut into frames and put together again, and
-- paced the way the client takes them.
local addon = {}
assert(loadfile('CommCore.lua'))('test', addon)
local C = addon.Comm

-- validUTF8 says s is whole UTF-8: no character cut at either end.
local function validUTF8(s)
	local i = 1
	while i <= #s do
		local b = s:byte(i)
		local n = b < 0x80 and 0 or b >= 0xF0 and 3 or b >= 0xE0 and 2 or b >= 0xC0 and 1 or nil
		if not n or i + n > #s then return false end
		for j = i + 1, i + n do
			local c = s:byte(j)
			if c < 0x80 or c >= 0xC0 then return false end
		end
		i = i + n + 1
	end
	return true
end

-- Values: whatever a field holds comes back as it was, and a frame never carries a space, a pipe or a separator of
-- its own.
for _, s in ipairs({ 'MC: Ragnaros', 'a,b;c:d=e+f%g|h', 'Огненные Недра', '', ' two  spaces ', 'tab\tand\nnewline' }) do
	local e = C.Escape(s)
	assert(not e:find('[ |;,:=\t\n]'), e)
	assert(C.Unescape(e) == s, s)
end
assert(C.Escape(nil) == '' and C.Escape(42) == '42')
local msg = C.Encode({ { 'T', 'MC, вторник; 20:00', 7, { 1, 2, 3 } }, { 'B', 'Ragnaros', {} } })
local recs = C.Decode(msg)
assert(#recs == 2 and recs[1][1] == 'T' and C.Text(recs[1][2]) == 'MC, вторник; 20:00')
assert(C.Number(recs[1][3]) == 7)
local list = C.Numbers(recs[1][4])
assert(#list == 3 and list[1] == 1 and list[3] == 3)
assert(#C.Numbers(recs[2][3]) == 0 and #C.List('') == 0)
assert(C.Number('-3') == -3 and C.Number('1.5') == nil and C.Number('x') == nil and C.Number('') == nil)
assert(C.Number(nil) == nil and C.Numbers('1:x:3') == nil)

-- Hashes and ids.
assert(C.Hash('abc'):match('^%x%x%x%x%x%x%x%x$') and C.Hash('abc') == C.Hash('abc') and C.Hash('abc') ~= C.Hash('abd'))
assert(C.Base36(0) == '0' and C.Base36(35) == 'z' and C.Base36(36) == '10' and C.Base36(1679615) == 'zzzz')

-- Frames: at most 250 bytes each, never cut inside a character, put together again in any order.
local long = {}
for i = 1, 400 do long[#long + 1] = 'Сила зверя ' .. i end
local payload = C.Encode({ long })
local frames = assert(C.Frames('a1', payload))
assert(#frames > 1)
local parts = {}
for i, f in ipairs(frames) do
	assert(#f <= C.FRAME_MAX, #f)
	assert(not f:find('[ |]'), 'a frame never holds a space or a pipe')
	local head, part = f:match('^(1a1%.' .. i .. '%.' .. #frames .. ':)(.*)$')
	assert(head, f:sub(1, 20))
	assert(validUTF8(part), 'frame ' .. i .. ' cut a character')
	parts[i] = part
end
assert(table.concat(parts) == payload)
local inbox = C.NewInbox(60)
for i = #frames, 2, -1 do
	local got, why = inbox:Add('Тошка-Forever', frames[i], 100)
	assert(got == nil and why == 'wait')
end
assert(inbox:Add('Тошка-Forever', frames[2], 100) == nil, 'a frame twice counts once')
assert(inbox:Add('Тошка-Forever', frames[1], 100) == payload)
-- One frame is a whole message; an empty one too.
assert(#C.Frames('b', '') == 1 and inbox:Add('X', C.Frames('b', '')[1], 1) == '')
assert(inbox:Add('X', C.Frames('b', 'A')[1], 1) == 'A')
-- Another version, or no frame at all, is turned away.
assert(select(2, inbox:Add('X', '2ab.1.1:A', 1)) == 'version')
for _, bad in ipairs({ 'hello', '1ab.0.1:A', '1ab.3.2:A', '1ab.1.999:A', '1.1.1:A' }) do
	assert(select(2, inbox:Add('X', bad, 1)) == 'frame', bad)
end
assert(C.Frames('c', string.rep('x', 300 * 250)) == nil, 'too long for one message')

-- Two senders with the same id stay apart; a message whose frames stop coming is dropped; a sender has four messages
-- under way at most.
local two = assert(C.Frames('z', string.rep('y', 400)))
assert(#two == 2)
inbox:Add('A', two[1], 10)
inbox:Add('B', two[2], 10)
assert(inbox:Add('A', two[2], 11) == string.rep('y', 400))
assert(inbox:Add('B', two[1], 11) == string.rep('y', 400))
inbox:Add('A', two[1], 20)
inbox:Purge(20 + 61)
assert(inbox:Add('A', two[2], 82) == nil, 'the first half was dropped')
inbox = C.NewInbox()
for i = 1, 5 do inbox:Add('A', (C.Frames('m' .. i, string.rep('q', 400)))[1], i) end
local n = 0
for _ in pairs(inbox.parts) do n = n + 1 end
assert(n == 4, n)
assert(inbox:Add('A', (C.Frames('m1', string.rep('q', 400)))[2], 9) == nil, 'the oldest went')
assert(inbox:Add('A', (C.Frames('m5', string.rep('q', 400)))[2], 9) == string.rep('q', 400))

-- Pacing: eight frames at once, then one a second; a message of one frame goes before a long one's frames.
local out = C.NewOutbox(C.BURST, C.RATE)
local wire = {}
local function send(frame, channel, target)
	wire[#wire + 1] = { frame = frame, channel = channel, target = target }
	return 'ok'
end
out:Push({ 'L1', 'L2', 'L3', 'L4', 'L5', 'L6', 'L7', 'L8', 'L9', 'L10' }, 'WHISPER', 'Тошка')
out:Push({ 'H' }, 'GUILD')
assert(out:Queued() == 11 and out:Queued('Тошка') == 10)
local wait = out:Pump(0, send)
assert(#wire == 8 and wire[1].frame == 'H' and wire[1].channel == 'GUILD' and wire[2].frame == 'L1')
assert(wait and math.abs(wait - 1) < 1e-9, wait)
assert(out:Pump(0.5, send) and #wire == 8, 'nothing before a whole token')
out:Pump(1, send)
assert(#wire == 9 and wire[9].frame == 'L8')
assert(out:Pump(100, send) == nil and #wire == 11 and wire[11].frame == 'L10')
-- After a long quiet the burst is whole again, not more.
for i = 1, 12 do out:Push({ 'S' .. i }, 'WHISPER', 'Вася') end
out:Pump(1000, send)
assert(#wire == 19 and out:Queued() == 4)
-- Frames to someone gone offline are taken out.
out:Drop(function(target) return target == 'Вася' end)
assert(out:Queued() == 0 and out:Pump(2000, send) == nil)

-- The client wants a pause: the frame waits (two seconds, all tokens gone) and goes again; after ten refusals the rest
-- of its message is dropped. A failed frame drops the rest of its message, not the next message.
out = C.NewOutbox(8, 1)
local answers = { 'throttled', 'ok', 'ok' }
local tried = {}
local function flaky(frame)
	tried[#tried + 1] = frame
	return table.remove(answers, 1) or 'ok'
end
out:Push({ 'a1', 'a2' }, 'GUILD')
wait = out:Pump(0, flaky)
assert(wait == 2 and #tried == 1 and out:Queued() == 2)
assert(out:Pump(1, flaky) and #tried == 1, 'no tokens yet')
assert(out:Pump(3, flaky) == nil and table.concat(tried, ',') == 'a1,a1,a2')
local function stuck() return 'throttled' end
out:Push({ 'b1', 'b2' }, 'GUILD')
local t = 10
for _ = 1, 9 do
	assert(out:Pump(t, stuck) == 2)
	t = t + 10
end
assert(out:Pump(t, stuck) == nil and out:Queued() == 0, 'given up after ten tries')
out:Push({ 'c1', 'c2', 'c3' }, 'GUILD')
out:Push({ 'd1', 'd2' }, 'GUILD')
tried = {}
local function failFirst(frame)
	tried[#tried + 1] = frame
	return frame == 'c1' and 'failed' or 'ok'
end
out:Pump(1000, failFirst)
assert(table.concat(tried, ',') == 'c1,d1,d2', table.concat(tried, ','))

-- What the client's SendAddonMessage answers.
local enum = { Success = 0, InvalidPrefix = 1, AddonMessageThrottle = 3, ChannelThrottle = 8, GeneralError = 9,
	AddOnMessageLockdown = 11 }
assert(C.Result(false, 'error') == 'failed')
assert(C.Result(true, nil) == 'ok' and C.Result(true, true) == 'ok' and C.Result(true, false) == 'throttled')
assert(C.Result(true, 0, enum) == 'ok' and C.Result(true, 3, enum) == 'throttled' and C.Result(true, 8, enum) == 'throttled')
assert(C.Result(true, 11, enum) == 'throttled' and C.Result(true, 9, enum) == 'failed' and C.Result(true, 1, enum) == 'failed')
assert(C.Result(true, 3) == 'throttled' and C.Result(true, 8) == 'throttled' and C.Result(true, 5) == 'failed')

-- The game's "no such player" line, English, Russian and positional.
local p = C.Pattern("No player named '%s' is currently playing.")
assert(("No player named 'Тошка-Forever' is currently playing."):match(p) == 'Тошка-Forever')
assert(("No player named 'X' is playing."):match(p) == nil)
p = C.Pattern('Персонаж по имени "%s" сейчас не в игре.')
assert(('Персонаж по имени "Вася" сейчас не в игре.'):match(p) == 'Вася')
p = C.Pattern('%1$s: 100%% (%d)')
assert(('Коля: 100% (5)'):match(p) == 'Коля')
assert(C.Pattern(nil) == nil)

-- Messages other than replies.
local function parse(s) return C.Parse(C.Decode(s)) end
local h = parse(C.Hello(1700000000, 3))
assert(h.kind == 'H' and h.generated == 1700000000 and h.count == 3)
assert(parse('H').generated == 0, 'a bare hello reads')
assert(parse(C.Ask()).kind == 'A')
local q = C.Request({ [42] = 'deadbeef', [7] = '0badf00d', [8] = 'not hex', x = 'ab' })
assert(q == 'Q,42=deadbeef:7=0badf00d', q)
q = parse(q)
assert(q.kind == 'Q' and q.have[42] == 'deadbeef' and q.have[7] == '0badf00d' and q.have[8] == nil)
assert(next(parse(C.Request({})).have) == nil)
local s = parse(C.Signup({ Raid = 42, Status = 'yes', Spec = 'priest_healer', Reserves = { 18814, 17076 }, At = 1234 }))
assert(s.kind == 'S' and s.raid == 42 and s.status == 'yes' and s.spec == 'priest_healer' and s.at == 1234)
assert(#s.reserves == 2 and s.reserves[1] == 18814 and s.reserves[2] == 17076)
s = parse(C.Signup({ Raid = 42, Status = 'no', At = 1 }))
assert(s.spec == nil and s.reserves == nil, 'left as they are')
s = parse(C.Signup({ Raid = 42, Status = 'maybe', Reserves = {}, At = 1 }))
assert(s.reserves and #s.reserves == 0, 'an empty set takes every reserve back')
assert(parse('S,42,yes,-,-,') == nil and parse('S,x,yes,-,-,1') == nil and parse('S,42,yes,-,1:x,1') == nil)
local k = parse(C.Ack(42, 1234, 1300))
assert(k.kind == 'K' and k.raid == 42 and k.at == 1234 and k.changed == 1300 and parse('K,42,1234') == nil)
local no = parse(C.Refuse(42, 1234, 'guild'))
assert(no.kind == 'N' and no.raid == 42 and no.at == 1234 and no.why == 'guild')
assert(parse('N,42,1234').why == 'bad' and parse('Z,1') == nil and parse('') == nil)

-- A reply: the raids whole the first time, only named the next (the member's addon has them), with the member's own
-- answer and the signup the officer keeps for them.
local raids = { {
	id = 42, title = 'MC; вторник, 20:00', zoneName = 'Огненные Недра', starts = 1765000000, status = 'open', sr = 2,
	locks = 1764990000, hard = { { item = 17076, note = 'Bonereaver, к ГМу' } },
	loot = { { boss = 'Magmadar', items = { 18203, 17065 } }, { boss = 'С нескольких боссов', items = { 18264 } } },
	items = { [18203] = { name = 'Eskhandar\'s Right Claw', quality = 4 }, [17065] = { name = 'Medallion of Steadfast Might', quality = 4 },
		[17076] = { name = 'Bonereaver\'s Edge', quality = 5 } },
	mine = { status = 'yes', spec = 'warrior_dps', reserves = { 18203 }, srChanged = 1764990500 },
	held = { Status = 'maybe', Spec = 'warrior_protection', Reserves = { 17065, 18264 }, At = 1764000000, Changed = 1764000100,
		SRAt = 1763999000 },
}, {
	id = 43, title = 'Onyxia', zoneName = '', starts = 1765100000, status = 'locked', sr = 1, locks = 0, hard = {}, loot = {},
	items = {}, mine = { reserves = {} },
} }
local reply = C.Reply(raids, {}, 1764999000, 1764000050)
local got = C.ParseReply(C.Decode(reply), {})
assert(got.kind == 'R' and got.generated == 1764999000 and got.uploaded == 1764000050 and not got.missing)
assert(#got.raids == 2)
local a = got.raids[1]
assert(a.id == 42 and a.title == raids[1].title and a.zoneName == 'Огненные Недра' and a.starts == 1765000000)
assert(a.status == 'open' and a.sr == 2 and a.locks == 1764990000)
assert(#a.hard == 1 and a.hard[1].item == 17076 and a.hard[1].note == 'Bonereaver, к ГМу')
assert(#a.loot == 2 and a.loot[1].boss == 'Magmadar' and a.loot[1].items[2] == 17065 and a.loot[2].items[1] == 18264)
assert(a.items[18203].name == 'Eskhandar\'s Right Claw' and a.items[18203].quality == 4)
assert(a.items[17076].quality == 5, 'a hard reserve is named too')
assert(a.items[18264] == nil, 'an item the officer has no name for comes without one')
assert(a.mine.status == 'yes' and a.mine.spec == 'warrior_dps' and #a.mine.reserves == 1 and a.mine.reserves[1] == 18203)
assert(a.held.Status == 'maybe' and a.held.Spec == 'warrior_protection' and a.held.At == 1764000000)
assert(a.held.Changed == 1764000100 and #a.held.Reserves == 2)
assert(a.mine.srChanged == 1764990500 and a.held.SRAt == 1763999000, 'the last changes of the reserves come along')
local b = got.raids[2]
assert(b.id == 43 and b.status == 'locked' and b.mine.status == nil and b.mine.spec == nil and #b.mine.reserves == 0)
assert(b.mine.srChanged == 0)
-- A reply of an officer's older addon has no last change: none.
local old = C.ParseReply(C.Decode('R,1,0;F,9,ab;T,t,z,1,open,1,0;M,9,yes,mage_dps,5;P,9,yes,-,5:6,10,11'), {})
assert(old.raids[1].mine.srChanged == 0 and old.raids[1].mine.reserves[1] == 5 and old.raids[1].held.SRAt == nil)
assert(b.held == nil and #b.loot == 0)
-- The reply comes whole through frames.
local inbox2 = C.NewInbox()
local whole
for _, f in ipairs(C.Frames('r', reply)) do whole = inbox2:Add('O', f, 1) or whole end
assert(whole == reply)

-- The member's addon names what it has: the next reply sends those raids by their hash only.
local have, cache = {}, {}
for _, raid in ipairs(got.raids) do
	have[raid.id] = raid.hash
	cache[raid.id] = raid
end
raids[1].mine = { status = 'maybe', reserves = {} }
raids[1].held = nil
local again = C.Reply(raids, have, 1764999000, 1764000200)
assert(#again < #reply / 2, 'the raids it has are named only')
assert(again:find('D,42,', 1, true) and again:find('D,43,', 1, true) and not again:find('F,', 1, true))
local got2 = C.ParseReply(C.Decode(again), cache)
assert(not got2.missing and #got2.raids == 2)
a = got2.raids[1]
assert(a.title == raids[1].title and a.loot[1].boss == 'Magmadar' and a.items[18203].name and a.hash == have[42])
assert(a.mine.status == 'maybe' and #a.mine.reserves == 0 and a.held == nil, 'the answer is always new')
-- A raid that changed is sent whole again; one the member's addon no longer has makes it ask again.
raids[2].sr = 2
local changed = C.ParseReply(C.Decode(C.Reply(raids, have, 1, 1)), cache)
assert(changed.raids[2].sr == 2 and changed.raids[2].hash ~= have[43])
raids[2].sr = 1
cache[43] = nil
assert(C.ParseReply(C.Decode(C.Reply(raids, { [42] = have[42], [43] = have[43] }, 1, 1)), cache).missing)
assert(C.ParseReply(C.Decode('X,1'), {}) == nil)

-- An ask carries the asker's data time; an old addon's bare "A" reads as 0.
assert(C.Parse(C.Decode(C.Ask(1764870000))).generated == 1764870000)
assert(C.Parse(C.Decode('A')).generated == 0)
local mh = C.Parse(C.Decode(C.MemberHello(1764870000, 'Данпиэль', 1764869000)))
assert(mh.kind == 'h' and mh.generated == 1764870000 and mh.officer == 'Данпиэль' and mh.at == 1764869000)
assert(C.Parse(C.Decode('h,0,x,0')) == nil and C.Parse(C.Decode('h,5,,0')) == nil)

-- A relayed reply: the raids' parts without anyone's answer, named by the officer they came from.
local relayed = C.ParseReply(C.Decode(C.Relayed(raids, { [43] = have[43] }, 1764870000, 'Данпиэль', 1764869000)),
	{ [43] = { id = 43, hash = have[43], title = 'Onyxia', items = {}, loot = {}, hard = {} } })
assert(relayed.kind == 'W' and relayed.officer == 'Данпиэль' and relayed.at == 1764869000 and not relayed.missing)
assert(#relayed.raids == #raids and relayed.raids[1].mine and #relayed.raids[1].mine.reserves == 0)
for _, raid in ipairs(relayed.raids) do assert(raid.mine.status == nil and raid.held == nil, 'no answers relayed') end
assert(C.ParseReply(C.Decode('W,1,,0'), {}) == nil, 'a relayed reply names its officer')

-- The line-up and the reserves go to an addon that asks for them, with a hash of their own: a new signup sends them
-- again and leaves the raid's static part alone. An older addon neither asks for them nor gets them.
do
	local ask = C.Parse(C.Decode(C.Request({ [42] = 'ab' }, {})))
	assert(ask.have[42] == 'ab' and ask.people and next(ask.people) == nil, 'asked for, none known')
	assert(C.Parse(C.Decode(C.Request({}, { [42] = 'cd' }))).people[42] == 'cd')
	assert(C.Parse(C.Decode(C.Request({ [42] = 'ab' }))).people == nil, 'an older addon does not ask')
	raids[1].team = { { name = 'Тошка', spec = 'warrior_protection', role = 'tank', status = 'yes', group = 1 },
		{ name = 'Вася', role = 'dps', status = 'maybe', group = 0 }, { name = 'Пуг', status = 'yes', group = 2, guest = true } }
	raids[1].picks = { { item = 18203, name = 'Тошка' }, { item = 17065, name = 'Вася' }, { item = 18203, name = 'Пуг' },
		{ item = 18203, name = 'Никто' } }
	assert(not C.Reply(raids, {}, 1, 1):find('pp,', 1, true), 'not to an addon that did not ask')
	local wire = C.Reply(raids, {}, 1, 1, {})
	local got = C.ParseReply(C.Decode(wire), {})
	local r = got.raids[1]
	assert(#r.team == 3 and r.team[1].name == 'Тошка' and r.team[1].spec == 'warrior_protection' and r.team[1].role == 'tank'
		and r.team[1].status == 'yes' and r.team[1].group == 1 and not r.team[1].guest)
	assert(r.team[2].spec == nil and r.team[2].status == 'maybe' and r.team[3].guest and r.team[3].role == nil)
	assert(#r.picks == 3, 'a reserve of nobody on the line-up is left out')
	local by = {}
	for _, p in ipairs(r.picks) do by[p.item] = (by[p.item] or '') .. p.name end
	assert(by[18203] == 'ТошкаПуг' and by[17065] == 'Вася')
	assert(got.raids[2].team == nil and got.raids[2].teamHash == nil, 'a raid without one')
	assert(got.raids[1].loot[1].boss == 'Magmadar', 'the static part beside it')
	-- What the addon has comes back as its hash; a new signup sends the line-up alone.
	local have, people, kept = { [42] = r.hash, [43] = got.raids[2].hash }, { [42] = r.teamHash }, { [42] = r, [43] = got.raids[2] }
	local same = C.Reply(raids, have, 1, 1, people)
	assert(not same:find('pp,', 1, true) and same:find('pl,42,', 1, true))
	local again = C.ParseReply(C.Decode(same), kept)
	assert(not again.missing and #again.raids[1].team == 3 and #again.raids[1].picks == 3 and again.raids[1].teamHash == r.teamHash)
	table.insert(raids[1].team, { name = 'Коля', status = 'yes', group = 0 })
	local more = C.Reply(raids, have, 1, 1, people)
	assert(more:find('Коля', 1, true) and not more:find('Magmadar', 1, true), 'the line-up alone')
	assert(#C.ParseReply(C.Decode(more), kept).raids[1].team == 4)
	-- Said to have a line-up it has not: none, and no hash, so the next request asks for it; the raid itself stays.
	local lost = C.ParseReply(C.Decode(C.Reply(raids, have, 1, 1, { [42] = C.Hash(C.TeamPart(raids[1])) })), kept)
	assert(not lost.missing and lost.raids[1].team == nil and lost.raids[1].teamHash == nil and lost.raids[1].title == raids[1].title)
	-- A member passes it on too, and an empty line-up is one.
	raids[2].team, raids[2].picks = {}, {}
	local passed = C.ParseReply(C.Decode(C.Relayed(raids, {}, 5, 'Данпиэль', 4, {})), {})
	assert(#passed.raids[1].team == 4 and #passed.raids[2].team == 0 and passed.raids[1].mine.status == nil)
	for _, raid in ipairs(raids) do raid.team, raid.picks = nil, nil end
end

-- The site's raids whole between officers: everything the first time, then only the part that changed.
local full = {
	id = 42, title = 'MC, четверг', zone = 2717, instance = 409, zoneName = 'Огненные Недра', starts = 1764956400,
	status = 'open', sr = 2, locks = 1764950000, hard = { { item = 17076, note = 'танкам' } },
	loot = { { boss = 'Ragnaros', items = { 17076, 18814 } } },
	items = { [17076] = { name = "Bonereaver's Edge", quality = 5 }, [18814] = { name = 'Choker of the Fire Lord', quality = 4 } },
	signups = { { name = 'Тошка', slug = 'toshka', status = 'yes', group = 1, role = 'healer', spec = 'priest_healer',
		srChanged = 1764860000 }, { name = 'Коля', slug = 'kolya', status = 'maybe', group = 0, role = 'dps', spec = 'druid_feralcat',
		srChanged = 0 } },
	declined = { { name = 'Вася', slug = 'vasya' } },
	reserves = { { item = 18814, name = 'Тошка', slug = 'toshka' }, { item = 18814, name = 'Коля', slug = 'kolya' } },
	awards = { { uid = 'u-1', item = 18814, name = 'Коля', slug = 'kolya', kind = 'ms', at = 1764957000 } },
}
local function same(a, b, path)
	assert(type(a) == type(b), path .. ': ' .. type(a) .. ' against ' .. type(b))
	if type(a) ~= 'table' then return assert(a == b, path .. ': ' .. tostring(a) .. ' against ' .. tostring(b)) end
	for k, v in pairs(a) do same(v, b[k], path .. '.' .. tostring(k)) end
	for k in pairs(b) do assert(a[k] ~= nil, path .. '.' .. tostring(k) .. ' extra') end
end
local first = C.ParsePeer(C.Decode(C.PeerReply({ full }, {}, 1764870000)), {})
assert(first.kind == 'U' and first.generated == 1764870000 and not first.missing and #first.raids == 1)
same(first.raids[1], full, 'raid')
local h = C.PeerHashes(full)
assert(h.s:match('^%x+$') and h.p:match('^%x+$'))
local req = C.Parse(C.Decode(C.PeerRequest({ [42] = h, [7] = { s = 'zz', p = '1' } })))
assert(req.kind == 'O' and req.have[42].s == h.s and req.have[42].p == h.p and req.have[7] == nil)
-- A new reserve: the static part (the loot list and its names) is not sent again.
local changed = {}
for k, v in pairs(full) do changed[k] = v end
changed.reserves = { full.reserves[1], full.reserves[2], { item = 17076, name = 'Вася', slug = 'vasya' } }
local wire = C.PeerReply({ changed }, { [42] = h }, 1764870600)
assert(not wire:find('Bonereaver', 1, true) and wire:find('vasya', 1, true), wire)
local kept = { [42] = { raid = full, s = h.s, p = h.p } }
local second = C.ParsePeer(C.Decode(wire), kept)
assert(not second.missing)
same(second.raids[1], changed, 'changed raid')
-- Nothing changed: hashes only. A part the asker no longer has: missing.
assert(#C.PeerReply({ full }, { [42] = h }, 1) < 60)
assert(C.ParsePeer(C.Decode(C.PeerReply({ full }, { [42] = h }, 1)), {}).missing)
assert(C.ParsePeer(C.Decode('X,1'), {}) == nil)

-- The loot rolls: a drop list, the rolls opened and ended, an award, a member's choice.
local drop = C.ParseLootList(C.Decode(C.LootList(7, 'MC, четверг', {
	{ id = 17076, mode = 'hr', names = {} }, { id = 18814, mode = 'sr', names = { 'Тошка', 'Коля' } },
	{ id = 18815, mode = 'open', names = {} } })))
assert(drop.id == 7 and drop.title == 'MC, четверг' and #drop.items == 3)
assert(drop.items[1].mode == 'hr' and drop.items[2].names[2] == 'Коля' and drop.items[3].mode == 'open')
local v = C.Parse(C.Decode(C.RollStart({ id = 5, item = 18814, mode = 'open', seconds = 12, eligible = {},
	plus = { ['Тошка'] = 1, ['Коля'] = 0 } })))
assert(v.kind == 'V' and v.id == 5 and v.item == 18814 and v.mode == 'open' and v.rollKind == nil and v.seconds == 12)
assert(#v.eligible == 0 and v.plus['Тошка'] == 1 and v.plus['Коля'] == nil)
v = C.Parse(C.Decode(C.RollStart({ id = 6, item = 1, mode = 'reroll', kind = 'os', seconds = 999, eligible = { 'А', 'Б' } })))
assert(v.rollKind == 'os' and v.seconds == 120 and v.eligible[2] == 'Б')
assert(C.Parse(C.Decode('V,1,2,steal,,5,,')) == nil)
local e = C.Parse(C.Decode(C.RollEnd(5, 18814, 'tie', 'ms', 87, { 'Тошка', 'Коля' })))
assert(e.kind == 'E' and e.id == 5 and e.outcome == 'tie' and e.rollKind == 'ms' and e.value == 87 and e.winners[2] == 'Коля')
e = C.Parse(C.Decode(C.RollEnd(nil, 17076, 'hr')))
assert(e.id == 0 and e.outcome == 'hr' and #e.winners == 0)
local g = C.Parse(C.Decode(C.Given(18814, 'Коля', 'sr')))
assert(g.kind == 'G' and g.item == 18814 and g.name == 'Коля' and g.rollKind == 'sr')
local ch = C.Parse(C.Decode(C.Choice(5, 'pass')))
assert(ch.kind == 'C' and ch.id == 5 and ch.choice == 'pass')
assert(C.Parse(C.Decode('C,5,steal')) == nil)

-- The craft orders: a search and its results, an order and an answer, their acknowledgement or refusal, the ask for
-- the player's orders and its reply. Each comes back as it went; the short ones fit in one frame.
local function craft(payload) return C.ParseCraft(C.Decode(payload)) end
local f = craft(C.CraftSearch('плащ, рунный', 0))
assert(f.kind == 'f' and f.text == 'плащ, рунный' and f.item == 0)
f = craft(C.CraftSearch('', 13860))
assert(f.text == '' and f.item == 13860)
assert(craft(C.CraftSearch('', 0)) == nil, 'a search of nothing')
local note = string.rep('ж', 100)
local o = craft(C.CraftOrder({ Recipe = 99903, Crafter = 'danpiel-evergrowing', At = 1764870000, Note = note }))
assert(o.kind == 'o' and o.recipe == 99903 and o.crafter == 'danpiel-evergrowing' and o.at == 1764870000 and o.note == note)
assert(#C.Frames('zz', C.CraftOrder({ Recipe = 99903, Crafter = 'danpiel-evergrowing', At = 1764870000, Note = 'к пятнице' }))
	== 1, 'an order with a short note is one frame')
o = craft(C.CraftOrder({ Recipe = 1, Crafter = 'x', At = 2 }))
assert(o.note == '')
assert(craft('o,1,,2,') == nil and craft('o,x,y,2,') == nil, 'an order needs its recipe and crafter')
local mv = craft(C.CraftMove({ Order = 42, Status = 'accepted', At = 1764870100 }))
assert(mv.kind == 'm' and mv.order == 42 and mv.status == 'accepted' and mv.at == 1764870100)
assert(craft('m,42,open,1') == nil and craft('m,42,steal,1') == nil, 'only the answers the site takes')
local k = craft(C.CraftAck('o', 99903, 1764870000, 1764870005))
assert(k.kind == 'k' and k.what == 'o' and k.ref == 99903 and k.at == 1764870000 and k.changed == 1764870005)
assert(craft('k,o,1,2,') == nil and craft('k,x,1,2,3') == nil)
local n = craft(C.CraftRefuse('m', 42, 1764870100, 'status'))
assert(n.kind == 'n' and n.what == 'm' and n.ref == 42 and n.why == 'status')
assert(craft('n,m,42,1,').why == 'bad')
assert(craft(C.CraftAsk()).kind == 'j' and #C.Frames('zz', C.CraftAsk()) == 1)
assert(craft('Z,1') == nil)
-- The results: the recipes with their crafters (best first) and the professions named.
local results = {}
for i = 1, 20 do
	results[i] = { id = 1000 + i, profession = 197, item = 13000 + i, name = 'Плащ, ' .. i, nameEn = 'Cloak ' .. i,
		crafters = { { slug = 'danpiel-evergrowing', name = 'Danpiel', skill = 300 }, { slug = 'тошка-ф', name = 'Тошка', skill = 0 } } }
end
local y = C.ParseCraftFound(C.Decode(C.CraftFound('плащ', 0, 20, results, { [197] = 'Портняжное дело', [164] = 'Кузнечное дело' })))
assert(y.kind == 'y' and y.text == 'плащ' and y.item == 0 and y.total == 20 and #y.results == C.CRAFT_RESULTS)
assert(y.results[1].id == 1001 and y.results[1].name == 'Плащ, 1' and y.results[1].nameEn == 'Cloak 1' and y.results[1].item == 13001)
assert(#y.results[3].crafters == 2 and y.results[3].crafters[1].name == 'Danpiel' and y.results[3].crafters[1].skill == 300)
assert(y.results[3].crafters[2].slug == 'тошка-ф' and y.results[3].crafters[2].skill == 0)
assert(y.professions[197] == 'Портняжное дело' and y.professions[164] == nil, 'only the professions named')
local none = C.ParseCraftFound(C.Decode(C.CraftFound('ничего', 0, 0, {}, {})))
assert(none.total == 0 and #none.results == 0)
assert(C.ParseCraftFound(C.Decode('x,1')) == nil)
-- The player's orders: the site's (id) and one an officer keeps (0), with the records not on the site yet.
local z = C.ParseCraftOrders(C.Decode(C.CraftOrders({
	{ id = 0, recipe = 99903, name = 'Плащ из рунной ткани', profession = 197, crafter = 'danpiel-evergrowing',
		crafterName = 'Danpiel', forName = 'Тошка', note = 'к пятнице, если можно', status = 'open', at = 5, updated = 5,
		held = { { Name = 'Тошка', Status = 'new', At = 5, Changed = 6 } } },
	{ id = 42, recipe = 99904, name = 'Runecloth Bag', profession = 197, crafter = 'тошка-ф', crafterName = 'Тошка',
		forName = 'Коля', note = '', status = 'open', at = 3, updated = 4,
		held = { { Name = 'Тошка', Status = 'accepted', At = 7, Changed = 8 } } },
}, 100, 200, { [197] = 'Портняжное дело' })))
assert(z.kind == 'z' and z.uploaded == 100 and z.generated == 200 and #z.orders == 2)
local o1, o2 = z.orders[1], z.orders[2]
assert(o1.id == 0 and o1.recipe == 99903 and o1.name == 'Плащ из рунной ткани' and o1.crafterName == 'Danpiel')
assert(o1.forName == 'Тошка' and o1.note == 'к пятнице, если можно' and o1.status == 'open' and o1.at == 5)
assert(#o1.held == 1 and o1.held[1].Status == 'new' and o1.held[1].At == 5 and o1.held[1].Changed == 6)
assert(o2.id == 42 and o2.crafter == 'тошка-ф' and o2.updated == 4 and o2.held[1].Status == 'accepted')
assert(z.professions[197] == 'Портняжное дело')
local empty = C.ParseCraftOrders(C.Decode(C.CraftOrders({}, 0, 0, {})))
assert(empty and #empty.orders == 0 and empty.uploaded == 0)

print('comm core tests passed')
