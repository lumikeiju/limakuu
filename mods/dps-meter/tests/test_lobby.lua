local token = string.rep("a", 32)
local state
local request
local draft
local consent
local hosting = true
local inLobby = true
local timer
local entry
local status
local panelVisibility = 0
local buttons = {}
local visuals = {}
local attached = 0
local removed = 0
local launches = 0

local function widget(fields)
    fields.IsValid = function() return true end
    return fields
end

local function slot()
    local function noOp() end
    return {
        SetPadding = noOp, SetAnchors = noOp, SetAlignment = noOp, SetPosition = noOp,
        SetAutoSize = noOp, SetZOrder = noOp, SetColumnSpan = noOp,
        SetHorizontalAlignment = function(_, value) assert(value == 0) end,
        SetVerticalAlignment = function(_, value) assert(value == 0) end,
    }
end

function io.open(path, mode)
    if path == "../Companion/start-companion.vbs" and mode == "r" then
        return { close = function() end }
    end
    if path == "pair-state.txt" and mode == "r" then
        return state and { read = function() return state end, close = function() end }
    end
    if path == "pair-consent.txt" and mode == "w" then
        return { write = function(_, ...) consent = table.concat({...}) end, close = function() return true end }
    end
    assert(path == "pair-action.txt.next" and mode == "w")
    return { write = function(_, ...) draft = table.concat({...}); return true end, close = function() return true end }
end

function ExecuteAsync(callback) callback() end
function os.execute(command)
    assert(command:find('wscript.exe" //B //Nologo', 1, true))
    assert(command:find('Companion\\start-companion.vbs', 1, true))
    launches = launches + 1
end

os.rename = function(source, target)
    assert(source == "pair-action.txt.next" and target == "pair-action.txt")
    request, draft = draft, nil
    return true
end
os.remove = function(path)
    if path == "pair-consent.txt" then consent = nil end
    return true
end
os.time = function() return 100 end
function FText(value) return value end
function LoopInGameThreadWithDelay(_, callback) timer = callback end

local font = { FontObject = {}, TypefaceFontName = "Regular" }
local offColor, onColor = {}, {}

local function nativeText()
    return widget({
        Font = font,
        SetText = function(self, text) self.value = text; status = text end,
        SetFontSize = function(self, value) self.size = value end,
        GetClass = function() return "WBP_Text_C" end,
    })
end

function StaticFindObject(path)
    if path ~= "/Script/UMG.Default__WidgetBlueprintLibrary" then return widget({ path = path }) end
    return widget({
        Create = function(_, context, class, player)
            assert(context:GetAddress() == 1 and player:IsValid())
            if class == "WBP_Text_C" then return nativeText() end
            assert(class == "WBP_ButtonText_C")
            local outline = widget({
                SetVisibility = function(self, value) self.visibility = value end,
                SetRenderOpacity = function(self, value) self.opacity = value end,
            })
            return widget({
                SetText = function(self, value) self.value = value end,
                SetIsEnabled = function(self, value) self.enabled = value end,
                SetVisibility = function(_, value) assert(value == 3) end,
                WBP_Text = nativeText(),
                WBP_ButtonBackground = widget({
                    WBP_Outline_Border = outline,
                    SetButtonColor = function(self, value) self.color = value end,
                    SetButtonSize = function(self, value) self.size = value end,
                }),
            })
        end,
    })
end
function StaticConstructObject(class)
    local function noOp() end
    if class.path:match("CheckBox$") then
        return widget({
            WidgetStyle = {},
            SetIsEnabled = function(self, enabled) self.enabled = enabled end,
            GetIsEnabled = function(self) return self.enabled end,
            IsHovered = function(self) return self.hovered or false end,
            HasAnyUserFocus = function(self) return self.focused or false end,
            SetIsChecked = function(self, checked) self.checked = checked end,
            IsChecked = function(self) return self.checked or false end,
        })
    end
    if class.path:match("Overlay$") then
        return widget({
            AddChildToOverlay = function(self, child)
                if not self.visual then
                    self.visual = child
                else
                    assert(child.WidgetStyle.UncheckedImage.DrawAs == 0)
                    local label = self.visual.value
                    buttons[label], visuals[label] = child, self.visual
                end
                return slot()
            end,
        })
    end
    if class.path:match("SizeBox$") then
        return widget({
            SetWidthOverride = noOp,
            SetContent = function(self, child) self.content = child end,
        })
    end
    if class.path:match("EditableTextBox$") then
        entry = widget({
            WidgetStyle = { TextStyle = { Font = {} } },
            SetHintText = noOp, SetForegroundColor = noOp,
            SetIsReadOnly = function(self, value) self.readonly = value end,
            SetText = function(self, value) self.value = value end,
            GetText = function(self) return { ToString = function() return self.value or "" end } end,
        })
        return entry
    end
    return widget({
        Font = {},
        SetFont = noOp,
        SetColorAndOpacity = noOp,
        SetVisibility = function(_, visibility) panelVisibility = visibility end,
        SetText = function(self, value) self.value = value; status = value end,
        AddChildToVerticalBox = slot, AddChildToGrid = slot,
        RemoveFromParent = function() removed = removed + 1 end,
    })
end

local menu = widget({
    NumPlayers = 2,
    GetAddress = function() return 1 end,
    IsVisible = function() return true end,
    IsInViewport = function() return inLobby end,
    WidgetTree = widget({}),
    WBP_Button_Play = widget({ WBP_Text = nativeText(), Background_Button = widget({}), ButtonColor = onColor }),
    WBP_Goobie_Button = widget({ GetClass = function() return "WBP_ButtonText_C" end, ButtonColor = offColor }),
    GetOwningPlayer = function() return widget({ HasAuthority = function() return hosting end }) end,
    CanvasPanel_Main = widget({
        IsVisible = function() return true end,
        AddChildToCanvas = function() attached = attached + 1; return slot() end,
    }),
})
function FindAllOf(class)
    assert(class == "WBP_MainMenu_C")
    return { setmetatable({}, { __index = menu }) }
end

local function setState(revision, phase, code, expiry)
    state = string.format("%s %d %d %s %s\n", token, expiry or 104, revision, phase, code or "-")
    timer()
end
local function click(label)
    buttons[label].checked = true
    timer()
    assert(not buttons[label].checked)
end

local invite = "3.38472.123-example-synthetic-code.00000000000000000000000000000000"
local optedIn = dofile("mods/dps-meter/Scripts/dps_meter_lobby.lua").start("", "")
local function activeSlot(name)
    return widget({
        IsVisible = function() return true end,
        GetFName = function() return { ToString = function() return name end } end,
    })
end
menu.CurrentActiveSlot = activeSlot("Play_Menu")
menu.Play_Menu = activeSlot("Play_Menu")
menu.NumPlayers = 3
timer()
assert(attached == 1 and launches == 1 and entry.readonly)
local entryFont = entry.WidgetStyle.TextStyle.Font
assert(entryFont.FontObject == font.FontObject and entryFont.Size == 16)
menu.CurrentActiveSlot = activeSlot("Settings_Slot")
timer()
assert(panelVisibility == 1)
menu.CurrentActiveSlot = activeSlot("Play_Menu")
timer()
assert(panelVisibility == 0 and attached == 1)
setState(1, "idle")
local box = buttons["Share co-op stats: OFF"]
local boxVisual = visuals["Share co-op stats: OFF"]
assert(box.enabled and not box.checked and not optedIn() and not consent and not request)
assert(not buttons["Create code"].enabled and not buttons.Join.enabled)
assert(boxVisual.WBP_ButtonBackground.size.X == 320 and boxVisual.WBP_Text.size == 16)
assert(boxVisual.WBP_ButtonBackground.color == offColor and not visuals.Join.enabled)
box.focused = true
timer()
assert(boxVisual.WBP_ButtonBackground.WBP_Outline_Border.visibility == 0)
box.focused = false
timer()
assert(boxVisual.WBP_ButtonBackground.WBP_Outline_Border.visibility == 1)

box.checked = true
timer()
assert(optedIn() and consent == token .. " 3 host\n")
assert(boxVisual.value == "Share co-op stats: ON" and boxVisual.WBP_ButtonBackground.color == onColor)
assert(request == token .. " 100001 create 3\n" and not buttons.Join.enabled)
setState(2, "offer", invite)
assert(entry.value == invite and entry.readonly)
click("Copy code")
assert(request == token .. " 100002 copy -\n")
setState(3, "pending")
assert(entry.value == "" and buttons["Cancel / disconnect"].enabled)

box.checked = false
timer()
assert(not optedIn() and not consent and request == token .. " 100003 cancel -\n")
assert(status == "Select to share co-op stats." and entry.value == "")

hosting = false
box.checked = true
timer()
assert(consent == token .. " 3 guest\n" and buttons.Join.enabled and not buttons["Create code"].enabled)
assert(status:gsub("\n", " ") == "Enter the code sent by your host.")
setState(4, "cancelled")
assert(optedIn() and status:gsub("\n", " ") == "Enter the code sent by your host." and entry.value == "")
entry.value = invite:gsub("^3", "2")
click("Join")
assert(request == token .. " 100003 cancel -\n")
entry.value = invite
click("Join")
assert(request == token .. " 100004 join " .. invite .. "\n" and entry.value == "")
setState(6, "pending")
inLobby = false
timer()
assert(optedIn(3, false) and consent)
inLobby = true
timer()
box = buttons["Share co-op stats: OFF"]
assert(not optedIn() and not box.checked and not consent)
setState(7, "offer", invite, 99)
assert(not box.enabled and not buttons["Copy code"].enabled)

local previewOptedIn = dofile("mods/dps-meter/Scripts/dps_meter_lobby.lua").start("", "", true)
timer()
box = buttons["Share co-op stats: OFF"]
box.checked = true
timer()
assert(previewOptedIn() and box.checked and buttons["Create code"].enabled)
timer()
assert(box.checked and previewOptedIn())
click("Create code")
timer()
assert(entry.value:find("preview", 1, true) and buttons["Copy code"].enabled)
click("Cancel / disconnect")
timer()
assert(not previewOptedIn() and not box.checked)
box.checked = true
timer()
assert(previewOptedIn() and buttons["Create code"].enabled and entry.value == "")
assert(status:gsub("\n", " ") == "Share one private code per teammate.")
click("Create code")
timer()
assert(entry.value:find("preview", 1, true))
box.checked = false
timer()
assert(status == "Select to share co-op stats." and entry.value == "")
box.checked = true
timer()
assert(previewOptedIn() and buttons["Create code"].enabled and not buttons["Copy code"].enabled)
assert(entry.value == "" and status:gsub("\n", " ") == "Share one private code per teammate.")
print("dps-meter lobby consent and role tests passed")
