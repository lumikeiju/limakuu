package.path = "mods/dps-meter/Scripts/?.lua;" .. package.path
local tracking
package.loaded.dps_meter_stats = {
    runDamage = function() return 1234 end,
    trackDamage = function(run) tracking = run end,
    sample = function() return { kills = 7, currentDps = 32, maxDps = 81, totalDamage = 1234 } end,
}
local sync = require("dps_meter_sync")
local steam = require("dps_meter_steam")

local nextAddress, ids = 0, {}
local function object(fields)
    nextAddress = nextAddress + 1
    local address = nextAddress
    fields.IsValid = function(self) return not self.invalid end
    fields.GetAddress = function() return address end
    return fields
end
local function player(id, name)
    local state = object({ GetPlayerName = function() return { ToString = function() return name end } end })
    ids[state:GetAddress()] = id
    return state
end
local self, host, other = (1 << 60) + 1, (1 << 60) + 2, (1 << 60) + 3
local me, alpha, beta = player(self, "Me"), player(host, "Same"), player(other, "Same")
local myEntry = setmetatable({ GetAddress = me.GetAddress }, {
    __index = me,
    __eq = function() error("Compare local states by object address") end,
})
local state = object({ PlayerArray = { beta, myEntry, alpha } })
local world = object({ GameState = state })
local pawn = object({ me = true, IsA = function(_, class)
    assert(class:find("BP_PlayerCharacterBaseClass_C", 1, true))
    return true
end })
local hud = object({ PlayerActor = pawn, IsInViewport = function() return true end })
pawn.WBP_HUD = hud
local foreignHud = object({ PlayerActor = object({}), IsInViewport = function() return true end })
local hosting = false
local function controller()
    return object({
        PlayerState = me,
        GetWorld = function() return world end,
        IsLocalPlayerController = function() return true end,
        HasAuthority = function() return hosting end,
    })
end
local menuController, gameController, oldController = controller(), controller(), controller()
gameController.Pawn = pawn
local menu = object({ NumPlayers = 3, GetOwningPlayer = function() return menuController end })
local library, lookup = object({}), object({})
local currentId = "123456"
local sessions = object({
    GetCurrentSessionID_AsString = function(_, widget, out)
        assert(widget == menu)
        out.SessionID = { ToString = function() return currentId end }
    end,
})
function StaticFindObject(path)
    if path == "/Script/SteamCorePro.Default__SteamUtilities" then return library end
    if path == "/Script/SteamCorePro.SteamUtilities:GetSteamIdFromPlayerState" then return lookup end
    if path == "/Script/AdvancedSessions.Default__AdvancedSessionsLibrary" then return sessions end
    error("Unexpected lookup")
end
local inMenu, inGame = true, false
function FindAllOf(name)
    if name == "WBP_HUD_C" then return { foreignHud, hud } end
    assert(name == "BP_PlayerController_C")
    return inGame and { oldController, gameController } or {}
end
local tick, toggle, enabled, lobbyMessage, visible, rows, shown, message
function LoopInGameThreadWithDelay(delay, callback)
    assert(delay == 250)
    tick = callback
end
local lobby = {
    findMenu = function() if inMenu then return menu end end,
    update = function(widget, sharing, status)
        enabled, lobbyMessage, visible = sharing, status, widget
        local requested = widget and toggle
        toggle = false
        return requested
    end,
}
local party = {
    hide = function() rows, shown, message = nil, nil, nil end,
    update = function(widget, readings, status) rows, shown, message = readings, widget, status end,
}

-- The game is a guest here. Its two peers run the production protocol.
local account, now, nonce, contexts, sends, closed, errors = self, 0, 1 << 61, 0, 0, 0, 0
local queues = { [self] = {}, [host] = {}, [other] = {} }
local members = { [self] = true, [host] = true, [other] = true }
local function endpoint(id)
    return {
        context = function() contexts = contexts + 1; return account, now end,
        player = function(cdo, fn, address)
            assert(cdo == library:GetAddress() and fn == lookup:GetAddress())
            return ids[address]
        end,
        lobby = function() end,
        nonce = function() nonce = nonce + 1; return nonce end,
        send = function(to, ...)
            if id == self then sends = sends + 1 end
            table.insert(queues[to], { id, ... })
            return 1
        end,
        close = function(to)
            assert(id == self and (to == host or to == other))
            closed = closed + 1
        end,
        receive = function()
            local packet = table.remove(queues[id], 1)
            if packet then return table.unpack(packet) end
        end,
    }
end
local api = endpoint(self)
local a, b
local function peers(game)
    a = steam.connect(endpoint(host), host, members, game)
    b = steam.connect(endpoint(other), other, members, game)
end
local function advance(count)
    for _ = 1, count or 1 do
        now = now + 250
        assert(not tick())
        if a then a.poll(now, { totalDamage = 800, kills = 3, currentDps = 71, maxDps = 101 }) end
        if b then b.poll(now, { totalDamage = 900, kills = 8, currentDps = 61, maxDps = 202 }) end
    end
end
local function click()
    toggle = true
    advance(2)
end
local log = print
function print(line)
    assert(not line:find(tostring(self), 1, true))
    errors = errors + 1
end

sync.start(nil, party, lobby)
click()
assert(not enabled and lobbyMessage == "Steam bridge missing")
sync.start(api, party, lobby)
menu.NumPlayers = 1
advance()
assert(not visible and contexts == 0)
menu.NumPlayers = 3
advance(4)
assert(visible and not enabled and contexts == 0 and sends == 0)
account = nil
click()
assert(not enabled and lobbyMessage == "Requires UE4SS v4.0.0")
account = self
ids[alpha:GetAddress()] = other
click()
assert(enabled and lobbyMessage == "Waiting for Steam IDs" and sends == 0)
ids[alpha:GetAddress()] = nil
advance()
assert(sends == 0)
ids[alpha:GetAddress()] = host
menuController.PlayerState = alpha
advance(2)
assert(sends == 0 and lobbyMessage == "Checking local player")
menuController.PlayerState = me
peers(false)
advance(16)
assert(lobbyMessage == "3/3 connected" and not rows and not tracking)

-- A controller can be absent for map loading, then take over before the old
-- menu disappears. The party and its original consent survive both conditions.
inMenu = false
advance(40)
assert(enabled and not visible and not rows and not tracking)
inMenu, inGame = true, true
peers(true)
advance(16)
assert(not visible and shown == hud and not message)
assert(rows[self].name == "Me" and rows[self].totalDamage == 1234 and rows[self].kills == 7)
assert(rows[host].name == rows[other].name and rows[host].totalDamage == 800 and rows[other].totalDamage == 900)
assert(rows[other].kills == 8 and rows[other].currentDps == 61 and rows[other].maxDps == 202)
local firstRun = assert(tracking)
inMenu = false
state.PlayerArray = { alpha, beta, me }
gameController.Pawn = nil
advance(4)
assert(shown == hud and rows[self].totalDamage == 1234 and rows[self].kills == nil and tracking == firstRun)
gameController.Pawn = object({ me = false, WBP_HUD = foreignHud, IsA = function() return true end })
advance()
assert(shown == hud and rows[self].kills == nil, "must not sample the spectated player")
gameController.PlayerCharacterPawn = pawn
advance()
assert(shown == hud and rows[self].kills == 7 and tracking == firstRun)
gameController.Pawn, gameController.PlayerCharacterPawn = pawn, nil
pawn.WBP_HUD = foreignHud
advance()
assert(shown == hud and rows[host].kills == 3)
pawn.WBP_HUD = hud

local sent = sends
account = 0
advance(140)
assert(sends == sent and enabled and tracking == firstRun and message == "Waiting for Steam")
assert(rows[self].totalDamage == 1234 and rows[other].kills == nil)
account = self
advance()
assert(rows[host].kills == nil, "old frames must expire")
advance(24)
assert(not message and rows[host].kills == 3 and rows[other].currentDps == 61)

sent = sends
state.PlayerArray = { me, alpha }
advance(4)
assert(sends == sent and not rows and tracking == firstRun)
state.PlayerArray = { me, alpha, beta }
advance(8)
assert(rows[host].totalDamage == 800 and tracking == firstRun)
local realPlayer = api.player
api.player = function() error("temporary world transition") end
advance(3)
assert(enabled and not rows and errors == 1)
api.player = realPlayer
advance(4)
assert(rows[host].totalDamage == 800 and tracking == firstRun)

-- Return to the same lobby, briefly solo during map travel. A second run
-- starts fresh without requiring another click or reusing previous samples.
inMenu, inGame, menu.NumPlayers = true, false, 1
advance(3)
assert(not rows and not tracking)
menu.NumPlayers = 2
sent = sends
advance(10)
assert(enabled and sent == sends and lobbyMessage == "Waiting for the party")
menu.NumPlayers = 3
peers(false)
advance(12)
assert(enabled and lobbyMessage == "3/3 connected" and closed == 0)
inMenu, inGame = false, true
advance()
assert(tracking and tracking ~= firstRun and rows[host].totalDamage == nil)
peers(true)
advance(16)
assert(rows[other].kills == 8)
ids[beta:GetAddress()] = (1 << 60) + 4
advance(2)
assert(not enabled and not tracking and not rows and closed == 2 and lobbyMessage == "Party changed")

ids[beta:GetAddress()] = other
inMenu, inGame = true, false
peers(false)
click()
currentId = "654321"
advance(2)
assert(not enabled and lobbyMessage == "Lobby changed")
click()
hosting = true
advance(2)
assert(not enabled and lobbyMessage == "Host changed")
click()
account = host
advance(2)
assert(not enabled and lobbyMessage == "Steam account changed")
account = self
click()
menu.NumPlayers = 2
advance(24)
assert(not enabled and lobbyMessage == "Party changed")
state.PlayerArray = { me, alpha }
click()
assert(enabled)
click()
assert(not enabled and not rows and not tracking)
sent = sends
advance(20)
assert(sent == sends and errors == 1)
-- Steam can already see the lobby while the menu PlayerArray is empty.
-- Reject other accounts, duplicates, and a changed owner. Never substitute
-- Steam lobby membership for missing in-game PlayerStates.
hosting, menu.NumPlayers, state.PlayerArray = false, 3, {}
currentId = tostring((0x01840000 << 32) + 1)
local owner, third = host, host
api.lobby = function(id)
    assert(id == (0x01840000 << 32) + 1 and math.type(id) == "integer")
    return owner, self, host, third
end
peers(false)
sent = sends
click()
assert(enabled and lobbyMessage == "Waiting for Steam IDs" and sent == sends)
third = other
advance(20)
assert(lobbyMessage == "3/3 connected" and not rows)
owner = other
advance(2)
assert(not enabled and lobbyMessage == "Host changed")
click()
advance(16)
assert(lobbyMessage == "3/3 connected")
sent = sends
inMenu, inGame = false, true
advance(8)
assert(not rows and sent == sends)
state.PlayerArray = { me, alpha, beta }
peers(true)
advance(16)
assert(rows[host].totalDamage == 800 and rows[other].maxDps == 202 and errors == 1)
local sameRun, closedBefore = tracking, closed
api.player = function() error("world temporarily unavailable") end
advance(16)
assert(closed == closedBefore + 2 and not rows and tracking == sameRun)
api.player = realPlayer
advance(20)
assert(enabled and rows[host].totalDamage == 800 and rows[other].maxDps == 202)
assert(tracking == sameRun and errors == 2)

print = log
print("Lobby, roster, run, recovery, and guest synchronization tests passed")
