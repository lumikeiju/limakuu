local callbacks = {}
local pending = {}
local function queue(callback)
    pending[#pending + 1] = callback
end

EObjectFlags = { RF_ClassDefaultObject = 1 }

function NotifyOnNewObject(class, callback)
    assert(callbacks[class] == nil)
    callbacks[class] = callback
end

function ExecuteInGameThread(callback)
    queue(callback)
end

local output = print
print = function() end
dofile("mods/skip-intro/Scripts/main.lua")
print = output

local expected = {
    ["/Game/UI/SplashScreens/WBP_CompanySplash.WBP_CompanySplash_C"] = false,
    ["/Game/UI/SplashScreens/WBP_EpilepsyWarning.WBP_EpilepsyWarning_C"] = true,
    ["/Game/UI/SplashScreens/WBP_IntroLoreSplash.WBP_IntroLoreSplash_C"] = false,
}

local count = 0
for class, enableSkip in pairs(expected) do
    count = count + 1
    local callback = assert(callbacks[class])
    local defaultObject = {
        HasAnyFlags = function(_, flag)
            assert(flag == EObjectFlags.RF_ClassDefaultObject)
            return true
        end,
    }
    assert(callback(defaultObject) == false)

    local widget = {
        valid = true,
        kills = 0,
        HasAnyFlags = function(_, flag)
            assert(flag == EObjectFlags.RF_ClassDefaultObject)
            return false
        end,
        IsValid = function(self) return self.valid end,
        kill = function(self)
            if enableSkip then
                assert(self.CanKill)
            else
                assert(self.CanKill == nil)
            end
            self.kills = self.kills + 1
        end,
    }
    assert(callback(widget) == true)
    assert(widget.kills == 0)
    local queued = table.remove(pending, 1)
    assert(queued)
    queued()
    assert(widget.kills == 1)
end

assert(count == 3)
assert(#pending == 0)
output("skip-intro tests passed")
