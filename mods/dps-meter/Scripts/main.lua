local party = require("dps_meter_party")
local lobby = require("dps_meter_lobby")
local scripts = assert(debug.getinfo(1, "S").source:match("^@(.+[\\/])"))
local marker = io.open(scripts .. "solo-preview.txt", "r")
if marker then
    marker:close()
    party.startPreview()
    local enabled = false
    LoopInGameThreadWithDelay(250, function()
        if lobby.update(lobby.findMenu(), enabled, "Solo preview") then enabled = not enabled end
    end)
else
    local steam = require("dps_meter_steam")
    require("dps_meter_sync").start(steam.load(scripts), party, lobby)
end
print("[LimakuuDpsMeter] Party HUD ready\n")
