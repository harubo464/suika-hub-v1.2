-- ============================================
-- Noob Hub - シンプル版
-- キック / 指名キック / バリア貫通 / スピンモード
-- ============================================

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local LP = Players.LocalPlayer

-- OrionLib
local OrionLib = loadstring(game:HttpGet("https://raw.githubusercontent.com/jadpy/suki/refs/heads/main/orion"))()

local Window = OrionLib:MakeWindow({
	Name = "Kick Hub",
	HidePremium = false,
	SaveConfig = false,
	ConfigFolder = "KickHub"
})

-- ========== 設定 ==========
local Settings = {
    NoclipEnabled = false,   -- バリア貫通
    SpinEnabled = false,      -- スピンモード
    SpinSpeed = 30,           -- スピン速度
    KickAllEnabled = false,   -- キックON/OFF
    KickAllLoop = nil         -- キックループ用
}

-- ========== ヘルパー関数 ==========
local function HRP(character)
    character = character or LP.Character
    if not character then return nil end
    return character:FindFirstChild("HumanoidRootPart")
end

local function SetNetworkOwner(part)
    if not part then return false end
    pcall(function()
        ReplicatedStorage.GrabEvents.SetNetworkOwner:FireServer(part, HRP().CFrame)
    end)
    return true
end

local function ungrab(part)
    if not part then return false end
    pcall(function()
        ReplicatedStorage.GrabEvents.DestroyGrabLine:FireServer(part)
    end)
    return true
end

-- ========== バリア貫通（超強化版） ==========
local noclipConnection = nil
local noclipStepped = nil
local characterAddedConnection = nil

local function applyNoclipToCharacter(char)
    if not char or not Settings.NoclipEnabled then return end
    
    -- Humanoidの状態を変更
    local humanoid = char:FindFirstChildOfClass("Humanoid")
    if humanoid then
        humanoid:SetStateEnabled(Enum.HumanoidStateType.FallingDown, false)
        humanoid:SetStateEnabled(Enum.HumanoidStateType.Ragdoll, false)
        humanoid:SetStateEnabled(Enum.HumanoidStateType.Physics, false)
        humanoid.PlatformStand = false
    end
    
    -- 全パーツの衝突を無効化
    for _, part in ipairs(char:GetDescendants()) do
        if part:IsA("BasePart") then
            part.CanCollide = false
            part.CanTouch = false
            part.CanQuery = false
        end
    end
end

local function noclipLoop()
    if not Settings.NoclipEnabled then return end
    local char = LP.Character
    if not char then return end
    
    -- 全子孫パーツの衝突を無効化
    for _, part in ipairs(char:GetDescendants()) do
        if part:IsA("BasePart") then
            part.CanCollide = false
            part.CanTouch = false
            part.CanQuery = false
        end
    end
    
    -- Humanoidの状態を常時リセット
    local humanoid = char:FindFirstChildOfClass("Humanoid")
    if humanoid then
        if humanoid:GetState() ~= Enum.HumanoidStateType.Running then
            humanoid.PlatformStand = false
        end
    end
end

local function noclipPhysics()
    if not Settings.NoclipEnabled then return end
    local hrp = HRP()
    if not hrp then return end
    
    -- 物理演算を完全に無効化
    hrp.Velocity = Vector3.zero
    hrp.RotVelocity = Vector3.zero
    hrp.AssemblyLinearVelocity = Vector3.zero
    hrp.AssemblyAngularVelocity = Vector3.zero
end

local function enableNoclip()
    if noclipConnection then return end
    
    -- 現在のキャラクターに即適用
    if LP.Character then
        applyNoclipToCharacter(LP.Character)
    end
    
    -- Heartbeatで常時判定
    noclipConnection = RunService.Heartbeat:Connect(noclipLoop)
    
    -- Steppedで物理演算も制御
    noclipStepped = RunService.Stepped:Connect(noclipPhysics)
    
    -- キャラクターが変わったら再適用
    characterAddedConnection = LP.CharacterAdded:Connect(function(char)
        task.wait(0.1)
        applyNoclipToCharacter(char)
    end)
end

local function disableNoclip()
    if noclipConnection then
        noclipConnection:Disconnect()
        noclipConnection = nil
    end
    if noclipStepped then
        noclipStepped:Disconnect()
        noclipStepped = nil
    end
    if characterAddedConnection then
        characterAddedConnection:Disconnect()
        characterAddedConnection = nil
    end
    
    local char = LP.Character
    if char then
        local humanoid = char:FindFirstChildOfClass("Humanoid")
        if humanoid then
            humanoid:SetStateEnabled(Enum.HumanoidStateType.FallingDown, true)
            humanoid:SetStateEnabled(Enum.HumanoidStateType.Ragdoll, true)
            humanoid:SetStateEnabled(Enum.HumanoidStateType.Physics, true)
        end
        
        for _, part in ipairs(char:GetDescendants()) do
            if part:IsA("BasePart") then
                part.CanCollide = true
                part.CanTouch = true
                part.CanQuery = true
            end
        end
    end
end

-- ========== スピンモード ==========
local spinConnection = nil

local function enableSpin()
    if spinConnection then return end
    
    spinConnection = RunService.Heartbeat:Connect(function(deltaTime)
        if not Settings.SpinEnabled then return end
        local hrp = HRP()
        if not hrp then return end
        
        hrp.CFrame = hrp.CFrame * CFrame.Angles(0, math.rad(Settings.SpinSpeed * deltaTime * 10), 0)
    end)
end

local function disableSpin()
    if spinConnection then
        spinConnection:Disconnect()
        spinConnection = nil
    end
end

-- ========== Blobman検索 ==========
local function findBlobman()
    for _, v in ipairs(Workspace:GetDescendants()) do
        if v.Name == "CreatureBlobman" and v:FindFirstChild("VehicleSeat") then
            local seat = v.VehicleSeat
            local weld = seat and seat:FindFirstChild("SeatWeld")
            if weld and weld.Part1 and weld.Part1:IsDescendantOf(LP.Character) then
                return v
            end
        end
    end
    return nil
end

-- ========== キック実行 ==========
local function executeKick(targetHRP, blobman)
    if not targetHRP or not blobman then return false end
    
    local success = false
    local myHRP = HRP()
    if not myHRP then return false end
    
    local leftDetector = blobman:FindFirstChild("LeftDetector")
    local leftWeld = leftDetector and leftDetector:FindFirstChild("LeftWeld")
    
    if leftDetector and leftWeld then
        pcall(function()
            blobman.BlobmanSeatAndOwnerScript.CreatureGrab:FireServer(leftDetector, myHRP, leftWeld)
            task.wait(0.05)
            SetNetworkOwner(targetHRP)
            task.wait(0.03)
            targetHRP.CFrame = targetHRP.CFrame + Vector3.new(0, 20, 0)
            task.wait(0.05)
            ungrab(targetHRP)
            blobman.BlobmanSeatAndOwnerScript.CreatureGrab:FireServer(leftDetector, targetHRP, leftWeld)
        end)
        success = true
    else
        local rightDetector = blobman:FindFirstChild("RightDetector")
        local rightWeld = rightDetector and rightDetector:FindFirstChild("RightWeld")
        
        if rightDetector and rightWeld then
            pcall(function()
                blobman.BlobmanSeatAndOwnerScript.CreatureGrab:FireServer(rightDetector, myHRP, rightWeld)
                task.wait(0.05)
                SetNetworkOwner(targetHRP)
                task.wait(0.03)
                targetHRP.CFrame = targetHRP.CFrame + Vector3.new(0, 20, 0)
                task.wait(0.05)
                ungrab(targetHRP)
                blobman.BlobmanSeatAndOwnerScript.CreatureGrab:FireServer(rightDetector, targetHRP, rightWeld)
            end)
            success = true
        end
    end
    
    return success
end

-- ========== テレポート（壁貫通強化） ==========
local function teleportToTarget(targetHRP)
    local myHRP = HRP()
    if not myHRP or not targetHRP then return false end
    
    if Settings.NoclipEnabled then
        -- 壁の中も貫通するように距離を詰める
        local direction = (targetHRP.Position - myHRP.Position).Unit
        myHRP.CFrame = CFrame.new(targetHRP.Position - direction * 1.5)
    else
        myHRP.CFrame = targetHRP.CFrame + Vector3.new(0, 2, -4)
    end
    return true
end

-- ========== 指名キック ==========
local function kickPlayer(targetPlayer)
    local blobman = findBlobman()
    if not blobman then
        OrionLib:MakeNotification({Name="エラー", Content="Blobmanが見つかりません", Time=1})
        return false
    end
    
    local targetHRP = HRP(targetPlayer.Character)
    if not targetHRP then
        OrionLib:MakeNotification({Name="エラー", Content="ターゲットが見つかりません", Time=1})
        return false
    end
    
    local myHRP = HRP()
    local originalPos = myHRP and myHRP.CFrame
    
    if myHRP then
        teleportToTarget(targetHRP)
        task.wait(0.05)
    end
    
    local success = executeKick(targetHRP, blobman)
    
    if myHRP and originalPos then
        pcall(function() myHRP.CFrame = originalPos end)
    end
    
    return success
end

-- ========== キック（1回） ==========
local function kickAllPlayersOnce()
    local blobman = findBlobman()
    if not blobman then
        OrionLib:MakeNotification({Name="エラー", Content="Blobmanが見つかりません", Time=1})
        return 0
    end
    
    local myHRP = HRP()
    local originalPos = myHRP and myHRP.CFrame
    local kickedCount = 0
    
    local targets = {}
    for _, player in ipairs(Players:GetPlayers()) do
        if player ~= LP and player.Character then
            local targetHRP = HRP(player.Character)
            if targetHRP then
                table.insert(targets, targetHRP)
            end
        end
    end
    
    for _, targetHRP in ipairs(targets) do
        if myHRP then
            teleportToTarget(targetHRP)
            task.wait(0.05)
        end
        
        if executeKick(targetHRP, blobman) then
            kickedCount = kickedCount + 1
        end
        
        task.wait(0.15)
    end
    
    if myHRP and originalPos then
        pcall(function() myHRP.CFrame = originalPos end)
    end
    
    return kickedCount
end

-- ========== キックループ（ON/OFF対応） ==========
local function startKickAllLoop()
    if Settings.KickAllLoop then return end
    
    Settings.KickAllLoop = task.spawn(function()
        while Settings.KickAllEnabled do
            local blobman = findBlobman()
            if not blobman then
                OrionLib:MakeNotification({Name="エラー", Content="Blobmanが見つかりません", Time=1})
                break
            end
            
            local myHRP = HRP()
            local originalPos = myHRP and myHRP.CFrame
            
            local targets = {}
            for _, player in ipairs(Players:GetPlayers()) do
                if player ~= LP and player.Character then
                    local targetHRP = HRP(player.Character)
                    if targetHRP then
                        table.insert(targets, targetHRP)
                    end
                end
            end
            
            for _, targetHRP in ipairs(targets) do
                if not Settings.KickAllEnabled then break end
                
                if myHRP then
                    teleportToTarget(targetHRP)
                    task.wait(0.05)
                end
                
                executeKick(targetHRP, blobman)
                task.wait(0.15)
            end
            
            if myHRP and originalPos then
                pcall(function() myHRP.CFrame = originalPos end)
            end
            
            if Settings.KickAllEnabled then
                task.wait(0.5)
            end
        end
        
        Settings.KickAllLoop = nil
    end)
end

local function stopKickAllLoop()
    Settings.KickAllEnabled = false
    Settings.KickAllLoop = nil
end

-- ========== プレイヤーリスト ==========
local function getPlayerList()
    local list = {}
    for _, player in ipairs(Players:GetPlayers()) do
        if player ~= LP then
            table.insert(list, player.DisplayName .. " (" .. player.Name .. ")")
        end
    end
    return list
end

local function getPlayerByDisplayName(displayString)
    for _, player in ipairs(Players:GetPlayers()) do
        local label = player.DisplayName .. " (" .. player.Name .. ")"
        if label == displayString then
            return player
        end
    end
    return nil
end

local selectedPlayerName = nil

-- ========== UI作成 ==========

local MainTab = Window:MakeTab({
    Name = "Kick",
    Icon = "rbxassetid://7733916988",
    PremiumOnly = false
})

-- バリア貫通トグル
MainTab:AddToggle({
    Name = "🧱 バリア貫通 (壁抜け)",
    Default = false,
    Color = Color3.fromRGB(255, 255, 0),
    Callback = function(state)
        Settings.NoclipEnabled = state
        if state then
            enableNoclip()
            OrionLib:MakeNotification({Name="バリア貫通", Content="🟢 有効", Time=1})
        else
            disableNoclip()
            OrionLib:MakeNotification({Name="バリア貫通", Content="🔴 無効", Time=1})
        end
    end
})

MainTab:AddSection({ Name = "🌀 スピンモード" })

-- スピンモードトグル
MainTab:AddToggle({
    Name = "🌀 スピンモード",
    Default = false,
    Color = Color3.fromRGB(0, 255, 255),
    Callback = function(state)
        Settings.SpinEnabled = state
        if state then
            enableSpin()
            OrionLib:MakeNotification({Name="スピンモード", Content="🟢 有効", Time=1})
        else
            disableSpin()
            OrionLib:MakeNotification({Name="スピンモード", Content="🔴 無効", Time=1})
        end
    end
})

-- スピン速度スライダー
MainTab:AddSlider({
    Name = "🌀 スピン速度",
    Min = 1,
    Max = 100,
    Default = 30,
    Color = Color3.fromRGB(0, 255, 255),
    Increment = 1,
    ValueName = "speed",
    Callback = function(value)
        Settings.SpinSpeed = value
    end
})

MainTab:AddSection({ Name = "🎯 指名キック" })

-- プレイヤードロップダウン
local playerDropdown = MainTab:AddDropdown({
    Name = "プレイヤー選択",
    Options = getPlayerList(),
    Callback = function(value)
        selectedPlayerName = value
    end
})

-- 更新ボタン
MainTab:AddButton({
    Name = "🔄 プレイヤーリスト更新",
    Callback = function()
        playerDropdown:Refresh(getPlayerList(), true)
    end
})

-- 指名キック実行
MainTab:AddButton({
    Name = "🦵 指名キック",
    Callback = function()
        if not selectedPlayerName then
            OrionLib:MakeNotification({Name="エラー", Content="プレイヤーを選択してください", Time=1})
            return
        end
        
        local target = getPlayerByDisplayName(selectedPlayerName)
        if target then
            if kickPlayer(target) then
                OrionLib:MakeNotification({Name="キック成功", Content=target.DisplayName, Time=1})
            else
                OrionLib:MakeNotification({Name="キック失敗", Content="もう一度お試しください", Time=1})
            end
        end
    end
})

-- テレポート
MainTab:AddButton({
    Name = "🚀 テレポート",
    Callback = function()
        if not selectedPlayerName then
            OrionLib:MakeNotification({Name="エラー", Content="プレイヤーを選択してください", Time=1})
            return
        end
        
        local target = getPlayerByDisplayName(selectedPlayerName)
        if target then
            local targetHRP = HRP(target.Character)
            if targetHRP then
                teleportToTarget(targetHRP)
                OrionLib:MakeNotification({Name="テレポート", Content=target.DisplayName, Time=1})
            end
        end
    end
})

MainTab:AddSection({ Name = "👥 キック" })

-- キックON/OFFトグル
MainTab:AddToggle({
    Name = "🔄 キック自動ループ",
    Default = false,
    Color = Color3.fromRGB(255, 0, 0),
    Callback = function(state)
        Settings.KickAllEnabled = state
        if state then
            startKickAllLoop()
            OrionLib:MakeNotification({Name="キック自動", Content="🟢 ON - キックし続けます", Time=2})
        else
            stopKickAllLoop()
            OrionLib:MakeNotification({Name="キック自動", Content="🔴 OFF - 停止しました", Time=2})
        end
    end
})

-- キックボタン（1回のみ）
MainTab:AddButton({
    Name = "💥 キック (1回のみ)",
    Callback = function()
        local count = kickAllPlayersOnce()
        OrionLib:MakeNotification({
            Name = "キック",
            Content = count .. " 人のプレイヤーをキックしました",
            Time = 2
        })
    end
})

MainTab:AddLabel("※ Blobmanに乗っている必要があります")
MainTab:AddLabel("※ バリア貫通ONで壁の向こうもキック可能")
MainTab:AddLabel("※ 自動ループONで入ってくる人を自動キック")

-- ========== プレイヤー追加/削除でリスト更新 ==========
Players.PlayerAdded:Connect(function()
    playerDropdown:Refresh(getPlayerList(), true)
end)

Players.PlayerRemoving:Connect(function()
    playerDropdown:Refresh(getPlayerList(), true)
end)

-- ========== 初期化 ==========
OrionLib:Init()

OrionLib:MakeNotification({
    Name = "Kick Hub シンプル版",
    Content = "✅ 指名キック\n✅ キック自動ループ\n✅ バリア貫通(最強)\n✅ スピンモード",
    Image = "rbxassetid://7733916988",
    Time = 4
})
