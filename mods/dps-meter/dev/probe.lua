local stats = require("dps_meter_stats")

local sampleInterval = 250
local sampleLimit = 64
local multicastPath = "/Game/Blueprints/PlayerCharacters/BP_PlayerCharacterBaseClass.BP_PlayerCharacterBaseClass_C:ReplicateStats_Multicast"
local captureNumber = 0
local captureHandle
local checkedMulticast = false

local function valid(object)
    return object and object:IsValid()
end

local function log(message)
    print("[DpsMeterProbe] " .. message .. "\n")
end

local function localController()
    for _, controller in ipairs(FindAllOf("BP_PlayerController_C") or {}) do
        if valid(controller) and controller:IsLocalPlayerController() then
            return controller
        end
    end
end

local function sampleText(sample)
    local function stat(value)
        if type(value) == "number" then
            return tostring(value)
        end
        if type(value) == "string" and value:match("^[%d.,]+[kKmMbB]?$") then
            return value
        end
        return "unavailable"
    end

    return string.format("dps=%s max=%s kills=%s killsSource=%s", stat(sample.currentDps),
        stat(sample.maxDps), stat(sample.kills), sample.killsSource or "hud")
end

local function observeMulticast()
    if checkedMulticast then
        return
    end
    checkedMulticast = true
    local registered = pcall(RegisterHook, multicastPath, function(_, statTypes)
        if not captureHandle then
            return
        end
        local ok, summary = pcall(function()
            local keys = statTypes:get()
            local kills, dps = false, 0
            for index = 1, #keys do
                local name = keys[index]:ToString():lower()
                kills = kills or name == "playerkills"
                if name:find("dps", 1, true) then
                    dps = dps + 1
                end
            end
            return string.format("entries=%d playerkills=%s dps_keys=%d", #keys, tostring(kills), dps)
        end)
        log(string.format("capture=%d game-stat-multicast %s", captureNumber, ok and summary or "unavailable"))
    end)
    if not registered then
        log("game-stat multicast hook unavailable")
    end
end

local function capture()
    if captureHandle then
        log("capture already running")
        return
    end

    local controller = localController()
    if not controller or not valid(controller.Pawn) or not valid(controller.Pawn.WBP_HUD) then
        log("start a run before capturing")
        return
    end

    observeMulticast()
    captureNumber = captureNumber + 1
    local sampleNumber = 0
    local peerStates = {}

    local function snapshot()
        local pawn = controller.Pawn
        local ownState = controller.PlayerState
        local own = stats.sample(pawn, valid(pawn) and pawn.WBP_HUD)
        local rows = { "self " .. sampleText(own) }
        if own.hud then
            rows[#rows + 1] = "hud " .. sampleText(own.hud)
        end

        local world = controller:GetWorld()
        local gameState = valid(world) and world.GameState
        local roster = valid(gameState) and valid(ownState) and gameState.PlayerArray
        if not roster then
            rows[#rows + 1] = "roster unavailable"
        else
            rows[#rows + 1] = "roster=" .. #roster
            for index = 1, #roster do
                local state = roster[index]
                if valid(state) and state ~= ownState then
                    local peer = 1
                    while peerStates[peer] and peerStates[peer] ~= state do
                        peer = peer + 1
                    end
                    peerStates[peer] = state
                    local peerPawn = state.PawnPrivate
                    rows[#rows + 1] = string.format("peer%d candidate pawn=%s %s", peer,
                        valid(peerPawn) and "present" or "missing", sampleText(stats.sample(peerPawn)))
                end
            end
        end
        return table.concat(rows, " | ")
    end

    log(string.format("capture=%d start interval_ms=%d", captureNumber, sampleInterval))
    captureHandle = LoopInGameThreadWithDelay(sampleInterval, function()
        sampleNumber = sampleNumber + 1
        if valid(controller) then
            local ok, row = pcall(snapshot)
            log(string.format("capture=%d sample=%d %s", captureNumber, sampleNumber,
                ok and row or "sample unavailable"))
        end
        if sampleNumber >= sampleLimit or not valid(controller) then
            log(string.format("capture=%d end", captureNumber))
            CancelDelayedAction(captureHandle)
            captureHandle = nil
        end
    end)
end

RegisterKeyBind(Key.F8, { ModifierKey.CONTROL, ModifierKey.SHIFT }, function()
    ExecuteInGameThread(capture)
end)

-- UE4SS sets the chunk source to the entry script's path.
local scriptFolder = debug.getinfo(1, "S").source:match("^@(.+[\\/])")
if scriptFolder then
    local requestPath = scriptFolder .. "capture.txt"
    LoopInGameThreadWithDelay(sampleInterval, function()
        local request = io.open(requestPath, "r")
        if request then
            local empty = request:read(1) == nil
            request:close()
            if empty and os.remove(requestPath) then
                capture()
            end
        end
    end)
end

log("ready (Ctrl+Shift+F8 or empty Scripts/capture.txt)")
