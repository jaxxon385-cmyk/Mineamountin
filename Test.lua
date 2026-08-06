local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local VirtualInputManager = game:GetService("VirtualInputManager")
local Camera = workspace.CurrentCamera
local LP = Players.LocalPlayer

local S = {
    Mine  = { AutoMine = false, FastMine = false, MineSpeed = 0.25, EquipTool = false },
    ESP   = { BoulderESP = false, RichRuneESP = false, LuckRuneESP = false, AllRuneESP = false },
    Runes = { AutoCollect = false, CollectRange = 30 },
    Dupe  = { AutoDupe = false, Amount = 3 },
    Extra = { AntiAFK = true, InfJump = false },
}

local PURPLE = Color3.fromRGB(120, 0, 200)
local DARK   = Color3.fromRGB(30, 0, 55)
local PINK   = Color3.fromRGB(255, 20, 147)
local SOFT   = Color3.fromRGB(255, 105, 180)
local WHITE  = Color3.fromRGB(255, 255, 255)
local GOLD   = Color3.fromRGB(255, 200, 60)
local CYAN   = Color3.fromRGB(80, 220, 255)

local function round(n) return math.floor(n + 0.5) end

local DRAW = nil
local hasDrawing = pcall(function() DRAW = Drawing; DRAW.new("Circle"):Remove() end)

local function corner(o, r) local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0, r); c.Parent = o end
local function stroke(o, c, t) local s = Instance.new("UIStroke"); s.Color = c; s.Thickness = t or 1; s.Parent = o end
local function gradient(o, c1, c2, rot) local g = Instance.new("UIGradient"); g.Color = ColorSequence.new(c1, c2); g.Rotation = rot or 90; g.Parent = o end

-- ========== GAME LISTS (from the actual game) ==========
local BOULDER_KEYWORDS = { "mossite", "voltite", "gildrite", "rimeveil", "nocturnite", "boulder" }
local RUNE_KEYWORDS = { "luck", "haste", "storm", "weight", "fortune", "detonation", "preservation", "warmth", "excavator", "colossus", "rune" }

-- Richest → poorest rune ranking
local RUNE_VALUE = {
    colossus = 100, excavator = 90, preservation = 80, warmth = 70,
    detonation = 60, fortune = 50, weight = 40, storm = 30, haste = 20, luck = 10,
}

-- Best luck runes (Luck is the luckiest, Fortune helps too)
local LUCK_RANK = { luck = 100, fortune = 80 }

local function getBoulders()
    local list = {}
    for _, v in pairs(workspace:GetDescendants()) do
        if v:IsA("BasePart") and v.Anchored and v.Size.Magnitude > 4 then
            local n = v.Name:lower()
            for _, kw in ipairs(BOULDER_KEYWORDS) do
                if n:find(kw, 1, true) then
                    table.insert(list, v)
                    break
                end
            end
        end
    end
    return list
end

local function getRunes()
    local list = {}
    for _, v in pairs(workspace:GetDescendants()) do
        if v:IsA("BasePart") then
            local n = v.Name:lower()
            for _, kw in ipairs(RUNE_KEYWORDS) do
                if n:find(kw, 1, true) then
                    table.insert(list, v)
                    break
                end
            end
        end
    end
    return list
end

local function runeValue(v)
    local n = v.Name:lower()
    local total = 0
    for k, r in pairs(RUNE_VALUE) do
        if n:find(k, 1, true) then total = total + r end
    end
    local tier = n:match("%[(%d+)%]")  -- Colossus [2] etc
    if tier then total = total * tonumber(tier) end
    return total
end

local function runeLuck(v)
    local n = v.Name:lower()
    for k, r in pairs(LUCK_RANK) do
        if n:find(k, 1, true) then return r end
    end
    return 0
end

local function nearestBoulder()
    local char = LP.Character
    if not char or not char:FindFirstChild("HumanoidRootPart") then return nil end
    local pos = char.HumanoidRootPart.Position
    local best, bestD = nil, math.huge
    for _, b in pairs(cachedBoulders) do
        local d = (b.Position - pos).Magnitude
        if d < bestD then best, bestD = b, d end
    end
    return best
end

local function nearestRune()
    local char = LP.Character
    if not char or not char:FindFirstChild("HumanoidRootPart") then return nil end
    local pos = char.HumanoidRootPart.Position
    local best, bestD = nil, math.huge
    for _, g in pairs(cachedRunes) do
        local d = (g.Position - pos).Magnitude
        if d < bestD then best, bestD = g, d end
    end
    return best
end

local function bestRichRune()
    local best, bestV = nil, 0
    for _, g in pairs(cachedRunes) do
        local v = runeValue(g)
        if v > bestV then best, bestV = g, v end
    end
    return best
end

local function bestLuckRune()
    local best, bestV = nil, 0
    for _, g in pairs(cachedRunes) do
        local v = runeLuck(g)
        if v > bestV then best, bestV = g, v end
    end
    return best
end

local function tpTo(part, offset)
    local char = LP.Character
    if char and char:FindFirstChild("HumanoidRootPart") and part and part.Position then
        char.HumanoidRootPart.CFrame = CFrame.new(part.Position) * CFrame.new(0, offset or 3, 0)
    end
end

-- ========== MINING ==========
local function mineTarget(part)
    if not part then return end
    for _, r in pairs(game:GetDescendants()) do
        if (r:IsA("RemoteEvent") or r:IsA("RemoteFunction")) then
            local n = r.Name:lower()
            if n:find("mine") or n:find("hit") or n:find("break") or n:find("swing") or n:find("damage") or n:find("collect") or n:find("harvest") then
                pcall(function()
                    if r:IsA("RemoteFunction") then r:InvokeServer(part) else r:FireServer(part) end
                end)
            end
        end
    end
    local sp = Camera:WorldToScreenPoint(part.Position)
    if sp.Z > 0 then
        VirtualInputManager:SendMouseButtonEvent(sp.X, sp.Y, 0, true, game, 1)
        VirtualInputManager:SendMouseButtonEvent(sp.X, sp.Y, 0, false, game, 1)
    end
end

local function speedUpTool()
    local tool = LP.Character and LP.Character:FindFirstChildOfClass("Tool")
    if not tool then return end
    for _, v in pairs(tool:GetDescendants()) do
        if v:IsA("NumberValue") or v:IsA("IntValue") then
            local n = v.Name:lower()
            if n:find("swing") or n:find("speed") or n:find("cooldown") or n:find("delay") or n:find("reload") then
                pcall(function() v.Value = 0.01 end)
            end
        end
    end
end

local function equipBestTool()
    local bp = LP:FindFirstChild("Backpack")
    if not bp then return end
    local best, bestScore = nil, 0
    for _, tool in pairs(bp:GetChildren()) do
        if tool:IsA("Tool") then
            local score = 0
            for _, v in pairs(tool:GetDescendants()) do
                if (v:IsA("NumberValue") or v:IsA("IntValue")) then
                    local n = v.Name:lower()
                    if n:find("damage") or n:find("power") or n:find("luck") or n:find("value") then score = score + v.Value end
                end
            end
            if score > bestScore then best, bestScore = tool, score end
        end
    end
    if best then pcall(function() best.Parent = LP.Character end) end
end

-- ========== DUPE ==========
local function findCrystals()
    local results = {}
    local containers = { LP.Backpack, LP.Character, LP:FindFirstChild("Inventory") }
    for _, container in pairs(containers) do
        if container then
            for _, item in pairs(container:GetChildren()) do
                if item:IsA("Tool") then
                    local n = item.Name:lower()
                    for _, kw in ipairs(RUNE_KEYWORDS) do
                        if n:find(kw, 1, true) then table.insert(results, item); break end
                    end
                end
            end
        end
    end
    return results
end

local function dupeCrystals()
    local runes = findCrystals()
    local bp = LP:FindFirstChild("Backpack") or LP:FindFirstChild("Inventory")
    local count = 0
    if bp then
        for _, c in pairs(runes) do
            for i = 1, S.Dupe.Amount do
                local clone = c:Clone()
                clone.Parent = bp
                count = count + 1
            end
        end
    end
    for _, r in pairs(game:GetDescendants()) do
        if r:IsA("RemoteEvent") or r:IsA("RemoteFunction") then
            local n = r.Name:lower()
            if n:find("dupe") or n:find("duplicate") or n:find("give") or n:find("add") or n:find("claim") or n:find("sell") then
                pcall(function()
                    if r:IsA("RemoteFunction") then r:InvokeServer() else r:FireServer() end
                end)
            end
        end
    end
    return count
end

-- ========== GUI ==========
local ScreenGui = Instance.new("ScreenGui")
ScreenGui.Name = "MineHub"
ScreenGui.ResetOnSpawn = false
ScreenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
ScreenGui.Parent = LP:WaitForChild("PlayerGui")

local Main = Instance.new("Frame")
Main.Size = UDim2.new(0, 400, 0, 560)
Main.Position = UDim2.new(0.5, -200, 0.5, -280)
Main.BackgroundColor3 = DARK
Main.Active = true
Main.Draggable = true
Main.Parent = ScreenGui
corner(Main, 16); stroke(Main, PINK, 2); gradient(Main, Color3.fromRGB(35, 0, 60), Color3.fromRGB(75, 0, 130), 90)

local Title = Instance.new("TextLabel")
Title.Size = UDim2.new(1, -60, 0, 44)
Title.BackgroundTransparency = 1
Title.Font = Enum.Font.GothamBold
Title.Text = "⛏️ Mine a Mountain Hub  💎"
Title.TextSize = 18
Title.TextColor3 = WHITE
Title.TextStrokeTransparency = 0
Title.TextStrokeColor3 = PURPLE
Title.TextXAlignment = Enum.TextXAlignment.Left
Title.Parent = Main

local fpsLabel = Instance.new("TextLabel")
fpsLabel.Size = UDim2.new(0, 90, 0, 20)
fpsLabel.Position = UDim2.new(1, -120, 0, 12)
fpsLabel.BackgroundTransparency = 1
fpsLabel.Font = Enum.Font.GothamBold
fpsLabel.Text = "FPS: 60"
fpsLabel.TextSize = 13
fpsLabel.TextColor3 = SOFT
fpsLabel.TextXAlignment = Enum.TextXAlignment.Right
fpsLabel.Parent = Main

local CloseBtn = Instance.new("TextButton")
CloseBtn.Size = UDim2.new(0, 28, 0, 28)
CloseBtn.Position = UDim2.new(1, -36, 0, 8)
CloseBtn.BackgroundColor3 = PINK
CloseBtn.Text = "✕"
CloseBtn.Font = Enum.Font.GothamBold
CloseBtn.TextSize = 14
CloseBtn.TextColor3 = WHITE
CloseBtn.Parent = Main
corner(CloseBtn, 8)
CloseBtn.MouseButton1Click:Connect(function() ScreenGui.Enabled = false end)

local TabBar = Instance.new("Frame")
TabBar.Size = UDim2.new(1, -20, 0, 34)
TabBar.Position = UDim2.new(0, 10, 0, 50)
TabBar.BackgroundTransparency = 1
TabBar.Parent = Main

local TabHolder = Instance.new("Frame")
TabHolder.Size = UDim2.new(1, -20, 1, -102)
TabHolder.Position = UDim2.new(0, 10, 0, 90)
TabHolder.BackgroundColor3 = Color3.fromRGB(40, 0, 70)
TabHolder.Parent = Main
corner(TabHolder, 12)

local StatusBar = Instance.new("TextLabel")
StatusBar.Size = UDim2.new(1, -20, 0, 22)
StatusBar.Position = UDim2.new(0, 10, 1, -30)
StatusBar.BackgroundTransparency = 1
StatusBar.Font = Enum.Font.Gotham
StatusBar.Text = "RightShift = toggle UI"
StatusBar.TextSize = 12
StatusBar.TextColor3 = Color3.fromRGB(220, 180, 240)
StatusBar.Parent = Main

local tabs = {}
local tabButtons = {}
local tabNames = { "⛏️ Mine", "👁️ ESP", "💎 Runes", "🔁 Dupe", "✨ More" }

local function makeTab(index)
    local panel = Instance.new("Frame")
    panel.Size = UDim2.new(1, -20, 1, -20)
    panel.Position = UDim2.new(0, 10, 0, 10)
    panel.BackgroundTransparency = 1
    panel.Visible = (index == 1)
    panel.Parent = TabHolder

    local scroll = Instance.new("ScrollingFrame")
    scroll.Size = UDim2.new(1, 0, 1, 0)
    scroll.BackgroundTransparency = 1
    scroll.ScrollBarThickness = 4
    scroll.ScrollBarImageColor3 = PINK
    scroll.CanvasSize = UDim2.new(0, 0, 0, 0)
    scroll.Parent = panel

    local list = Instance.new("UIListLayout")
    list.Padding = UDim.new(0, 8)
    list.HorizontalAlignment = Enum.HorizontalAlignment.Center
    list.Parent = scroll
    list:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(function()
        scroll.CanvasSize = UDim2.new(0, 0, 0, list.AbsoluteContentSize.Y + 24)
    end)

    tabs[index] = { panel = panel, scroll = scroll }
end

local btnW = (400 - 20 - 16) / 5
for i = 1, #tabNames do
    local btn = Instance.new("TextButton")
    btn.Size = UDim2.new(0, btnW, 1, 0)
    btn.Position = UDim2.new(0, (i - 1) * (btnW + 4), 0, 0)
    btn.BackgroundColor3 = (i == 1) and PINK or PURPLE
    btn.Text = tabNames[i]
    btn.Font = Enum.Font.GothamBold
    btn.TextSize = 12
    btn.TextColor3 = WHITE
    btn.Parent = TabBar
    corner(btn, 8)
    btn.MouseButton1Click:Connect(function()
        for j, b in pairs(tabButtons) do
            TweenService:Create(b, TweenInfo.new(0.15), { BackgroundColor3 = PURPLE }):Play()
        end
        TweenService:Create(btn, TweenInfo.new(0.15), { BackgroundColor3 = PINK }):Play()
        for j, t in pairs(tabs) do t.panel.Visible = (j == i) end
    end)
    tabButtons[i] = btn
end

for i = 1, 5 do makeTab(i) end

-- ========== WIDGETS ==========
local function addToggle(index, title, module, key)
    local scroll = tabs[index].scroll
    local row = Instance.new("Frame")
    row.Size = UDim2.new(1, -24, 0, 46)
    row.BackgroundColor3 = Color3.fromRGB(20, 0, 40)
    row.BackgroundTransparency = 0.35
    row.Parent = scroll
    corner(row, 12); stroke(row, SOFT, 1)

    local label = Instance.new("TextLabel")
    label.Size = UDim2.new(1, -70, 1, 0)
    label.Position = UDim2.new(0, 14, 0, 0)
    label.BackgroundTransparency = 1
    label.Font = Enum.Font.Gotham
    label.Text = title
    label.TextSize = 14
    label.TextColor3 = WHITE
    label.TextXAlignment = Enum.TextXAlignment.Left
    label.Parent = row

    local pill = Instance.new("TextButton")
    pill.Size = UDim2.new(0, 46, 0, 26)
    pill.Position = UDim2.new(1, -58, 0, 10)
    pill.BackgroundColor3 = Color3.fromRGB(120, 30, 60)
    pill.Text = ""
    pill.Parent = row
    corner(pill, 13)

    local knob = Instance.new("Frame")
    knob.Size = UDim2.new(0, 20, 0, 20)
    knob.Position = UDim2.new(0, 3, 0, 3)
    knob.BackgroundColor3 = WHITE
    knob.Parent = pill
    corner(knob, 10)

    local function update()
        if module[key] then
            TweenService:Create(knob, TweenInfo.new(0.15), { Position = UDim2.new(0, 23, 0, 3) }):Play()
            TweenService:Create(pill, TweenInfo.new(0.15), { BackgroundColor3 = PINK }):Play()
        else
            TweenService:Create(knob, TweenInfo.new(0.15), { Position = UDim2.new(0, 3, 0, 3) }):Play()
            TweenService:Create(pill, TweenInfo.new(0.15), { BackgroundColor3 = Color3.fromRGB(120, 30, 60) }):Play()
        end
    end
    pill.MouseButton1Click:Connect(function() module[key] = not module[key]; update() end)
end

local function addSlider(index, title, module, key, min, max, fmt)
    local scroll = tabs[index].scroll
    local row = Instance.new("Frame")
    row.Size = UDim2.new(1, -24, 0, 62)
    row.BackgroundColor3 = Color3.fromRGB(20, 0, 40)
    row.BackgroundTransparency = 0.35
    row.Parent = scroll
    corner(row, 12); stroke(row, SOFT, 1)

    local label = Instance.new("TextLabel")
    label.Size = UDim2.new(1, -20, 0, 22)
    label.Position = UDim2.new(0, 14, 0, 6)
    label.BackgroundTransparency = 1
    label.Font = Enum.Font.Gotham
    label.Text = title
    label.TextSize = 14
    label.TextColor3 = WHITE
    label.TextXAlignment = Enum.TextXAlignment.Left
    label.Parent = row

    local bar = Instance.new("Frame")
    bar.Size = UDim2.new(1, -30, 0, 6)
    bar.Position = UDim2.new(0, 15, 0, 40)
    bar.BackgroundColor3 = Color3.fromRGB(90, 20, 80)
    bar.Parent = row
    corner(bar, 3)

    local fill = Instance.new("Frame")
    fill.Size = UDim2.new(0, 0, 1, 0)
    fill.BackgroundColor3 = PINK
    fill.Parent = bar
    corner(fill, 3)

    local knob = Instance.new("Frame")
    knob.Size = UDim2.new(0, 16, 0, 16)
    knob.BackgroundColor3 = WHITE
    knob.Parent = bar
    corner(knob, 8)

    local function setKnob(t)
        knob.Position = UDim2.new(t, -8, -5, 0)
        fill.Size = UDim2.new(t, 0, 1, 0)
        local val = min + (max - min) * t
        module[key] = val
        label.Text = title .. ": " .. (fmt and fmt(val) or tostring(math.floor(val)))
    end
    setKnob((module[key] - min) / (max - min))

    local dragging = false
    knob.InputBegan:Connect(function(inp)
        if inp.UserInputType == Enum.UserInputType.MouseButton1 then dragging = true end
    end)
    UserInputService.InputEnded:Connect(function(inp)
        if inp.UserInputType == Enum.UserInputType.MouseButton1 then dragging = false end
    end)
    UserInputService.InputChanged:Connect(function(inp)
        if not dragging or inp.UserInputType ~= Enum.UserInputType.MouseMovement then return end
        local t = math.clamp((inp.Position.X - bar.AbsolutePosition.X) / bar.AbsoluteSize.X, 0, 1)
        setKnob(t)
    end)
end

local function addButton(index, title, color, onClick)
    local scroll = tabs[index].scroll
    local btn = Instance.new("TextButton")
    btn.Size = UDim2.new(1, -24, 0, 44)
    btn.BackgroundColor3 = color
    btn.Text = title
    btn.Font = Enum.Font.GothamBold
    btn.TextSize = 14
    btn.TextColor3 = WHITE
    btn.Parent = scroll
    corner(btn, 10); stroke(btn, WHITE, 1)
    btn.MouseButton1Click:Connect(onClick)
    return btn
end

-- ========== FILL TABS ==========
addToggle(1, "Auto Mine", S.Mine, "AutoMine")
addToggle(1, "Fast Mine", S.Mine, "FastMine")
addSlider(1, "Mine Speed", S.Mine, "MineSpeed", 0.05, 1, function(v) return tostring(math.floor(v * 100) / 100) .. "s" end)
addToggle(1, "Auto Equip Best Tool", S.Mine, "EquipTool")
addButton(1, "⛏️ Teleport to Boulder", PURPLE, function() tpTo(nearestBoulder(), 5) end)

addToggle(2, "Boulder ESP", S.ESP, "BoulderESP")
addToggle(2, "Richest Rune ESP", S.ESP, "RichRuneESP")
addToggle(2, "Best Luck Rune ESP", S.ESP, "LuckRuneESP")
addToggle(2, "All Rune ESP", S.ESP, "AllRuneESP")

addToggle(3, "Auto Collect Runes", S.Runes, "AutoCollect")
addSlider(3, "Collect Range", S.Runes, "CollectRange", 10, 100, function(v) return tostring(round(v)) .. " studs" end)
addButton(3, "💎 Teleport to Richest Rune", PINK, function() tpTo(bestRichRune(), 2) end)
addButton(3, "🍀 Teleport to Best Luck Rune", PURPLE, function() tpTo(bestLuckRune(), 2) end)

addSlider(4, "Dupe Amount", S.Dupe, "Amount", 1, 50, function(v) return "x" .. tostring(round(v)) end)
addToggle(4, "Auto Dupe", S.Dupe, "AutoDupe")
addButton(4, "🔁 DUPE RUNES NOW", PINK, function()
    local n = dupeCrystals()
    pcall(function()
        game:GetService("StarterGui"):SetCore("SendNotification", {
            Title = "Dupe", Text = "Duplicated " .. n .. " runes!", Duration = 3,
        })
    end)
end)

addToggle(5, "Anti AFK", S.Extra, "AntiAFK")
addToggle(5, "Infinite Jump", S.Extra, "InfJump")
addButton(5, "🔄 Rescan Map", PURPLE, function() scanNow() end)

-- ========== SCAN CACHE ==========
local cachedBoulders = {}
local cachedRunes = {}
local lastScan = 0
local function scanNow() lastScan = 0 end
local function scan()
    local now = tick()
    if now - lastScan < 0.5 then return end
    lastScan = now
    cachedBoulders = getBoulders()
    cachedRunes = getRunes()
end
scanNow()

-- ========== ESP ==========
local espDraw = {}
local function drawBox(part, color, labelText)
    if not part then return end
    if not espDraw[part] and hasDrawing then
        local e = {}
        e.box = DRAW.new("Square"); e.box.Filled = false; e.box.Thickness = 1.5; e.box.Color = color
        e.name = DRAW.new("Text"); e.name.Size = 12; e.name.Color = color; e.name.Center = true; e.name.Outline = true; e.name.OutlineColor = Color3.fromRGB(0, 0, 0)
        espDraw[part] = e
    end
    local e = espDraw[part]
    if not e then return end
    local topP = Camera:WorldToScreenPoint(part.Position + Vector3.new(0, part.Size.Y / 2 + 0.5, 0))
    local botP = Camera:WorldToScreenPoint(part.Position - Vector3.new(0, part.Size.Y / 2 + 0.5, 0))
    local h = topP.Y - botP.Y
    local w = math.max(h * 0.8, 8)
    e.box.Visible = h > 0
    e.box.Position = Vector2.new(botP.X - w / 2, botP.Y)
    e.box.Size = Vector2.new(w, h)
    e.name.Visible = h > 0
    e.name.Position = Vector2.new(botP.X, botP.Y - 14)
    e.name.Text = labelText or part.Name
end

local function clearESP()
    for _, e in pairs(espDraw) do
        if hasDrawing then
            pcall(function() e.box:Remove() end)
            pcall(function() e.name:Remove() end)
        end
    end
    espDraw = {}
end

-- ========== MAIN LOOP ==========
local frames = 0
local lastTick = tick()

RunService.RenderStepped:Connect(function(dt)
    pcall(function()
        frames = frames + 1
        local now = tick()
        if now - lastTick >= 0.5 then
            fpsLabel.Text = "FPS: " .. round(frames / (now - lastTick))
            frames = 0
            lastTick = now
        end

        scan()
        local anyESP = S.ESP.BoulderESP or S.ESP.RichRuneESP or S.ESP.LuckRuneESP or S.ESP.AllRuneESP
        if not anyESP then
            if next(espDraw) then clearESP() end
        else
            if S.ESP.BoulderESP then
                local char = LP.Character
                local pos = char and char:FindFirstChild("HumanoidRootPart") and char.HumanoidRootPart.Position or Vector3.new()
                local sorted = {}
                for _, b in pairs(cachedBoulders) do table.insert(sorted, b) end
                table.sort(sorted, function(a, b) return (a.Position - pos).Magnitude < (b.Position - pos).Magnitude end)
                for i = 1, math.min(8, #sorted) do
                    drawBox(sorted[i], PURPLE, sorted[i].Name .. "  ⛏️")
                end
            end
            if S.ESP.RichRuneESP then
                drawBox(bestRichRune(), PINK, "💎 $$$")
            end
            if S.ESP.LuckRuneESP then
                drawBox(bestLuckRune(), GOLD, "🍀 LUCK")
            end
            if S.ESP.AllRuneESP then
                local char = LP.Character
                local pos = char and char:FindFirstChild("HumanoidRootPart") and char.HumanoidRootPart.Position or Vector3.new()
                local sorted = {}
                for _, g in pairs(cachedRunes) do table.insert(sorted, g) end
                table.sort(sorted, function(a, b) return (a.Position - pos).Magnitude < (b.Position - pos).Magnitude end)
                for i = 1, math.min(6, #sorted) do
                    drawBox(sorted[i], CYAN, sorted[i].Name .. "  $" .. runeValue(sorted[i]))
                end
            end
            -- cleanup stale
            local live = {}
            for part in pairs(espDraw) do
                if part.Parent then live[part] = true end
            end
            for part in pairs(espDraw) do
                if not live[part] then
                    local e = espDraw[part]
                    if hasDrawing then
                        pcall(function() e.box:Remove() end)
                        pcall(function() e.name:Remove() end)
                    end
                    espDraw[part] = nil
                end
            end
        end
    end)
end)

-- ========== BACKGROUND LOOPS ==========
task.spawn(function() -- Auto mine
    while true do
        task.wait(S.Mine.MineSpeed)
        pcall(function()
            if S.Mine.AutoMine then
                local target = nearestBoulder()
                if target then
                    local char = LP.Character
                    if char and char:FindFirstChild("HumanoidRootPart") then
                        if (target.Position - char.HumanoidRootPart.Position).Magnitude > 7 then
                            char.HumanoidRootPart.CFrame = target.CFrame * CFrame.new(0, 2, 5)
                        end
                    end
                    mineTarget(target)
                    if S.Mine.FastMine then
                        mineTarget(target)
                        speedUpTool()
                    end
                end
            end
            if S.Mine.EquipTool then equipBestTool() end
        end)
    end
end)

task.spawn(function() -- Auto collect runes
    while true do
        task.wait(0.4)
        pcall(function()
            if S.Runes.AutoCollect then
                local char = LP.Character
                if char and char:FindFirstChild("HumanoidRootPart") then
                    local g = nearestRune()
                    if g and (g.Position - char.HumanoidRootPart.Position).Magnitude < S.Runes.CollectRange then
                        tpTo(g, 2)
                    end
                end
            end
        end)
    end
end)

task.spawn(function() -- Auto dupe
    while true do
        task.wait(1)
        pcall(function()
            if S.Dupe.AutoDupe then dupeCrystals() end
        end)
    end
end)

task.spawn(function() -- Anti AFK + Inf Jump
    local lastAfk = tick()
    while true do
        task.wait(0.12)
        pcall(function()
            local hum = LP.Character and LP.Character:FindFirstChild("Humanoid")
            if not hum then return end
            if S.Extra.InfJump and UserInputService:IsKeyDown(Enum.KeyCode.Space) then
                hum:ChangeState(Enum.HumanoidStateType.Jumping)
            end
            if S.Extra.AntiAFK and tick() - lastAfk > 60 then
                hum:ChangeState(Enum.HumanoidStateType.Jumping)
                lastAfk = tick()
            end
        end)
    end
end)

-- ========== KEYBIND ==========
UserInputService.InputBegan:Connect(function(input, gpe)
    if gpe then return end
    if input.KeyCode == Enum.KeyCode.RightShift then
        ScreenGui.Enabled = not ScreenGui.Enabled
    end
end)

pcall(function()
    game:GetService("StarterGui"):SetCore("SendNotification", {
        Title = "Mine Hub", Text = "Loaded! RightShift = toggle UI", Duration = 4,
    })
end)
