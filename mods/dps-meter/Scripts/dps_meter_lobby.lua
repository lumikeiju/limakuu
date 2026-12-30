local lobby = {}
local view
local label = "Share co-op stats"

local function valid(object)
    return object and object:IsValid()
end

local function widget(class, tree)
    local object = StaticConstructObject(StaticFindObject("/Script/UMG." .. class), tree)
    assert(valid(object), "Could not create " .. class)
    return object
end

function lobby.findMenu()
    for _, menu in ipairs(FindAllOf("WBP_MainMenu_C") or {}) do
        if valid(menu) and menu:IsInViewport() and menu:IsVisible() then return menu end
    end
end

local function isLobbyScreen(menu)
    if not valid(menu) or not menu:IsInViewport() or not menu:IsVisible() then return false end
    local canvas = menu.CanvasPanel_Main
    if not valid(canvas) or not canvas:IsVisible() then return false end
    local active = menu.CurrentActiveSlot
    if not valid(active) or not active:IsVisible() then return true end
    local name = active:GetFName():ToString()
    return name == "Play_Menu" or name == "CanvasPanel_Play" or name == "CanvasPanel_Main"
end

-- WBP_CheckBox forwards focus into its button. Give that actual focus target
-- a label and state even though the visible text sits beside the checkbox.
local function labelButton(checkbox, enabled, message)
    local background = checkbox.WBP_ButtonBackground
    local button = valid(background) and background.Button
    if not valid(button) then return end
    local data = button.AccessibleWidgetData
    if not valid(data) then
        data = widget("SlateAccessibleWidgetData", button)
        button.AccessibleWidgetData = data
    end
    data.AccessibleBehavior = 3 -- Custom
    local state = enabled and "On" or "Off"
    local text = label .. ", " .. state
    if message and message ~= "" and message ~= state then text = text .. ", " .. message end
    data.AccessibleText = FText(text)
end

local function makePanel(menu, enabled, message)
    local tree = menu.WidgetTree
    local factory = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
    local settings = menu.WBP_Settings
    local checkboxRow = valid(settings) and settings.BossCutscene_Check
    local checkboxTemplate = valid(checkboxRow) and checkboxRow.WBP_CheckBox
    local checkboxClass = valid(checkboxTemplate) and checkboxTemplate:GetClass() or
        StaticFindObject("/Game/UI/Defaults/WBP_CheckBox.WBP_CheckBox_C")
    local stats = menu.WBP_AllStats
    local backgroundTemplate = valid(stats) and stats.WBP_BackgroundBorder
    local backgroundClass = valid(backgroundTemplate) and backgroundTemplate:GetClass() or
        StaticFindObject("/Game/UI/Defaults/WBP_BackgroundBorder.WBP_BackgroundBorder_C")
    local playButton = menu.WBP_Button_Play
    local textTemplate = valid(playButton) and playButton.WBP_Text
    if not valid(tree) or not valid(factory) or not valid(checkboxClass) or not valid(backgroundClass) or
        not valid(textTemplate) then return end
    local controller = menu:GetOwningPlayer()
    local function native(class)
        local object = factory:Create(menu, class, controller)
        assert(valid(object), "Could not create native lobby widget")
        return object
    end

    local panel = widget("Overlay", tree)
    panel:SetVisibility(4) -- SelfHitTestInvisible; only the checkbox accepts input.
    local background = native(backgroundClass)
    background:SetVisibility(3) -- HitTestInvisible, including descendants.
    local backdrop = panel:AddChildToOverlay(background)
    backdrop:SetHorizontalAlignment(0)
    backdrop:SetVerticalAlignment(0)

    local row = widget("HorizontalBox", tree)
    local inset = panel:AddChildToOverlay(row)
    inset:SetPadding({ Left = 8, Top = 6, Right = 10, Bottom = 6 })
    local checkbox = native(checkboxClass)
    -- Slate reads accessibility data when a widget joins the live tree.
    pcall(labelButton, checkbox, enabled, message)
    local checkboxSlot = row:AddChildToHorizontalBox(checkbox)
    checkboxSlot:SetVerticalAlignment(2)

    local textStack = widget("VerticalBox", tree)
    local textSlot = row:AddChildToHorizontalBox(textStack)
    textSlot:SetSize({ SizeRule = 1, Value = 1 }) -- Fill and let the native status text wrap.
    textSlot:SetPadding({ Left = 8, Top = 0, Right = 0, Bottom = 0 })
    textSlot:SetVerticalAlignment(2)
    local function addText()
        local text = native(textTemplate:GetClass())
        text:SetVisibility(3)
        textStack:AddChildToVerticalBox(text)
        return text
    end
    local title, status = addText(), addText()
    title:SetText(FText(label))
    local size = widget("SizeBox", tree)
    size:SetWidthOverride(300)
    size:SetContent(panel)
    size:SetVisibility(1)
    local slot = menu.CanvasPanel_Main:AddChildToCanvas(size)
    slot:SetAnchors({ Minimum = { X = 1, Y = 0 }, Maximum = { X = 1, Y = 0 } })
    slot:SetAlignment({ X = 1, Y = 0 })
    slot:SetPosition({ X = -30, Y = 128 })
    slot:SetAutoSize(true)
    slot:SetZOrder(10)
    return { owner = menu:GetAddress(), panel = size, checkbox = checkbox, status = status }
end

function lobby.update(menu, enabled, status)
    if view and (not valid(view.panel) or not valid(view.checkbox) or not valid(view.status) or
        not valid(view.panel:GetParent()) or
        (valid(menu) and menu:GetAddress() ~= view.owner)) then
        if valid(view.panel) then view.panel:RemoveFromParent() end
        view = nil
    end
    if not isLobbyScreen(menu) then
        if view and view.visible then
            view.panel:SetVisibility(1) -- Collapsed so the checkbox leaves navigation.
            view.visible = false
        end
        return
    end
    view = view or makePanel(menu, enabled, status)
    if not view then return end

    enabled = not not enabled
    local toggle
    local checked = view.checkbox.IsChecked
    local enabledChanged = view.enabled ~= enabled
    local accepted = view.pending and enabledChanged
    if not view.visible or (not accepted and (view.pending or enabledChanged)) then
        if checked ~= enabled then view.checkbox:SetCheck(enabled) end
        checked = enabled
    else
        toggle = checked ~= enabled
    end
    view.enabled, view.pending = enabled, toggle
    if not view.visible then
        view.panel:SetVisibility(4)
        view.visible = true
    end
    local message = status and status ~= "" and status or (checked and "On" or "Off")
    if view.message ~= message then
        view.status:SetText(FText(message))
        view.message = message
    end
    if view.labelMessage ~= message or view.labelState ~= checked then
        pcall(labelButton, view.checkbox, checked, message)
        view.labelMessage, view.labelState = message, checked
    end
    return toggle
end

return lobby
