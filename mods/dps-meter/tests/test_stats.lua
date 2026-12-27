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

print("dps-meter stats tests passed")
