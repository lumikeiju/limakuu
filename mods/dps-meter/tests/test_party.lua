local writes = 0
local function object(fields)
    fields.IsValid = function() return true end
    return fields
end

local function noOp() end
local slot = { SetPadding = noOp, SetHorizontalAlignment = noOp, SetVerticalAlignment = noOp }

function StaticFindObject(path) return path:match("[^.]+$") end
function FText(text) return text end
function StaticConstructObject(class)
    if class == "HorizontalBox" or class == "VerticalBox" then
        return object({
            children = {},
            SetVisibility = function(_, visibility) assert(visibility == 3) end,
            AddChildToHorizontalBox = function(self, child)
                self.children[#self.children + 1] = child
                return slot
            end,
            AddChildToVerticalBox = function() return slot end,
            GetParent = function(self) return self.parent end,
            RemoveFromParent = function(self)
                if self.parent then
                    for index, child in ipairs(self.parent.children) do
                        if child == self then table.remove(self.parent.children, index); break end
                    end
                    self.parent = nil
                end
            end,
        })
    elseif class == "Border" then
        return object({ SetBrush = noOp, SetContent = noOp, SetPadding = noOp,
            SetHorizontalAlignment = noOp, SetVerticalAlignment = noOp })
    elseif class == "SizeBox" then
        return object({
            SetWidthOverride = function(self, width) self.width = width end,
            SetHeightOverride = function(self, height) self.height = height end,
            SetContent = function(self, child) self.child = child end,
        })
    elseif class == "Image" then
        return object({
            SetBrush = function(self, brush) self.brush = brush end,
            SetDesiredSizeOverride = noOp,
        })
    end
    assert(class == "TextBlock")
    return object({
        Font = {},
        SetFont = function(self, font) self.font = font end,
        SetMinDesiredWidth = noOp,
        SetColorAndOpacity = noOp,
        SetShadowColorAndOpacity = noOp,
        SetShadowOffset = noOp,
        SetText = function(self, text)
            self.text = text
            writes = writes + 1
        end,
    })
end

local function makeHud(pawn)
    local row = object({ BP_Player = pawn, visible = true, IsVisible = function(self) return self.visible end })
    local stack = object({
        children = { row },
        GetChildrenCount = function(self) return #self.children end,
        GetChildAt = function(self, index) return self.children[index + 1] end,
        AddChildToVerticalBox = function(self, child)
            child.parent = self
            self.children[#self.children + 1] = child
            return slot
        end,
    })
    return object({
        WidgetTree = object({}),
        KillCount = object({ Font = { Size = 17, FontObject = {} } }),
        KilledEnemy_Image = object({ Brush = {} }),
        OthersHpBars_VerticalBox = stack,
        visible = true,
        IsVisible = function(self) return self.visible end,
    }), row, stack
end

local party = dofile("mods/dps-meter/Scripts/dps_meter_party.lua")
local pawn = object({})
local hud, healthRow, stack = makeHud(pawn)
local peer = { pawn = pawn, currentDps = 0, maxDps = 1358, kills = 28 }
party.update(hud, { [1] = { pawn = object({}) } })
assert(#stack.children == 1)

party.update(hud, { [1] = peer })
local strip = stack.children[2]
assert(#stack.children == 2 and stack.children[1] == healthRow)
local metrics = strip.children
assert(metrics[1].child.brush == hud.KilledEnemy_Image.Brush)
assert(metrics[1].width == 20 and metrics[1].height == 17)
assert(metrics[2].font.FontObject == hud.KillCount.Font.FontObject and metrics[2].font.Size == 15)
assert(metrics[2].text == "28" and metrics[3].text == "DPS:" and metrics[4].text == "0")
assert(metrics[5].text == "MAX DPS:" and metrics[6].text == "1,358")
local initialWrites = writes
party.update(hud, { [1] = peer })
assert(writes == initialWrites and stack.children[2] == strip)
party.update(hud, { [1] = { pawn = pawn } })
assert(metrics[2].text == "-" and metrics[4].text == "-" and metrics[6].text == "-")

healthRow.visible = false
party.update(hud, { [1] = peer })
assert(#stack.children == 1 and stack.children[1] == healthRow)
healthRow.visible = true
party.update(hud, { [1] = peer })
stack.children[2]:RemoveFromParent()
party.update(hud, { [1] = peer })
assert(#stack.children == 2)

local nextHud, nextRow, nextStack = makeHud(pawn)
party.update(nextHud, { [1] = peer })
assert(#stack.children == 1 and #nextStack.children == 2)
local otherPawn = object({})
local otherHud = makeHud(otherPawn)
local otherRow = otherHud.OthersHpBars_VerticalBox.children[1]
nextStack.children[#nextStack.children + 1] = otherRow
party.update(nextHud, { [1] = peer, [2] = { pawn = otherPawn, name = "Teammate B", kills = 8 } })
assert(#nextStack.children == 4 and nextStack.children[4].children[1].text == "Teammate B")
party.update(nextHud, { [2] = { pawn = otherPawn, name = "Teammate B", kills = 9 } })
assert(#nextStack.children == 3 and nextStack.children[3].children[3].text == "9")
table.remove(nextStack.children, 2)
party.hide()
assert(#nextStack.children == 1 and nextStack.children[1] == nextRow)

local previewHud, _, previewStack = makeHud(pawn)
previewStack.children = {}
local visibility = 1
previewStack.IsVisible = function() return visibility == 3 end
previewStack.GetVisibility = function() return visibility end
previewStack.SetVisibility = function(_, value) visibility = value end
pawn.WBP_HUD, previewHud.PlayerActor = previewHud, pawn
local state = object({ PlayerArray = { {} } })
local controller = object({
    Pawn = pawn, IsLocalPlayerController = function() return true end,
    GetWorld = function() return object({ GameState = state }) end,
})
function FindAllOf() return { controller } end
local tick
function LoopInGameThreadWithDelay(_, callback) tick = callback end
local seconds = 6
os.time = function() return seconds end
party.startPreview()
tick()
assert(#previewStack.children == 2 and visibility == 3)
local previewMetrics = previewStack.children[2].children
assert(previewMetrics[2].text == "18" and previewMetrics[6].text == "1,358")
seconds = 9
tick()
assert(previewMetrics[2].text == "-" and previewMetrics[6].text == "-")
state.PlayerArray[2] = {}
tick()
assert(#previewStack.children == 0 and visibility == 1)
print("dps-meter integrated HUD tests passed")
