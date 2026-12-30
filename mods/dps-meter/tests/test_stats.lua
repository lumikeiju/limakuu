package.path = "mods/dps-meter/Scripts/?.lua;" .. package.path
local stats = require("dps_meter_stats")

local nextAddress = 0
local function object(properties)
    nextAddress = nextAddress + 1
    local address = nextAddress
    properties.IsValid = function() return true end
    properties.GetAddress = function() return address end
    return properties
end

local function savedStats(entries)
    return {
        ForEach = function(_, callback)
            for name, fields in pairs(entries) do
                if callback({ get = function() return { ToString = function() return name end } end },
                    { get = function() return fields end }) then
                    return
                end
            end
        end,
    }
end

local function killRecord(value)
    return { Value_6_2DDC36D645EBEB9417B1209875E5E4A2 = value }
end

local function text(value)
    return { TextBlock = { GetText = function() return { ToString = function() return value end } end } }
end

local pawn = object({
    me = true,
    PlayerIndex = 0,
    ["DPS Current"] = 47.3,
    ["DPS Previous"] = 58.92,
    ["DPS Max"] = 74,
    SaveStats = savedStats({ PlayerKills = killRecord(6), killgoal_best = killRecord(74) }),
})
local hud = object({
    PlayerActor = pawn,
    WBP_DPS_Text = text("58"),
    WBP_DPS_Max_Text = text("74"),
    KillCount = text("6"),
})

local sample = stats.sample(pawn, hud)
assert(sample.currentDps == 58 and sample.maxDps == 74)
assert(sample.kills == 6 and sample.killsSource == "stat")
assert(sample.hud.currentDps == "58" and sample.hud.maxDps == "74" and sample.hud.kills == "6")
assert(sample.totalDamage == nil)

pawn["DPS Previous"] = 0
sample = stats.sample(pawn)
assert(sample.currentDps == 0 and sample.maxDps == 74 and sample.hud == nil)

pawn.SaveStats = savedStats({ PlayerKills = killRecord(0) })
sample = stats.sample(pawn)
assert(sample.kills == 0 and sample.killsSource == "stat")

pawn.SaveStats = savedStats({ killgoal_best = killRecord(19) })
hud.KillCount = text("0")
sample = stats.sample(pawn, hud)
assert(sample.kills == 0 and sample.killsSource == "hud-zero")
sample = stats.sample(pawn)
assert(sample.kills == nil and sample.killsSource == "absent")
sample = stats.sample(pawn, object({ PlayerActor = object({}), KillCount = text("0") }))
assert(sample.kills == nil and sample.hud == nil)
sample = stats.sample(pawn, object({ PlayerActor = { IsValid = function() return false end } }))
assert(sample.kills == nil and sample.hud == nil)
hud.KillCount = text("23")
sample = stats.sample(pawn, hud)
assert(sample.kills == nil and sample.killsSource == "absent" and sample.hud.kills == "23")

hud.KillCount = text("0")
for _, value in ipairs({ true, -1, math.huge, 0 / 0, 0.5 }) do
    pawn.SaveStats = savedStats({ playerkills = killRecord(value) })
    sample = stats.sample(pawn, hud)
    assert(sample.kills == nil and sample.killsSource == "unavailable")
end

pawn.SaveStats = nil
pawn["DPS Previous"] = 0 / 0
pawn["DPS Max"] = 83
sample = stats.sample(pawn, hud)
assert(sample.currentDps == nil and sample.maxDps == 83)
assert(sample.kills == nil and sample.killsSource == "unavailable")

sample = stats.sample({ IsValid = function() return false end }, hud)
assert(sample.currentDps == nil and sample.maxDps == nil and sample.killsSource == "unavailable")

local hitFunctionLoaded, rejectHook = false, true
local hook, registrations = nil, 0
local hitPath = "/Game/Blueprints/PlayerCharacters/BP_PlayerCharacterBaseClass.BP_PlayerCharacterBaseClass_C:Dispatch_SpawnHitNumbers_Multicast"
local hitFunction = object({})
function StaticFindObject(path)
    assert(path == hitPath)
    return hitFunctionLoaded and hitFunction or nil
end

function RegisterHook(path, callback)
    assert(path == hitPath)
    registrations = registrations + 1
    if rejectHook then error("hook unavailable") end
    hook = callback
    return 1, -1
end

local function param(value)
    return { get = function() return value end }
end

local function hit(context, playerIndex, damage)
    hook(param(context), param(nil), param(nil), param({
        PlayerIndex_10_FFC0223A4625C82404044F8582A24A09 = playerIndex,
        Damage_9_D179D89D48FAB70C019AC9965B21F2B1 = damage,
    }))
end

stats.trackDamage("room-a")
assert(registrations == 0 and stats.sample(pawn).totalDamage == nil)
hitFunctionLoaded = true
stats.trackDamage("room-a")
stats.trackDamage("room-a")
assert(registrations == 1 and stats.sample(pawn).totalDamage == nil)

rejectHook = false
stats.trackDamage("room-b")
assert(registrations == 2 and stats.sample(pawn).totalDamage == 0)
hit(pawn, 0, 64)
hit(pawn, 1, 200)
local remote = object({ me = false, PlayerIndex = 0 })
hit(remote, 0, 300)
hit(nil, 0, 300)
hit({ IsValid = function() return false end }, 0, 300)
hit(pawn, nil, 300)
for _, value in ipairs({ true, -1, math.huge, 0 / 0, 0.5, 2147483648 }) do
    hit(pawn, 0, value)
end
hook(param(pawn), nil, nil, param(nil))
hook(param(pawn), nil, nil, {})
stats.trackDamage("room-b")
assert(stats.sample(pawn).totalDamage == 64 and stats.sample(remote).totalDamage == nil)
assert(stats.sample(nil).totalDamage == nil and stats.runDamage() == 64)

local replacement = object({ me = true, PlayerIndex = 2 })
hit(replacement, 2, 9)
assert(stats.sample(replacement).totalDamage == 73)
stats.trackDamage("room-c")
assert(registrations == 2 and stats.sample(replacement).totalDamage == 0)
hit(replacement, 2, 10)
assert(stats.sample(replacement).totalDamage == 10)
stats.trackDamage(nil)
assert(stats.runDamage() == nil)
hit(replacement, 2, 500)
assert(stats.sample(replacement).totalDamage == nil)
stats.trackDamage("room-c")
assert(registrations == 2 and stats.sample(replacement).totalDamage == 0)

print("dps-meter stats tests passed")
