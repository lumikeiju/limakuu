package.path = "mods/dps-meter/Scripts/?.lua;" .. package.path
local steam = require("dps_meter_steam")
local HELLO, SAMPLE, LEAVE = 1, 2, 3
local host, guest, friend, outsider = (1 << 60) + 1, (1 << 60) + 2, (1 << 60) + 3, (1 << 60) + 4
local duo = { [host] = true, [guest] = true }
local trio = { [host] = true, [guest] = true, [friend] = true }

-- Only the transport supplies a sender. Mock queues can drop, delay, reorder,
-- or duplicate a frame without changing which endpoint sent it.
local now, nextToken, samples = 0, 1 << 61, 0
local nodes, blocked = {}, {}
local function node(id, value)
    local n = {
        id = id, queue = {}, closes = {}, last = {},
        stats = { totalDamage = value, kills = value + 1, currentDps = value + 2, maxDps = value + 3 },
    }
    n.api = {
        nonce = function()
            nextToken = nextToken + 1
            return nextToken
        end,
        send = function(to, ...)
            assert(to ~= id and n.members[to] and nodes[to])
            local packet = { id, ... }
            assert(#packet == 13 and packet[4] == (n.members == duo and 2 or 3))
            if packet[2] == SAMPLE then
                assert(packet[3] == 1 and packet[6] ~= 0 and packet[9] > 0)
                assert(packet[10] == (n.stats.totalDamage or -1), "must send only local damage")
                samples = samples + 1
            else
                assert(packet[2] == HELLO or packet[2] == LEAVE)
                for i = 10, 13 do assert(packet[i] == -1) end
            end
            n.last[to] = packet
            if n.fail then return 0 end
            if not blocked[id] and not blocked[to] then table.insert(nodes[to].queue, packet) end
            return 1
        end,
        receive = function()
            local frame = table.remove(n.queue, 1)
            if frame then return table.unpack(frame) end
        end,
        close = function(to)
            assert(n.members[to] and to ~= id)
            n.closes[to] = (n.closes[to] or 0) + 1
        end,
    }
    function n.start(members, run)
        if n.session then n.stop() end
        n.members = members
        n.session = assert(steam.connect(n.api, id, members, run))
        n.readings = {}
    end
    function n.stop()
        local session = n.session
        session.stop()
        session.stop()
        assert(select(2, session.poll(now, n.stats)) == 0)
        n.session = nil
    end
    function n.poll()
        if n.session and not n.paused then
            n.readings, n.connected, n.ready = n.session.poll(now, n.stats)
        end
    end
    nodes[id] = n
    return n
end
local a, b, c = node(host, 10), node(guest, 20), node(friend, 30)
local function advance(ticks)
    for _ = 1, ticks do
        now = now + 250
        a.poll()
        b.poll()
        c.poll()
    end
end
local function check(n, other)
    local row = assert(n.readings[other.id], "missing direct reading")
    for _, key in ipairs({ "totalDamage", "kills", "currentDps", "maxDps" }) do
        assert(row[key] == other.stats[key], key)
    end
    assert(not n.readings[n.id] and not n.readings[outsider])
end
local function checkAll()
    for _, n in ipairs({ a, b, c }) do
        assert(n.connected == 3 and n.ready)
        for _, other in ipairs({ a, b, c }) do
            if n ~= other then check(n, other) end
        end
    end
end

assert(not steam.connect(a.api, host, { [host] = true }, true))
assert(not steam.connect(a.api, outsider, trio, true))
assert(not steam.connect({ nonce = function() return 0 end }, host, duo, true))
assert(not steam.load("missing-bridge/"))

a.start(trio, false)
b.start(trio, false)
advance(16)
assert(a.connected == 2 and not a.ready and b.connected == 2 and not b.ready)
c.start(trio, false)
advance(16)
assert(a.ready and b.ready and c.ready and samples == 0)
local lobbyToken = a.session.token
a.start(trio, true)
b.start(trio, true)
advance(20)
assert(a.session.token ~= lobbyToken and not a.ready and samples == 0)
c.start(trio, true)
advance(20)
checkAll()

-- Loss of both host links must not prevent guest-to-guest sharing.
blocked[host] = true
advance(20)
b.stats.totalDamage, c.stats.maxDps = 42, 900
advance(2)
check(b, c)
check(c, b)
assert(not b.readings[host] and not c.readings[host] and not next(a.readings))
assert(a.connected == 1 and b.connected == 2 and c.connected == 2)
blocked[host] = nil
advance(20)
checkAll()

-- A stalled callback loop must not count old queued snapshots as recent.
a.paused = true
advance(160)
assert(not b.readings[host] and not c.readings[host])
a.paused = false
advance(1)
assert(not next(a.readings))
advance(20)
checkAll()
b.fail = true
advance(20)
assert(not next(b.readings) and not c.readings[guest])
b.fail = false
advance(20)
checkAll()

-- Leave, then rejoin with a different nonce. Peers must agree again.
local old = b.last[host]
local closes = b.closes[host]
b.stop()
advance(4)
assert(b.closes[host] == closes + 1 and not next(a.readings) and not next(c.readings))
local before = samples
advance(12)
assert(samples == before and a.connected == 2)
b.start(trio, true)
advance(20)
checkAll()
assert(old[5] ~= b.session.token)
table.insert(a.queue, old)
advance(2)
checkAll()

-- A late hello from an even older opt-in must not permanently retire the
-- current sender while the channel is healthy.
table.insert(a.queue, { guest, HELLO, 1, 3, 55, 0, 0, 1, 0, -1, -1, -1, -1 })
advance(32)
checkAll()

-- Exercise asynchronous ticks, loss, duplicates, reordering, and repeated
-- restarts. Once faults stop the party should settle without a fresh opt-in.
math.randomseed(648)
local party = { a, b, c }
for tick = 1, 300 do
    if tick % 57 == 0 then party[math.random(3)].start(trio, true) end
    for _, n in ipairs(party) do
        n.paused = math.random(4) == 1
        if #n.queue > 0 then
            local packet = table.remove(n.queue, math.random(#n.queue))
            if math.random(3) ~= 1 then table.insert(n.queue, packet) end
            if math.random(4) == 1 then table.insert(n.queue, 1, packet) end
        end
    end
    advance(1)
end
for _, n in ipairs(party) do n.paused = false end
advance(48)
checkAll()

-- Drain unrelated, malformed, stale, and out-of-order packets with a bounded poll.
b.paused, c.paused = true, true
a.queue = {}
local last = b.last[host]
local function inject(index, value, number)
    local data = { table.unpack(last) }
    data[8], data[10] = number or last[8] + 50, 99999
    data[index] = value
    table.insert(a.queue, data)
end
inject(1, outsider)
inject(1, host)
inject(2, 99)
inject(3, 0)
inject(4, 2)
inject(5, old[5])
inject(6, 0)
inject(8, 1)
inject(9, -1)
inject(9, last[9] + 10000)
for _ = 1, 20 do table.insert(a.queue, { 0 }) end
advance(1)
assert(#a.queue == 14)
check(a, b)
advance(12)
assert(not next(a.readings))

-- A different third participant cannot satisfy the three-way agreement.
a.stop()
b.stop()
c.stop()
local x = node(outsider, 40)
local alternate = { [host] = true, [guest] = true, [outsider] = true }
a.start(trio, true)
b.start(alternate, true)
c.start(trio, true)
x.start(alternate, true)
b.paused, c.paused = false, false
before = samples
for _ = 1, 20 do advance(1); x.poll() end
assert(not a.ready and not b.ready and samples == before)
c.stop()
x.stop()

-- A two-person run also needs a fresh exchange. No old three-person readings.
a.start(duo, true)
b.start(duo, true)
advance(16)
assert(a.connected == 2 and b.connected == 2 and a.ready and b.ready)
check(a, b)
check(b, a)
assert(not a.readings[friend] and not b.readings[friend])
b.stats = { totalDamage = 9007199254740991, kills = -1, currentDps = math.huge, maxDps = 13.6 }
advance(2)
local row = assert(a.readings[guest])
assert(row.totalDamage == 9007199254740991 and row.kills == nil and row.currentDps == nil and row.maxDps == 14)
b.stats = {}
advance(2)
assert(not next(a.readings[guest]))
a.stop()
advance(1)
assert(not next(b.readings) and b.connected == 1)
b.stop()
print("Steam direct peer, recovery, and consent tests passed")
