local sync = require("seedeeps_sync")
local party = require("seedeeps_party")
local lobby = require("seedeeps_lobby")
local scripts = assert(debug.getinfo(1, "S").source:match("^@(.+[\\/])"))
local localData = os.getenv("LOCALAPPDATA")
local bridge = localData and localData .. "/Limakuu/seedeeps/"

local marker = io.open(scripts .. "solo-preview.txt", "r")
if marker then
    marker:close()
    party.startPreview()
    lobby.start(scripts, scripts, true)
elseif bridge then
    sync.start(bridge, party, lobby.start(scripts, bridge, false))
end
print("[LimakuuSeedeeps] Party HUD ready\n")
