local textClass = "/Game/UI/Defaults/WBP_Text.WBP_Text_C"
local checkboxClass = "/Game/UI/Defaults/WBP_CheckBox.WBP_CheckBox_C"
local backgroundClass = "/Game/UI/Defaults/WBP_BackgroundBorder.WBP_BackgroundBorder_C"
local nextAddress = 0

local function object(fields)
    nextAddress = nextAddress + 1
    local address = nextAddress
    fields.IsValid = function(self) return not self.invalid end
    fields.GetAddress = function() return address end
    fields.IsVisible = function(self) return self.visibility ~= 1 and self.visibility ~= 2 end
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
        "Size", "VerticalAlignment", "ZOrder" }) do
        slot["Set" .. property] = function(slot, value) slot[property] = value end
    end
    child.layout = slot
    return slot
end

local function click(checkbox, from)
    assert(checkbox.class == checkboxClass and (from == "mouse" or checkbox.focusable))
    local ancestor = checkbox
    while ancestor do
        if not ancestor:IsVisible() or ancestor.visibility == 3 then return end
        ancestor = ancestor:GetParent()
    end
    checkbox.IsChecked = not checkbox.IsChecked
end

local factory = object({ Create = function(_, owner, class, controller)
    assert(owner.controller == controller)
    if type(class) == "table" then class = class.path end
    if class == checkboxClass then
        return object({ class = class, IsChecked = true, focusable = true,
            WBP_ButtonBackground = object({ Button = object({}) }),
            SetCheck = function(self, enabled)
                self.IsChecked = enabled
                self.sets = (self.sets or 0) + 1
            end,
        })
    elseif class == textClass then
        return object({ class = class, SetText = function(self, value)
            self.text = value
            self.writes = (self.writes or 0) + 1
        end })
    end
    assert(class == backgroundClass)
    return object({ class = class })
end })

local backgroundAvailable, checkboxAvailable = true, true
function StaticFindObject(path)
    if path == "/Script/UMG.Default__WidgetBlueprintLibrary" then return factory end
    if path == backgroundClass and not backgroundAvailable then return nil end
    if path == checkboxClass and not checkboxAvailable then return nil end
    return object({ path = path })
end
function FText(text) return text end
function StaticConstructObject(class, tree)
    assert(tree:IsValid())
    local kind = class.path:match("[^.]+$")
    assert(({ HorizontalBox = true, Overlay = true, SlateAccessibleWidgetData = true, SizeBox = true, VerticalBox = true })[kind])
    return object({ class = kind, children = {}, AddChildToOverlay = addChild, AddChildToHorizontalBox = addChild,
        AddChildToVerticalBox = addChild,
        SetWidthOverride = function(self, value) self.width = value end,
        SetContent = function(self, value) addChild(self, value) end,
    })
end

local function activeSlot(name)
    return object({ GetFName = function() return { ToString = function() return name end } end })
end

local function makeMenu()
    return object({
        CurrentActiveSlot = activeSlot("Play_Menu"), inViewport = true, WidgetTree = object({}),
        CanvasPanel_Main = object({ children = {}, AddChildToCanvas = function(self, child)
            local checkbox = child.children[1].children[2].children[1]
            local label = checkbox.WBP_ButtonBackground.Button.AccessibleWidgetData
            assert(label and label.AccessibleText:find("Share co-op stats", 1, true), "label before attachment")
            return addChild(self, child)
        end }),
        WBP_Button_Play = object({ WBP_Text = object({ GetClass = function() return textClass end }) }),
        controller = object({}), GetOwningPlayer = function(self) return self.controller end,
        IsInViewport = function(self) return self.inViewport end,
    })
end

local menu = makeMenu()
local hiddenMenu, oldMenu = makeMenu(), makeMenu()
hiddenMenu.visibility, oldMenu.inViewport = 2, false
local menus = { hiddenMenu, oldMenu, menu }
function FindAllOf(class)
    assert(class == "WBP_MainMenu_C")
    return menus
end

local lobby = dofile("mods/dps-meter/Scripts/dps_meter_lobby.lua")
assert(lobby.findMenu() == menu)
local children = menu.CanvasPanel_Main.children
assert(not lobby.update(menu, false) and #children == 1)
local panel = children[1]
assert(panel.visibility == 4 and panel.width == 300)
assert(panel.layout.Anchors.Minimum.X == 1 and panel.layout.Anchors.Minimum.Y == 0)
assert(panel.layout.Alignment.X == 1 and panel.layout.AutoSize)
local overlay = panel.children[1]
local backdrop, row = table.unpack(overlay.children)
assert(overlay.visibility == 4 and backdrop.class == backgroundClass and backdrop.visibility == 3)
assert(backdrop.layout.HorizontalAlignment == 0 and backdrop.layout.VerticalAlignment == 0)
assert(row.layout.Padding.Left > 0 and row.layout.Padding.Top > 0)
local checkbox, textStack = table.unpack(row.children)
assert(checkbox.class == checkboxClass and checkbox.focusable and checkbox.layout.VerticalAlignment == 2)
assert(textStack.layout.Size.SizeRule == 1)
local title, status = table.unpack(textStack.children)
assert(title.class == textClass and status.class == textClass and #textStack.children == 2)
assert(title.visibility == 3 and status.visibility == 3)
assert(title.text == "Share co-op stats" and not checkbox.IsChecked and status.text == "Off")
local accessible = checkbox.WBP_ButtonBackground.Button.AccessibleWidgetData
assert(accessible.AccessibleBehavior == 3 and accessible.AccessibleText == "Share co-op stats, Off")
assert(not lobby.update(menu, false) and status.writes == 1 and checkbox.sets == 1)

click(checkbox, "mouse")
assert(lobby.update(menu, false) and status.text == "On")
assert(not lobby.update(menu, true, "Waiting for teammates") and checkbox.IsChecked)
assert(not lobby.update(menu, true, "Waiting for teammates") and status.writes == 3 and checkbox.sets == 1)
assert(accessible.AccessibleText == "Share co-op stats, On, Waiting for teammates")
click(checkbox, "keyboard")
assert(lobby.update(menu, true))
assert(not lobby.update(menu, false) and status.text == "Off")
click(checkbox, "controller")
assert(lobby.update(menu, false) and checkbox.IsChecked)
assert(not lobby.update(menu, false) and not checkbox.IsChecked and status.text == "Off")
assert(not lobby.update(menu, false) and not checkbox.IsChecked)
click(checkbox, "controller")
assert(lobby.update(menu, false))
assert(not lobby.update(menu, true, "Sharing co-op stats"))

menu.CurrentActiveSlot = activeSlot("Settings_Slot")
assert(lobby.findMenu() == menu and not lobby.update(menu, true))
assert(panel.visibility == 1)
click(checkbox, "controller")
assert(checkbox.IsChecked)
checkbox.IsChecked = false -- Ignore a late activation while the panel is hidden.
menu.CurrentActiveSlot = activeSlot("Play_Menu")
assert(not lobby.update(menu, true, "Sharing co-op stats"))
assert(panel.visibility == 4 and checkbox.IsChecked and #children == 1)

menu.CanvasPanel_Main.visibility = 2
assert(lobby.findMenu() == menu and not lobby.update(menu, true))
assert(panel.visibility == 1)
menu.CanvasPanel_Main.visibility = 0
lobby.update(menu, true)
assert(not lobby.update(nil, true) and panel.visibility == 1)
assert(not lobby.update(menu, false, "Sharing off") and not checkbox.IsChecked and status.text == "Sharing off")

panel:RemoveFromParent()
assert(not lobby.update(menu, true, "New panel") and children[1] ~= panel)
local replacement = makeMenu()
menus = { replacement }
assert(lobby.findMenu() == replacement and not lobby.update(replacement, true, "New menu"))
assert(#children == 0 and #replacement.CanvasPanel_Main.children == 1)
local replacementRow = replacement.CanvasPanel_Main.children[1].children[1].children[2]
assert(replacementRow.children[1].IsChecked and replacementRow.children[2].children[2].text == "New menu")

menus = { oldMenu, hiddenMenu }
assert(lobby.findMenu() == nil)
local unready = makeMenu()
backgroundAvailable, checkboxAvailable = false, false
assert(not lobby.update(unready, false) and #unready.CanvasPanel_Main.children == 0)
unready.WBP_Settings = object({ BossCutscene_Check = object({ WBP_CheckBox = object({
    GetClass = function() return object({ path = checkboxClass }) end,
}) }) })
unready.WBP_AllStats = object({ WBP_BackgroundBorder = object({
    GetClass = function() return object({ path = backgroundClass }) end,
}) })
assert(not lobby.update(unready, false) and #unready.CanvasPanel_Main.children == 1)
print("dps-meter native lobby tests passed")
