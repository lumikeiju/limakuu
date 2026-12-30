local stats = require("dps_meter_stats")
local steam = require("dps_meter_steam")
local sync = {}
local gameplayPawnClass = "/Game/Blueprints/PlayerCharacters/BP_PlayerCharacterBaseClass.BP_PlayerCharacterBaseClass_C"

local function valid(object)
    return object and object:IsValid()
end

local function address(object)
    return valid(object) and object:GetAddress() or nil
end

local function findHud(pawn, previous)
    local owner = address(pawn)
    if owner then
        local hud = pawn.WBP_HUD
        if valid(hud) and address(hud.PlayerActor) == owner then return hud end
    end
    -- The same controller may temporarily lose its pawn while spectating.
    if not owner and not previous then return end
    for _, hud in ipairs(FindAllOf("WBP_HUD_C") or {}) do
        if valid(hud) and hud:IsInViewport() and
            ((owner and address(hud.PlayerActor) == owner) or (not owner and address(hud) == previous)) then
            return hud
        end
    end
end

local function gameplay(previous)
    local fallback
    for _, controller in ipairs(FindAllOf("BP_PlayerController_C") or {}) do
        if valid(controller) and controller:IsLocalPlayerController() then
            local pawn = controller.Pawn
            if valid(pawn) and pawn:IsA(gameplayPawnClass) and pawn.me == true then
                return controller, pawn
            end
            local character = controller.PlayerCharacterPawn
            if valid(character) and character.me == true and character:IsA(gameplayPawnClass) then
                return controller, character
            end
            if address(controller) == previous then fallback = controller end
        end
    end
    return fallback
end

-- Resolve the actual replicated PlayerStates in both menu and gameplay worlds.
-- Never use a name, a player-array index, or an ID claimed in a packet as identity.
local function roster(api, controller, own, count)
    local world = controller:GetWorld()
    local state = valid(world) and world.GameState
    local players = valid(state) and state.PlayerArray
    local mine = address(controller.PlayerState)
    if players and #players > count then return nil, "Party changed", true end
    if not players or not mine or #players ~= count then return nil, "Waiting for the party" end
    local library = StaticFindObject("/Script/SteamCorePro.Default__SteamUtilities")
    local lookup = StaticFindObject("/Script/SteamCorePro.SteamUtilities:GetSteamIdFromPlayerState")
    if not valid(library) or not valid(lookup) then return nil, "Steam IDs unavailable" end
    local members = {}
    for index = 1, count do
        local player = players[index]
        if not valid(player) then return nil, "Waiting for players" end
        local id = api.player(library:GetAddress(), lookup:GetAddress(), player:GetAddress())
        if not id or members[id] then return nil, "Waiting for Steam IDs" end
        members[id] = player
    end
    if address(members[own]) ~= mine then return nil, "Checking local player" end
    return members
end

-- Bind opt-in to the current Steam lobby when the online subsystem has an ID.
-- The game can report an empty session during map travel. Keep IDs in memory.
local function lobbyId(menu)
    local library = StaticFindObject("/Script/AdvancedSessions.Default__AdvancedSessionsLibrary")
    if not valid(library) then return end
    local result = {}
    library:GetCurrentSessionID_AsString(menu, result)
    local id = result.SessionID
    if id and type(id) ~= "string" then id = id:ToString() end
    if id and id:match("^[1-9]%d*$") then return math.tointeger(id) end
end

local function lobbyRoster(api, id, own, team)
    local players = { api.lobby(id) }
    local owner = players[1]
    if not owner then return end
    if #players ~= team.count + 1 then return nil, "Waiting for the party" end
    local members = {}
    for i = 2, #players do
        if members[players[i]] then return nil, "Waiting for Steam IDs" end
        members[players[i]] = true
    end
    if not members[own] or not members[owner] then return nil, "Checking lobby members" end
    if team.owner and team.owner ~= owner then return nil, "Host changed", true end
    team.owner = owner
    return members
end

local function showParty(party, hud, members, own, values, readings, status)
    local rows = {}
    for id, player in pairs(members) do
        local row = id == own and values or readings[id] or {}
        row.name = player:GetPlayerName():ToString():gsub("[%c]", " ")
        rows[id] = row
    end
    party.update(hud, rows, status)
end

function sync.start(api, party, lobby)
    local team, session, lastController, lastHud, run
    local status, lastError
    local failedPolls = 0

    local function closeSession()
        local old = session
        session = nil
        if old then old.stop() end
    end

    local function stop(reason)
        team, lastController, lastHud, run = nil, nil, nil, nil
        status = reason
        stats.trackDamage(nil)
        closeSession()
        party.hide()
    end

    local function tick()
        local menu = lobby.findMenu()
        local controller, pawn, room
        if team then controller, pawn = gameplay(lastController) end
        -- The previous menu can still be in the viewport when a run begins.
        if pawn then menu = nil end
        local count = menu and menu.NumPlayers
        local coOp = count == 2 or count == 3
        if lobby.update(coOp and menu or nil, team ~= nil, status) then
            if team then stop(); return end
            if not api then status = "Steam bridge missing"; return end
            if not coOp then return end
            team = { count = count }
            status = "Finding teammates"
        end
        if not team then return end
        local own, now = api.context()
        if not own then stop("Requires UE4SS v4.0.0"); return end
        if own ~= 0 and team.own and team.own ~= own then stop("Steam account changed"); return end

        if menu then
            run, lastController, lastHud = nil, nil, nil
            stats.trackDamage(nil)
            party.hide()
            -- A three-player group can arrive in the menu one player at a
            -- time. Pause until the original roster is back or the party settles.
            if count ~= team.count then
                team.changedAt = team.changedAt or now
                status = "Waiting for the party"
                if (count and count > team.count) or now - team.changedAt >= 5000 then stop("Party changed") end
                return
            end
            team.changedAt = nil
            controller = menu:GetOwningPlayer()
            local ok, id = pcall(lobbyId, menu)
            if ok and id then
                if team.lobby and team.lobby ~= id then stop("Lobby changed"); return end
                team.lobby, room = id, id
            end
        end
        if not valid(controller) then
            party.hide()
            team.missingAt = team.missingAt or now
            if now - team.missingAt > 120000 then stop() end
            return
        end
        team.missingAt = nil
        local inRun = not menu
        if inRun then
            team.changedAt = nil
            lastController = controller:GetAddress()
            run = run or {}
            stats.trackDamage(run)
        end

        -- Keep tracking local damage even while Steam is offline. Never send
        -- while the roster is incomplete or before rechecking all identities.
        local online = own ~= 0
        if not online then
            status, own = "Waiting for Steam", team.own
            if not own then return end
        end
        local members, waiting, changed
        if room and online then
            members, waiting, changed = lobbyRoster(api, room, own, team)
        end
        if not members and not waiting then
            members, waiting, changed = roster(api, controller, own, team.count)
        end
        if changed then stop(waiting); return end
        if not members then
            status = waiting
            party.hide()
            return
        end
        if not team.members then
            team.members, team.own, team.host = {}, own, controller:HasAuthority()
            for id in pairs(members) do team.members[id] = true end
        elseif team.host ~= controller:HasAuthority() then
            stop("Host changed")
            return
        else
            for id in pairs(members) do
                if not team.members[id] then stop("Party changed"); return end
            end
        end

        local hud, values
        if inRun then
            hud = findHud(pawn, lastHud)
            if hud then lastHud = address(hud) end
            values = pawn and stats.sample(pawn, hud) or { totalDamage = stats.runDamage() }
        end
        local readings, connected, ready = {}
        if online then
            -- Rotate tokens on every phase transition without tearing down
            -- a healthy Steam channel when the map changes.
            if not session or session.run ~= run then
                session = steam.connect(api, own, members, inRun)
                if not session then stop("Steam unavailable"); return end
                session.run = run
            end
            readings, connected, ready = session.poll(now, values)
            failedPolls = 0
            status = connected == team.count and not ready and "Connecting party" or
                string.format("%d/%d connected", connected, team.count)
        end
        if inRun then
            local message
            if not ready then message = status end
            showParty(party, hud, members, own, values, readings, message)
        end
    end

    LoopInGameThreadWithDelay(250, function()
        local ok, message = pcall(tick)
        if ok then failedPolls = 0; return end
        -- Objects can disappear between callbacks during travel. Retry after
        -- rechecking consent and the full roster on the next game-thread tick.
        status = "Reconnecting"
        failedPolls = failedPolls + 1
        if failedPolls >= 12 and session then
            -- A sustained failure releases only this mod's channels. The
            -- next valid update starts a fresh handshake for the same run.
            pcall(closeSession)
        end
        pcall(party.hide)
        if lastError ~= message then
            print("[LimakuuDpsMeter] Retrying after a game or Steam update failed\n")
            lastError = message
        end
    end)
end

return sync
