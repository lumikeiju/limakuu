local stats = {}

local killValueField = "Value_6_2DDC36D645EBEB9417B1209875E5E4A2"
local hitPath = "/Game/Blueprints/PlayerCharacters/BP_PlayerCharacterBaseClass.BP_PlayerCharacterBaseClass_C:Dispatch_SpawnHitNumbers_Multicast"
local damageField = "Damage_9_D179D89D48FAB70C019AC9965B21F2B1"
local playerIndexField = "PlayerIndex_10_FFC0223A4625C82404044F8582A24A09"
local damageToken, totalDamage
local damageHookInstalled, damageHookAttempted

local function read(getter)
    local ok, value = pcall(getter)
    if ok then
        return value
    end
end

local function nonnegativeNumber(value)
    if type(value) == "number" and value >= 0 and value < math.huge then
        return value
    end
end

local function countHit(context, packageParameter)
    local pawn = context:get()
    if not pawn or not pawn:IsValid() or pawn.me ~= true then
        return
    end
    local index = pawn.PlayerIndex
    if type(index) ~= "number" or index % 1 ~= 0 then
        return
    end
    local hit = packageParameter:get()
    if not hit or index ~= hit[playerIndexField] then
        return
    end
    local damage = nonnegativeNumber(hit[damageField])
    if damage and damage <= 2147483647 and damage % 1 == 0 then
        totalDamage = totalDamage + damage
    end
end

local function onHit(context, _, _, packageParameter)
    if damageToken then
        pcall(countHit, context, packageParameter)
    end
end

local function hitFunctionLoaded()
    local hitFunction = StaticFindObject(hitPath)
    return hitFunction and hitFunction:IsValid()
end

-- Call on the game thread with a fresh run token, or nil on opt-out.
function stats.trackDamage(token)
    if token ~= damageToken then
        damageToken, totalDamage, damageHookAttempted = token, 0, false
    end
    if not token or damageHookInstalled or damageHookAttempted then
        return
    end
    -- The Blueprint may still be loading. Once found, attempt registration once
    -- per run until it succeeds.
    if read(hitFunctionLoaded) then
        damageHookAttempted = true
        damageHookInstalled = pcall(RegisterHook, hitPath, onHit)
    end
end

-- The running sum belongs to the current run, including time spent without a pawn.
function stats.runDamage()
    if damageToken and damageHookInstalled then return totalDamage end
end

local function readTotalDamage(pawn)
    return read(function()
        if pawn.me == true then
            return stats.runDamage()
        end
    end)
end

local function readKills(pawn)
    local ok, value, source = pcall(function()
        local found = false
        local count
        pawn.SaveStats:ForEach(function(key, entry)
            if key:get():ToString():lower() == "playerkills" then
                found = true
                count = nonnegativeNumber(entry:get()[killValueField])
                return true
            end
        end)
        if not found then
            return nil, "absent"
        end
        if count and count == math.floor(count) then
            return count, "stat"
        end
        return nil, "unavailable"
    end)
    if ok then
        return value, source
    end
    return nil, "unavailable"
end

local function readText(hud, field)
    return read(function()
        return hud[field].TextBlock:GetText():ToString()
    end)
end

-- Call on the game thread. Only pass a HUD for the locally controlled pawn.
function stats.sample(pawn, hud)
    if not pawn or not pawn:IsValid() then
        return { killsSource = "unavailable" }
    end

    local smoothed = nonnegativeNumber(read(function()
        return pawn["DPS Previous"]
    end))
    local maximum = nonnegativeNumber(read(function()
        return pawn["DPS Max"]
    end))
    local kills, killsSource = readKills(pawn)
    local sample = {
        currentDps = smoothed and math.floor(smoothed),
        maxDps = maximum,
        kills = kills,
        killsSource = killsSource,
        totalDamage = readTotalDamage(pawn),
    }

    local actor = hud and hud:IsValid() and hud.PlayerActor
    if actor and actor:IsValid() and actor:GetAddress() == pawn:GetAddress() then
        sample.hud = {
            currentDps = readText(hud, "WBP_DPS_Text"),
            maxDps = readText(hud, "WBP_DPS_Max_Text"),
            kills = readText(hud, "KillCount"),
        }
        if killsSource == "absent" and sample.hud.kills == "0" then
            sample.kills = 0
            sample.killsSource = "hud-zero"
        end
    end

    return sample
end

return stats
