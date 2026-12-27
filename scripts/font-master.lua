local directory = assert(debug.getinfo(1, "S").source:match("^@(.+[\\/])"))
local request = directory .. "request.txt"
local pending

local function valid(object)
    return object and object:IsValid()
end

local function finish(job, message)
    if valid(job.actor) then job.actor:K2_DestroyActor() end
    local status = assert(io.open(directory .. "result.tmp", "wb"))
    status:write(message)
    status:close()
    assert(os.rename(directory .. "result.tmp", directory .. job.id .. ".txt"))
end

local function start(job, menu, size, label)
    local player = menu:GetOwningPlayer()
    local template = menu.WBP_Button_Play.WBP_Text
    local factory = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
    local widget = factory:Create(menu, template:GetClass(), player)
    assert(valid(widget), "Could not create the native text widget.")
    widget:SetText(FText(label))
    widget:SetFontSize(size)
    local longest, lines = 0, 0
    for line in (label .. "\n"):gmatch("([^\n]*)\n") do
        longest = math.max(longest, utf8.len(line) or #line)
        lines = lines + 1
    end
    assert(longest * size <= 8192 and lines * size <= 4096,
        "Text is too large. Use a smaller font size or shorter lines.")

    local world = player:GetWorld()
    job.actor = world:SpawnActor(StaticFindObject("/Script/Engine.Actor"),
        { X = 0, Y = 0, Z = -1000000 }, { Pitch = 0, Yaw = 0, Roll = 0 })
    assert(valid(job.actor), "Could not create the off-screen renderer.")
    job.component = job.actor:AddComponentByClass(StaticFindObject("/Script/UMG.WidgetComponent"), false, {
        Rotation = { X = 0, Y = 0, Z = 0, W = 1 },
        Translation = { X = 0, Y = 0, Z = 0 },
        Scale3D = { X = 1, Y = 1, Z = 1 },
    }, false)
    assert(valid(job.component), "Could not create the widget component.")
    job.component:SetWindowFocusable(false)
    job.component:SetTickWhenOffscreen(true)
    job.component:SetBackgroundColor({ R = 0, G = 0, B = 0, A = 1 })
    -- Slate measures the widget on its first off-screen layout pass.
    job.component:SetDrawAtDesiredSize(true)
    job.component:SetWidget(widget)
    job.component:RequestRenderUpdate()
    job.wait = 5
end

local function tick()
    if pending then
        pending.wait = pending.wait - 1
        if pending.wait > 0 then return end
        local job = pending
        pending = nil
        local ok, message = pcall(function()
            assert(valid(job.component), "The game left the menu during rendering.")
            local target = job.component:GetRenderTarget()
            assert(valid(target), "The game did not render the text.")
            local renderer = StaticFindObject("/Script/Engine.Default__KismetRenderingLibrary")
            renderer:ExportRenderTarget(job.actor, target, directory, job.id .. ".exr")
        end)
        finish(job, ok and "OK" or tostring(message))
        return
    end

    local file = io.open(request, "rb")
    if not file then return end
    local id, size, label = file:read("*l", "*l", 8193)
    file:close()
    if not os.remove(request) then return end
    if not id or #id ~= 32 or not id:match("^[0-9a-f]+$") then return end

    local job = { id = id }
    local ok, message = pcall(function()
        size = tonumber(size)
        assert(size and size % 1 == 0 and size >= 8 and size <= 256, "Invalid font size.")
        assert(label and #label <= 8192 and label:find("%S") and not label:find("%z"), "Invalid text.")
        for _, menu in ipairs(FindAllOf("WBP_MainMenu_C") or {}) do
            if valid(menu) and menu:IsInViewport() and valid(menu.WBP_Button_Play) then
                start(job, menu, size, label)
                pending = job
                return
            end
        end
        error("Open the Goobies 2 main menu first.", 0)
    end)
    if not ok then finish(job, tostring(message)) end
end

LoopInGameThreadWithDelay(100, tick)
