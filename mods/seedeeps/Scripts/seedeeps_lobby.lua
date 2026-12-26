local lobby = {}
local waiting = "Waiting for the seedeeps pairing companion."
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

local function valid(object)
    return object and object:IsValid()
end

local function widget(class, tree)
    local object = StaticConstructObject(StaticFindObject("/Script/UMG." .. class), tree)
    assert(valid(object), "Could not create " .. class)
    return object
end

local function slateColor(red, green, blue)
    return { SpecifiedColor = { R = red, G = green, B = blue, A = 1 }, ColorUseRule = 0 }
end

local function outlinedFont(text, size, nativeFont)
    local font = text.Font
    if nativeFont then
        font.FontObject = nativeFont.FontObject
        font.TypefaceFontName = nativeFont.TypefaceFontName
    end
    font.Size = size
    font.OutlineSettings = { OutlineSize = 2, OutlineColor = { R = 0, G = 0, B = 0, A = 1 } }
    text:SetFont(font)
end

local function buttonBrush(red, green, blue)
    return {
        DrawAs = 4, -- RoundedBox
        TintColor = slateColor(red, green, blue),
        OutlineSettings = { RoundingType = 1 }, -- HalfHeightRadius
    }
end

local function actionButton(tree, label, nativeFont)
    local button = widget("CheckBox", tree)
    local style = button.WidgetStyle
    local normal = buttonBrush(0.16, 0.34, 0.64)
    local hover = buttonBrush(0.23, 0.44, 0.76)
    local pressed = buttonBrush(0.10, 0.24, 0.49)
    style.CheckBoxType = 1 -- ToggleButton records an activation until the Lua timer consumes it.
    style.UncheckedImage, style.CheckedImage = normal, normal
    style.UncheckedHoveredImage, style.CheckedHoveredImage = hover, hover
    style.UncheckedPressedImage, style.CheckedPressedImage = pressed, pressed
    style.Padding = { Left = 12, Top = 7, Right = 12, Bottom = 7 }
    button.WidgetStyle = style

    local text = widget("TextBlock", tree)
    outlinedFont(text, 16, nativeFont)
    text:SetColorAndOpacity(slateColor(1, 1, 1))
    text:SetText(FText(label))
    button:SetContent(text)
    return button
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
    return not valid(active) or not active:IsVisible() or
        active == menu.Play_Menu or active == menu.CanvasPanel_Play or active == menu.CanvasPanel_Main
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
    local playLabel = valid(playButton) and playButton.WBP_Text
    local nativeFont = valid(playLabel) and playLabel.Font

    local function add(child)
        local slot = column:AddChildToVerticalBox(child)
        slot:SetPadding({ Left = 0, Top = 0, Right = 0, Bottom = 6 })
    end

    local function text(label, size)
        local block = widget("TextBlock", tree)
        outlinedFont(block, size)
        block:SetText(FText(label))
        add(block)
        return block
    end

    text(preview and "seedeeps solo preview" or "seedeeps pairing", 20)
    local consent = widget("CheckBox", tree)
    local label = widget("TextBlock", tree)
    outlinedFont(label, 16, nativeFont)
    label:SetText(FText("Share co-op stats"))
    consent:SetContent(label)
    consent:SetIsChecked(false)
    add(consent)
    local status = text(waiting, 15)
    local code = widget("EditableTextBox", tree)
    code:SetHintText(FText("Paste your teammate's code"))
    code:SetForegroundColor({ R = 0.012, G = 0.028, B = 0.05, A = 1 })
    add(code)
    local grid = widget("GridPanel", tree)
    add(grid)

    local buttons = {}
    for index, item in ipairs(actions) do
        local button = actionButton(tree, item[2], nativeFont)
        local cell = grid:AddChildToGrid(button, (index - 1) // 2, (index - 1) % 2)
        cell:SetPadding({ Left = 0, Top = 4, Right = 8, Bottom = 0 })
        if item[1] == "cancel" then cell:SetColumnSpan(2) end
        buttons[item[1]] = button
    end

    local slot = menu.CanvasPanel_Main:AddChildToCanvas(column)
    slot:SetAnchors({ Minimum = { X = 1, Y = 0 }, Maximum = { X = 1, Y = 0 } })
    slot:SetAlignment({ X = 1, Y = 0 })
    slot:SetPosition({ X = -30, Y = 128 })
    slot:SetAutoSize(true)
    slot:SetZOrder(10)
    return { panel = column, status = status, code = code, buttons = buttons, consent = consent, visible = true }
end

function lobby.start(scripts, bridge, preview)
    local statePath = bridge .. "pair-state.txt"
    local actionPath = bridge .. "pair-action.txt"
    local consentPath = bridge .. "pair-consent.txt"
    local actionDraft = actionPath .. ".next"
    local view, owner, enrollment, played, lastError, previousStatus
    local sequence = os.time() * 1000
    local nextLaunch = 0
    local demo = { revision = 0, status = "idle", code = "" }
    local demoCode = "2.38472.123-demo-seedeeps-preview.00000000000000000000000000000000"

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
        local offering = status == "offer" or status == "copied" or status == "copyfailed"
        local busy = offering or status == "creating" or status == "joining" or status == "pending" or status == "connected"
        local idle = enrollment and not busy
        local message = token and "Sharing is off. Check the box to opt in." or waiting
        if enrollment then
            message = messages[status] or waiting
            if status == "idle" and role == "guest" then message = "Enter the code sent by your host." end
        end
        view.status:SetText(FText(message))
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
        if enrollment and (enrollment.token ~= token or
            (status ~= previousStatus and (status == "cancelled" or status == "disconnected"))) then revoke() end
        previousStatus = status
        if menu ~= owner or (view and not valid(view.panel)) then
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
            view, owner = makePanel(menu, preview), menu
            view.consent:SetIsChecked(enrollment ~= nil)
        elseif not view.visible then
            for _, button in pairs(view.buttons) do button:SetIsChecked(false) end
            view.panel:SetVisibility(0)
            view.visible = true
        end

        local enabled = token and view.consent:IsChecked()
        if enabled and not enrollment then
            enrollment = { token = token, count = count, role = role }
            beat()
            if role == "host" and not preview then send("create", token, count) end
        elseif not enabled and enrollment then
            send("cancel", enrollment.token, enrollment.count)
            revoke()
        end
        beat()
        update(token, revision, status, secret, role)
        for _, item in ipairs(actions) do
            local button = view.buttons[item[1]]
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
                print("[LimakuuSeedeeps] Could not update lobby controls: " .. tostring(message) .. "\n")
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
