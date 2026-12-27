local stats = {}

local killValueField = "Value_6_2DDC36D645EBEB9417B1209875E5E4A2"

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
