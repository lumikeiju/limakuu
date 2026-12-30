-- Steam supplies the sender identity, independently of the message body.
-- Only the current game roster can take part. No Steam IDs or names go on the wire.
local steam = {}
local HELLO, SAMPLE, LEAVE = 1, 2, 3
local freshness = 2500
local counterLimit = 9007199254740991

function steam.load(scripts)
    if not package.loadlib then return nil end
    local api = {}
    for _, name in ipairs({ "context", "nonce", "lobby", "player", "send", "receive", "close" }) do
        local fn = package.loadlib(scripts .. "dps-meter-steam.dll", "meter_" .. name)
        if not fn then return nil end
        api[name] = fn
    end
    return api
end

local function encode(n)
    if type(n) == "number" and n >= 0 and n <= counterLimit then
        return math.tointeger(n) or math.floor(n + 0.5)
    end
    return -1
end

local function decode(n)
    if n >= 0 and n <= counterLimit then return n end
end

local function newPeer()
    return { token = 0, sequence = 0, third = 0, echo = 0, sent = {} }
end

-- A fresh token for each lobby/run prevents queued messages from a previous
-- run or opt-in from authorizing this one. The two other players must also
-- agree on each other's token before a three-person group starts sharing.
function steam.connect(api, own, members, inRun)
    local session = { token = api.nonce(), phase = inRun and 1 or 0 }
    if not session.token or session.token <= 0 then return end
    local peers, count = {}, 1
    for id in pairs(members) do
        if id ~= own then
            peers[id], count = newPeer(), count + 1
        end
    end
    if not members[own] or (count ~= 2 and count ~= 3) then return end
    local sequence, established, stopped = 0, false, false

    local function thirdToken(id)
        for other, peer in pairs(peers) do
            if other ~= id then return peer.token end
        end
        return 0
    end

    local function send(id, peer, kind, values)
        sequence = sequence + 1
        values = values or {}
        return api.send(id, kind, session.phase, count, session.token, peer.token,
            thirdToken(id), sequence, peer.sequence, encode(values.totalDamage),
            encode(values.kills), encode(values.currentDps), encode(values.maxDps)) == 1
    end

    local function accept(now, id, kind, phase, size, token, ack, third, number, echo, damage, kills, dps, maximum)
        local peer = peers[id]
        if not peer or phase ~= session.phase or size ~= count or token <= 0 or number <= 0 or
            ack < 0 or echo < 0 or third < 0 or (count == 2 and third ~= 0) or
            (kind ~= HELLO and kind ~= SAMPLE and kind ~= LEAVE) then return end
        if kind == SAMPLE and (not inRun or ack ~= session.token) then return end
        if peer.token ~= token then
            if kind ~= HELLO or peer.retired == token then return end
            -- Only an explicit leave retires a token. A delayed greeting can
            -- force a fresh exchange, but cannot lock out the current peer.
            local retired = peer.retired
            peer = newPeer()
            peer.retired, peer.token = retired, token
            peers[id], established = peer, false
        end
        if number <= peer.sequence then return end
        if kind == LEAVE then
            if ack ~= session.token then return end
            peers[id] = newPeer()
            peers[id].retired = token
            established = false
            return
        end
        -- Echoes prove a recent round trip, even after a stalled game drains
        -- a queue of old snapshots. A peer can only acknowledge its own link.
        if ack ~= session.token or echo < peer.echo or not peer.sent[echo] or
            now - peer.sent[echo] > freshness then
            if kind == HELLO then
                peer.sequence = number
                if ack ~= session.token then peer.seen, peer.reading = nil, nil end
            end
            return
        end
        peer.sequence = number
        peer.echo, peer.seen, peer.third = echo, peer.sent[echo], third
        if kind == SAMPLE then
            peer.reading = {
                totalDamage = decode(damage), kills = decode(kills),
                currentDps = decode(dps), maxDps = decode(maximum),
            }
        else
            peer.reading = nil
        end
    end

    function session.poll(now, values)
        if stopped then return {}, 0 end
        for _ = 1, 16 do
            local packet = { api.receive() }
            if not packet[1] then break end
            if packet[1] ~= 0 then accept(now, table.unpack(packet)) end
        end
        local connected, ready = 1, 1
        for id, peer in pairs(peers) do
            for number, at in pairs(peer.sent) do
                if now - at > freshness then peer.sent[number] = nil end
            end
            local fresh = peer.seen and now - peer.seen <= freshness
            if fresh then connected = connected + 1 end
            peer.ready = fresh and peer.third == thirdToken(id) and (count == 2 or peer.third ~= 0)
            if peer.ready then ready = ready + 1 end
        end
        if ready == count then established = true end

        local readings = {}
        for id, peer in pairs(peers) do
            -- A lost link doesn't block a healthy pair once all opted in.
            -- A leave or a new participant token requires group agreement again.
            local live = established and peer.ready and inRun
            if live and peer.reading then readings[id] = peer.reading end
            if live or not peer.lastSend or now - peer.lastSend >= 750 then
                if send(id, peer, live and SAMPLE or HELLO, live and values or nil) then
                    peer.sent[sequence] = now
                end
                peer.lastSend = now
            end
        end
        return readings, connected, ready == count
    end

    function session.stop()
        if stopped then return end
        stopped = true
        for id, peer in pairs(peers) do
            if peer.token ~= 0 then send(id, peer, LEAVE) end
            api.close(id)
        end
    end

    return session
end

return steam
