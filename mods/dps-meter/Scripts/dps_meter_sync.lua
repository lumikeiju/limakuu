local stats = require("dps_meter_stats")
local sync = {}

local function valid(object)
    return object and object:IsValid()
end

local function sample(count)
    for _, controller in ipairs(FindAllOf("BP_PlayerController_C") or {}) do
        if valid(controller) and controller:IsLocalPlayerController() then
            local pawn = controller.Pawn
            local hud = valid(pawn) and pawn.WBP_HUD
            local world = controller:GetWorld()
            local state = valid(world) and world.GameState
            local roster = valid(state) and state.PlayerArray
            if not roster or #roster ~= count then return end
            local ownState = controller.PlayerState
            if not valid(ownState) then return end
            local ownId, ids, players = ownState.PlayerId, {}, {}
            for index = 1, count do
                local player = roster[index]
                local id = valid(player) and player.PlayerId
                if type(id) ~= "number" or id < 1 or id > 2147483647 or id % 1 ~= 0 or players[id] then return end
                ids[index], players[id] = id, player
            end
            if players[ownId] ~= ownState then return end
            table.sort(ids)
            local gameHud = valid(hud) and hud.PlayerActor == pawn and hud
            return gameHud and stats.sample(pawn, hud) or {}, gameHud, ownId, ids, players, controller:HasAuthority()
        end
    end
end

local function read(path, limit)
    local file = io.open(path, "r")
    if not file then return "" end
    local line = file:read(limit + 1)
    file:close()
    return line and #line <= limit and line or ""
end

local function parse(value, integer)
    local number = tonumber(value)
    if number and number >= 0 and number < math.huge and (not integer or number == math.floor(number)) then
        return number
    end
end

local function peers(path, token, now, ownId, players)
    local lease, expiry, rows = read(path, 256):match("^([0-9a-f]+) (%d+)\n(.*)$")
    if lease ~= token or tonumber(expiry) < now then return {} end
    local result = {}
    for id, dps, maximum, kills in rows:gmatch("(%d+) (%S+) (%S+) (%S+)\n") do
        id = tonumber(id)
        local player = players[id]
        if id ~= ownId and valid(player) then
            local pawn = player.PawnPrivate
            result[id] = {
                pawn = valid(pawn) and pawn or nil,
                currentDps = parse(dps, true), maxDps = parse(maximum, false), kills = parse(kills, true),
                name = player:GetPlayerName():ToString():gsub("[%c]", " "),
            }
        end
    end
    return result
end

function sync.start(scripts, party, optedIn)
    local request = scripts .. "sync-request.txt"
    local published = scripts .. "sync-sample.txt"
    local peer = scripts .. "sync-peer.txt"
    local activeToken

    local function tick()
        if not optedIn() then activeToken = nil; party.hide(); return end
        local token, expiry, count = read(request, 64):match("^([0-9a-f]+) (%d+) ([23])\n$")
        local now = os.time()
        if not token or #token ~= 32 or tonumber(expiry) < now then party.hide(); return end

        local values, hud, ownId, ids, players, hosting = sample(tonumber(count))
        if not ownId or (not hud and activeToken ~= token) or not optedIn(tonumber(count), hosting) then
            os.remove(published)
            party.hide()
            return
        end
        activeToken = token
        local function field(value)
            return value and string.format("%.17g", value) or "-"
        end
        local output = io.open(published, "w")
        if output then
            output:write(token, " ", tostring(ownId), " ", table.concat(ids, ","), " ",
                field(values.currentDps), " ", field(values.maxDps), " ", field(values.kills), "\n")
            output:close()
        end
        party.update(hud, peers(peer, token, now, ownId, players))
    end

    local lastError
    LoopInGameThreadWithDelay(250, function()
        local ok, message = pcall(tick)
        if not ok then
            party.hide()
            if message ~= lastError then
                print("[LimakuuDpsMeter] Could not update party HUD: " .. tostring(message) .. "\n")
                lastError = message
            end
        end
    end)
end

return sync
