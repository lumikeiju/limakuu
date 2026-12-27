package.path = "mods/dps-meter/Scripts/?.lua;" .. package.path
package.loaded.dps_meter_stats = { sample = function() return { kills = 7, currentDps = 32, maxDps = 81 } end }

local files, timer, shared = {}, nil, false
local token = string.rep("a", 32)
local nextAddress = 0
local function valid(object)
    nextAddress = nextAddress + 1
    local address = nextAddress
    object.IsValid = function() return true end
    object.GetAddress = function() return address end
    return object
end

local hud = valid({ IsInViewport = function() return true end })
local gameplayPawn = true
local selfPawn = valid({ WBP_HUD = hud, IsA = function(_, class)
    assert(class:find("BP_PlayerCharacterBaseClass_C", 1, true))
    return gameplayPawn
end })
hud.PlayerActor = selfPawn
local first, second = valid({}), valid({})
local me = valid({ PlayerId = 21, PawnPrivate = selfPawn })
local alpha = valid({ PlayerId = 20, PawnPrivate = first,
    GetPlayerName = function() return { ToString = function() return "Alpha" end } end })
local beta = valid({ PlayerId = 22, PawnPrivate = second,
    GetPlayerName = function() return { ToString = function() return "Beta" end } end })
local myRosterEntry = setmetatable({ GetAddress = me.GetAddress }, {
    __index = me,
    __eq = function() error("The roster must compare validated object addresses") end,
})
local state = valid({ PlayerArray = { beta, myRosterEntry, alpha } })
local controller = valid({
    Pawn = selfPawn, PlayerState = me,
    IsLocalPlayerController = function() return true end,
    GetWorld = function() return valid({ GameState = state }) end,
    HasAuthority = function() return false end,
})
local oldController = valid({
    IsLocalPlayerController = function() return true end,
    GetWorld = function() return valid({ GameState = valid({ PlayerArray = {} }) }) end,
    HasAuthority = function() return false end,
})
local mismatchedController = valid({ Pawn = selfPawn, PlayerState = me,
    IsLocalPlayerController = function() return true end,
    GetWorld = controller.GetWorld,
    HasAuthority = function() return true end,
})
local foreignHud = valid({ PlayerActor = first, IsInViewport = function() return true end })
local controllers, viewportHuds = { controller }, { foreignHud, hud }
function FindAllOf(class)
    if class == "WBP_HUD_C" then return viewportHuds end
    assert(class == "BP_PlayerController_C")
    return controllers
end
function LoopInGameThreadWithDelay(_, callback) timer = callback end
os.time = function() return 100 end
os.remove = function(path) files[path] = nil end
io.open = function(path, mode)
    if mode == "r" and files[path] then
        return { read = function() return files[path] end, close = function() end }
    elseif mode == "w" then
        return { write = function(_, ...) files[path] = table.concat({ ... }); return true end,
            close = function() return true end }
    end
end
local rows
local messages = {}
local printResult = print
print = function(message) messages[#messages + 1] = message end
local party = { hide = function() rows = nil end, update = function(currentHud, peers)
    rows = currentHud and peers
    return 0
end }
local sync = require("dps_meter_sync")
sync.start("", party, function(count, hosting)
    assert(not count or (count == 3 and not hosting))
    return shared, false
end)
files["sync-request.txt"] = token .. " 102 3\n"
files["sync-peer.txt"] = token .. " 102\n22 8 12 1\n20 10 80 9\n21 7 7 7\n"
timer()
assert(not rows and not files["sync-sample.txt"])

shared = true
gameplayPawn = false
timer()
assert(not rows and not files["sync-sample.txt"])
gameplayPawn = true
selfPawn.WBP_HUD = nil
viewportHuds = { foreignHud }
timer()
assert(not rows and files["sync-sample.txt"] == token .. " 21 20,21,22 32 81 7\n")
assert(messages[#messages]:find("waiting for the local gameplay HUD", 1, true))
messages = {}
selfPawn.WBP_HUD = hud
viewportHuds = { foreignHud, hud }
timer()
assert(files["sync-sample.txt"] == token .. " 21 20,21,22 32 81 7\n")
assert(rows[20].pawn == first and rows[20].kills == 9 and rows[20].name == "Alpha")
assert(rows[22].pawn == second and rows[22].kills == 1 and rows[22].name == "Beta")
assert(not rows[21])
assert(#messages == 1 and messages[1]:find("waiting for a visible HUD panel", 1, true))
timer()
assert(#messages == 1 and rows[20].name == "Alpha" and rows[22].name == "Beta")

-- During travel, an old local controller can precede the gameplay controller.
-- A guest's viewport HUD can appear before the pawn's HUD reference is set.
controllers = { oldController, mismatchedController, controller }
selfPawn.WBP_HUD = nil
timer()
assert(files["sync-sample.txt"] == token .. " 21 20,21,22 32 81 7\n" and rows[20])

-- A verified reading can be attributed by player state before the remote pawn is replicated.
alpha.PawnPrivate = nil
timer()
assert(rows[20].pawn == nil and rows[20].kills == 9)

alpha.PlayerId = 22
timer()
assert(not rows and not files["sync-sample.txt"])
printResult("dps-meter roster binding and consent tests passed")
