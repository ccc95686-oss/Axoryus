-- axoryus v2752 — single-file Blox Fruits script
-- Target: Arceus X (Android), low-end devices
-- Features: tab menu, item filter, auto weapon equip, auto pick weapon, auto hop, Vietnamese input

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local HttpService = game:GetService("HttpService")
local VirtualUser = game:GetService("VirtualUser")
local TeleportService = game:GetService("TeleportService")
local LP = Players.LocalPlayer
local CONFIG_PATH = "axoryus_config.json"
local VERSION = "2752"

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
    weapon = { enabled=false, name="", pickEnabled=false, pickName="" },
    hop = { auto=false, interval=0 },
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

local function normalize(s)
    if type(s) ~= "string" then return "" end
    s = s:lower()
    s = s:gsub("à","a"):gsub("á","a"):gsub("ả","a"):gsub("ã","a"):gsub("ạ","a")
    s = s:gsub("ă","a"):gsub("ằ","a"):gsub("ắ","a"):gsub("ẳ","a"):gsub("ẵ","a"):gsub("ặ","a")
    s = s:gsub("â","a"):gsub("ầ","a"):gsub("ấ","a"):gsub("ẩ","a"):gsub("ẫ","a"):gsub("ậ","a")
    s = s:gsub("è","e"):gsub("é","e"):gsub("ẻ","e"):gsub("ẽ","e"):gsub("ẹ","e")
    s = s:gsub("ê","e"):gsub("ề","e"):gsub("ế","e"):gsub("ể","e"):gsub("ễ","e"):gsub("ệ","e")
    s = s:gsub("ì","i"):gsub("í","i"):gsub("ỉ","i"):gsub("ĩ","i"):gsub("ị","i")
    s = s:gsub("ò","o"):gsub("ó","o"):gsub("ỏ","o"):gsub("õ","o"):gsub("ọ","o")
    s = s:gsub("ô","o"):gsub("ồ","o"):gsub("ố","o"):gsub("ổ","o"):gsub("ỗ","o"):gsub("ộ","o")
    s = s:gsub("ơ","o"):gsub("ờ","o"):gsub("ớ","o"):gsub("ở","o"):gsub("ỡ","o"):gsub("ợ","o")
    s = s:gsub("ù","u"):gsub("ú","u"):gsub("ủ","u"):gsub("ũ","u"):gsub("ụ","u")
    s = s:gsub("ư","u"):gsub("ừ","u"):gsub("ứ","u"):gsub("ử","u"):gsub("ữ","u"):gsub("ự","u")
    s = s:gsub("ỳ","y"):gsub("ý","y"):gsub("ỷ","y"):gsub("ỹ","y"):gsub("ỵ","y")
    s = s:gsub("đ","d")
    return s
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

local itemFilter = {}
local collected = {}
local pickedWeapons = {}
local _lastHop = nil
local guiParent = getGuiParent()
local sg
local hopServerRef = nil

do
    sg = Instance.new("ScreenGui")
    sg.Name = "axoryus"
    sg.ResetOnSpawn = false
    sg.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    sg.Parent = guiParent

    local frame = Instance.new("Frame")
    frame.Name = "Main"
    frame.Size = UDim2.fromOffset(340, 400)
    frame.Position = UDim2.new(0.5, -170, 0.5, -200)
    frame.BackgroundColor3 = Color3.fromRGB(22, 22, 30)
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
    title.Size = UDim2.new(1, 0, 0, 26)
    title.BackgroundColor3 = Color3.fromRGB(40, 40, 58)
    title.BorderSizePixel = 0
    title.Text = "axoryus v" .. VERSION
    title.TextColor3 = Color3.fromRGB(180, 180, 220)
    title.TextSize = 13
    title.Font = Enum.Font.SourceSansSemibold
    title.Parent = frame

    local hideBtn = Instance.new("TextButton")
    hideBtn.Size = UDim2.fromOffset(46, 20)
    hideBtn.Position = UDim2.new(1, -50, 0, 3)
    hideBtn.BackgroundColor3 = Color3.fromRGB(60, 60, 85)
    hideBtn.BorderSizePixel = 0
    hideBtn.Text = "Hide"
    hideBtn.TextColor3 = Color3.new(1, 1, 1)
    hideBtn.TextSize = 10
    hideBtn.Parent = frame

    local showBtn = Instance.new("TextButton")
    showBtn.Size = UDim2.fromOffset(60, 26)
    showBtn.Position = UDim2.new(0, 10, 0, 10)
    showBtn.BackgroundColor3 = Color3.fromRGB(40, 40, 58)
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

    local tabBar = Instance.new("Frame")
    tabBar.Size = UDim2.new(1, 0, 0, 28)
    tabBar.Position = UDim2.new(0, 0, 0, 26)
    tabBar.BackgroundColor3 = Color3.fromRGB(28, 28, 40)
    tabBar.BorderSizePixel = 0
    tabBar.Parent = frame

    local tabLayout = Instance.new("UIListLayout")
    tabLayout.FillDirection = Enum.FillDirection.Horizontal
    tabLayout.Padding = UDim.new(0, 2)
    tabLayout.Parent = tabBar

    local content = Instance.new("Frame")
    content.Size = UDim2.new(1, 0, 1, -54)
    content.Position = UDim2.new(0, 0, 0, 54)
    content.BackgroundTransparency = 1
    content.Parent = frame

    local pages = {}

    local function showTab(name)
        for n, page in pairs(pages) do
            page.Visible = (n == name)
        end
    end

    local function addTab(name)
        local btn = Instance.new("TextButton")
        btn.Size = UDim2.fromOffset(64, 26)
        btn.BackgroundColor3 = Color3.fromRGB(28, 28, 40)
        btn.BorderSizePixel = 0
        btn.Text = name
        btn.TextColor3 = Color3.fromRGB(180, 180, 220)
        btn.TextSize = 11
        btn.Parent = tabBar
        btn.MouseButton1Click:Connect(function()
            showTab(name)
        end)

        local page = Instance.new("ScrollingFrame")
        page.Size = UDim2.new(1, 0, 1, 0)
        page.Position = UDim2.new(0, 0, 0, 0)
        page.BackgroundTransparency = 1
        page.BorderSizePixel = 0
        page.ScrollBarThickness = 4
        page.CanvasSize = UDim2.new(0, 0, 0, 0)
        page.Visible = false
        page.Parent = content
        local lay = Instance.new("UIListLayout")
        lay.Padding = UDim.new(0, 4)
        lay.Parent = page
        pages[name] = page
        return page
    end

    local function makeRow(page, text)
        local row = Instance.new("Frame")
        row.Size = UDim2.new(1, -12, 0, 26)
        row.BackgroundTransparency = 1
        row.Parent = page
        local lbl = Instance.new("TextLabel")
        lbl.Size = UDim2.new(1, -60, 1, 0)
        lbl.Position = UDim2.new(0, 8, 0, 0)
        lbl.BackgroundTransparency = 1
        lbl.TextColor3 = Color3.fromRGB(210, 210, 220)
        lbl.TextSize = 12
        lbl.TextXAlignment = Enum.TextXAlignment.Left
        lbl.Text = text
        lbl.Parent = row
        return row
    end

    local function addToggle(page, text, path, default)
        local row = makeRow(page, text)
        local b = Instance.new("TextButton")
        b.Size = UDim2.fromOffset(50, 20)
        b.Position = UDim2.new(1, -56, 0, 3)
        b.BackgroundColor3 = default and Color3.fromRGB(0, 120, 60) or Color3.fromRGB(60, 60, 80)
        b.BorderSizePixel = 0
        b.Text = default and "ON" or "OFF"
        b.TextColor3 = Color3.new(1, 1, 1)
        b.TextSize = 10
        b.Parent = row
        local on = default and true or false
        b.MouseButton1Click:Connect(function()
            on = not on
            b.Text = on and "ON" or "OFF"
            b.BackgroundColor3 = on and Color3.fromRGB(0, 120, 60) or Color3.fromRGB(60, 60, 80)
            setKey(path, on)
        end)
    end

    local function addTextbox(page, text, path, default, placeholder)
        local row = makeRow(page, text)
        local box = Instance.new("TextBox")
        box.Size = UDim2.fromOffset(120, 20)
        box.Position = UDim2.new(1, -126, 0, 3)
        box.BackgroundColor3 = Color3.fromRGB(38, 38, 52)
        box.BorderSizePixel = 0
        box.TextColor3 = Color3.new(1, 1, 1)
        box.TextSize = 11
        box.PlaceholderText = placeholder or ""
        box.Text = default or ""
        box.Parent = row
        box.FocusLost:Connect(function() setKey(path, box.Text) end)
    end

    local function addButton(page, text, fn)
        local row = makeRow(page, "")
        local b = Instance.new("TextButton")
        b.Size = UDim2.new(1, 0, 1, 0)
        b.BackgroundColor3 = Color3.fromRGB(48, 48, 72)
        b.BorderSizePixel = 0
        b.Text = text
        b.TextColor3 = Color3.new(1, 1, 1)
        b.TextSize = 11
        b.Parent = row
        b.MouseButton1Click:Connect(fn)
    end

    -- Farm
    local farmPage = addTab("Farm")
    addToggle(farmPage, "Auto Farm Level", "farm.enabled", state.farm.enabled)
    addTextbox(farmPage, "Mob/boss name", "farm.mobName", state.farm.mobName, "mob name")
    addToggle(farmPage, "Auto Quest", "farm.quest", state.farm.quest)

    -- Weapon
    local weaponPage = addTab("Weapon")
    addToggle(weaponPage, "Auto Equip Weapon", "weapon.enabled", state.weapon.enabled)
    addTextbox(weaponPage, "Equip name", "weapon.name", state.weapon.name, "weapon name")
    addToggle(weaponPage, "Auto Pick Weapon", "weapon.pickEnabled", state.weapon.pickEnabled)
    addTextbox(weaponPage, "Pick name", "weapon.pickName", state.weapon.pickName, "weapon name")

    -- Collect
    local collectPage = addTab("Collect")
    addToggle(collectPage, "Auto Fruit", "collect.fruit", state.collect.fruit)
    addToggle(collectPage, "Auto Chest", "collect.chest", state.collect.chest)
    addToggle(collectPage, "Auto Berry", "collect.berry", state.collect.berry)
    addToggle(collectPage, "Auto Money", "collect.money", state.collect.money)
    addToggle(collectPage, "Auto Material", "collect.material", state.collect.material)

    local filterRow = makeRow(collectPage, "Item filter")
    local fBox = Instance.new("TextBox")
    fBox.Size = UDim2.fromOffset(100, 20)
    fBox.Position = UDim2.new(1, -158, 0, 3)
    fBox.BackgroundColor3 = Color3.fromRGB(38, 38, 52)
    fBox.BorderSizePixel = 0
    fBox.TextColor3 = Color3.new(1, 1, 1)
    fBox.TextSize = 11
    fBox.PlaceholderText = "name"
    fBox.Parent = filterRow
    local fBtn = Instance.new("TextButton")
    fBtn.Size = UDim2.fromOffset(28, 20)
    fBtn.Position = UDim2.new(1, -30, 0, 3)
    fBtn.BackgroundColor3 = Color3.fromRGB(0, 90, 120)
    fBtn.BorderSizePixel = 0
    fBtn.Text = "+"
    fBtn.TextColor3 = Color3.new(1, 1, 1)
    fBtn.TextSize = 12
    fBtn.Parent = filterRow
    fBtn.MouseButton1Click:Connect(function()
        local nm = fBox.Text
        if nm and nm ~= "" then
            table.insert(itemFilter, nm)
            fBox.Text = ""
            local lbl = filterRow:FindFirstChild("FilterList")
            if not lbl then
                lbl = Instance.new("TextLabel")
                lbl.Name = "FilterList"
                lbl.Size = UDim2.new(1, -12, 0, 24)
                lbl.Position = UDim2.new(0, 6, 1, 0)
                lbl.BackgroundTransparency = 1
                lbl.TextColor3 = Color3.fromRGB(140, 200, 140)
                lbl.TextSize = 10
                lbl.TextXAlignment = Enum.TextXAlignment.Left
                lbl.TextWrapped = true
                lbl.Parent = filterRow
            end
            lbl.Text = "Filter: " .. table.concat(itemFilter, ", ")
        end
    end)
    addButton(collectPage, "Clear filter", function()
        table.clear(itemFilter)
        local lbl = filterRow:FindFirstChild("FilterList")
        if lbl then lbl.Text = "" end
    end)

    -- ESP
    local espPage = addTab("ESP")
    addToggle(espPage, "ESP Fruit", "esp.fruit", state.esp.fruit)
    addToggle(espPage, "ESP Chest", "esp.chest", state.esp.chest)

    -- TP
    local tpPage = addTab("TP")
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
        addButton(tpPage, "TP " .. name, function()
            local char = LP.Character
            if char and char:FindFirstChild("HumanoidRootPart") then
                char.HumanoidRootPart.CFrame = CFrame.new(pos)
            end
        end)
    end

    -- Misc
    local miscPage = addTab("Misc")
    addToggle(miscPage, "Anti-AFK", "antiAfk", state.antiAfk)
    addButton(miscPage, "Hop Server", function()
        if hopServerRef then hopServerRef() end
    end)
    addToggle(miscPage, "Auto Hop", "hop.auto", state.hop.auto)
    addTextbox(miscPage, "Hop interval (min)", "hop.interval", state.hop.interval or 0, "0 = off")

    showTab("Farm")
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
    for p in pairs(collected) do
        if not p.Parent then collected[p] = nil end
    end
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
                if p.Name:find(pattern) and not collected[p] then
                    local matched = (#itemFilter == 0)
                    if not matched then
                        for _, fname in ipairs(itemFilter) do
                            if normalize(p.Name):find(normalize(fname), 1, true) then
                                matched = true
                                break
                            end
                        end
                    end
                    if matched then
                        local d = (p.Position - hrp.Position).Magnitude
                        if d <= state.radius and d > 5 then
                            if tweenTo(p.Position) then
                                collected[p] = true
                                lastCollect = now
                                return
                            end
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
    local needle = normalize(name)
    local best, bestD = nil, math.huge
    for _, mob in ipairs(scanCache.models) do
        if normalize(mob.Name):find(needle, 1, true) then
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

local function updateWeapon()
    if not state.weapon.enabled then return end
    local name = state.weapon.name
    if not name or name == "" then return end
    local char = LP.Character
    if not char then return end
    local needle = normalize(name)
    local current = char:FindFirstChildOfClass("Tool")
    if current and normalize(current.Name):find(needle, 1, true) then return end
    for _, tool in ipairs(char:GetChildren()) do
        if tool:IsA("Tool") and normalize(tool.Name):find(needle, 1, true) then
            local hum = char:FindFirstChildOfClass("Humanoid")
            if hum then hum:EquipTool(tool) end
            return
        end
    end
    local backpack = LP:FindFirstChild("Backpack")
    if backpack then
        for _, tool in ipairs(backpack:GetChildren()) do
            if tool:IsA("Tool") and normalize(tool.Name):find(needle, 1, true) then
                local hum = char:FindFirstChildOfClass("Humanoid")
                if hum then hum:EquipTool(tool) end
                return
            end
        end
    end
end

local function updatePickWeapon(now)
    if not state.weapon.pickEnabled then return end
    local name = state.weapon.pickName
    if not name or name == "" then return end
    for p in pairs(pickedWeapons) do
        if not p.Parent then pickedWeapons[p] = nil end
    end
    local char = LP.Character
    if not char then return end
    local hrp = char:FindFirstChild("HumanoidRootPart")
    if not hrp then return end
    local needle = normalize(name)
    for _, p in ipairs(scanCache.parts) do
        if not pickedWeapons[p] then
            local match = normalize(p.Name):find(needle, 1, true) ~= nil
            if not match and p.Parent and p.Parent:IsA("Model") then
                match = normalize(p.Parent.Name):find(needle, 1, true) ~= nil
            end
            if match then
                local d = (p.Position - hrp.Position).Magnitude
                if d <= state.radius and d > 3 then
                    if tweenTo(p.Position) then
                        pickedWeapons[p] = true
                        return
                    end
                end
            end
        end
    end
end

local function getServerList()
    local ok, servers = pcall(function()
        local url = string.format("https://games.roblox.com/v1/games/%d/servers/Public?limit=100", game.PlaceId)
        local res = HttpService:JSONDecode(game:HttpGet(url))
        return res.data or {}
    end)
    if not ok or type(servers) ~= "table" then return {} end
    return servers
end

local function hopServer()
    local servers = getServerList()
    local current = game.JobId
    local candidates = {}
    for _, s in ipairs(servers) do
        if s.id ~= current and s.playing < s.maxPlayers then
            table.insert(candidates, s.id)
        end
    end
    if #candidates == 0 then
        warn("[axoryus] no available server to hop")
        return false
    end
    local target = candidates[math.random(1, #candidates)]
    local ok = pcall(function()
        TeleportService:TeleportToPlaceInstance(game.PlaceId, target, LP)
    end)
    if not ok then
        warn("[axoryus] hop failed")
        return false
    end
    return true
end

hopServerRef = hopServer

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
        updateWeapon()
        updatePickWeapon(tick())
        if state.hop.auto and state.hop.interval and state.hop.interval > 0 then
            if not _lastHop then _lastHop = tick() end
            if tick() - _lastHop > state.hop.interval * 60 then
                _lastHop = tick()
                hopServer()
            end
        end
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
