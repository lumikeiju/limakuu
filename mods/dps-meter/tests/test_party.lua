local nativeText = "/Game/UI/Defaults/WBP_Text.WBP_Text_C"
local nativeBackground = "/Game/UI/Defaults/WBP_BackgroundBorder.WBP_BackgroundBorder_C"
local writes = 0
local nextAddress = 0

local function object(fields)
    nextAddress = nextAddress + 1
    local address = nextAddress
    fields.IsValid = function(self) return not self.invalid end
    fields.GetAddress = function() return address end
    fields.GetParent = function(self) return self.parent end
    fields.SetVisibility = function(self, value) self.visibility = value end
    fields.RemoveFromParent = function(self)
        if not self.parent then return end
        for index, child in ipairs(self.parent.children) do
            if child == self then
                table.remove(self.parent.children, index)
                break
            end
        end
        self.parent = nil
    end
    return fields
end

local function addChild(self, child)
    child.parent = self
    self.children[#self.children + 1] = child
    local slot = {}
    for _, property in ipairs({ "Alignment", "Anchors", "AutoSize", "HorizontalAlignment", "Padding", "Position",
        "VerticalAlignment", "ZOrder" }) do
        slot["Set" .. property] = function(slot, value) slot[property] = value end
    end
    child.layout = slot
    return slot
end

local font = { FontObject = "Font_Master", TypefaceFontName = "Bold", Size = 18 }
local backgroundClass = object({ path = nativeBackground })
local factory = object({ Create = function(_, hud, class, controller)
    assert(controller == hud.controller)
    if class == backgroundClass then return object({ class = class.path }) end
    assert(class == nativeText)
    return object({ class = class, Font = font, AutoWrapText = true,
        SetClipping = function(self, mode) self.clipping = mode end,
        SetText = function(self, value)
            self.text = value
            writes = writes + 1
        end,
        TextBlock = object({
            SetAutoWrapText = function(self, mode) self.wrap = mode end,
            SetTextOverflowPolicy = function(self, mode) self.overflow = mode end,
            SetJustification = function(self, mode) self.justification = mode end,
        }),
    })
end })

function StaticFindObject(path)
    if path == "/Script/UMG.Default__WidgetBlueprintLibrary" then return factory end
    if path == "/Script/Engine.Default__KismetTextLibrary" then
        return object({ Conv_Int64ToText = function(_, n, sign, grouping, minimum, maximum)
            assert(math.type(n) == "integer" and not sign and grouping and minimum == 1 and maximum == 324)
            return (tostring(n):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", ""))
        end })
    end
    if path == nativeBackground then return backgroundClass end
    return path:match("[^.]+$")
end
function FText(text) return text end

function StaticConstructObject(class, tree)
    assert(tree:IsValid())
    assert(({ HorizontalBox = true, Overlay = true, ScaleBox = true, SizeBox = true, VerticalBox = true })[class])
    return object({
        children = {},
        AddChildToHorizontalBox = addChild,
        AddChildToOverlay = addChild,
        AddChildToVerticalBox = addChild,
        SetWidthOverride = function(self, width) self.width = width end,
        SetStretch = function(self, mode) self.stretch = mode end,
        SetStretchDirection = function(self, mode) self.direction = mode end,
        SetContent = addChild,
    })
end

local function isVisible(self) return self.visible end

local function makeHud()
    local canvas = object({ children = {}, visible = true, IsVisible = isVisible, AddChildToCanvas = addChild })
    local hud = object({
        WidgetTree = object({}),
        KillCount = object({ GetClass = function() return nativeText end }),
        WBP_AllStats = object({ WBP_BackgroundBorder = object({ GetClass = function() return backgroundClass end }) }),
        MainCanvas = canvas, visible = true, IsVisible = isVisible,
        controller = object({}), GetOwningPlayer = function(self) return self.controller end,
    })
    setmetatable(hud, { __index = function(_, key)
        assert(key ~= "OthersHpBars_VerticalBox", "The HUD must never read native cards")
    end })
    return hud, canvas
end

local function checkRow(row, expected)
    assert(#row.children == #expected)
    for index, value in ipairs(expected) do
        local box = row.children[index]
        local text = box.children[1]
        if index ~= 1 then
            assert(text.stretch == 2 and text.direction == 1)
            text = text.children[1]
            assert(text.layout.HorizontalAlignment == 3 and text.layout.VerticalAlignment == 2)
        end
        assert(box.width > 0 and box.width <= 166 and text.class == nativeText)
        assert(text.Font == font and text.AutoWrapText == false and text.TextBlock.wrap == false)
        assert(text.clipping == 1)
        assert((index == 1 and text.TextBlock.overflow == 1) or text.TextBlock.justification == 2)
        assert(text.text == value)
    end
end

local party = dofile("mods/dps-meter/Scripts/dps_meter_party.lua")
local hud, canvas = makeHud()
local players = {
    [13] = { name = "Local player", totalDamage = 29654, currentDps = 0, maxDps = 1358, kills = 28 },
    [6] = { name = "Teammate A" },
}
assert(party.update(hud, {}) == 0 and #canvas.children == 0)
assert(party.update(hud, players, "Waiting for teammate stats") == 2)
local panel = canvas.children[1]
local canvasSlot = panel.layout
local backdrop, stack = table.unpack(panel.children)
local header, roster, status = table.unpack(stack.children)
local rows = roster.children
assert(#canvas.children == 1 and #rows == 2 and panel.visibility == 3)
assert(backdrop.class == nativeBackground and backdrop.layout.HorizontalAlignment == 0 and backdrop.layout.VerticalAlignment == 0)
assert(stack.layout.Padding.Left > 0 and stack.layout.Padding.Top > 0)
assert(canvasSlot.Anchors.Minimum.X == 0 and canvasSlot.Anchors.Minimum.Y == 0)
assert(canvasSlot.Anchors.Maximum.X == 0 and canvasSlot.Anchors.Maximum.Y == 0)
assert(canvasSlot.Alignment.X == 0 and canvasSlot.Alignment.Y == 0)
assert(canvasSlot.Position.X > 0 and canvasSlot.Position.Y > 0 and canvasSlot.AutoSize)
assert(status.visibility == 3 and status.text == "Waiting for teammate stats" and status.class == nativeText)
checkRow(header, { "Player", "Total DMG", "Kills", "DPS", "Max DPS" })
checkRow(rows[1], { "Teammate A", "-", "-", "-", "-" })
checkRow(rows[2], { "Local player", "29,654", "28", "0", "1,358" })
for column, box in ipairs(header.children) do
    assert(box.width == rows[1].children[column].width and box.width == rows[2].children[column].width)
end

local initialWrites = writes
assert(party.update(hud, players, "Waiting for teammate stats") == 2 and writes == initialWrites)
assert(canvas.children[1] == panel and status.visibility == 3)
players[6].kills = 0
assert(party.update(hud, players) == 2 and writes == initialWrites + 1 and status.visibility == 1)
checkRow(rows[1], { "Teammate A", "-", "0", "-", "-" })

local earlierRows = { rows[1], rows[2] }
local longName = string.rep("Teammate B", 20) .. "\n<Name> & Name"
players[1] = { name = longName, totalDamage = 125000000, kills = 0, currentDps = 800 }
assert(party.update(hud, players) == 3 and #rows == 3)
assert(rows[1] == earlierRows[1] and rows[2] == earlierRows[2])
checkRow(rows[1], { "Teammate A", "-", "0", "-", "-" })
checkRow(rows[2], { "Local player", "29,654", "28", "0", "1,358" })
checkRow(rows[3], { string.rep("Teammate B", 20) .. " &lt;Name&gt; &amp; Name", "125,000,000", "0", "800", "-" })
players[1] = { name = "Large values", totalDamage = 9007199254740991, kills = -1, currentDps = 1e30, maxDps = 0 / 0 }
assert(party.update(hud, players) == 3)
checkRow(rows[3], { "Large values", "9,007,199,254,740,991", "-", "-", "-" })
players[1] = nil
players[6].name = ""
assert(party.update(hud, players) == 2 and #rows == 2)
checkRow(rows[1], { "Player 1", "-", "0", "-", "-" })

panel:RemoveFromParent()
assert(party.update(hud, players, "Reconnecting") == 2 and #canvas.children == 1 and canvas.children[1] ~= panel)
assert(canvas.children[1].children[2].children[3].text == "Reconnecting")
local nextHud, nextCanvas = makeHud()
assert(party.update(nextHud, players) == 2 and #canvas.children == 0 and #nextCanvas.children == 1)
assert(nextCanvas.children[1].children[2].children[3].visibility == 1)
nextCanvas.visible = false
assert(party.update(nextHud, players) == 0 and #nextCanvas.children == 0)
nextCanvas.visible = true
assert(party.update(nextHud, players) == 2)
nextHud.visible = false
assert(party.update(nextHud, players) == 0 and #nextCanvas.children == 0)
nextHud.visible = true
assert(party.update(nextHud, players) == 2)
party.hide()
assert(#nextCanvas.children == 0)

local previewHud, previewCanvas = makeHud()
local pawn = object({ WBP_HUD = previewHud })
previewHud.PlayerActor = pawn
local state = object({ PlayerArray = { {} } })
local controller = object({
    Pawn = pawn, IsLocalPlayerController = function() return true end,
    GetWorld = function() return object({ GameState = state }) end,
})
function FindAllOf() return { controller } end
local tick
function LoopInGameThreadWithDelay(_, callback) tick = callback end
local seconds = 6
local originalTime = os.time
os.time = function() return seconds end
party.startPreview()
tick()
local previewStack = previewCanvas.children[1].children[2]
local previewRows = previewStack.children[2].children
assert(#previewRows == 3 and previewStack.children[3].visibility == 1)
checkRow(previewRows[2], { "Practice teammate", "8,943", "18", "312", "1,358" })
seconds = 9
tick()
checkRow(previewRows[2], { "Practice teammate", "-", "-", "-", "-" })
assert(previewStack.children[3].text == "Waiting for teammate stats" and previewStack.children[3].visibility == 3)
state.PlayerArray[2] = {}
tick()
assert(#previewCanvas.children == 0)
os.time = originalTime
print("dps-meter native party HUD tests passed")
