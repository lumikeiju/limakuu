package.path = "mods/dps-meter/Scripts/?.lua;" .. package.path
package.loaded.dps_meter_stats = { sample = function() return { kills = 7, currentDps = 32, maxDps = 81 } end }

local files, timer, shared = {}, nil, false
local token = string.rep("a", 32)
local function valid(object)
    object.IsValid = function() return true end
    return object
end

local hud = valid({})
local selfPawn = valid({ WBP_HUD = hud })
hud.PlayerActor = selfPawn
local first, second = valid({}), valid({})
local me = valid({ PlayerId = 21, PawnPrivate = selfPawn })
local alpha = valid({ PlayerId = 20, PawnPrivate = first,
    GetPlayerName = function() return { ToString = function() return "Alpha" end } end })
local beta = valid({ PlayerId = 22, PawnPrivate = second,
    GetPlayerName = function() return { ToString = function() return "Beta" end } end })
local state = valid({ PlayerArray = { beta, me, alpha } })
local controller = valid({
    Pawn = selfPawn, PlayerState = me,
    IsLocalPlayerController = function() return true end,
    GetWorld = function() return valid({ GameState = state }) end,
    HasAuthority = function() return false end,
})
function FindAllOf() return { controller } end
function LoopInGameThreadWithDelay(_, callback) timer = callback end
os.time = function() return 100 end
os.remove = function(path) files[path] = nil end
io.open = function(path, mode)
    if mode == "r" and files[path] then
        return { read = function() return files[path] end, close = function() end }
    elseif mode == "w" then
        return { write = function(_, ...) files[path] = table.concat({ ... }) end, close = function() end }
    end
end
local rows
local party = { hide = function() rows = nil end, update = function(_, peers) rows = peers end }
local sync = require("dps_meter_sync")
sync.start("", party, function(count, hosting)
    assert(not count or (count == 3 and not hosting))
    return shared
end)
files["sync-request.txt"] = token .. " 102 3\n"
files["sync-peer.txt"] = token .. " 102\n22 8 12 1\n20 10 80 9\n21 7 7 7\n"
timer()
assert(not rows and not files["sync-sample.txt"])

shared = true
timer()
assert(files["sync-sample.txt"] == token .. " 21 20,21,22 32 81 7\n")
assert(rows[20].pawn == first and rows[20].kills == 9 and rows[20].name == "Alpha")
assert(rows[22].pawn == second and rows[22].kills == 1 and rows[22].name == "Beta")
assert(not rows[21])

alpha.PlayerId = 22
timer()
assert(not rows and not files["sync-sample.txt"])
print("dps-meter roster binding and consent tests passed")
