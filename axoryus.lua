-- axoryus v2750 — single-file Blox Fruits script
-- Target: Arceus X (Android), low-end devices
-- Fixes: config merge, hide/show, double-load guard, fallback scan, post-tween check

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local HttpService = game:GetService("HttpService")
local VirtualUser = game:GetService("VirtualUser")
local LP = Players.LocalPlayer
local CONFIG_PATH = "axoryus_config.json"
local VERSION = "2750"

if getgenv and getgenv()._axoryus_loaded then
    warn("[axoryus] already loaded, skipping")
    return
end
if getgenv then getgenv()._axoryus_loaded = true end

local SCAN_INTERVAL = 1.5
local SCAN_RADIUS = 250
local COLLECT_COOLDOWN = 2
local TWEEN_TIME = 1.2

local DEFAULT_STATE = {
    collect = { fruit=false, chest=false, berry=false, money=false, material=false },
    radius = 150,
    cooldown = COLLECT_COOLDOWN,
    timeLimit = 30,
    esp = { fruit=false, chest=false },
    antiAfk = true,
    farm = { enabled=false, quest=false, mobName="" },
}

local function deepMerge(dst, src)
    for k, v in pairs(src) do
        if type(v) == "table" and type(dst[k]) == "table" then
            deepMerge(dst[k], v)
        else
            dst[k] = v
        end
    end
end

local state = {}
deepMerge(state, DEFAULT_STATE)

local function splitPath(s)
    local t = {}
    if type(s) ~= "string" then return t end
    for part in string.gmatch(s, "[^%.]+") do table.insert(t, part) end
    return t
end

do
    local ok, data = pcall(function()
        if isfile and isfile(CONFIG_PATH) then
            return HttpService:JSONDecode(readfile(CONFIG_PATH))
        end
    end)
    if ok and type(data) == "table" then
        deepMerge(state, data)
    end
end

local function saveConfig()
    pcall(function()
        if writefile then
            writefile(CONFIG_PATH, HttpService:JSONEncode(state))
        end
    end)
end

local function setKey(path, value)
    local parts = splitPath(path)
    if #parts == 0 then return end
    local cur = state
    for i = 1, #parts - 1 do
        if type(cur[parts[i]]) ~= "table" then cur[parts[i]] = {} end
        cur = cur[parts[i]]
    end
    cur[parts[#parts]] = value
    saveConfig()
end

local function getGuiParent()
    local ok, cg = pcall(function() return game:GetService("CoreGui") end)
    if ok and cg then
        local ok2 = pcall(function() cg.Name = cg.Name end)
        if ok2 then return cg end
    end
    return LP:WaitForChild("PlayerGui")
end

local guiParent = getGuiParent()
local sg

do
    sg = Instance.new("ScreenGui")
    sg.Name = "axoryus"
    sg.ResetOnSpawn = false
    sg.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    sg.Parent = guiParent

    local frame = Instance.new("Frame")
    frame.Name = "Main"
    frame.Size = UDim2.fromOffset(340, 380)
    frame.Position = UDim2.new(0.5, -170, 0.5, -190)
    frame.BackgroundColor3 = Color3.fromRGB(25, 25, 35)
    frame.BorderSizePixel = 0
    frame.Active = true
    frame.Parent = sg

    do
        local dragging, dragStart, startPos
        frame.InputBegan:Connect(function(input)
            if input.UserInputType == Enum.UserInputType.MouseButton1
                or input.UserInputType == Enum.UserInputType.Touch then
                dragging = true
                dragStart = input.Position
                startPos = frame.Position
                input.Changed:Connect(function()
                    if input.UserInputState == Enum.UserInputState.End then
                        dragging = false
                    end
                end)
            end
        end)
        frame.InputChanged:Connect(function(input)
            if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement
                or input.UserInputType == Enum.UserInputType.Touch) then
                local delta = input.Position - dragStart
                frame.Position = UDim2.new(
                    startPos.X.Scale, startPos.X.Offset + delta.X,
                    startPos.Y.Scale, startPos.Y.Offset + delta.Y
                )
            end
        end)
    end

    local title = Instance.new("TextLabel")
    title.Size = UDim2.new(1, 0, 0, 28)
    title.BackgroundColor3 = Color3.fromRGB(45, 45, 65)
    title.BorderSizePixel = 0
    title.Text = "axoryus v" .. VERSION
    title.TextColor3 = Color3.new(1, 1, 1)
    title.TextSize = 14
    title.Parent = frame

    local hideBtn = Instance.new("TextButton")
    hideBtn.Size = UDim2.fromOffset(50, 22)
    hideBtn.Position = UDim2.new(1, -54, 0, 3)
    hideBtn.BackgroundColor3 = Color3.fromRGB(70, 70, 90)
    hideBtn.BorderSizePixel = 0
    hideBtn.Text = "Hide"
    hideBtn.TextColor3 = Color3.new(1, 1, 1)
    hideBtn.TextSize = 11
    hideBtn.Parent = frame

    local showBtn = Instance.new("TextButton")
    showBtn.Size = UDim2.fromOffset(60, 30)
    showBtn.Position = UDim2.new(0, 10, 0, 10)
    showBtn.BackgroundColor3 = Color3.fromRGB(45, 45, 65)
    showBtn.BorderSizePixel = 0
    showBtn.Text = "axoryus"
    showBtn.TextColor3 = Color3.new(1, 1, 1)
    showBtn.TextSize = 10
    showBtn.Visible = false
    showBtn.Parent = sg

    local function setHidden(h)
        frame.Visible = not h
        hideBtn.Text = h and "Show" or "Hide"
        showBtn.Visible = h
    end
    local hidden = false
    hideBtn.MouseButton1Click:Connect(function()
        hidden = not hidden
        setHidden(hidden)
    end)
    showBtn.MouseButton1Click:Connect(function()
        hidden = false
        setHidden(false)
    end)

    local list = Instance.new("ScrollingFrame")
    list.Size = UDim2.new(1, 0, 1, -28)
    list.Position = UDim2.new(0, 0, 0, 28)
    list.BackgroundTransparency = 1
    list.BorderSizePixel = 0
    list.ScrollBarThickness = 4
    list.CanvasSize = UDim2.new(0, 0, 0, 1200)
    list.Parent = frame

    local y = 4
    local function addRow(text)
        local lbl = Instance.new("TextLabel")
        lbl.Size = UDim2.new(1, -16, 0, 22)
        lbl.Position = UDim2.new(0, 8, 0, y)
        lbl.BackgroundTransparency = 1
        lbl.TextColor3 = Color3.fromRGB(220, 220, 220)
        lbl.TextSize = 12
        lbl.TextXAlignment = Enum.TextXAlignment.Left
        lbl.Text = text
        lbl.Parent = list
        y = y + 24
        return lbl
    end
    local function addToggle(text, path, default)
        addRow(text)
        local b = Instance.new("TextButton")
        b.Size = UDim2.fromOffset(52, 20)
        b.Position = UDim2.new(1, -60, 0, y - 23)
        b.BackgroundColor3 = default and Color3.fromRGB(0, 130, 0) or Color3.fromRGB(70, 70, 70)
        b.BorderSizePixel = 0
        b.Text = default and "ON" or "OFF"
        b.TextColor3 = Color3.new(1, 1, 1)
        b.TextSize = 11
        b.Parent = list
        local on = default and true or false
        b.MouseButton1Click:Connect(function()
            on = not on
            b.Text = on and "ON" or "OFF"
            b.BackgroundColor3 = on and Color3.fromRGB(0, 130, 0) or Color3.fromRGB(70, 70, 70)
            setKey(path, on)
        end)
    end
    local function addTextbox(text, path, default)
        addRow(text)
        local box = Instance.new("TextBox")
        box.Size = UDim2.new(0, 130, 0, 20)
        box.Position = UDim2.new(1, -138, 0, y - 23)
        box.BackgroundColor3 = Color3.fromRGB(40, 40, 55)
        box.BorderSizePixel = 0
        box.TextColor3 = Color3.new(1, 1, 1)
        box.TextSize = 11
        box.PlaceholderText = "mob/boss name"
        box.Text = default or ""
        box.Parent = list
        box.FocusLost:Connect(function() setKey(path, box.Text) end)
    end
    local function addButton(text, fn)
        local b = Instance.new("TextButton")
        b.Size = UDim2.new(1, -16, 0, 22)
        b.Position = UDim2.new(0, 8, 0, y)
        b.BackgroundColor3 = Color3.fromRGB(55, 55, 85)
        b.BorderSizePixel = 0
        b.Text = text
        b.TextColor3 = Color3.new(1, 1, 1)
        b.TextSize = 12
        b.Parent = list
        b.MouseButton1Click:Connect(fn)
        y = y + 24
    end

    addToggle("Anti-AFK", "antiAfk", state.antiAfk)
    addToggle("Auto Farm Level", "farm.enabled", state.farm.enabled)
    addToggle("Auto Quest", "farm.quest", state.farm.quest)
    addTextbox("Mob/boss name", "farm.mobName", state.farm.mobName)
    addToggle("ESP Fruit", "esp.fruit", state.esp.fruit)
    addToggle("ESP Chest", "esp.chest", state.esp.chest)
    addToggle("Auto Fruit", "collect.fruit", state.collect.fruit)
    addToggle("Auto Chest", "collect.chest", state.collect.chest)
    addToggle("Auto Berry", "collect.berry", state.collect.berry)
    addToggle("Auto Money", "collect.money", state.collect.money)
    addToggle("Auto Material", "collect.material", state.collect.material)

    local islands = {
        ["Starter"] = Vector3.new(1044, 16, 1421),
        ["Marine"] = Vector3.new(-2400, 20, -4200),
        ["Jungle"] = Vector3.new(-1400, 30, 400),
        ["Rose"] = Vector3.new(-2900, 10, 5200),
        ["Green"] = Vector3.new(-4600, 10, 5400),
        ["Port"] = Vector3.new(-2700, 10, 1200),
        ["Hydra"] = Vector3.new(5900, 10, 900),
    }
    for name, pos in pairs(islands) do
        addButton("TP " .. name, function()
            local char = LP.Character
            if char and char:FindFirstChild("HumanoidRootPart") then
                char.HumanoidRootPart.CFrame = CFrame.new(pos)
            end
        end)
    end

    list.CanvasSize = UDim2.new(0, 0, 0, y + 8)
end

LP.CharacterAdded:Connect(function()
    task.wait(1)
    if sg and sg.Parent == nil then
        local ok = pcall(function() sg.Parent = getGuiParent() end)
        if not ok then warn("[axoryus] failed to reattach GUI") end
    end
end)

task.spawn(function()
    while true do
        task.wait(90)
        if state.antiAfk then
            pcall(function()
                VirtualUser:CaptureController()
                VirtualUser:ClickButton1(Vector2.new(0, 0))
            end)
        end
    end
end)

local scanCache = { parts = {}, models = {} }
local espCache = {}

local function doScan()
    table.clear(scanCache.parts)
    table.clear(scanCache.models)
    local char = LP.Character
    if not char then return end
    local hrp = char:FindFirstChild("HumanoidRootPart")
    if not hrp then return end

    local ok, parts = pcall(function()
        if OverlapParams then
            local params = OverlapParams.new()
            params.FilterType = Enum.RaycastFilterType.Exclude
            params.FilterDescendantsInstances = { char }
            return workspace:GetPartBoundsInRadius(hrp.Position, SCAN_RADIUS, params)
        end
        error("no OverlapParams")
    end)
    if not ok or not parts then
        parts = {}
        local pos = hrp.Position
        for _, top in ipairs(workspace:GetChildren()) do
            if top:IsA("BasePart") then
                if (top.Position - pos).Magnitude <= SCAN_RADIUS then
                    table.insert(parts, top)
                end
            else
                for _, child in ipairs(top:GetChildren()) do
                    if child:IsA("BasePart") and (child.Position - pos).Magnitude <= SCAN_RADIUS then
                        table.insert(parts, child)
                    end
                end
            end
        end
    end
    for _, p in ipairs(parts) do
        table.insert(scanCache.parts, p)
        local parent = p.Parent
        if parent and parent:IsA("Model") and parent:FindFirstChildOfClass("Humanoid") then
            table.insert(scanCache.models, parent)
        end
    end
end

local function updateESP()
    if not (state.esp.fruit or state.esp.chest) then
        if next(espCache) then
            for _, box in pairs(espCache) do box:Destroy() end
            table.clear(espCache)
        end
        return
    end
    local need = {}
    for _, p in ipairs(scanCache.parts) do
        local name = p.Name
        if (state.esp.fruit and name:find("Fruit")) or (state.esp.chest and name:find("Chest")) then
            need[p] = (state.esp.fruit and name:find("Fruit")) and Color3.fromRGB(0, 255, 0) or Color3.fromRGB(255, 200, 0)
        end
    end
    for p, box in pairs(espCache) do
        if not need[p] or not p.Parent then
            box:Destroy()
            espCache[p] = nil
        end
    end
    for p, color in pairs(need) do
        if not espCache[p] then
            local box = Instance.new("BoxHandleAdornment")
            box.Size = p.Size
            box.Adornee = p
            box.AlwaysOnTop = true
            box.ZIndex = 5
            box.Color3 = color
            box.Transparency = 0.5
            box.Parent = p
            espCache[p] = box
        end
    end
end

local function tweenTo(pos)
    local char = LP.Character
    if not char then return false end
    local hrp = char:FindFirstChild("HumanoidRootPart")
    if not hrp then return false end
    local t = TweenService:Create(hrp, TweenInfo.new(TWEEN_TIME, Enum.EasingStyle.Linear),
        { CFrame = CFrame.new(pos + Vector3.new(0, 3, 0)) })
    t:Play()
    t.Completed:Wait()
    return hrp.Parent ~= nil
end

local lastCollect = 0
local function updateCollect(now)
    if now - lastCollect < state.cooldown then return end
    local char = LP.Character
    if not char then return end
    local hrp = char:FindFirstChild("HumanoidRootPart")
    if not hrp then return end
    local patterns = {
        fruit = "Fruit", chest = "Chest", berry = "Berry",
        money = "Money", material = "Material",
    }
    for name, pattern in pairs(patterns) do
        if state.collect[name] then
            for _, p in ipairs(scanCache.parts) do
                if p.Name:find(pattern) then
                    local d = (p.Position - hrp.Position).Magnitude
                    if d <= state.radius and d > 5 then
                        if tweenTo(p.Position) then
                            lastCollect = now
                            return
                        end
                    end
                end
            end
        end
    end
end

local attackRemote = nil
local function getAttackRemote()
    if attackRemote and attackRemote.Parent then return attackRemote end
    for _, v in ipairs(game:GetService("ReplicatedStorage"):GetChildren()) do
        if v:IsA("RemoteEvent") and v.Name:lower():find("attack") then
            attackRemote = v
            return v
        end
    end
    return nil
end

local function updateFarm()
    if not state.farm.enabled then return end
    local name = state.farm.mobName
    if not name or name == "" then return end
    local char = LP.Character
    if not char then return end
    local hrp = char:FindFirstChild("HumanoidRootPart")
    if not hrp then return end
    local needle = name:lower()
    local best, bestD = nil, math.huge
    for _, mob in ipairs(scanCache.models) do
        if mob.Name:lower():find(needle, 1, true) then
            local hum = mob:FindFirstChildOfClass("Humanoid")
            local root = mob:FindFirstChild("HumanoidRootPart")
            if hum and root and hum.Health > 0 then
                local d = (root.Position - hrp.Position).Magnitude
                if d < bestD then best, bestD = mob, d end
            end
        end
    end
    if not best then return end
    local root = best:FindFirstChild("HumanoidRootPart")
    if not root then return end
    local t = TweenService:Create(hrp, TweenInfo.new(0.4, Enum.EasingStyle.Linear),
        { CFrame = CFrame.new(root.Position + Vector3.new(0, 0, 4)) })
    t:Play()
    t.Completed:Wait()
    local remote = getAttackRemote()
    if remote then
        pcall(function() remote:FireServer() end)
        pcall(function() remote:FireServer(best) end)
    end
    local tool = char:FindFirstChildOfClass("Tool")
    if tool then pcall(function() tool:Activate() end) end
end

task.spawn(function()
    local startTime = tick()
    while true do
        task.wait(SCAN_INTERVAL)
        if state.timeLimit > 0 and tick() - startTime > state.timeLimit * 60 then
            for k in pairs(state.collect) do state.collect[k] = false end
            startTime = tick()
        end
        doScan()
        updateESP()
        updateCollect(tick())
        updateFarm()
        if state.farm.quest then
            local qg = workspace:FindFirstChild("Quest Giver") or workspace:FindFirstChild("QuestGiver")
            if qg and qg:FindFirstChild("HumanoidRootPart") then
                local char = LP.Character
                if char and char:FindFirstChild("HumanoidRootPart") then
                    char.HumanoidRootPart.CFrame = qg.HumanoidRootPart.CFrame * CFrame.new(0, 0, 3)
                end
            end
        end
    end
end)

print("[axoryus] v" .. VERSION .. " loaded")
