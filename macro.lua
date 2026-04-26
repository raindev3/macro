--[[
    ╔══════════════════════════════════════════╗
    ║         XenoTinyTask  v1.0               ║
    ║   TinyTask-style Macro Recorder/Player   ║
    ║         Designed for Xeno Executor       ║
    ╚══════════════════════════════════════════╝
    
    FEATURES:
      • Record mouse clicks & keyboard inputs
      • Playback with speed multiplier
      • Loop mode with optional repeat count
      • Save / Load macros (writefile / readfile)
      • Hotkeys: F5 = Record  |  F6 = Play  |  F7 = Stop
--]]

local Players            = game:GetService("Players")
local UserInputService   = game:GetService("UserInputService")
local RunService         = game:GetService("RunService")
local TweenService       = game:GetService("TweenService")
local HttpService        = game:GetService("HttpService")

local LocalPlayer        = Players.LocalPlayer
local Mouse              = LocalPlayer:GetMouse()

local State = {
    recording    = false,
    playing      = false,
    macro        = {},
    startTime    = 0,
    playThread   = nil,
    loopEnabled  = false,
    loopCount    = 0,
    loopsDone    = 0,
    speed        = 1.0,
    connections  = {},
    macroName    = "macro1",
}

local function now() return tick() end
local function log(msg) print("[XenoTinyTask] " .. msg) end

local function deepCopy(t)
    local c = {}
    for k, v in pairs(t) do
        c[k] = (type(v) == "table") and deepCopy(v) or v
    end
    return c
end

-- Recording
local function startRecording()
    if State.recording or State.playing then return end
    State.macro     = {}
    State.startTime = now()
    State.recording = true
    log("Recording started ...")

    local c1 = UserInputService.InputBegan:Connect(function(input, gp)
        if not State.recording then return end
        local t = now() - State.startTime
        if input.UserInputType == Enum.UserInputType.MouseButton1 then
            table.insert(State.macro, { time = t, kind = "click", data = { x = Mouse.X, y = Mouse.Y, button = "Left" } })
        elseif input.UserInputType == Enum.UserInputType.MouseButton2 then
            table.insert(State.macro, { time = t, kind = "click", data = { x = Mouse.X, y = Mouse.Y, button = "Right" } })
        elseif input.UserInputType == Enum.UserInputType.Keyboard then
            table.insert(State.macro, { time = t, kind = "keydown", data = { key = input.KeyCode.Name } })
        end
    end)

    local c2 = UserInputService.InputEnded:Connect(function(input, gp)
        if not State.recording then return end
        local t = now() - State.startTime
        if input.UserInputType == Enum.UserInputType.Keyboard then
            table.insert(State.macro, { time = t, kind = "keyup", data = { key = input.KeyCode.Name } })
        end
    end)

    local lastMoveTime = 0
    local c3 = RunService.Heartbeat:Connect(function()
        if not State.recording then return end
        local t = now() - State.startTime
        if t - lastMoveTime >= 0.05 then
            lastMoveTime = t
            table.insert(State.macro, { time = t, kind = "move", data = { x = Mouse.X, y = Mouse.Y } })
        end
    end)

    State.connections = { c1, c2, c3 }
end

local function stopRecording()
    if not State.recording then return end
    State.recording = false
    for _, c in ipairs(State.connections) do c:Disconnect() end
    State.connections = {}
    log(("Recording stopped. %d events captured."):format(#State.macro))
end

-- Playback
local function simulateEvent(event)
    if event.kind == "move" then
        if mousemoveabs then
            mousemoveabs(event.data.x, event.data.y)
        end

    elseif event.kind == "click" then
        if mousemoveabs then
            mousemoveabs(event.data.x, event.data.y)
        end
        if event.data.button == "Left" then
            if mouse1click then mouse1click() end
        elseif event.data.button == "Right" then
            if mouse2click then mouse2click() end
        end

    elseif event.kind == "keydown" then
        local ok, kc = pcall(function() return Enum.KeyCode[event.data.key] end)
        if ok and kc and keypress then keypress(kc.Value) end

    elseif event.kind == "keyup" then
        local ok, kc = pcall(function() return Enum.KeyCode[event.data.key] end)
        if ok and kc and keyrelease then keyrelease(kc.Value) end
    end
end

local function playMacro(statusCallback)
    if State.playing or #State.macro == 0 then return end
    State.playing   = true
    State.loopsDone = 0

    State.playThread = task.spawn(function()
        repeat
            local events    = deepCopy(State.macro)
            local playStart = now()
            local idx       = 1

            while State.playing and idx <= #events do
                local event      = events[idx]
                local targetTime = event.time / State.speed
                local elapsed    = now() - playStart

                if elapsed < targetTime then
                    task.wait(targetTime - elapsed)
                end

                if State.playing then
                    simulateEvent(event)
                end
                idx = idx + 1
            end

            State.loopsDone = State.loopsDone + 1
            if statusCallback then
                statusCallback(("Loop %d done"):format(State.loopsDone))
            end

            local infinite = State.loopCount == 0
            local limitHit = (not infinite) and (State.loopsDone >= State.loopCount)
            if limitHit then break end

        until not State.playing or not State.loopEnabled

        State.playing = false
        if statusCallback then statusCallback("Idle") end
        log("Playback finished.")
    end)
end

local function stopPlayback()
    State.playing = false
    if State.playThread then
        task.cancel(State.playThread)
        State.playThread = nil
    end
    log("Playback stopped.")
end

-- Save / Load
local function saveMacro(name)
    local fname = (name or State.macroName) .. ".json"
    local ok, encoded = pcall(HttpService.JSONEncode, HttpService, State.macro)
    if ok and writefile then
        writefile(fname, encoded)
        log("Macro saved to " .. fname)
        return true
    end
    log("Save failed")
    return false
end

local function loadMacro(name)
    local fname = (name or State.macroName) .. ".json"
    if readfile then
        local ok, raw = pcall(readfile, fname)
        if ok and raw then
            local ok2, decoded = pcall(HttpService.JSONDecode, HttpService, raw)
            if ok2 then
                State.macro = decoded
                log(("Macro loaded: %d events from %s"):format(#State.macro, fname))
                return true
            end
        end
    end
    log("Load failed: " .. fname)
    return false
end

-- GUI
local existing = LocalPlayer.PlayerGui:FindFirstChild("XenoTinyTask")
if existing then existing:Destroy() end

local ScreenGui = Instance.new("ScreenGui")
ScreenGui.Name = "XenoTinyTask"
ScreenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
ScreenGui.ResetOnSpawn = false
ScreenGui.Parent = LocalPlayer.PlayerGui

local Main = Instance.new("Frame")
Main.Name = "Main"
Main.Size = UDim2.new(0, 320, 0, 400)
Main.Position = UDim2.new(0.5, -160, 0.5, -200)
Main.BackgroundColor3 = Color3.fromRGB(18, 18, 24)
Main.BorderSizePixel = 0
Main.ClipsDescendants = true
Main.Parent = ScreenGui

local corner = Instance.new("UICorner")
corner.CornerRadius = UDim.new(0, 10)
corner.Parent = Main

local Shadow = Instance.new("Frame")
Shadow.Size = UDim2.new(1, 16, 1, 16)
Shadow.Position = UDim2.new(0, -8, 0, -8)
Shadow.BackgroundColor3 = Color3.fromRGB(0,0,0)
Shadow.BackgroundTransparency = 0.55
Shadow.BorderSizePixel = 0
Shadow.ZIndex = -1
Shadow.Parent = Main
local sc = Instance.new("UICorner")
sc.CornerRadius = UDim.new(0, 14)
sc.Parent = Shadow

local TitleBar = Instance.new("Frame")
TitleBar.Name = "TitleBar"
TitleBar.Size = UDim2.new(1, 0, 0, 40)
TitleBar.BackgroundColor3 = Color3.fromRGB(26, 26, 36)
TitleBar.BorderSizePixel = 0
TitleBar.Parent = Main

local TitleCorner = Instance.new("UICorner")
TitleCorner.CornerRadius = UDim.new(0, 10)
TitleCorner.Parent = TitleBar

local TitleFix = Instance.new("Frame")
TitleFix.Size = UDim2.new(1, 0, 0.5, 0)
TitleFix.Position = UDim2.new(0, 0, 0.5, 0)
TitleFix.BackgroundColor3 = Color3.fromRGB(26, 26, 36)
TitleFix.BorderSizePixel = 0
TitleFix.Parent = TitleBar

local TitleLabel = Instance.new("TextLabel")
TitleLabel.Text = "⏺  XenoTinyTask"
TitleLabel.Font = Enum.Font.GothamBold
TitleLabel.TextSize = 15
TitleLabel.TextColor3 = Color3.fromRGB(220, 220, 255)
TitleLabel.BackgroundTransparency = 1
TitleLabel.Size = UDim2.new(1, -50, 1, 0)
TitleLabel.Position = UDim2.new(0, 14, 0, 0)
TitleLabel.TextXAlignment = Enum.TextXAlignment.Left
TitleLabel.Parent = TitleBar

local CloseBtn = Instance.new("TextButton")
CloseBtn.Text = "✕"
CloseBtn.Font = Enum.Font.GothamBold
CloseBtn.TextSize = 13
CloseBtn.TextColor3 = Color3.fromRGB(180, 80, 80)
CloseBtn.BackgroundColor3 = Color3.fromRGB(40, 26, 36)
CloseBtn.Size = UDim2.new(0, 28, 0, 22)
CloseBtn.Position = UDim2.new(1, -36, 0.5, -11)
CloseBtn.BorderSizePixel = 0
CloseBtn.Parent = TitleBar
local cc = Instance.new("UICorner")
cc.CornerRadius = UDim.new(0, 6)
cc.Parent = CloseBtn

CloseBtn.MouseButton1Click:Connect(function()
    ScreenGui:Destroy()
end)

local dragging, dragStart, startPos
TitleBar.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 then
        dragging = true
        dragStart = input.Position
        startPos = Main.Position
    end
end)
UserInputService.InputChanged:Connect(function(input)
    if dragging and input.UserInputType == Enum.UserInputType.MouseMovement then
        local delta = input.Position - dragStart
        Main.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X, startPos.Y.Scale, startPos.Y.Offset + delta.Y)
    end
end)
UserInputService.InputEnded:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 then
        dragging = false
    end
end)

local Content = Instance.new("Frame")
Content.Size = UDim2.new(1, 0, 1, -40)
Content.Position = UDim2.new(0, 0, 0, 40)
Content.BackgroundTransparency = 1
Content.Parent = Main

local Pad = Instance.new("UIPadding")
Pad.PaddingLeft = UDim.new(0, 16)
Pad.PaddingRight = UDim.new(0, 16)
Pad.PaddingTop = UDim.new(0, 12)
Pad.PaddingBottom = UDim.new(0, 12)
Pad.Parent = Content

local Layout = Instance.new("UIListLayout")
Layout.SortOrder = Enum.SortOrder.LayoutOrder
Layout.Padding = UDim.new(0, 10)
Layout.Parent = Content

local StatusFrame = Instance.new("Frame")
StatusFrame.Size = UDim2.new(1, 0, 0, 32)
StatusFrame.BackgroundColor3 = Color3.fromRGB(26, 26, 36)
StatusFrame.BorderSizePixel = 0
StatusFrame.LayoutOrder = 1
StatusFrame.Parent = Content
local sf_c = Instance.new("UICorner")
sf_c.CornerRadius = UDim.new(0, 8)
sf_c.Parent = StatusFrame

local StatusDot = Instance.new("Frame")
StatusDot.Size = UDim2.new(0, 10, 0, 10)
StatusDot.Position = UDim2.new(0, 12, 0.5, -5)
StatusDot.BackgroundColor3 = Color3.fromRGB(80, 200, 120)
StatusDot.BorderSizePixel = 0
StatusDot.Parent = StatusFrame
local sd_c = Instance.new("UICorner")
sd_c.CornerRadius = UDim.new(1, 0)
sd_c.Parent = StatusDot

local StatusLabel = Instance.new("TextLabel")
StatusLabel.Text = "Idle"
StatusLabel.Font = Enum.Font.Gotham
StatusLabel.TextSize = 13
StatusLabel.TextColor3 = Color3.fromRGB(200, 200, 220)
StatusLabel.BackgroundTransparency = 1
StatusLabel.Size = UDim2.new(1, -30, 1, 0)
StatusLabel.Position = UDim2.new(0, 30, 0, 0)
StatusLabel.TextXAlignment = Enum.TextXAlignment.Left
StatusLabel.Parent = StatusFrame

local EventCountLabel = Instance.new("TextLabel")
EventCountLabel.Text = "0 events"
EventCountLabel.Font = Enum.Font.Gotham
EventCountLabel.TextSize = 11
EventCountLabel.TextColor3 = Color3.fromRGB(120, 120, 150)
EventCountLabel.BackgroundTransparency = 1
EventCountLabel.Size = UDim2.new(0, 70, 1, 0)
EventCountLabel.Position = UDim2.new(1, -75, 0, 0)
EventCountLabel.TextXAlignment = Enum.TextXAlignment.Right
EventCountLabel.Parent = StatusFrame

local function setStatus(text, dotColor)
    StatusLabel.Text = text
    StatusDot.BackgroundColor3 = dotColor or Color3.fromRGB(80, 200, 120)
    EventCountLabel.Text = #State.macro .. " events"
end

local function makeButton(text, color, order)
    local btn = Instance.new("TextButton")
    btn.Text = text
    btn.Font = Enum.Font.GothamBold
    btn.TextSize = 13
    btn.TextColor3 = Color3.fromRGB(240, 240, 255)
    btn.BackgroundColor3 = color
    btn.Size = UDim2.new(1, 0, 0, 36)
    btn.BorderSizePixel = 0
    btn.LayoutOrder = order
    btn.AutoButtonColor = false
    btn.Parent = Content
    local bc = Instance.new("UICorner")
    bc.CornerRadius = UDim.new(0, 8)
    bc.Parent = btn
    btn.MouseEnter:Connect(function()
        TweenService:Create(btn, TweenInfo.new(0.15), { BackgroundColor3 = color:Lerp(Color3.new(1,1,1), 0.12) }):Play()
    end)
    btn.MouseLeave:Connect(function()
        TweenService:Create(btn, TweenInfo.new(0.15), { BackgroundColor3 = color }):Play()
    end)
    return btn
end

local RecBtn  = makeButton("⏺  Record  (F5)", Color3.fromRGB(200, 55, 55), 2)
local PlayBtn = makeButton("▶  Play  (F6)",    Color3.fromRGB(55, 160, 90), 3)
local ClearBtn = makeButton("🗑  Clear Macro",  Color3.fromRGB(60, 60, 80),  4)

RecBtn.MouseButton1Click:Connect(function()
    if State.recording then
        stopRecording()
        setStatus("Idle", Color3.fromRGB(80, 200, 120))
        RecBtn.Text = "⏺  Record  (F5)"
    elseif not State.playing then
        startRecording()
        setStatus("● Recording ...", Color3.fromRGB(220, 60, 60))
        RecBtn.Text = "⏹  Stop Recording"
    end
end)

PlayBtn.MouseButton1Click:Connect(function()
    if State.playing then
        stopPlayback()
        setStatus("Idle", Color3.fromRGB(80, 200, 120))
        PlayBtn.Text = "▶  Play  (F6)"
    elseif not State.recording then
        if #State.macro == 0 then
            setStatus("No macro recorded!", Color3.fromRGB(200, 160, 40))
            return
        end
        PlayBtn.Text = "⏹  Stop Playback"
        setStatus("▶ Playing ...", Color3.fromRGB(55, 200, 100))
        playMacro(function(msg)
            setStatus(msg == "Idle" and "Idle" or ("▶ " .. msg),
                      msg == "Idle" and Color3.fromRGB(80, 200, 120) or Color3.fromRGB(55, 200, 100))
            if msg == "Idle" then PlayBtn.Text = "▶  Play  (F6)" end
        end)
    end
end)

ClearBtn.MouseButton1Click:Connect(function()
    stopRecording()
    stopPlayback()
    State.macro = {}
    setStatus("Macro cleared", Color3.fromRGB(120, 120, 160))
    RecBtn.Text  = "⏺  Record  (F5)"
    PlayBtn.Text = "▶  Play  (F6)"
end)

local Div = Instance.new("Frame")
Div.Size = UDim2.new(1, 0, 0, 1)
Div.BackgroundColor3 = Color3.fromRGB(40, 40, 58)
Div.BorderSizePixel = 0
Div.LayoutOrder = 5
Div.Parent = Content

local SpeedRow = Instance.new("Frame")
SpeedRow.Size = UDim2.new(1, 0, 0, 28)
SpeedRow.BackgroundTransparency = 1
SpeedRow.LayoutOrder = 6
SpeedRow.Parent = Content
local SpeedLayout = Instance.new("UIListLayout")
SpeedLayout.FillDirection = Enum.FillDirection.Horizontal
SpeedLayout.VerticalAlignment = Enum.VerticalAlignment.Center
SpeedLayout.Padding = UDim.new(0, 8)
SpeedLayout.Parent = SpeedRow

local SpeedLbl = Instance.new("TextLabel")
SpeedLbl.Text = "Speed:"
SpeedLbl.Font = Enum.Font.Gotham
SpeedLbl.TextSize = 12
SpeedLbl.TextColor3 = Color3.fromRGB(160, 160, 190)
SpeedLbl.BackgroundTransparency = 1
SpeedLbl.Size = UDim2.new(0, 50, 1, 0)
SpeedLbl.TextXAlignment = Enum.TextXAlignment.Left
SpeedLbl.Parent = SpeedRow

local function makeSmallBtn(label, w, parent)
    local b = Instance.new("TextButton")
    b.Text = label
    b.Font = Enum.Font.GothamBold
    b.TextSize = 11
    b.TextColor3 = Color3.fromRGB(200, 200, 230)
    b.BackgroundColor3 = Color3.fromRGB(35, 35, 50)
    b.Size = UDim2.new(0, w, 0, 24)
    b.BorderSizePixel = 0
    b.Parent = parent
    local bc = Instance.new("UICorner")
    bc.CornerRadius = UDim.new(0, 6)
    bc.Parent = b
    return b
end

local SpeedDown = makeSmallBtn("−", 26, SpeedRow)
local SpeedValLbl = Instance.new("TextLabel")
SpeedValLbl.Text = "1.0×"
SpeedValLbl.Font = Enum.Font.GothamBold
SpeedValLbl.TextSize = 12
SpeedValLbl.TextColor3 = Color3.fromRGB(200, 200, 255)
SpeedValLbl.BackgroundTransparency = 1
SpeedValLbl.Size = UDim2.new(0, 38, 1, 0)
SpeedValLbl.TextXAlignment = Enum.TextXAlignment.Center
SpeedValLbl.Parent = SpeedRow
local SpeedUp = makeSmallBtn("+", 26, SpeedRow)

local speedSteps = { 0.25, 0.5, 0.75, 1.0, 1.5, 2.0, 3.0, 5.0 }
local speedIdx = 4
local function updateSpeed()
    State.speed = speedSteps[speedIdx]
    SpeedValLbl.Text = State.speed .. "×"
end
SpeedDown.MouseButton1Click:Connect(function() speedIdx = math.max(1, speedIdx - 1); updateSpeed() end)
SpeedUp.MouseButton1Click:Connect(function()   speedIdx = math.min(#speedSteps, speedIdx + 1); updateSpeed() end)

local LoopRow = Instance.new("Frame")
LoopRow.Size = UDim2.new(1, 0, 0, 28)
LoopRow.BackgroundTransparency = 1
LoopRow.LayoutOrder = 7
LoopRow.Parent = Content
local LoopLayout = Instance.new("UIListLayout")
LoopLayout.FillDirection = Enum.FillDirection.Horizontal
LoopLayout.VerticalAlignment = Enum.VerticalAlignment.Center
LoopLayout.Padding = UDim.new(0, 8)
LoopLayout.Parent = LoopRow

local LoopToggle = Instance.new("TextButton")
LoopToggle.Text = "[ ] Loop"
LoopToggle.Font = Enum.Font.Gotham
LoopToggle.TextSize = 12
LoopToggle.TextColor3 = Color3.fromRGB(160, 160, 190)
LoopToggle.BackgroundTransparency = 1
LoopToggle.Size = UDim2.new(0, 70, 1, 0)
LoopToggle.TextXAlignment = Enum.TextXAlignment.Left
LoopToggle.Parent = LoopRow

local LoopDown = makeSmallBtn("−", 26, LoopRow)
local LoopValLbl = Instance.new("TextLabel")
LoopValLbl.Text = "∞"
LoopValLbl.Font = Enum.Font.GothamBold
LoopValLbl.TextSize = 13
LoopValLbl.TextColor3 = Color3.fromRGB(160, 160, 200)
LoopValLbl.BackgroundTransparency = 1
LoopValLbl.Size = UDim2.new(0, 38, 1, 0)
LoopValLbl.TextXAlignment = Enum.TextXAlignment.Center
LoopValLbl.Parent = LoopRow
local LoopUp = makeSmallBtn("+", 26, LoopRow)

local loopCounts = { 0, 2, 3, 5, 10, 25, 50, 100 }
local loopIdx = 1
local function updateLoop()
    State.loopCount = loopCounts[loopIdx]
    State.loopEnabled = true
    LoopValLbl.Text = (State.loopCount == 0) and "∞" or tostring(State.loopCount)
end
LoopDown.MouseButton1Click:Connect(function() loopIdx = math.max(1, loopIdx - 1); updateLoop() end)
LoopUp.MouseButton1Click:Connect(function()   loopIdx = math.min(#loopCounts, loopIdx + 1); updateLoop() end)
LoopToggle.MouseButton1Click:Connect(function()
    State.loopEnabled = not State.loopEnabled
    LoopToggle.Text = State.loopEnabled and "[✓] Loop" or "[ ] Loop"
    LoopToggle.TextColor3 = State.loopEnabled and Color3.fromRGB(100, 220, 140) or Color3.fromRGB(160, 160, 190)
end)

local Div2 = Instance.new("Frame")
Div2.Size = UDim2.new(1, 0, 0, 1)
Div2.BackgroundColor3 = Color3.fromRGB(40, 40, 58)
Div2.BorderSizePixel = 0
Div2.LayoutOrder = 8
Div2.Parent = Content

local SaveRow = Instance.new("Frame")
SaveRow.Size = UDim2.new(1, 0, 0, 36)
SaveRow.BackgroundTransparency = 1
SaveRow.LayoutOrder = 9
SaveRow.Parent = Content
local SaveLayout = Instance.new("UIListLayout")
SaveLayout.FillDirection = Enum.FillDirection.Horizontal
SaveLayout.VerticalAlignment = Enum.VerticalAlignment.Center
SaveLayout.Padding = UDim.new(0, 8)
SaveLayout.Parent = SaveRow

local NameBox = Instance.new("TextBox")
NameBox.PlaceholderText = "macro name"
NameBox.Text = "macro1"
NameBox.Font = Enum.Font.Gotham
NameBox.TextSize = 12
NameBox.TextColor3 = Color3.fromRGB(200, 200, 230)
NameBox.PlaceholderColor3 = Color3.fromRGB(90, 90, 110)
NameBox.BackgroundColor3 = Color3.fromRGB(26, 26, 40)
NameBox.BorderSizePixel = 0
NameBox.ClearTextOnFocus = false
NameBox.Size = UDim2.new(0, 100, 0, 30)
NameBox.Parent = SaveRow
local nb_c = Instance.new("UICorner")
nb_c.CornerRadius = UDim.new(0, 6)
nb_c.Parent = NameBox
NameBox:GetPropertyChangedSignal("Text"):Connect(function() State.macroName = NameBox.Text end)

local function makeActionBtn(label, color, w)
    local b = Instance.new("TextButton")
    b.Text = label
    b.Font = Enum.Font.GothamBold
    b.TextSize = 12
    b.TextColor3 = Color3.fromRGB(240, 240, 255)
    b.BackgroundColor3 = color
    b.Size = UDim2.new(0, w, 0, 30)
    b.BorderSizePixel = 0
    b.Parent = SaveRow
    local bc = Instance.new("UICorner")
    bc.CornerRadius = UDim.new(0, 6)
    bc.Parent = b
    return b
end

local SaveBtn = makeActionBtn("💾 Save", Color3.fromRGB(50, 100, 180), 60)
local LoadBtn = makeActionBtn("📂 Load", Color3.fromRGB(80, 60, 140), 60)

SaveBtn.MouseButton1Click:Connect(function()
    local ok = saveMacro(State.macroName)
    setStatus(ok and ("Saved: " .. State.macroName) or "Save failed!", ok and Color3.fromRGB(80, 200, 120) or Color3.fromRGB(200, 80, 80))
end)
LoadBtn.MouseButton1Click:Connect(function()
    local ok = loadMacro(State.macroName)
    setStatus(ok and ("Loaded: " .. State.macroName .. " (" .. #State.macro .. " events)") or "Load failed!",
              ok and Color3.fromRGB(80, 200, 120) or Color3.fromRGB(200, 80, 80))
end)

-- Hotkeys
UserInputService.InputBegan:Connect(function(input, gp)
    if gp then return end
    if input.KeyCode == Enum.KeyCode.F5 then
        if State.recording then
            stopRecording()
            setStatus("Idle", Color3.fromRGB(80, 200, 120))
            RecBtn.Text = "⏺  Record  (F5)"
        elseif not State.playing then
            startRecording()
            setStatus("● Recording ...", Color3.fromRGB(220, 60, 60))
            RecBtn.Text = "⏹  Stop Recording"
        end
    elseif input.KeyCode == Enum.KeyCode.F6 then
        if State.playing then
            stopPlayback()
            setStatus("Idle", Color3.fromRGB(80, 200, 120))
            PlayBtn.Text = "▶  Play  (F6)"
        elseif not State.recording then
            if #State.macro == 0 then return end
            PlayBtn.Text = "⏹  Stop Playback"
            setStatus("▶ Playing ...", Color3.fromRGB(55, 200, 100))
            playMacro(function(msg)
                setStatus(msg == "Idle" and "Idle" or ("▶ " .. msg),
                          msg == "Idle" and Color3.fromRGB(80, 200, 120) or Color3.fromRGB(55, 200, 100))
                if msg == "Idle" then PlayBtn.Text = "▶  Play  (F6)" end
            end)
        end
    elseif input.KeyCode == Enum.KeyCode.F7 then
        stopRecording()
        stopPlayback()
        setStatus("Stopped (F7)", Color3.fromRGB(120, 120, 160))
        RecBtn.Text  = "⏺  Record  (F5)"
        PlayBtn.Text = "▶  Play  (F6)"
    end
end)

Main.BackgroundTransparency = 1
TweenService:Create(Main, TweenInfo.new(0.35, Enum.EasingStyle.Quad), { BackgroundTransparency = 0 }):Play()

log("XenoTinyTask loaded. F5=Record | F6=Play | F7=Stop")
setStatus("Ready — F5 to record", Color3.fromRGB(80, 200, 120))