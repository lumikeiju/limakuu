local party = {}
local strips = {}
local fallback

local function valid(object)
    return object and object:IsValid()
end

local function widget(class, tree)
    local object = StaticConstructObject(StaticFindObject("/Script/UMG." .. class), tree)
    assert(valid(object), "Could not construct " .. class)
    return object
end

local function sized(tree, child, width, height)
    local box = widget("SizeBox", tree)
    box:SetWidthOverride(width)
    box:SetHeightOverride(height)
    box:SetContent(child)
    return box
end

local function nativeFont(block, source, size)
    local font = block.Font
    font.FontObject = source.FontObject
    font.TypefaceFontName = source.TypefaceFontName
    font.Size = size
    block:SetFont(font)
end

local function clearFallback()
    if fallback and valid(fallback.stack) then fallback.stack:RemoveFromParent() end
    fallback = nil
end

local function removeStrip(id)
    local strip = strips[id]
    if strip and valid(strip.row) then strip.row:RemoveFromParent() end
    strips[id] = nil
end

function party.hide()
    for id in pairs(strips) do removeStrip(id) end
    clearFallback()
end

local function create(hud, stack, name)
    local tree = hud.WidgetTree
    local kills = hud.KillCount
    assert(valid(tree) and valid(kills), "The local HUD style is unavailable")

    local row = widget("HorizontalBox", tree)
    row:SetVisibility(3) -- HitTestInvisible, including all descendants.
    local font = kills.Font
    local labelTint = { R = 0.62, G = 0.77, B = 0.94, A = 1 }
    local valueTint = { R = 1, G = 1, B = 1, A = 1 }
    local shadow = { R = 0, G = 0, B = 0, A = 0.85 }

    local function add(child, left)
        local slot = row:AddChildToHorizontalBox(child)
        slot:SetVerticalAlignment(2)
        slot:SetPadding({ Left = left, Top = 0, Right = 0, Bottom = 0 })
    end

    local function text(label, tint, left)
        local block = widget("TextBlock", tree)
        nativeFont(block, font, 15)
        block:SetColorAndOpacity({ SpecifiedColor = tint, ColorUseRule = 0 })
        block:SetShadowColorAndOpacity(shadow)
        block:SetShadowOffset({ X = 1, Y = 1 })
        block:SetText(FText(label))
        add(block, left)
        return block
    end

    local hasName = name and name ~= ""
    if hasName then text(name, valueTint, 0) end
    local icon = hud.KilledEnemy_Image
    if valid(icon) then
        local image = widget("Image", tree)
        image:SetBrush(icon.Brush)
        add(sized(tree, image, 20, 17), hasName and 8 or 0)
    else
        text("KILLS:", labelTint, 0)
    end
    local killCount = text("-", valueTint, 5)
    text("DPS:", labelTint, 12)
    local currentDps = text("-", valueTint, 5)
    text("MAX DPS:", labelTint, 12)
    local maxDps = text("-", valueTint, 5)

    local slot = stack:AddChildToVerticalBox(row)
    slot:SetHorizontalAlignment(1)
    slot:SetPadding({ Left = 0, Top = 2, Right = 0, Bottom = 0 })
    return {
        row = row, address = row:GetAddress(), name = name, displayed = {},
        cells = { kills = killCount, currentDps = currentDps, maxDps = maxDps },
    }
end

local function previewHealthRow(hud)
    local tree = hud.WidgetTree
    local font = hud.KillCount.Font
    local row = widget("HorizontalBox", tree)
    row:SetVisibility(3)

    local function text(label, tint)
        local block = widget("TextBlock", tree)
        nativeFont(block, font, 14)
        block:SetColorAndOpacity({ SpecifiedColor = tint, ColorUseRule = 0 })
        block:SetText(FText(label))
        return block
    end

    local function rounded(child, tint)
        local border = widget("Border", tree)
        border:SetBrush({
            DrawAs = 4,
            OutlineSettings = { RoundingType = 1 },
            TintColor = { SpecifiedColor = tint, ColorUseRule = 0 },
        })
        border:SetContent(child)
        return border
    end

    local white = { R = 1, G = 1, B = 1, A = 1 }
    local avatar = rounded(text("P", white), { R = 0.09, G = 0.06, B = 0.16, A = 1 })
    avatar:SetHorizontalAlignment(2)
    avatar:SetVerticalAlignment(2)
    row:AddChildToHorizontalBox(sized(tree, avatar, 40, 40)):SetVerticalAlignment(2)

    local details = widget("VerticalBox", tree)
    details:AddChildToVerticalBox(text("Practice teammate (preview)", { R = 0.62, G = 0.77, B = 0.94, A = 1 }))
    local bar = rounded(text("45 / 55", white), { R = 1, G = 0.03, B = 0.04, A = 1 })
    bar:SetPadding({ Left = 6, Top = 0, Right = 0, Bottom = 0 })
    bar:SetVerticalAlignment(2)
    details:AddChildToVerticalBox(sized(tree, bar, 160, 18)):SetHorizontalAlignment(1)
    local slot = row:AddChildToHorizontalBox(details)
    slot:SetPadding({ Left = 6, Top = 0, Right = 0, Bottom = 0 })
    slot:SetVerticalAlignment(2)
    return row
end

local function format(value)
    if value == nil then return "-" end
    if value >= 1e15 then return string.format("%.3g", value) end
    local count = string.format("%.0f", value)
    return (count:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", ""))
end

local function render(hud, id, placement, peer, attached)
    local strip = strips[id]
    local parent = placement.stack:GetAddress()
    if not strip or strip.parent ~= parent or strip.healthRow ~= placement.healthRow or not valid(strip.row) or
        not attached or strip.name ~= placement.label then
        removeStrip(id)
        strip = create(hud, placement.stack, placement.label)
        strip.healthRow, strip.parent = placement.healthRow, parent
        strips[id] = strip
    end
    for field, cell in pairs(strip.cells) do
        local value = format(peer[field])
        if value ~= strip.displayed[field] then
            cell:SetText(FText(value))
            strip.displayed[field] = value
        end
    end
end

local function fallbackStack(hud)
    local canvas = hud.MainCanvas
    local tree = hud.WidgetTree
    if not valid(canvas) or not canvas:IsVisible() or not valid(tree) then return end
    local address = canvas:GetAddress()
    if fallback and fallback.canvas == address and valid(fallback.stack) and valid(fallback.stack:GetParent()) then
        return fallback.stack
    end
    clearFallback()
    local stack = widget("VerticalBox", tree)
    stack:SetVisibility(3)
    local slot = canvas:AddChildToCanvas(stack)
    slot:SetAnchors({ Minimum = { X = 1, Y = 0.62 }, Maximum = { X = 1, Y = 0.62 } })
    slot:SetAlignment({ X = 1, Y = 0 })
    slot:SetPosition({ X = -28, Y = 0 })
    slot:SetAutoSize(true)
    fallback = { stack = stack, canvas = address }
    return stack
end

local function scanStack(stack, modRows, attached, match)
    for index = 0, stack:GetChildrenCount() - 1 do
        local row = stack:GetChildAt(index)
        if valid(row) then
            local address = row:GetAddress()
            if modRows[address] then
                attached[address] = true
            elseif match then
                match(row, address)
            end
        end
    end
end

local function matchHealthRows(stack, peers, modRows, attached)
    local matches, visible = {}, 0
    if not valid(stack) or not stack:IsVisible() then return matches, visible end
    local peerByPawn = {}
    for id, peer in pairs(peers) do
        if valid(peer.pawn) then peerByPawn[peer.pawn:GetAddress()] = id end
    end
    scanStack(stack, modRows, attached, function(row, address)
        local pawn = row.BP_Player
        if valid(pawn) and row:IsVisible() then
            visible = visible + 1
            local id = peerByPawn[pawn:GetAddress()]
            if id then matches[id] = address end
        end
    end)
    return matches, visible
end

function party.update(hud, peers)
    if not next(peers) or not valid(hud) or not hud:IsVisible() then party.hide(); return 0 end
    local stack = hud.OthersHpBars_VerticalBox
    local attached, modRows = {}, {}
    for _, strip in pairs(strips) do modRows[strip.address] = true end
    local matches, visibleHealthRows = matchHealthRows(stack, peers, modRows, attached)
    local alternate
    for id in pairs(peers) do
        if not matches[id] then
            alternate = fallbackStack(hud)
            if alternate then scanStack(alternate, modRows, attached) end
            break
        end
    end

    local rendered = {}
    local displayed = 0
    for id, peer in pairs(peers) do
        local healthRow = matches[id]
        local parent = healthRow and stack or alternate
        if parent then
            -- Rows in the native stack follow all of its health bars.
            local label = (not healthRow or visibleHealthRows > 1) and peer.name or nil
            local strip = strips[id]
            render(hud, id, { stack = parent, healthRow = healthRow, label = label }, peer,
                strip and attached[strip.address])
            rendered[id] = true
            displayed = displayed + 1
        end
    end
    for id in pairs(strips) do
        if not rendered[id] then removeStrip(id) end
    end
    if not alternate then clearFallback() end
    return displayed
end

function party.startPreview()
    local row, parent, previousVisibility
    local frames = {
        { currentDps = 0, maxDps = 0, kills = 0 },
        { currentDps = 630, maxDps = 769, kills = 14 },
        { currentDps = 312, maxDps = 1358, kills = 18 },
        {},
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

    local function tick()
        local hud = soloHud()
        local stack = hud and hud.OthersHpBars_VerticalBox
        if stack ~= parent or (row and (not valid(row) or row:GetParent() ~= stack)) then
            party.hide()
            if valid(row) then row:RemoveFromParent() end
            if valid(parent) and previousVisibility then parent:SetVisibility(previousVisibility) end
            row, parent, previousVisibility = nil, nil, nil
        end
        if not valid(stack) then return end
        if not row then
            row = previewHealthRow(hud)
            stack:AddChildToVerticalBox(row)
            parent = stack
        end
        if not stack:IsVisible() then
            previousVisibility = previousVisibility or stack:GetVisibility()
            stack:SetVisibility(3)
        end
        local strip = strips[0]
        local attached = strip and valid(strip.row) and strip.row:GetParent() == stack
        render(hud, 0, { stack = stack, healthRow = row:GetAddress() }, frames[(os.time() // 3) % #frames + 1], attached)
    end

    local lastError
    LoopInGameThreadWithDelay(250, function()
        local ok, message = pcall(tick)
        if not ok and message ~= lastError then
            lastError = message
            print("[LimakuuDpsMeter] Could not update solo HUD preview: " .. tostring(message) .. "\n")
        end
    end)
end

return party
