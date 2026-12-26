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

function StaticFindObject(path)
    return widget({ path = path })
end
function StaticConstructObject(class)
    local function noOp() end
    assert(not class.path:match("Border$"))
    if class.path:match("CheckBox$") then
        return widget({
            WidgetStyle = {},
            SetContent = function(self, text)
                buttons[text.value] = self
            end,
            SetIsEnabled = function(self, enabled) self.enabled = enabled end,
            GetIsEnabled = function(self) return self.enabled end,
            SetIsChecked = function(self, checked) self.checked = checked end,
            IsChecked = function(self) return self.checked or false end,
        })
    end
    if class.path:match("EditableTextBox$") then
        entry = widget({
            SetHintText = noOp, SetForegroundColor = noOp,
            SetIsReadOnly = function(self, value) self.readonly = value end,
            SetText = function(self, value) self.value = value end,
            GetText = function(self) return { ToString = function() return self.value or "" end } end,
        })
        return entry
    end
    return widget({
        Font = {},
        SetFont = function(_, font) assert(font.OutlineSettings.OutlineSize == 2) end,
        SetColorAndOpacity = noOp,
        SetVisibility = function(_, visibility) panelVisibility = visibility end,
        SetText = function(self, value) self.value = value; status = value end,
        AddChildToVerticalBox = slot, AddChildToGrid = slot,
        RemoveFromParent = function() removed = removed + 1 end,
    })
end

local menu = widget({
    NumPlayers = 2,
    IsVisible = function() return true end,
    IsInViewport = function() return inLobby end,
    WidgetTree = widget({}),
    GetOwningPlayer = function() return widget({ HasAuthority = function() return hosting end }) end,
    CanvasPanel_Main = widget({
        IsVisible = function() return true end,
        AddChildToCanvas = function() attached = attached + 1; return slot() end,
    }),
})
function FindAllOf(class) assert(class == "WBP_MainMenu_C"); return { menu } end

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
local optedIn = dofile("mods/seedeeps/Scripts/seedeeps_lobby.lua").start("", "")
menu.NumPlayers = 3
timer()
assert(attached == 1 and launches == 1 and entry.readonly)
setState(1, "idle")
local box = buttons["Share co-op stats"]
assert(box.enabled and not box.checked and not optedIn() and not consent and not request)
assert(not buttons["Create code"].enabled and not buttons.Join.enabled)

box.checked = true
timer()
assert(optedIn() and consent == token .. " 3 host\n")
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
setState(4, "cancelled")

hosting = false
setState(5, "idle")
box.checked = true
timer()
assert(consent == token .. " 3 guest\n" and buttons.Join.enabled and not buttons["Create code"].enabled)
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
box = buttons["Share co-op stats"]
assert(not optedIn() and not box.checked and not consent)
setState(7, "offer", invite, 99)
assert(not box.enabled and not buttons["Copy code"].enabled)
print("seedeeps lobby consent and role tests passed")

