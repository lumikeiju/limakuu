local sync = require("dps_meter_sync")
local party = require("dps_meter_party")
local lobby = require("dps_meter_lobby")
local scripts = assert(debug.getinfo(1, "S").source:match("^@(.+[\\/])"))
local localData = os.getenv("LOCALAPPDATA")
local bridge = localData and localData .. "/Limakuu/dps-meter/"

local marker = io.open(scripts .. "solo-preview.txt", "r")
if marker then
    marker:close()
    party.startPreview()
    lobby.start(scripts, scripts, true)
elseif bridge then
    sync.start(bridge, party, lobby.start(scripts, bridge, false))
end
print("[LimakuuDpsMeter] Party HUD ready\n")
