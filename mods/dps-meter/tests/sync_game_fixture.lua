-- Drives the real Lua file bridge with a synthetic game roster and HUD.
local bridge, count, ownIndex = arg[1] .. "/", tonumber(arg[2]), tonumber(arg[3])
package.path = "mods/dps-meter/Scripts/?.lua;" .. package.path

local nextAddress = 0
local function object(fields)
    nextAddress = nextAddress + 1
    local address = nextAddress
    fields.IsValid = function() return true end
    fields.GetAddress = function() return address end
    return fields
end

local players = {}
for index = 0, count - 1 do
    local id = index + 20
    local pawn = object({
        ["DPS Previous"] = id,
        ["DPS Max"] = id * 2,
        IsA = function() return true end,
        SaveStats = { ForEach = function() end },
    })
    players[index + 1] = object({
        PlayerId = id, PawnPrivate = pawn,
        GetPlayerName = function()
            return { ToString = function() return "Test player " .. tostring(id) end }
        end,
    })
end

local me = players[ownIndex + 1]
local pawn = me.PawnPrivate
local zero = { GetText = function() return { ToString = function() return "0" end } end }
pawn.WBP_HUD = object({ PlayerActor = pawn, KillCount = { TextBlock = zero } })
local state = object({ PlayerArray = players })
local world = object({ GameState = state })
local host = ownIndex == 0
local controller = object({
    Pawn = pawn, PlayerState = me,
    IsLocalPlayerController = function() return true end,
    GetWorld = function() return world end,
    HasAuthority = function() return host end,
})

function FindAllOf(class)
    assert(class == "BP_PlayerController_C")
    return { controller }
end

local tick, observed
function LoopInGameThreadWithDelay(_, callback) tick = callback end
function print(message)
    if message:find("Could not update party HUD", 1, true) then error(message) end
end

require("dps_meter_sync").start(bridge, {
    hide = function() end,
    update = function(hud, peers)
        local received = 0
        assert(hud == pawn.WBP_HUD)
        for id, peer in pairs(peers) do
            assert(id ~= me.PlayerId and peer.pawn == players[id - 19].PawnPrivate)
            assert(peer.currentDps == id and peer.maxDps == id * 2 and peer.kills == 0)
            received = received + 1
        end
        observed = received
        return received
    end,
}, function(partySize, hosting)
    assert(not partySize or (partySize == count and hosting == host))
    return true, host
end)
tick()
io.write(tostring(observed or 0), "\n")
