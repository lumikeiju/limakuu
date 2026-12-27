local function validObject(fields)
    fields.IsValid = function() return true end
    return fields
end

local hud = validObject({})
local ownPawn = validObject({ WBP_HUD = hud })
local peerPawn = validObject({})
local ownState = validObject({})
local firstPeer = validObject({})
local secondPeer = validObject({ PawnPrivate = peerPawn })
local gameState = validObject({ PlayerArray = { ownState, firstPeer, secondPeer } })
local world = validObject({ GameState = gameState })
local controller = validObject({
    Pawn = ownPawn,
    PlayerState = ownState,
    IsLocalPlayerController = function() return true end,
    GetWorld = function() return world end,
})

package.loaded.dps_meter_stats = {
    sample = function(pawn, localHud)
        if pawn == ownPawn then
            assert(localHud == hud)
            return {
                currentDps = 0,
                maxDps = 26,
                kills = 0,
                killsSource = "hud-zero",
                hud = { currentDps = "0", maxDps = "26", kills = "0" },
            }
        elseif pawn == peerPawn then
            assert(localHud == nil)
            return { currentDps = 17, maxDps = 29, killsSource = "absent" }
        end
        return { killsSource = "unavailable" }
    end,
}

local keyCallback, sampleCallback, requestCallback, multicastCallback
local timerHandle = 1
local requestPending = false
local lines = {}
local consolePrint = print
print = function(line) lines[#lines + 1] = line end
Key = { F8 = 8 }
ModifierKey = { CONTROL = 1, SHIFT = 2 }

function RegisterKeyBind(key, modifiers, callback)
    assert(key == Key.F8 and modifiers[1] == ModifierKey.CONTROL and modifiers[2] == ModifierKey.SHIFT)
    keyCallback = callback
end

function ExecuteInGameThread(callback)
    callback()
end

function FindAllOf(class)
    assert(class == "BP_PlayerController_C")
    return { controller }
end

function LoopInGameThreadWithDelay(interval, callback)
    assert(interval == 250)
    if not requestCallback then
        requestCallback = callback
        return 2
    end
    assert(sampleCallback == nil)
    sampleCallback = callback
    return timerHandle
end

function CancelDelayedAction(handle)
    assert(handle == timerHandle)
    sampleCallback = nil
end

function RegisterHook(path, callback)
    assert(path:match(":ReplicateStats_Multicast$") and multicastCallback == nil)
    multicastCallback = callback
end

io.open = function(path, mode)
    assert(path == "mods/dps-meter/dev/capture.txt" and mode == "r")
    if requestPending then
        return { read = function() return nil end, close = function() end }
    end
end

os.remove = function(path)
    assert(path == "mods/dps-meter/dev/capture.txt" and requestPending)
    requestPending = false
    return true
end

dofile("mods/dps-meter/dev/probe.lua")
requestPending = true
requestCallback()
assert(not requestPending)
sampleCallback()
assert(lines[#lines]:find("self dps=0 max=26 kills=0 killsSource=hud-zero", 1, true))
assert(lines[#lines]:find("peer1 candidate pawn=missing", 1, true))
assert(lines[#lines]:find("peer2 candidate pawn=present dps=17 max=29 kills=unavailable killsSource=absent", 1, true))

multicastCallback(nil, { get = function()
    return { { ToString = function() return "playerkills" end }, { ToString = function() return "sample_dps" end } }
end })
assert(lines[#lines]:find("game-stat-multicast entries=2 playerkills=true dps_keys=1", 1, true))

keyCallback()
assert(lines[#lines]:find("capture already running", 1, true))

gameState.PlayerArray = { secondPeer, ownState }
sampleCallback()
assert(lines[#lines]:find("peer2 candidate pawn=present", 1, true))
assert(not lines[#lines]:find("peer1 candidate", 1, true))

for _ = 3, 64 do
    sampleCallback()
end
assert(sampleCallback == nil and lines[#lines]:find("capture=1 end", 1, true))

controller.Pawn = nil
keyCallback()
assert(sampleCallback == nil and lines[#lines]:find("start a run before capturing", 1, true))
consolePrint("dps-meter probe tests passed")
