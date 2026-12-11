--!strict
-- クライアントの入口。自分の車が生成されたら、操作・カメラ・エフェクト・HUDをつなぐ。

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local CarConfig = require(Shared:WaitForChild("CarConfig"))
local VehicleController = require(Shared:WaitForChild("VehicleController"))
local InputController = require(script.Parent:WaitForChild("InputController"))
local CameraController = require(script.Parent:WaitForChild("CameraController"))
local VehicleEffects = require(script.Parent:WaitForChild("VehicleEffects"))
local Hud = require(script.Parent:WaitForChild("Hud"))
local RaceClient = require(script.Parent:WaitForChild("RaceClient"))
local GarageClient = require(script.Parent:WaitForChild("GarageClient"))

local PERFECT_START_BOOST = 1.2
local SLIPSTREAM_DELAY = 0.6 -- 真後ろにこの秒数いたら効き始める
local NO_INPUT: VehicleController.Input = { throttle = 0, brake = 0, steer = 0, drift = false, nitro = false }

local player = Players.LocalPlayer
local carsFolder = workspace:WaitForChild("Cars")

local function lockCharacter(character: Model)
	local humanoid = character:WaitForChild("Humanoid") :: Humanoid
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Jumping, false)
	humanoid.JumpHeight = 0
	humanoid.JumpPower = 0

	-- Disable は移動を止めるために Player:Move を呼ぶ。読み込み中に再生成された場合は新しいキャラに任せる。
	local ok, err = pcall(function()
		local playerModule = require(player:WaitForChild("PlayerScripts"):WaitForChild("PlayerModule") :: any)
		if player.Character == character and humanoid.Parent == character then
			playerModule:GetControls():Disable()
		end
	end)
	if not ok then
		warn("標準操作を無効にできませんでした: " .. tostring(err))
	end
end

player.CharacterAdded:Connect(lockCharacter)
if player.Character then
	task.spawn(lockCharacter, player.Character)
end

VehicleEffects.StartRemoteWheels(player.UserId)

-- レースの画面は車が作り直されても使い続ける(サーバーからの通知を取りこぼさないため)
local race = RaceClient.new()
local garage = GarageClient.new(function()
	return race:CanOpenGarage()
end)
race.onOpenGarage = function()
	garage:Open()
end
garage.onRace = function()
	race:RequestRace()
end

local active: { cleanup: () -> () }? = nil

local function readStats(model: Model): CarConfig.Stats
	return {
		speed = model:GetAttribute("Speed") :: number,
		accel = model:GetAttribute("Accel") :: number,
		handling = model:GetAttribute("Handling") :: number,
		nitro = model:GetAttribute("Nitro") :: number,
	}
end

local function startDriving(model: Model)
	if active then
		active.cleanup()
	end
	if not model.PrimaryPart then
		model:GetPropertyChangedSignal("PrimaryPart"):Wait()
	end

	local tuning = CarConfig.BuildTuning(readStats(model))
	local controller = VehicleController.new(model, tuning)
	local input = InputController.new()
	local camera = CameraController.new(model.PrimaryPart :: BasePart)
	local effects = VehicleEffects.CreateLocal(model)
	local hud = Hud.new()

	controller.onDriftEnd = function(_driftTime, gotMiniBoost)
		if gotMiniBoost then
			hud:Popup("MINI BOOST!")
		end
	end
	race.onPerfectStart = function()
		controller:GiveBoost(PERFECT_START_BOOST)
		hud:Popup("PERFECT START!")
	end

	local telemetry = controller:GetTelemetry()
	local latestInput = input:Read()

	-- スリップストリームの判定: 前方6〜35stud・左右3.5stud以内に車がいて、時速60以上
	local slipTime = 0
	local function updateSlipstream(dt: number)
		local chassis = model.PrimaryPart :: BasePart
		local cf = chassis.CFrame
		local speed = chassis.AssemblyLinearVelocity:Dot(cf.LookVector)
		local myRace = model:GetAttribute("RaceId")
		local behind = false
		if speed > 60 then
			for _, other in carsFolder:GetChildren() do
				if other == model or not other:IsA("Model") or not other.PrimaryPart then
					continue
				end
				-- レース中は同じレースの車だけ(すり抜ける車では効かない)
				if myRace ~= nil and other:GetAttribute("RaceId") ~= myRace then
					continue
				end
				local rel = cf:PointToObjectSpace((other.PrimaryPart :: BasePart).Position)
				if -rel.Z > 6 and -rel.Z < 35 and math.abs(rel.X) < 3.5 and math.abs(rel.Y) < 4 then
					behind = true
					break
				end
			end
		end
		slipTime = if behind then slipTime + dt else math.max(0, slipTime - dt * 2)
		controller.slipstream = slipTime >= SLIPSTREAM_DELAY
	end
	camera:Start(function()
		return telemetry
	end)
	garage:Attach(model.PrimaryPart :: BasePart, camera)

	-- ガレージで強化したら、サーバーが属性を書き換える → チューニングを作り直す
	local function refreshTuning()
		controller.tuning = CarConfig.BuildTuning(readStats(model))
	end

	local connections = {
		-- 物理の直前に力を加える。カウントダウン中は入力を止める(サスペンションは動かし続ける)
		RunService.PreSimulation:Connect(function(dt)
			if input:ConsumeReset() then
				controller:Reset()
			end
			latestInput = input:Read()
			updateSlipstream(dt)
			local locked = race:IsLocked() or garage:IsOpen()
			controller:Step(dt, if locked then NO_INPUT else latestInput)
		end),
		-- 描画の直前に見た目を更新する
		RunService.PreRender:Connect(function(dt)
			telemetry = controller:GetTelemetry()
			effects:Update(dt, telemetry)
			hud:Update(telemetry)
			race:Update(dt, latestInput, telemetry)
			-- レース中は上部のボタンを隠し、ガレージは閉じる
			local racing = race:IsRacing()
			garage:SetTopBarVisible(race:CanOpenGarage())
			if racing and garage:IsOpen() then
				garage:Close()
			end
		end),
		model:GetAttributeChangedSignal("Speed"):Connect(refreshTuning),
		model:GetAttributeChangedSignal("Accel"):Connect(refreshTuning),
		model:GetAttributeChangedSignal("Handling"):Connect(refreshTuning),
		model:GetAttributeChangedSignal("Nitro"):Connect(refreshTuning),
	}

	local cleaned = false
	local function cleanup()
		if cleaned then
			return
		end
		cleaned = true
		for _, c in connections do
			c:Disconnect()
		end
		camera:Destroy()
		input:Destroy()
		effects:Destroy()
		hud:Destroy()
		active = nil
	end
	table.insert(connections, model.AncestryChanged:Connect(function(_, parent)
		if parent == nil then
			cleanup()
		end
	end))
	active = { cleanup = cleanup }
end

local function isMine(child: Instance): boolean
	return child:IsA("Model") and child:GetAttribute("OwnerUserId") == player.UserId
end

carsFolder.ChildAdded:Connect(function(child)
	-- 属性が複製されるのを1フレーム待つ
	task.defer(function()
		if isMine(child) then
			startDriving(child :: Model)
		end
	end)
end)
for _, child in carsFolder:GetChildren() do
	if isMine(child) then
		startDriving(child :: Model)
	end
end
