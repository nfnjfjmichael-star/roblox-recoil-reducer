-- Recoil Hub — external Luau recoil remover for Roblox shooters.
-- Run this from any executor / script runner. F1 toggles the sunset panel.
--
-- How it works: every frame while RMB + LMB are held, the camera's pitch is
-- sampled. Upward pitch change on that frame is multiplied by (1 - pct/100)
-- and written back to the camera, so recoil climb is scaled or removed while
-- downward recovery and look-down pass through untouched.
-- 0% = the game's own recoil, 100% = climb collapses to a dot.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local env = (getgenv and getgenv()) or _G

-- re-execution guard: clean the previous instance first
if env.RecoilHubCleanup then
    pcall(env.RecoilHubCleanup)
end

local state = {
    percent = env.RecoilHubPercent or 50,
    enabled = true,
    visible = true,
    draggingSlider = false,
    draggingPanel = false,
    dragOffset = Vector2.new(0, 0),
}
env.RecoilHubPercent = state.percent

local camConn = nil
local cleanupFns = {}

local function addCleanup(fn)
    table.insert(cleanupFns, fn)
end

-- ---------------------------------------------------------------- GUI parent
local parent = nil
do
    local ok, res = pcall(function()
        if gethui then return gethui() end
        return nil
    end)
    if ok and res then
        parent = res
    else
        local ok2, res2 = pcall(function()
            return Players.LocalPlayer:WaitForChild("PlayerGui")
        end)
        if ok2 and res2 then parent = res2 end
    end
end
if not parent then
    warn("Recoil Hub: no GUI parent available (run this in an executor)")
    return
end

-- ---------------------------------------------------------------- sunset GUI
local COL_YELLOW = Color3.fromRGB(255, 216, 88)
local COL_PINK = Color3.fromRGB(255, 92, 158)
local COL_PURPLE = Color3.fromRGB(156, 96, 255)

local function sunsetGradient(parent, rotation)
    local grad = Instance.new("UIGradient")
    grad.Color = ColorSequence.new({
        ColorSequenceKeypoint.new(0, COL_YELLOW),
        ColorSequenceKeypoint.new(0.5, COL_PINK),
        ColorSequenceKeypoint.new(1, COL_PURPLE),
    })
    grad.Rotation = rotation or 0
    grad.Parent = parent
    return grad
end

local gui = Instance.new("ScreenGui")
gui.Name = "RecoilHub"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.DisplayOrder = 999
gui.Parent = parent

local panel = Instance.new("Frame")
panel.Name = "Panel"
panel.Size = UDim2.new(0, 420, 0, 300)
panel.Position = UDim2.new(0.5, -210, 0.5, -150)
panel.BackgroundColor3 = Color3.fromRGB(22, 14, 34)
panel.BackgroundTransparency = 0.04
panel.BorderSizePixel = 0
panel.Active = true
panel.Parent = gui
do
    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, 16)
    corner.Parent = panel
    local stroke = Instance.new("UIStroke")
    stroke.Thickness = 1.5
    stroke.Color = COL_PINK
    stroke.Transparency = 0.35
    stroke.Parent = panel
    -- faint sunset wash over the dark panel
    local wash = Instance.new("UIGradient")
    wash.Color = ColorSequence.new({
        ColorSequenceKeypoint.new(0, Color3.fromRGB(70, 32, 96)),
        ColorSequenceKeypoint.new(0.5, Color3.fromRGB(52, 20, 62)),
        ColorSequenceKeypoint.new(1, Color3.fromRGB(18, 12, 28)),
    })
    wash.Rotation = 90
    wash.Parent = panel
end

-- title, gradient text
local title = Instance.new("TextLabel")
title.Name = "Title"
title.BackgroundTransparency = 1
title.Size = UDim2.new(0, 260, 0, 38)
title.Position = UDim2.new(0, 22, 0, 14)
title.Font = Enum.Font.GothamBlack
title.Text = "RECOIL HUB"
title.TextSize = 26
title.TextXAlignment = Enum.TextXAlignment.Left
title.TextColor3 = Color3.fromRGB(255, 255, 255)
title.Parent = panel
sunsetGradient(title, 0)

local sub = Instance.new("TextLabel")
sub.Name = "Sub"
sub.BackgroundTransparency = 1
sub.Size = UDim2.new(1, -44, 0, 16)
sub.Position = UDim2.new(0, 22, 0, 52)
sub.Font = Enum.Font.Gotham
sub.Text = "external recoil remover  ·  hold RMB + LMB  ·  F1 to toggle"
sub.TextSize = 12
sub.TextXAlignment = Enum.TextXAlignment.Left
sub.TextColor3 = Color3.fromRGB(176, 160, 198)
sub.Parent = panel

local hideBtn = Instance.new("TextButton")
hideBtn.Name = "Hide"
hideBtn.BackgroundTransparency = 1
hideBtn.Size = UDim2.new(0, 32, 0, 32)
hideBtn.Position = UDim2.new(1, -42, 0, 14)
hideBtn.Font = Enum.Font.GothamBold
hideBtn.Text = "X"
hideBtn.TextSize = 16
hideBtn.TextColor3 = Color3.fromRGB(176, 160, 198)
hideBtn.AutoButtonColor = false
hideBtn.Parent = panel

local accent = Instance.new("Frame")
accent.Name = "Accent"
accent.Size = UDim2.new(1, -44, 0, 2)
accent.Position = UDim2.new(0, 22, 0, 74)
accent.BorderSizePixel = 0
accent.Parent = panel
sunsetGradient(accent, 0)

-- reduction label + value
local pctLabel = Instance.new("TextLabel")
pctLabel.BackgroundTransparency = 1
pctLabel.Position = UDim2.new(0, 22, 0, 88)
pctLabel.Size = UDim2.new(0, 180, 0, 16)
pctLabel.Font = Enum.Font.GothamBold
pctLabel.Text = "RECOIL REDUCTION"
pctLabel.TextSize = 12
pctLabel.TextXAlignment = Enum.TextXAlignment.Left
pctLabel.TextColor3 = Color3.fromRGB(176, 160, 198)
pctLabel.Parent = panel

local pctValue = Instance.new("TextLabel")
pctValue.BackgroundTransparency = 1
pctValue.Position = UDim2.new(1, -162, 0, 84)
pctValue.Size = UDim2.new(0, 140, 0, 24)
pctValue.Font = Enum.Font.GothamBlack
pctValue.Text = ""
pctValue.TextSize = 18
pctValue.TextXAlignment = Enum.TextXAlignment.Right
pctValue.TextColor3 = Color3.fromRGB(255, 255, 255)
pctValue.Parent = panel
sunsetGradient(pctValue, 0)

-- slider
local track = Instance.new("Frame")
track.Name = "Track"
track.Position = UDim2.new(0, 30, 0, 132)
track.Size = UDim2.new(1, -60, 0, 8)
track.BackgroundColor3 = Color3.fromRGB(62, 46, 84)
track.BorderSizePixel = 0
track.Parent = panel
do
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(1, 0)
    c.Parent = track
end

local fill = Instance.new("Frame")
fill.Name = "Fill"
fill.Size = UDim2.new(0, 0, 1, 0)
fill.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
fill.BorderSizePixel = 0
fill.Parent = track
do
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(1, 0)
    c.Parent = fill
    sunsetGradient(fill, 0)
end

local knob = Instance.new("Frame")
knob.Name = "Knob"
knob.Size = UDim2.new(0, 22, 0, 22)
knob.AnchorPoint = Vector2.new(0.5, 0.5)
knob.Position = UDim2.new(0, 0, 0.5, 0)
knob.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
knob.BorderSizePixel = 0
knob.ZIndex = 3
knob.Parent = track
do
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(1, 0)
    c.Parent = knob
    local g = sunsetGradient(knob, 0)
    g.Parent = knob
end

local trackHit = Instance.new("TextButton")
trackHit.Name = "TrackHit"
trackHit.BackgroundTransparency = 1
trackHit.Text = ""
trackHit.Size = UDim2.new(1, 0, 0, 36)
trackHit.Position = UDim2.new(0, 0, 0.5, -18)
trackHit.AnchorPoint = Vector2.new(0, 0)
trackHit.ZIndex = 4
trackHit.Parent = track

local hint = Instance.new("TextLabel")
hint.BackgroundTransparency = 1
hint.Position = UDim2.new(0, 22, 0, 158)
hint.Size = UDim2.new(1, -44, 0, 16)
hint.Font = Enum.Font.Gotham
hint.Text = "0% = the game's own recoil   ·   100% = climb collapses to a dot"
hint.TextSize = 12
hint.TextXAlignment = Enum.TextXAlignment.Left
hint.TextColor3 = Color3.fromRGB(176, 160, 198)
hint.Parent = panel

-- status pill (click to arm / pause)
local statusPill = Instance.new("TextButton")
statusPill.Name = "Status"
statusPill.Position = UDim2.new(0, 22, 0, 196)
statusPill.Size = UDim2.new(1, -44, 0, 54)
statusPill.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
statusPill.BorderSizePixel = 0
statusPill.AutoButtonColor = false
statusPill.Font = Enum.Font.GothamBlack
statusPill.TextSize = 16
statusPill.TextXAlignment = Enum.TextXAlignment.Left
statusPill.TextColor3 = Color3.fromRGB(22, 12, 32)
statusPill.Text = ""
statusPill.Parent = panel
do
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, 14)
    c.Parent = statusPill
    local g = sunsetGradient(statusPill, 0)
    g.Name = "Gradient"
    local pad = Instance.new("UIPadding")
    pad.PaddingLeft = UDim.new(0, 18)
    pad.Parent = statusPill
end

local footer = Instance.new("TextLabel")
footer.BackgroundTransparency = 1
footer.Position = UDim2.new(0, 22, 0, 262)
footer.Size = UDim2.new(1, -44, 0, 16)
footer.Font = Enum.Font.Gotham
footer.Text = "F1 shows / hides this panel  ·  click the bar to arm or pause"
footer.TextSize = 11
footer.TextXAlignment = Enum.TextXAlignment.Left
footer.TextColor3 = Color3.fromRGB(150, 134, 172)
footer.Parent = panel

-- hide button also flips visible state
hideBtn.MouseEnter:Connect(function()
    hideBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
end)
hideBtn.MouseLeave:Connect(function()
    hideBtn.TextColor3 = Color3.fromRGB(176, 160, 198)
end)

-- ---------------------------------------------------------------- slider logic
local function refreshGui()
    local pct = math.clamp(state.percent, 0, 100)
    pctValue.Text = (pct == 0 and "0% · full recoil") or (pct == 100 and "100% · dot") or (tostring(pct) .. "%")
    local frac = pct / 100
    local w = track.AbsoluteSize.X
    local h = track.AbsoluteSize.Y
    fill.Size = UDim2.new(frac, 0, 1, 0)
    knob.Position = UDim2.new(frac, 0, 0.5, 0)
    if not state.enabled then
        statusPill.Text = "PAUSED — click to arm"
    else
        statusPill.Text = "ARMED — hold RMB + LMB in the game"
    end
end

local function setPercentFromMouse(mouseX)
    local left = track.AbsolutePosition.X
    local w = track.AbsoluteSize.X
    if w <= 0 then return end
    local frac = (mouseX - left) / w
    frac = math.clamp(frac, 0, 1)
    state.percent = math.floor(frac * 100 + 0.5)
    env.RecoilHubPercent = state.percent
    refreshGui()
end

trackHit.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
        state.draggingSlider = true
        setPercentFromMouse(input.Position.X)
    end
end)

local mouseMoveConn = UserInputService.InputChanged:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
        if state.draggingSlider then
            setPercentFromMouse(UserInputService:GetMouseLocation().X)
        elseif state.draggingPanel then
            local p = panel.Position
            panel.Position = UDim2.new(p.X.Scale, p.X.Offset + input.Delta.X, p.Y.Scale, p.Y.Offset + input.Delta.Y)
        end
    end
end)
addCleanup(function() mouseMoveConn:Disconnect() end)

local mouseUpConn = UserInputService.InputEnded:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
        state.draggingSlider = false
        state.draggingPanel = false
    end
end)
addCleanup(function() mouseUpConn:Disconnect() end)

statusPill.MouseButton1Click:Connect(function()
    state.enabled = not state.enabled
    refreshGui()
end)

hideBtn.MouseButton1Click:Connect(function()
    state.visible = false
    gui.Enabled = false
end)

-- panel drag from the header area
local headerHit = Instance.new("TextButton")
headerHit.Name = "HeaderHit"
headerHit.BackgroundTransparency = 1
headerHit.Text = ""
headerHit.Size = UDim2.new(1, -80, 0, 74)
headerHit.Position = UDim2.new(0, 0, 0, 0)
headerHit.ZIndex = 1
headerHit.Parent = panel
headerHit.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 then
        state.draggingPanel = true
    end
end)

-- ---------------------------------------------------------------- F1 / F2
local keyConn = UserInputService.InputBegan:Connect(function(input, gameProcessed)
    if input.KeyCode == Enum.KeyCode.F1 then
        state.visible = not state.visible
        gui.Enabled = state.visible
    elseif input.KeyCode == Enum.KeyCode.F2 then
        state.enabled = not state.enabled
        refreshGui()
    end
end)
addCleanup(function() keyConn:Disconnect() end)

-- ---------------------------------------------------------------- recoil suppression
do
    local lastPitch = nil
    local LIMIT = 1.45 -- radians, stay away from the ±π/2 gimbal flip

    local function onRender()
        local cam = Workspace.CurrentCamera
        if not cam then
            lastPitch = nil
            return
        end

        local firing = state.enabled and state.percent > 0
            and UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton1)
            and UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton2)

        if not firing then
            lastPitch = nil
            return
        end

        local cf = cam.CFrame
        local rx, ry, rz = cf:ToOrientation()
        if math.abs(rx) > LIMIT then
            lastPitch = nil
            return
        end
        if lastPitch == nil or math.abs(rx - lastPitch) > 0.6 then
            -- trigger start, respawn, or a camera cut: re-anchor without touching it
            lastPitch = rx
            return
        end

        local delta = rx - lastPitch
        if delta > 0 then
            -- upward pitch change = recoil climb (or look-up): scale it
            local keep = delta * (1 - state.percent / 100)
            local newRx = rx - (delta - keep)
            cam.CFrame = CFrame.new(cf.Position) * CFrame.fromOrientation(newRx, ry, rz)
            lastPitch = newRx
        else
            -- downward recovery / look-down passes through
            lastPitch = rx
        end
    end

    RunService:BindToRenderStep("RecoilHubCamera", Enum.RenderPriority.Camera.Value + 1, onRender)
    addCleanup(function() pcall(function() RunService:UnbindFromRenderStep("RecoilHubCamera") end) end)
end

-- ---------------------------------------------------------------- cleanup hook
env.RecoilHubCleanup = function()
    for _, fn in ipairs(cleanupFns) do
        pcall(fn)
    end
    cleanupFns = {}
    pcall(function() gui:Destroy() end)
    env.RecoilHubCleanup = nil
end

refreshGui()
