--!strict
-- 追従カメラ。位置はばね風(指数減衰)で追いかけ、速度に応じて画角を広げる。
-- コーナーでは曲がる方向を少し先に見せ、ニトロ中は画角を一気に開いて軽く揺らす。

local RunService = game:GetService("RunService")

local CameraController = {}
CameraController.__index = CameraController

export type CameraController = typeof(setmetatable(
	{} :: {
		camera: Camera,
		chassis: BasePart,
		position: Vector3,
		lookAt: Vector3,
		fov: number,
		shakeTime: number,
		bindName: string,
		-- ガレージなどで別のカメラにしたいときに設定する(nil を返せば通常のカメラ)
		override: ((dt: number) -> CFrame?)?,
	},
	CameraController
))

local BASE_FOV = 70
local SPEED_FOV = 20
local BOOST_FOV = 10
local DISTANCE = 15
local HEIGHT = 5.5
local POSITION_SHARPNESS = 10 -- 大きいほどカメラがきびきび追従する
local LOOK_SHARPNESS = 14
local FOV_SHARPNESS = 4

local function damp(current: Vector3, target: Vector3, sharpness: number, dt: number): Vector3
	return current:Lerp(target, 1 - math.exp(-sharpness * dt))
end

local function dampNumber(current: number, target: number, sharpness: number, dt: number): number
	return current + (target - current) * (1 - math.exp(-sharpness * dt))
end

function CameraController.new(chassis: BasePart): CameraController
	local camera = workspace.CurrentCamera
	camera.CameraType = Enum.CameraType.Scriptable
	local cf = chassis.CFrame
	local self = setmetatable({
		camera = camera,
		chassis = chassis,
		position = cf:PointToWorldSpace(Vector3.new(0, HEIGHT, DISTANCE)),
		lookAt = chassis.Position,
		fov = BASE_FOV,
		shakeTime = 0,
		bindName = "RacingCamera",
		override = nil,
	}, CameraController)
	return self
end

-- telemetry は VehicleController:GetTelemetry() の結果
function CameraController.Start(self: CameraController, getTelemetry: () -> any)
	RunService:BindToRenderStep(self.bindName, Enum.RenderPriority.Camera.Value + 1, function(dt)
		self:_update(dt, getTelemetry())
	end)
end

function CameraController._update(self: CameraController, dt: number, telemetry: any)
	if self.override then
		local cf = self.override(dt)
		if cf then
			-- 通常カメラに戻ったとき飛ばないよう、位置も合わせておく
			self.position = cf.Position
			self.lookAt = cf.Position + cf.LookVector * 10
			self.fov = dampNumber(self.fov, 60, FOV_SHARPNESS, dt)
			self.camera.FieldOfView = self.fov
			self.camera.CFrame = cf
			return
		end
	end
	local chassis = self.chassis
	local cf = chassis.CFrame
	local velocity = chassis.AssemblyLinearVelocity
	local speedRatio: number = telemetry.speedRatio

	-- 水平の向きだけを使う(車体のロールやピッチでカメラが揺れないように)
	local flatLook = cf.LookVector * Vector3.new(1, 0, 1)
	if flatLook.Magnitude < 0.05 then
		flatLook = Vector3.new(0, 0, -1)
	end
	flatLook = flatLook.Unit

	-- 速いほど少し後ろに引く。ドリフト中は進行方向寄りから見る
	local heading = flatLook
	local planarVelocity = velocity * Vector3.new(1, 0, 1)
	if telemetry.drifting and planarVelocity.Magnitude > 10 then
		heading = flatLook:Lerp(planarVelocity.Unit, 0.45).Unit
	end
	local distance = DISTANCE + speedRatio * 3
	local targetPosition = chassis.Position - heading * distance + Vector3.new(0, HEIGHT, 0)

	-- 先読み: 曲がる方向に少し視線をずらす
	local rightFlat = Vector3.new(-flatLook.Z, 0, flatLook.X)
	local targetLook = chassis.Position + flatLook * (8 + speedRatio * 10) + rightFlat * telemetry.steer * 3 + Vector3.new(0, 1.5, 0)

	self.position = damp(self.position, targetPosition, POSITION_SHARPNESS, dt)
	self.lookAt = damp(self.lookAt, targetLook, LOOK_SHARPNESS, dt)

	local targetFov = BASE_FOV + SPEED_FOV * math.min(speedRatio, 1.2) + (if telemetry.boosting then BOOST_FOV else 0)
	self.fov = dampNumber(self.fov, targetFov, if telemetry.boosting then FOV_SHARPNESS * 2.5 else FOV_SHARPNESS, dt)

	-- ニトロ中の小さな揺れ
	local shake = Vector3.zero
	if telemetry.boosting then
		self.shakeTime += dt
		local s = self.shakeTime * 40
		shake = Vector3.new(math.noise(s, 0, 0), math.noise(0, s, 0), 0) * 0.18
	end

	self.camera.FieldOfView = self.fov
	self.camera.CFrame = CFrame.lookAt(self.position + shake, self.lookAt)
end

function CameraController.Destroy(self: CameraController)
	RunService:UnbindFromRenderStep(self.bindName)
	self.camera.CameraType = Enum.CameraType.Custom
	self.camera.FieldOfView = BASE_FOV
end

return CameraController
