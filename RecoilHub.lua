-- Recoil Hub — external Luau recoil remover for Roblox shooters.
-- Run this from any executor / script runner. F1 toggles the panel.
--
-- How it works: every frame while RMB + LMB are held, the camera's pitch and
-- yaw change is compared against the mouse delta the player actually moved
-- (gain learned from normal aiming before firing). Only the leftover kick is
-- scaled by (1 - pct/100) and written back to the camera, so deliberate
-- look-up, turn, and downward recovery pass through untouched.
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

local pendX, pendY = 0, 0 -- mouse delta since the last render step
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
        pendX = pendX + input.Delta.X
        pendY = pendY + input.Delta.Y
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
    local lookPitch = nil -- radians per pixel of mouse Y, learned while not firing
    local lookYaw = nil   -- radians per pixel of mouse X, learned while not firing
    local LOOK_DEFAULT = 0.0025
    local LOOK_MIN, LOOK_MAX = 0.0002, 0.02
    local LIMIT = 1.45 -- radians, stay away from the ±π/2 gimbal flip
    local JUMP = 0.6   -- radians, trigger start / respawn / camera cut

    local function onRender()
        local cam = Workspace.CurrentCamera
        if not cam then
            lastPitch, lastYaw = nil, nil
            pendX, pendY = 0, 0
            return
        end

        local mx, my = pendX, pendY
        pendX, pendY = 0, 0

        local firing = state.enabled and (state.vPercent > 0 or state.hPercent > 0)
            and UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton1)
            and UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton2)

        local cf = cam.CFrame
        local rx, ry, rz = cf:ToOrientation()
        local yawDelta = lastYaw and math.atan2(math.sin(ry - lastYaw), math.cos(ry - lastYaw)) or 0
        local pitchDelta = lastPitch and (rx - lastPitch) or 0

        if math.abs(rx) > LIMIT or lastPitch == nil or lastYaw == nil
            or math.abs(pitchDelta) > JUMP or math.abs(yawDelta) > JUMP then
            -- trigger start, respawn, or a camera cut: re-anchor without touching it
            lastPitch, lastYaw = rx, ry
            return
        end

        if not firing then
            -- no recoil on the wire: camera change is pure player input, learn the gain
            local myIntent, mxIntent = -my, -mx
            if myIntent * pitchDelta > 0 and math.abs(my) > 2 then
                local gain = pitchDelta / myIntent
                if gain >= LOOK_MIN and gain <= LOOK_MAX then
                    lookPitch = lookPitch and (lookPitch * 0.9 + gain * 0.1) or gain
                end
            end
            if mxIntent * yawDelta > 0 and math.abs(mx) > 2 then
                local gain = yawDelta / mxIntent
                if gain >= LOOK_MIN and gain <= LOOK_MAX then
                    lookYaw = lookYaw and (lookYaw * 0.9 + gain * 0.1) or gain
                end
            end
            lastPitch, lastYaw = rx, ry
            return
        end

        local gainPitch = lookPitch or LOOK_DEFAULT
        local gainYaw = lookYaw or LOOK_DEFAULT
        local newRx, newRy = rx, ry

        if state.vPercent > 0 then
            -- subtract the look-up the player asked for; only the leftover is recoil
            local pitchKick = pitchDelta - (-my * gainPitch)
            if pitchKick > 0 then
                newRx = rx - pitchKick * (state.vPercent / 100)
            end
        end

        if state.hPercent > 0 then
            local yawKick = yawDelta - (-mx * gainYaw)
            if math.abs(yawKick) > 1e-5 then
                newRy = ry - yawKick * (state.hPercent / 100)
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
