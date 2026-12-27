local stats = require("dps_meter_stats")
local sync = {}
local gameplayPawnClass = "/Game/Blueprints/PlayerCharacters/BP_PlayerCharacterBaseClass.BP_PlayerCharacterBaseClass_C"

local function valid(object)
    return object and object:IsValid()
end

local function address(object)
    return valid(object) and object:GetAddress() or nil
end

local function findHud(pawn)
    local pawnAddress = address(pawn)
    if not pawnAddress then return end
    local hud = pawn.WBP_HUD
    if valid(hud) and address(hud.PlayerActor) == pawnAddress then return hud end
    for _, candidate in ipairs(FindAllOf("WBP_HUD_C") or {}) do
        if valid(candidate) and candidate:IsInViewport() and address(candidate.PlayerActor) == pawnAddress then
            return candidate
        end
    end
end

local function readRoster(controller, count)
    local world = controller:GetWorld()
    local state = valid(world) and world.GameState
    local roster = valid(state) and state.PlayerArray
    if not roster or #roster ~= count then return nil, "Waiting for the paired game roster" end
    local ownState = controller.PlayerState
    if not valid(ownState) then return nil, "Waiting for the local player state" end
    local ownId, ids, players = ownState.PlayerId, {}, {}
    for index = 1, count do
        local player = roster[index]
        local id = valid(player) and player.PlayerId
        if type(id) ~= "number" or id < 1 or id > 2147483647 or id % 1 ~= 0 or players[id] then
            return nil, "Waiting for unique in-game player IDs"
        end
        ids[index], players[id] = id, player
    end
    if address(players[ownId]) ~= ownState:GetAddress() then
        return nil, "Waiting for the local player in the game roster"
    end
    table.sort(ids)
    return { ownId = ownId, ids = ids, players = players }
end

local function readGame(controller, count, expectedHost)
    local hosting = controller:HasAuthority()
    if expectedHost ~= nil and hosting ~= expectedHost then
        return nil, "Waiting for the local controller with the paired role"
    end
    local game, reason = readRoster(controller, count)
    if not game then return nil, reason end

    game.controllerAddress = controller:GetAddress()
    game.hosting = hosting
    local pawn = controller.Pawn
    if valid(pawn) and pawn:IsA(gameplayPawnClass) then
        game.hud = findHud(pawn)
        game.values = stats.sample(pawn, game.hud)
    end
    return game
end

local function sample(count, activeController, expectedHost)
    local reason = "Waiting for a local player controller"
    local fallback
    for _, controller in ipairs(FindAllOf("BP_PlayerController_C") or {}) do
        if valid(controller) and controller:IsLocalPlayerController() then
            local game, rosterReason = readGame(controller, count, expectedHost)
            if game then
                if game.values then return game end
                if game.controllerAddress == activeController then fallback = game end
                reason = "Game roster ready, waiting for the local gameplay pawn"
            elseif not fallback then
                reason = rosterReason
            end
        end
    end
    return fallback, reason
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

local function formatCounter(value)
    return value and string.format("%.17g", value) or "-"
end

local function writeSample(path, token, game)
    local output = io.open(path, "w")
    if not output then return "Could not open the local sample for the companion" end
    local values = game.values or {}
    local written = output:write(token, " ", tostring(game.ownId), " ", table.concat(game.ids, ","), " ",
        formatCounter(values.currentDps), " ", formatCounter(values.maxDps), " ", formatCounter(values.kills), "\n")
    local closed = output:close()
    if not written or not closed then return "Could not write the local sample for the companion" end
end

function sync.start(bridge, party, optedIn)
    local request = bridge .. "sync-request.txt"
    local published = bridge .. "sync-sample.txt"
    local peer = bridge .. "sync-peer.txt"
    local activeToken, activeController, loggedToken
    local reported = {}

    local function report(message)
        if not reported[message] then
            reported[message] = true
            print("[LimakuuDpsMeter] " .. message .. "\n")
        end
    end

    local function tick()
        local consent, expectedHost = optedIn()
        if not consent then
            activeToken, activeController = nil, nil
            party.hide()
            return
        end
        local token, expiry, count = read(request, 64):match("^([0-9a-f]+) (%d+) ([23])\n$")
        local now = os.time()
        if not token or #token ~= 32 or tonumber(expiry) < now then party.hide(); return end
        if token ~= loggedToken then
            loggedToken, reported = token, {}
            report("Paired room waiting for the in-game roster and local gameplay pawn")
        end

        count = tonumber(count)
        local game, reason = sample(count, activeToken == token and activeController, expectedHost)
        if not game or not optedIn(count, game.hosting, game.values ~= nil) then
            report(game and "In-game role or party size changed" or reason)
            os.remove(published)
            party.hide()
            return
        end
        activeToken, activeController = token, game.controllerAddress
        local sampleError = writeSample(published, token, game)
        if sampleError then report(sampleError) end
        local readings = peers(peer, token, now, game.ownId, game.players)
        local displayed = party.update(game.hud, readings)
        if not next(readings) then
            report("Local run found, waiting for teammate readings")
        elseif not game.hud then
            report("Teammate readings received, waiting for the local gameplay HUD")
        elseif displayed == 0 then
            report("Teammate readings received, waiting for a visible HUD panel")
        else
            report("DPS Meter showing teammate readings")
        end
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
