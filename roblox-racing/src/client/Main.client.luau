--!strict
-- クライアントの入口。自分の車が生成されたら、操作・カメラ・エフェクト・HUDをつなぐ。

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local CarConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("CarConfig"))
local VehicleController = require(script.Parent:WaitForChild("VehicleController"))
local InputController = require(script.Parent:WaitForChild("InputController"))
local CameraController = require(script.Parent:WaitForChild("CameraController"))
local VehicleEffects = require(script.Parent:WaitForChild("VehicleEffects"))
local Hud = require(script.Parent:WaitForChild("Hud"))

local player = Players.LocalPlayer
local carsFolder = workspace:WaitForChild("Cars")

-- 標準のキャラクター操作を止める(WASDやジャンプで車から降りないように)
local function disableDefaultControls()
	local ok, err = pcall(function()
		local playerModule = require(player:WaitForChild("PlayerScripts"):WaitForChild("PlayerModule") :: any)
		playerModule:GetControls():Disable()
	end)
	if not ok then
		warn("標準操作を無効にできませんでした: " .. tostring(err))
	end
end

local function lockCharacter(character: Model)
	local humanoid = character:WaitForChild("Humanoid") :: Humanoid
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Jumping, false)
	humanoid.JumpHeight = 0
	humanoid.JumpPower = 0
end

disableDefaultControls()
if player.Character then
	task.spawn(lockCharacter, player.Character)
end
player.CharacterAdded:Connect(lockCharacter)

VehicleEffects.StartRemoteWheels(player.UserId)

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

	local telemetry = controller:GetTelemetry()
	camera:Start(function()
		return telemetry
	end)

	local connections = {
		-- 物理の直前に力を加える
		RunService.PreSimulation:Connect(function(dt)
			if input:ConsumeReset() then
				controller:Reset()
			end
			controller:Step(dt, input:Read())
		end),
		-- 描画の直前に見た目を更新する
		RunService.PreRender:Connect(function(dt)
			telemetry = controller:GetTelemetry()
			effects:Update(dt, telemetry)
			hud:Update(telemetry)
		end),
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
