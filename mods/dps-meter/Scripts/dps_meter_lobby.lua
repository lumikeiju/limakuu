local lobby = {}
local waiting = "Waiting for the DPS Meter pairing companion."
local actions = {
    { "create", "Create code" }, { "copy", "Copy code" },
    { "paste", "Paste code" }, { "join", "Join" }, { "cancel", "Cancel / disconnect" },
}
local messages = {
    idle = "Share one private code per teammate.",
    creating = "Creating a pairing code...",
    offer = "Share this code privately with your teammate.",
    copied = "Code copied. Send it privately to your teammate.",
    copyfailed = "Clipboard unavailable. Select and copy the code.",
    pasted = "Code pasted. Choose Join.",
    joining = "Connecting to your teammate...",
    pending = "Paired. Stats wait for everyone to opt in and start the run.",
    sampled = "Local stats ready. Waiting for teammates' game updates.",
    paused = "Paired. Waiting for game updates to resume.",
    connected = "Sharing with the paired team.",
    cancelled = "Pairing ended.",
    disconnected = "Teammate disconnected.",
    timeout = "Pairing timed out. Try a new code.",
    failed = "Pairing failed. Check the code and try again.",
    clipboard = "The clipboard has no valid pairing code.",
}
local failureMessages = {
    ["roster-mismatch"] = "Players see different co-op rosters. Rejoin the lobby and pair again.",
    ["roster-changed"] = "The co-op roster changed. Pair again.",
    ["local-sample-timeout"] = "This game stopped providing stats. Pair again.",
    ["peer-sample-timeout"] = "A teammate stopped providing stats. Pair again.",
    ["peer-start-timeout"] = "A paired teammate did not start sending stats. Pair again.",
    ["link-disconnected"] = "The pairing connection closed. Pair again.",
}

local function isOffering(status)
    return status == "offer" or status == "copied" or status == "copyfailed"
end

local function isPairing(status)
    return isOffering(status) or status == "creating" or status == "joining" or
        status == "pending" or status == "sampled" or status == "paused" or status == "connected"
end

local function pairingEnded(status)
    return status == "cancelled" or status == "disconnected"
end

local function valid(object)
    return object and object:IsValid()
end

local function widget(class, tree)
    local object = StaticConstructObject(StaticFindObject("/Script/UMG." .. class), tree)
    assert(valid(object), "Could not create " .. class)
    return object
end

local function wrapStatus(message)
    local lines, line = {}, ""
    for word in message:gmatch("%S+") do
        if #line > 0 and #line + #word + 1 > 32 then
            lines[#lines + 1], line = line, word
        else
            line = line == "" and word or line .. " " .. word
        end
    end
    lines[#lines + 1] = line
    return table.concat(lines, "\n")
end

local function nativeWidget(factory, menu, template)
    local object = factory:Create(menu, template:GetClass(), menu:GetOwningPlayer())
    assert(valid(object), "Could not create native lobby widget")
    return object
end

local function actionButton(factory, menu, tree, template, label, width, color)
    local visual = nativeWidget(factory, menu, template)
    visual:SetText(FText(label))
    visual.WBP_Text:SetFontSize(16)
    visual.WBP_ButtonBackground:SetButtonSize({ X = width, Y = 40 })
    visual.WBP_ButtonBackground:SetButtonColor(color)
    visual:SetVisibility(3)

    local button = widget("CheckBox", tree)
    local style = button.WidgetStyle
    local transparent = { DrawAs = 0 }
    style.CheckBoxType = 1 -- ToggleButton records an activation until the Lua timer consumes it.
    style.UncheckedImage, style.CheckedImage = transparent, transparent
    style.UncheckedHoveredImage, style.CheckedHoveredImage = transparent, transparent
    style.UncheckedPressedImage, style.CheckedPressedImage = transparent, transparent
    style.Padding = { Left = 0, Top = 0, Right = 0, Bottom = 0 }
    button.WidgetStyle = style

    local overlay = widget("Overlay", tree)
    overlay:AddChildToOverlay(visual)
    local input = overlay:AddChildToOverlay(button)
    input:SetHorizontalAlignment(0)
    input:SetVerticalAlignment(0)
    return overlay, button, visual
end

local function readState(path, now)
    local file = io.open(path, "r")
    if not file then return end
    local line = file:read(224)
    file:close()
    local token, expiry, revision, status, code =
        (line or ""):match("^([a-f0-9]+) (%d+) (%d+) ([a-z]+) ([a-z0-9.-]+)\n$")
    if token and #token == 32 and tonumber(expiry) >= now and messages[status] then
        return { token = token, revision = revision, status = status, detail = code == "-" and "" or code }
    end
end

local function findMenu()
    for _, menu in ipairs(FindAllOf("WBP_MainMenu_C") or {}) do
        if valid(menu) and menu:IsInViewport() and valid(menu.CanvasPanel_Main) then
            return menu
        end
    end
end

local function isLobbyScreen(menu)
    local active = menu.CurrentActiveSlot
    if not valid(active) or not active:IsVisible() then return true end
    local name = active:GetFName():ToString()
    return name == "Play_Menu" or name == "CanvasPanel_Play" or name == "CanvasPanel_Main"
end

local function startCompanion(scripts)
    local launch = package.loadlib(scripts .. "../Companion/dps-meter-launcher.dll", "launch_companion")
    if launch then ExecuteAsync(function() launch() end) end
end

local function makePanel(menu, preview)
    local tree = menu.WidgetTree
    assert(valid(tree), "Lobby widget tree unavailable")

    local column = widget("VerticalBox", tree)
    local playButton = menu.WBP_Button_Play
    local buttonTemplate = menu.WBP_Goobie_Button
    local textTemplate = valid(playButton) and playButton.WBP_Text
    local factory = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
    assert(valid(factory) and valid(buttonTemplate) and valid(textTemplate) and
        valid(playButton.Background_Button), "Native lobby styles unavailable")
    local offColor, onColor = buttonTemplate.ButtonColor, playButton.ButtonColor

    local function add(child)
        local slot = column:AddChildToVerticalBox(child)
        slot:SetPadding({ Left = 0, Top = 0, Right = 0, Bottom = 6 })
    end

    local function text(label, size)
        local block = nativeWidget(factory, menu, textTemplate)
        block:SetText(FText(label))
        block:SetFontSize(size)
        add(block)
        return block
    end

    text(preview and "DPS Meter solo preview" or "DPS Meter pairing", 20)
    local consentOverlay, consent, consentVisual =
        actionButton(factory, menu, tree, buttonTemplate, "Share co-op stats: OFF", 320, offColor)
    consent:SetIsChecked(false)
    add(consentOverlay)
    local status = text(waiting, 15)
    local code = widget("EditableTextBox", tree)
    code:SetHintText(FText("Enter invite code"))
    code:SetForegroundColor({ R = 0.012, G = 0.028, B = 0.05, A = 1 })
    local editStyle = code.WidgetStyle
    local editTextStyle = editStyle.TextStyle
    local editFont = editTextStyle.Font
    editFont.FontObject = textTemplate.Font.FontObject
    editFont.TypefaceFontName = textTemplate.Font.TypefaceFontName
    editFont.Size = 16
    editTextStyle.Font = editFont
    editStyle.TextStyle = editTextStyle
    code.WidgetStyle = editStyle
    local codeBox = widget("SizeBox", tree)
    codeBox:SetWidthOverride(330)
    codeBox:SetContent(code)
    add(codeBox)
    local grid = widget("GridPanel", tree)
    add(grid)

    local buttons, visuals = {}, {}
    for index, item in ipairs(actions) do
        local width = item[1] == "cancel" and 320 or 155
        local overlay, button, visual = actionButton(factory, menu, tree, buttonTemplate, item[2], width, offColor)
        local cell = grid:AddChildToGrid(overlay, (index - 1) // 2, (index - 1) % 2)
        cell:SetPadding({ Left = 0, Top = 4, Right = 8, Bottom = 0 })
        if item[1] == "cancel" then cell:SetColumnSpan(2) end
        buttons[item[1]] = button
        visuals[item[1]] = visual
    end

    local slot = menu.CanvasPanel_Main:AddChildToCanvas(column)
    slot:SetAnchors({ Minimum = { X = 1, Y = 0 }, Maximum = { X = 1, Y = 0 } })
    slot:SetAlignment({ X = 1, Y = 0 })
    slot:SetPosition({ X = -30, Y = 128 })
    slot:SetAutoSize(true)
    slot:SetZOrder(10)
    return { panel = column, status = status, code = code, buttons = buttons, visuals = visuals,
        consent = consent, consentVisual = consentVisual, offColor = offColor, onColor = onColor,
        appearance = {}, visible = true }
end

function lobby.start(scripts, bridge, preview)
    local statePath = bridge .. "pair-state.txt"
    local actionPath = bridge .. "pair-action.txt"
    local consentPath = bridge .. "pair-consent.txt"
    local actionDraft = actionPath .. ".next"
    local view, owner, enrollment, lastGameplayUpdate, lastError, loggedRevision, loggedToken
    local missingStateSince
    local sequence = os.time() * 1000
    local nextLaunch = 0
    local demo = { token = "preview", revision = 0, status = "idle", detail = "" }
    local demoCode = "2.38472.123-demo-dps-meter-preview.00000000000000000000000000000000"

    local function revoke(reason)
        if enrollment and not preview then
            print("[LimakuuDpsMeter] Sharing stopped: " .. reason .. "\n")
        end
        enrollment, lastGameplayUpdate, missingStateSince = nil, nil, nil
        if view and valid(view.consent) then view.consent:SetIsChecked(false) end
        if not preview then os.remove(consentPath) end
    end
    if not preview then os.remove(consentPath) end

    local function send(action, token, count)
        local argument = action == "create" and tostring(count) or "-"
        if action == "join" then
            argument = view.code:GetText():ToString():lower():match("^%s*(.-)%s*$")
            if #argument > 140 or not argument:match("^" .. count .. "%.%d+%.[a-z0-9-]+%.[a-f0-9]+$") then
                view.status:SetText(FText("Enter a code for this party size."))
                return
            end
        end
        if preview then
            local states = { create = "offer", copy = "copied", paste = "pasted", join = "connected", cancel = "cancelled" }
            demo.status, demo.detail = states[action], demoCode
            demo.revision = demo.revision + 1
            return
        end
        local output = io.open(actionDraft, "w")
        if not output then return end
        sequence = sequence + 1
        local written = output:write(token, " ", tostring(sequence), " ", action, " ", argument, "\n")
        local closed = output:close()
        if not written or not closed or not os.rename(actionDraft, actionPath) then
            os.remove(actionDraft)
            view.status:SetText(FText("Could not send the request. Try again."))
            return
        end
        if action == "join" then view.code:SetText(FText("")) end
    end

    local function updateControls(state, role)
        local token = state and state.token
        local revision = state and state.revision
        if token == view.token and revision == view.revision and role == view.role and
            view.enrollment == enrollment then return end
        view.token, view.revision, view.role, view.enrollment = token, revision, role, enrollment
        local status = state and state.status
        local detail = state and state.detail
        if enrollment and (revision == enrollment.startRevision or pairingEnded(status)) then
            status, detail = "idle", ""
        end
        local offering = isOffering(status)
        local busy = isPairing(status)
        local idle = enrollment and not busy
        local message = token and "Select to share co-op stats." or waiting
        if enrollment then
            message = messages[status] or waiting
            if status == "failed" then message = failureMessages[detail] or message end
            if status == "idle" and role == "guest" then message = "Enter the code sent by your host." end
        end
        view.status:SetText(FText(wrapStatus(message)))
        view.consentVisual:SetText(FText(enrollment and "Share co-op stats: ON" or "Share co-op stats: OFF"))
        view.consent:SetIsEnabled(token ~= nil)
        view.buttons.create:SetIsEnabled(not not (idle and role == "host"))
        view.buttons.paste:SetIsEnabled(not not (idle and (role == "guest" or preview)))
        view.buttons.join:SetIsEnabled(not not (idle and (role == "guest" or preview)))
        view.buttons.copy:SetIsEnabled(not not (enrollment and offering))
        view.buttons.cancel:SetIsEnabled(not not (enrollment and busy))
        view.code:SetIsReadOnly(not idle or (role == "host" and not preview))
        if enrollment and (offering or status == "pasted") then
            view.code:SetText(FText(detail))
        elseif view.showingOffer or not enrollment or busy then
            view.code:SetText(FText(""))
        end
        view.showingOffer = enrollment and offering
    end

    local function beat()
        if not enrollment or preview then return end
        local output = io.open(consentPath, "w")
        if not output then return end
        output:write(enrollment.token, " ", tostring(enrollment.count), " ", enrollment.role, "\n")
        output:close()
    end

    local function refreshButton(key, button, visual, selected)
        local enabled = button:GetIsEnabled()
        local focused = enabled and (button:IsHovered() or button:HasAnyUserFocus())
        local appearance = (selected and "on" or "off") .. (focused and "-focus" or "") ..
            (enabled and "-enabled" or "-disabled")
        if view.appearance[key] == appearance then return end
        view.appearance[key] = appearance
        visual:SetIsEnabled(enabled)
        local background = visual.WBP_ButtonBackground
        background:SetButtonColor(selected and view.onColor or view.offColor)
        background.WBP_Outline_Border:SetVisibility(focused and 0 or 1)
        background.WBP_Outline_Border:SetRenderOpacity(1)
    end

    local function logCompanionState(state)
        if not state or (state.token == loggedToken and state.revision == loggedRevision) then return end
        loggedToken, loggedRevision = state.token, state.revision
        if state.status == "sampled" then
            print("[LimakuuDpsMeter] Companion accepted the local sample, waiting for teammates\n")
        elseif state.status == "failed" then
            local detail = state.detail
            local reason = failureMessages[detail] or detail:match("^room%-%d+$") or
                detail:match("^pairing%-%d+$") or "unknown"
            print("[LimakuuDpsMeter] Sharing failed: " .. reason .. "\n")
        end
    end

    local function updateEnrollment(state, now)
        if not enrollment then return true end
        if not state then
            if view and view.visible and valid(view.consent) and not view.consent:IsChecked() then
                revoke("sharing was turned off")
                return true
            end
            -- Allow a missed companion update without treating it as an opt-out.
            missingStateSince = missingStateSince or now
            if now - missingStateSince < 2 then return false end
            revoke("companion state expired")
        elseif enrollment.token ~= state.token then
            revoke("companion state expired or changed")
        elseif enrollment.pairing and pairingEnded(state.status) then
            revoke(state.detail == "consent-ended" and "companion lost the consent heartbeat" or "companion ended pairing")
        elseif state.revision ~= enrollment.startRevision and isPairing(state.status) then
            enrollment.pairing = true
        end
        missingStateSince = nil
        return true
    end

    local function tick()
        local now = os.time()
        local state = preview and demo or readState(statePath, now)
        if not state and now >= nextLaunch then
            nextLaunch = now + 15
            startCompanion(scripts)
        end
        logCompanionState(state)
        if not updateEnrollment(state, now) then return end

        if lastGameplayUpdate and now - lastGameplayUpdate < 2 then
            -- A lobby widget can still be visible while the gameplay pawn is active.
            if view and view.visible and valid(view.panel) then
                view.panel:SetVisibility(2)
                view.visible = false
            end
            beat()
            return
        end
        local menu = findMenu()
        local address = menu and menu:GetAddress()
        if address ~= owner or (view and not valid(view.panel)) then
            if view and valid(view.panel) then view.panel:RemoveFromParent() end
            view, owner = nil, nil
        end
        if not menu or not menu:IsVisible() or not menu.CanvasPanel_Main:IsVisible() then
            beat()
            return
        end

        local count = preview and 2 or menu.NumPlayers
        local controller = not preview and menu:GetOwningPlayer()
        local role = preview and "host" or (valid(controller) and (controller:HasAuthority() and "host" or "guest"))
        if enrollment and role and (count ~= enrollment.count or role ~= enrollment.role) then
            revoke("lobby party size or role changed")
        end
        if (count ~= 2 and count ~= 3) or not role or not isLobbyScreen(menu) then
            if view and view.visible then
                view.panel:SetVisibility(1) -- Collapsed
                view.visible = false
            end
            beat()
            return
        end
        if lastGameplayUpdate then revoke("returned to the lobby") end
        if not view then
            view, owner = makePanel(menu, preview), address
            view.consent:SetIsChecked(enrollment ~= nil)
        elseif not view.visible then
            for _, button in pairs(view.buttons) do button:SetIsChecked(false) end
            view.panel:SetVisibility(0)
            view.visible = true
        end

        local enabled = state and view.consent:IsChecked()
        if enabled and not enrollment then
            -- Ignore the last published state until this opt-in receives a fresh update.
            enrollment = { token = state.token, count = count, role = role, startRevision = state.revision }
            beat()
            if role == "host" and not preview then send("create", state.token, count) end
        elseif not enabled and enrollment then
            send("cancel", enrollment.token, enrollment.count)
            revoke("sharing was turned off")
        end
        beat()
        updateControls(state, role)
        refreshButton("consent", view.consent, view.consentVisual, enrollment ~= nil)
        for _, item in ipairs(actions) do
            local button = view.buttons[item[1]]
            refreshButton(item[1], button, view.visuals[item[1]], false)
            if button:IsChecked() then
                button:SetIsChecked(false)
                if enrollment and button:GetIsEnabled() then
                    send(item[1], enrollment.token, count)
                    if item[1] == "cancel" and not preview then revoke("pairing was cancelled") end
                    break
                end
            end
        end
    end

    LoopInGameThreadWithDelay(200, function()
        local ok, message = pcall(tick)
        if not ok then
            revoke("lobby update failed")
            if message ~= lastError then
                print("[LimakuuDpsMeter] Could not update lobby controls: " .. tostring(message) .. "\n")
                lastError = message
            end
        end
    end)
    return function(count, hosting, hasGameplayPawn)
        if not enrollment or missingStateSince then return false end
        if count then
            local role = hosting and "host" or "guest"
            if count ~= enrollment.count or role ~= enrollment.role then
                revoke("gameplay party size or role changed")
                return false
            end
            if hasGameplayPawn then lastGameplayUpdate = os.time() end
        end
        return true, enrollment.role == "host"
    end
end

return lobby
