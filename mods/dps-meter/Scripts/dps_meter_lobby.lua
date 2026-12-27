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
    connected = "Sharing with the paired team.",
    cancelled = "Pairing ended.",
    disconnected = "Teammate disconnected.",
    timeout = "Pairing timed out. Try a new code.",
    failed = "Pairing failed. Check the code and try again.",
    clipboard = "The clipboard has no valid pairing code.",
}

local function isOffering(status)
    return status == "offer" or status == "copied" or status == "copyfailed"
end

local function isPairing(status)
    return isOffering(status) or status == "creating" or status == "joining" or status == "pending" or status == "connected"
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

local function readState(path)
    local file = io.open(path, "r")
    if not file then return end
    local line = file:read(224)
    file:close()
    local token, expiry, revision, status, code =
        (line or ""):match("^([a-f0-9]+) (%d+) (%d+) ([a-z]+) ([a-z0-9.-]+)\n$")
    if token and #token == 32 and tonumber(expiry) >= os.time() and messages[status] then
        return token, revision, status, code == "-" and "" or code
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
    if not menu:IsVisible() or not menu.CanvasPanel_Main:IsVisible() then return false end
    local active = menu.CurrentActiveSlot
    if not valid(active) or not active:IsVisible() then return true end
    local name = active:GetFName():ToString()
    return name == "Play_Menu" or name == "CanvasPanel_Play" or name == "CanvasPanel_Main"
end

local function startCompanion(scripts)
    local path = scripts .. "../Companion/start-companion.vbs"
    if path:find('[%%!"\r\n]') then return end
    local launcher = io.open(path, "r")
    if not launcher then return end
    launcher:close()
    path = path:gsub("/", "\\")
    ExecuteAsync(function()
        os.execute('start "" /b "%SystemRoot%\\System32\\wscript.exe" //B //Nologo "' .. path .. '"')
    end)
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
    local view, owner, enrollment, played, lastError
    local sequence = os.time() * 1000
    local nextLaunch = 0
    local demo = { revision = 0, status = "idle", code = "" }
    local demoCode = "2.38472.123-demo-dps-meter-preview.00000000000000000000000000000000"

    local function revoke()
        enrollment, played = nil, nil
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
            demo.status, demo.code = states[action], demoCode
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

    local function update(token, revision, status, secret, role)
        if token == view.token and revision == view.revision and role == view.role and
            view.enrollment == enrollment then return end
        view.token, view.revision, view.role, view.enrollment = token, revision, role, enrollment
        if enrollment and (revision == enrollment.startRevision or pairingEnded(status)) then
            status, secret = "idle", ""
        end
        local offering = isOffering(status)
        local busy = isPairing(status)
        local idle = enrollment and not busy
        local message = token and "Select to share co-op stats." or waiting
        if enrollment then
            message = messages[status] or waiting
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
            view.code:SetText(FText(secret))
        elseif view.showedCode or not enrollment or busy then
            view.code:SetText(FText(""))
        end
        view.showedCode = enrollment and offering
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

    local function tick()
        local menu = findMenu()
        local token, revision, status, secret = readState(statePath)
        local now = os.time()
        if preview then
            token, revision, status, secret = "preview", demo.revision, demo.status, demo.code
        elseif not token and now >= nextLaunch then
            nextLaunch = now + 15
            startCompanion(scripts)
        end
        if enrollment then
            if enrollment.token ~= token or (enrollment.pairing and pairingEnded(status)) then
                revoke()
            elseif revision ~= enrollment.startRevision and isPairing(status) then
                enrollment.pairing = true
            end
        end
        local address = menu and menu:GetAddress()
        if address ~= owner or (view and not valid(view.panel)) then
            if view and valid(view.panel) then view.panel:RemoveFromParent() end
            view, owner = nil, nil
        end
        if not menu then beat(); return end

        local count = preview and 2 or menu.NumPlayers
        local controller = not preview and menu:GetOwningPlayer()
        local role = preview and "host" or (valid(controller) and (controller:HasAuthority() and "host" or "guest"))
        if enrollment and (count ~= enrollment.count or role ~= enrollment.role) then revoke() end
        if (count ~= 2 and count ~= 3) or not role or not isLobbyScreen(menu) then
            if view and view.visible then
                view.panel:SetVisibility(1) -- Collapsed
                view.visible = false
            end
            beat()
            return
        end
        if played then revoke() end
        if not view then
            view, owner = makePanel(menu, preview), address
            view.consent:SetIsChecked(enrollment ~= nil)
        elseif not view.visible then
            for _, button in pairs(view.buttons) do button:SetIsChecked(false) end
            view.panel:SetVisibility(0)
            view.visible = true
        end

        local enabled = token and view.consent:IsChecked()
        if enabled and not enrollment then
            -- Ignore the last published state until this opt-in receives a fresh update.
            enrollment = { token = token, count = count, role = role, startRevision = revision }
            beat()
            if role == "host" and not preview then send("create", token, count) end
        elseif not enabled and enrollment then
            send("cancel", enrollment.token, enrollment.count)
            revoke()
        end
        beat()
        update(token, revision, status, secret, role)
        refreshButton("consent", view.consent, view.consentVisual, enrollment ~= nil)
        for _, item in ipairs(actions) do
            local button = view.buttons[item[1]]
            refreshButton(item[1], button, view.visuals[item[1]], false)
            if button:IsChecked() then
                button:SetIsChecked(false)
                if enrollment and button:GetIsEnabled() then
                    send(item[1], token, count)
                    if item[1] == "cancel" and not preview then revoke() end
                    break
                end
            end
        end
    end

    LoopInGameThreadWithDelay(200, function()
        local ok, message = pcall(tick)
        if not ok then
            revoke()
            if message ~= lastError then
                print("[LimakuuDpsMeter] Could not update lobby controls: " .. tostring(message) .. "\n")
                lastError = message
            end
        end
    end)
    return function(count, hosting)
        if not enrollment then return false end
        if count then
            local role = hosting and "host" or "guest"
            if count ~= enrollment.count or role ~= enrollment.role then revoke(); return false end
            played = true
        end
        return true
    end
end

return lobby
