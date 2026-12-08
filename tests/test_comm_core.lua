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
	mine = { status = 'yes', spec = 'warrior_dps', reserves = { 18203 } },
	held = { Status = 'maybe', Spec = 'warrior_protection', Reserves = { 17065, 18264 }, At = 1764000000, Changed = 1764000100 },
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
local b = got.raids[2]
assert(b.id == 43 and b.status == 'locked' and b.mine.status == nil and b.mine.spec == nil and #b.mine.reserves == 0)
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

print('comm core tests passed')
