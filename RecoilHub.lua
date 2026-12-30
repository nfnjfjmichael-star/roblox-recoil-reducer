-- Recoil Hub — external Luau recoil remover for Roblox shooters.
-- Run this from any executor / script runner. F1 toggles the panel.
--
-- How it works: every frame while RMB + LMB are held, the camera's pitch and
-- yaw are sampled. Upward pitch change and horizontal yaw change on that frame
-- are each scaled by (1 - pct/100) and written back to the camera, so climb and
-- side kick are scaled or removed while downward recovery and look-down pass
-- through untouched.
-- 0% = the game's own recoil, 100% = climb and side kick flattened.
-- Startup preset: 90% vertical, 90% horizontal.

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
    vPercent = env.RecoilHubPercent or 90,
    hPercent = env.RecoilHubHPercent or 90,
    enabled = true,
    visible = false,
    draggingSlider = nil, -- "v" or "h"
    draggingPanel = false,
}
env.RecoilHubPercent = state.vPercent
env.RecoilHubHPercent = state.hPercent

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

-- ---------------------------------------------------------------- calm green / white palette
local COL_GREEN = Color3.fromRGB(112, 176, 142)
local COL_WHITE = Color3.fromRGB(244, 250, 246)
local COL_MUTED = Color3.fromRGB(162, 192, 175)
local COL_PANEL_TOP = Color3.fromRGB(24, 48, 38)
local COL_PANEL_BOT = Color3.fromRGB(12, 26, 21)
local COL_TRACK = Color3.fromRGB(40, 68, 55)
local COL_INK = Color3.fromRGB(14, 30, 24)

local function calmGradient(parent, rotation)
    local grad = Instance.new("UIGradient")
    grad.Color = ColorSequence.new({
        ColorSequenceKeypoint.new(0, COL_GREEN),
        ColorSequenceKeypoint.new(0.5, Color3.fromRGB(178, 214, 194)),
        ColorSequenceKeypoint.new(1, COL_WHITE),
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
gui.Enabled = state.visible
gui.Parent = parent

local panel = Instance.new("Frame")
panel.Name = "Panel"
panel.Size = UDim2.new(0, 420, 0, 384)
panel.Position = UDim2.new(0.5, -210, 0.5, -192)
panel.BackgroundColor3 = COL_PANEL_BOT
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
    stroke.Color = COL_GREEN
    stroke.Transparency = 0.5
    stroke.Parent = panel
    local wash = Instance.new("UIGradient")
    wash.Color = ColorSequence.new({
        ColorSequenceKeypoint.new(0, COL_PANEL_TOP),
        ColorSequenceKeypoint.new(0.6, Color3.fromRGB(18, 38, 30)),
        ColorSequenceKeypoint.new(1, COL_PANEL_BOT),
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
title.TextColor3 = COL_WHITE
title.Parent = panel
calmGradient(title, 0)

local sub = Instance.new("TextLabel")
sub.Name = "Sub"
sub.BackgroundTransparency = 1
sub.Size = UDim2.new(1, -44, 0, 16)
sub.Position = UDim2.new(0, 22, 0, 52)
sub.Font = Enum.Font.Gotham
sub.Text = "vertical + horizontal recoil  ·  hold RMB + LMB  ·  F1 to toggle"
sub.TextSize = 12
sub.TextXAlignment = Enum.TextXAlignment.Left
sub.TextColor3 = COL_MUTED
sub.Parent = panel

local hideBtn = Instance.new("TextButton")
hideBtn.Name = "Hide"
hideBtn.BackgroundTransparency = 1
hideBtn.Size = UDim2.new(0, 32, 0, 32)
hideBtn.Position = UDim2.new(1, -42, 0, 14)
hideBtn.Font = Enum.Font.GothamBold
hideBtn.Text = "X"
hideBtn.TextSize = 16
hideBtn.TextColor3 = COL_MUTED
hideBtn.AutoButtonColor = false
hideBtn.Parent = panel

local accent = Instance.new("Frame")
accent.Name = "Accent"
accent.Size = UDim2.new(1, -44, 0, 2)
accent.Position = UDim2.new(0, 22, 0, 74)
accent.BorderSizePixel = 0
accent.Parent = panel
calmGradient(accent, 0)

local function makeSlider(name, labelText, hintText, y, zeroText, maxText)
    local label = Instance.new("TextLabel")
    label.Name = name .. "Label"
    label.BackgroundTransparency = 1
    label.Position = UDim2.new(0, 22, 0, y)
    label.Size = UDim2.new(0, 200, 0, 16)
    label.Font = Enum.Font.GothamBold
    label.Text = labelText
    label.TextSize = 12
    label.TextXAlignment = Enum.TextXAlignment.Left
    label.TextColor3 = COL_MUTED
    label.Parent = panel

    local value = Instance.new("TextLabel")
    value.Name = name .. "Value"
    value.BackgroundTransparency = 1
    value.Position = UDim2.new(1, -162, 0, y - 4)
    value.Size = UDim2.new(0, 140, 0, 24)
    value.Font = Enum.Font.GothamBlack
    value.Text = ""
    value.TextSize = 18
    value.TextXAlignment = Enum.TextXAlignment.Right
    value.TextColor3 = COL_WHITE
    value.Parent = panel

    local track = Instance.new("Frame")
    track.Name = name .. "Track"
    track.Position = UDim2.new(0, 30, 0, y + 44)
    track.Size = UDim2.new(1, -60, 0, 8)
    track.BackgroundColor3 = COL_TRACK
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
    fill.BackgroundColor3 = COL_GREEN
    fill.BorderSizePixel = 0
    fill.Parent = track
    do
        local c = Instance.new("UICorner")
        c.CornerRadius = UDim.new(1, 0)
        c.Parent = fill
        calmGradient(fill, 0)
    end

    local knob = Instance.new("Frame")
    knob.Name = "Knob"
    knob.Size = UDim2.new(0, 22, 0, 22)
    knob.AnchorPoint = Vector2.new(0.5, 0.5)
    knob.Position = UDim2.new(0, 0, 0.5, 0)
    knob.BackgroundColor3 = COL_WHITE
    knob.BorderSizePixel = 0
    knob.ZIndex = 3
    knob.Parent = track
    do
        local c = Instance.new("UICorner")
        c.CornerRadius = UDim.new(1, 0)
        c.Parent = knob
        local stroke = Instance.new("UIStroke")
        stroke.Thickness = 1.5
        stroke.Color = COL_GREEN
        stroke.Transparency = 0.35
        stroke.Parent = knob
    end

    local hit = Instance.new("TextButton")
    hit.Name = "TrackHit"
    hit.BackgroundTransparency = 1
    hit.Text = ""
    hit.Size = UDim2.new(1, 0, 0, 36)
    hit.Position = UDim2.new(0, 0, 0.5, -18)
    hit.AnchorPoint = Vector2.new(0, 0)
    hit.ZIndex = 4
    hit.Parent = track

    local hint = Instance.new("TextLabel")
    hint.Name = name .. "Hint"
    hint.BackgroundTransparency = 1
    hint.Position = UDim2.new(0, 22, 0, y + 70)
    hint.Size = UDim2.new(1, -44, 0, 16)
    hint.Font = Enum.Font.Gotham
    hint.Text = hintText
    hint.TextSize = 12
    hint.TextXAlignment = Enum.TextXAlignment.Left
    hint.TextColor3 = COL_MUTED
    hint.Parent = panel

    return {
        track = track,
        hit = hit,
        value = value,
        fill = fill,
        knob = knob,
        zeroText = zeroText,
        maxText = maxText,
    }
end

local vSlider = makeSlider(
    "Vertical", "VERTICAL RECOIL",
    "0% = the game's own climb   ·   100% = climb collapses to a dot",
    88, "full recoil", "dot"
)

local hSlider = makeSlider(
    "Horizontal", "HORIZONTAL RECOIL",
    "0% = the game's own side kick   ·   100% = horizontal kick flattened",
    188, "full sway", "locked"
)

-- status pill (click to arm / pause)
local statusPill = Instance.new("TextButton")
statusPill.Name = "Status"
statusPill.Position = UDim2.new(0, 22, 0, 292)
statusPill.Size = UDim2.new(1, -44, 0, 54)
statusPill.BackgroundColor3 = COL_WHITE
statusPill.BorderSizePixel = 0
statusPill.AutoButtonColor = false
statusPill.Font = Enum.Font.GothamBlack
statusPill.TextSize = 16
statusPill.TextXAlignment = Enum.TextXAlignment.Left
statusPill.TextColor3 = COL_INK
statusPill.Text = ""
statusPill.Parent = panel
do
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, 14)
    c.Parent = statusPill
    calmGradient(statusPill, 0)
    local pad = Instance.new("UIPadding")
    pad.PaddingLeft = UDim.new(0, 18)
    pad.Parent = statusPill
end

local footer = Instance.new("TextLabel")
footer.BackgroundTransparency = 1
footer.Position = UDim2.new(0, 22, 0, 358)
footer.Size = UDim2.new(1, -44, 0, 16)
footer.Font = Enum.Font.Gotham
footer.Text = "F1 shows / hides this panel  ·  F2 or click the bar to arm or pause"
footer.TextSize = 11
footer.TextXAlignment = Enum.TextXAlignment.Left
footer.TextColor3 = COL_MUTED
footer.Parent = panel

-- hide button also flips visible state
hideBtn.MouseEnter:Connect(function()
    hideBtn.TextColor3 = COL_WHITE
end)
hideBtn.MouseLeave:Connect(function()
    hideBtn.TextColor3 = COL_MUTED
end)

-- ---------------------------------------------------------------- slider logic
local function refreshSlider(cfg, pct)
    local v = math.clamp(pct, 0, 100)
    if v == 0 then
        cfg.value.Text = "0% · " .. cfg.zeroText
    elseif v == 100 then
        cfg.value.Text = "100% · " .. cfg.maxText
    else
        cfg.value.Text = tostring(v) .. "%"
    end
    local frac = v / 100
    cfg.fill.Size = UDim2.new(frac, 0, 1, 0)
    cfg.knob.Position = UDim2.new(frac, 0, 0.5, 0)
end

local function refreshGui()
    refreshSlider(vSlider, state.vPercent, "full recoil", "dot")
    refreshSlider(hSlider, state.hPercent, "full sway", "locked")
    if state.enabled then
        statusPill.Text = "ARMED — hold RMB + LMB in the game"
    else
        statusPill.Text = "PAUSED — click to arm"
    end
end

local function setPercentFromMouse(which, mouseX)
    local cfg = (which == "h") and hSlider or vSlider
    local left = cfg.track.AbsolutePosition.X
    local w = cfg.track.AbsoluteSize.X
    if w <= 0 then return end
    local frac = math.clamp((mouseX - left) / w, 0, 1)
    local pct = math.floor(frac * 100 + 0.5)
    if which == "h" then
        state.hPercent = pct
        env.RecoilHubHPercent = pct
    else
        state.vPercent = pct
        env.RecoilHubPercent = pct
    end
    refreshGui()
end

vSlider.hit.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
        state.draggingSlider = "v"
        setPercentFromMouse("v", input.Position.X)
    end
end)

hSlider.hit.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
        state.draggingSlider = "h"
        setPercentFromMouse("h", input.Position.X)
    end
end)

local mouseMoveConn = UserInputService.InputChanged:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
        if state.draggingSlider then
            local mx = (input.UserInputType == Enum.UserInputType.Touch)
                and input.Position.X or UserInputService:GetMouseLocation().X
            setPercentFromMouse(state.draggingSlider, mx)
        elseif state.draggingPanel then
            local p = panel.Position
            panel.Position = UDim2.new(p.X.Scale, p.X.Offset + input.Delta.X, p.Y.Scale, p.Y.Offset + input.Delta.Y)
        end
    end
end)
addCleanup(function() mouseMoveConn:Disconnect() end)

local mouseUpConn = UserInputService.InputEnded:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
        state.draggingSlider = nil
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
    local lastYaw = nil
    local pitchAim = 0.0 -- EMA of the player's deliberate pitch rate
    local yawAim = 0.0   -- EMA of the player's deliberate yaw rate
    local LIMIT = 1.45   -- radians, stay away from the ±π/2 gimbal flip
    local JUMP = 0.6     -- radians, trigger start / respawn / camera cut
    local AIM_SLOW = 0.10 -- fresh impulse is mostly recoil: keep baseline low
    local AIM_FAST = 0.45 -- repeated same-direction motion is deliberate aim

    local function onRender()
        local cam = Workspace.CurrentCamera
        if not cam then
            lastPitch, lastYaw, pitchAim, yawAim = nil, nil, 0.0, 0.0
            return
        end

        local firing = state.enabled and (state.vPercent > 0 or state.hPercent > 0)
            and UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton1)
            and UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton2)

        if not firing then
            lastPitch, lastYaw, pitchAim, yawAim = nil, nil, 0.0, 0.0
            return
        end

        local cf = cam.CFrame
        local rx, ry, rz = cf:ToOrientation()
        local yawDelta = lastYaw and math.atan2(math.sin(ry - lastYaw), math.cos(ry - lastYaw)) or 0

        if math.abs(rx) > LIMIT then
            lastPitch, lastYaw, pitchAim, yawAim = nil, nil, 0.0, 0.0
            return
        end
        if lastPitch == nil or lastYaw == nil
            or math.abs(rx - lastPitch) > JUMP or math.abs(yawDelta) > JUMP then
            -- trigger start, respawn, or a camera cut: re-anchor without touching it
            lastPitch, lastYaw, pitchAim, yawAim = rx, ry, 0.0, 0.0
            return
        end

        local newRx, newRy = rx, ry
        local pitchDelta = rx - lastPitch

        if state.vPercent > 0 then
            local alpha = (pitchDelta > 0 and pitchAim > 0) and AIM_FAST or AIM_SLOW
            pitchAim = pitchAim * (1 - alpha) + math.max(0, pitchDelta) * alpha
            local kick = pitchDelta - pitchAim
            if pitchDelta > 0 and kick > 0 then
                -- sustained look-up rides the baseline through; only the spike gets cut
                newRx = lastPitch + pitchAim + kick * (1 - state.vPercent / 100)
            elseif pitchDelta <= 0 then
                -- downward recovery / look-down passes through
                pitchAim = 0.0
            end
        end

        if state.hPercent > 0 then
            local alpha = (yawDelta * yawAim > 0) and AIM_FAST or AIM_SLOW
            yawAim = yawAim * (1 - alpha) + yawDelta * alpha
            local kick = yawDelta - yawAim
            if kick * yawDelta > 0 then
                newRy = lastYaw + yawAim + kick * (1 - state.hPercent / 100)
            end
        end

        if newRx ~= rx or newRy ~= ry then
            cam.CFrame = CFrame.new(cf.Position) * CFrame.fromOrientation(newRx, newRy, rz)
        end
        lastPitch, lastYaw = newRx, newRy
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
