local party = {}
local panel

local columns = {
    { label = "Player", field = "name", width = 166 },
    { label = "Total DMG", field = "totalDamage", width = 136 },
    { label = "Kills", field = "kills", width = 80 },
    { label = "DPS", field = "currentDps", width = 98 },
    { label = "Max DPS", field = "maxDps", width = 116 },
}

local function valid(object)
    return object and object:IsValid()
end

local function widget(class, tree)
    local object = StaticConstructObject(StaticFindObject("/Script/UMG." .. class), tree)
    assert(valid(object), "Could not construct " .. class)
    return object
end

local function playerName(name, index)
    if not name or name == "" then return "Player " .. index end
    -- The game's WBP_Text uses a rich-text block. Display Steam names literally.
    return (name:gsub("%c", " "):gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"))
end

function party.hide()
    if panel and valid(panel.overlay) then panel.overlay:RemoveFromParent() end
    panel = nil
end

local function addRow(view, stack, header)
    local row = widget("HorizontalBox", view.tree)
    local cells = {}
    for index, column in ipairs(columns) do
        local text = view.native(view.textClass)
        local block = text.TextBlock
        assert(valid(block), "Native HUD text block unavailable")
        text.AutoWrapText = false
        block:SetAutoWrapText(false)
        text:SetClipping(1) -- ClipToBounds keeps player names inside their own cell.
        if index == 1 then
            block:SetTextOverflowPolicy(1) -- Ellipsis.
        else
            text.Justification = 2 -- Right-align counters with their column labels.
            block:SetJustification(text.Justification)
        end
        if header then text:SetText(FText(column.label)) end

        local box = widget("SizeBox", view.tree)
        box:SetWidthOverride(column.width)
        if index == 1 then
            box:SetContent(text)
        else
            -- Keep the native font at full size until a grouped value would
            -- overflow. Never clip a leading digit or switch to scientific notation.
            local fit = widget("ScaleBox", view.tree)
            fit:SetStretch(2) -- ScaleToFit
            fit:SetStretchDirection(1) -- DownOnly
            local content = fit:SetContent(text)
            content:SetHorizontalAlignment(3)
            content:SetVerticalAlignment(2)
            box:SetContent(fit)
        end
        local slot = row:AddChildToHorizontalBox(box)
        slot:SetPadding({ Left = index == 1 and 0 or 8, Top = 0, Right = 0, Bottom = 0 })
        cells[index] = text
    end

    local slot = stack:AddChildToVerticalBox(row)
    slot:SetPadding({ Left = 0, Top = header and 0 or 3, Right = 0, Bottom = header and 3 or 0 })
    return { row = row, cells = cells, displayed = {} }
end

local function ensurePanel(hud, canvas, tree, kills)
    local address = canvas:GetAddress()
    local parent = panel and valid(panel.overlay) and panel.overlay:GetParent()
    if valid(parent) and parent:GetAddress() == address then return panel end

    party.hide()
    local factory = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
    local numbers = StaticFindObject("/Script/Engine.Default__KismetTextLibrary")
    local stats = hud.WBP_AllStats
    local backgroundTemplate = valid(stats) and stats.WBP_BackgroundBorder
    local backgroundClass = valid(backgroundTemplate) and backgroundTemplate:GetClass() or
        StaticFindObject("/Game/UI/Defaults/WBP_BackgroundBorder.WBP_BackgroundBorder_C")
    if not valid(factory) or not valid(numbers) or not valid(backgroundClass) then return end
    local controller = hud:GetOwningPlayer()
    local function native(class)
        local object = factory:Create(hud, class, controller)
        assert(valid(object), "Could not create native HUD widget")
        return object
    end

    local overlay = widget("Overlay", tree)
    overlay:SetVisibility(3) -- HitTestInvisible, including all descendants.
    local background = overlay:AddChildToOverlay(native(backgroundClass))
    background:SetHorizontalAlignment(0)
    background:SetVerticalAlignment(0)
    local stack = widget("VerticalBox", tree)
    local inset = overlay:AddChildToOverlay(stack)
    inset:SetPadding({ Left = 10, Top = 7, Right = 10, Bottom = 7 })

    local view = {
        overlay = overlay, tree = tree, textClass = kills:GetClass(),
        native = native, numbers = numbers, rows = {},
    }
    addRow(view, stack, true)
    view.roster = widget("VerticalBox", tree)
    stack:AddChildToVerticalBox(view.roster)
    view.status = native(view.textClass)
    view.status:SetVisibility(1)
    local statusSlot = stack:AddChildToVerticalBox(view.status)
    statusSlot:SetPadding({ Left = 0, Top = 6, Right = 0, Bottom = 0 })

    local slot = canvas:AddChildToCanvas(overlay)
    slot:SetAnchors({ Minimum = { X = 0, Y = 0 }, Maximum = { X = 0, Y = 0 } })
    slot:SetAlignment({ X = 0, Y = 0 })
    slot:SetPosition({ X = 20, Y = 20 })
    slot:SetAutoSize(true)
    slot:SetZOrder(10)
    panel = view
    return panel
end

function party.update(hud, players, status)
    if not next(players) or not valid(hud) or not hud:IsVisible() then
        party.hide()
        return 0
    end
    local canvas, tree, kills = hud.MainCanvas, hud.WidgetTree, hud.KillCount
    if not valid(canvas) or not canvas:IsVisible() or not valid(tree) or not valid(kills) then
        party.hide()
        return 0
    end

    local view = ensurePanel(hud, canvas, tree, kills)
    if not view then return 0 end

    -- Keep the existing order as players join or their samples come and go.
    local existing = {}
    for index = #view.rows, 1, -1 do
        local row = view.rows[index]
        if players[row.id] then
            existing[row.id] = true
        else
            if valid(row.row) then row.row:RemoveFromParent() end
            table.remove(view.rows, index)
        end
    end
    local added = {}
    for id in pairs(players) do
        if not existing[id] then added[#added + 1] = id end
    end
    table.sort(added)
    for _, id in ipairs(added) do
        local row = addRow(view, view.roster, false)
        row.id = id
        view.rows[#view.rows + 1] = row
    end
    for index, row in ipairs(view.rows) do
        local player = players[row.id]
        for cellIndex, column in ipairs(columns) do
            local value = player[column.field]
            if cellIndex == 1 then
                value = playerName(value, index)
            elseif type(value) == "number" and value >= 0 and value <= 9007199254740991 then
                value = math.tointeger(value) or math.floor(value + 0.5)
            else
                value = "-"
            end
            if row.displayed[cellIndex] ~= value then
                -- Match the game's kill counter, including the player's locale.
                local text = type(value) == "number" and view.numbers:Conv_Int64ToText(value, false, true, 1, 324)
                    or FText(value)
                row.cells[cellIndex]:SetText(text)
                row.displayed[cellIndex] = value
            end
        end
    end
    if status == "" then status = nil end
    if status ~= view.message then
        if status then view.status:SetText(FText(status)) end
        view.status:SetVisibility(status and 3 or 1)
        view.message = status
    end
    return #view.rows
end

function party.startPreview()
    local frames = {
        { name = "Practice teammate", totalDamage = 0, currentDps = 0, maxDps = 0, kills = 0 },
        { name = "Practice teammate", totalDamage = 4216, currentDps = 630, maxDps = 769, kills = 14 },
        { name = "Practice teammate", totalDamage = 8943, currentDps = 312, maxDps = 1358, kills = 18 },
        { name = "Practice teammate" },
    }
    local function soloHud()
        for _, controller in ipairs(FindAllOf("BP_PlayerController_C") or {}) do
            if valid(controller) and controller:IsLocalPlayerController() then
                local pawn = controller.Pawn
                local hud = valid(pawn) and pawn.WBP_HUD
                local world = controller:GetWorld()
                local state = valid(world) and world.GameState
                if valid(hud) and hud:IsVisible() and hud.PlayerActor == pawn and valid(state) and #state.PlayerArray == 1 then
                    return hud
                end
            end
        end
    end

    local lastError
    LoopInGameThreadWithDelay(250, function()
        local ok, message = pcall(function()
            local teammate = frames[(os.time() // 3) % #frames + 1]
            party.update(soloHud(), {
                [1] = { name = "Local player", totalDamage = 7012, currentDps = 412, maxDps = 912, kills = 15 },
                [2] = teammate,
                [3] = { name = "Second practice teammate", totalDamage = 3764, currentDps = 172, maxDps = 550, kills = 7 },
            }, not teammate.totalDamage and "Waiting for teammate stats" or nil)
        end)
        if not ok and message ~= lastError then
            lastError = message
            print("[LimakuuDpsMeter] Could not update solo HUD preview: " .. tostring(message) .. "\n")
        end
    end)
end

return party
