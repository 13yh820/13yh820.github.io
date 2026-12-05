--!strict
-- 走りの見た目と音: タイヤの位置合わせと回転、スキッド痕、タイヤスモーク、ニトロの炎、スピード線、エンジン音。
-- タイヤはすべての車について各クライアントがレイキャストで動かす(サーバーへの通信は不要)。

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local CarConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("CarConfig"))

-- 音のアセットIDを入れると鳴る(Creator Store で権利的に問題のない音を選ぶ)
local ENGINE_SOUND_ID = ""
local SKID_SOUND_ID = ""

local VehicleEffects = {}

type WheelVisual = {
	part: BasePart,
	rim: BasePart?, -- ホイールの色(タイヤと一緒に動かす)
	offset: Vector3,
	front: boolean,
	spin: number,
	height: number,
}

type CarVisual = {
	model: Model,
	chassis: BasePart,
	tuning: CarConfig.Tuning,
	wheels: { WheelVisual },
	params: RaycastParams,
}

local function readStats(model: Model): CarConfig.Stats
	return {
		speed = model:GetAttribute("Speed") :: number? or 150,
		accel = model:GetAttribute("Accel") :: number? or 150,
		handling = model:GetAttribute("Handling") :: number? or 150,
		nitro = model:GetAttribute("Nitro") :: number? or 150,
	}
end

local function createCarVisual(model: Model): CarVisual?
	local chassis = model.PrimaryPart
	local wheelFolder = model:FindFirstChild("Wheels")
	if not chassis or not wheelFolder then
		return nil
	end
	local tuning = CarConfig.BuildTuning(readStats(model))
	local wheels = {}
	for _, part in wheelFolder:GetChildren() do
		local index = part:GetAttribute("Index") :: number?
		if part:IsA("BasePart") and index and tuning.wheelOffsets[index] then
			table.insert(wheels, {
				part = part,
				rim = part:FindFirstChild("Rim") :: BasePart?,
				offset = tuning.wheelOffsets[index],
				front = index <= 2,
				spin = 0,
				height = tuning.suspensionRest,
			})
		end
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { workspace:FindFirstChild("Cars") or model }
	return { model = model, chassis = chassis, tuning = tuning, wheels = wheels, params = params }
end

-- タイヤの位置と回転を更新する。steer が nil のときはヨー角速度から推定する(他プレイヤーの車)
local function updateWheels(car: CarVisual, dt: number, steer: number?)
	local chassis = car.chassis
	local cf = chassis.CFrame
	local up = cf.UpVector
	local t = car.tuning
	local velocity = chassis.AssemblyLinearVelocity
	local forwardSpeed = velocity:Dot(cf.LookVector)
	local steerValue = steer
	if steerValue == nil then
		local yaw = chassis.AssemblyAngularVelocity:Dot(up)
		steerValue = math.clamp(-yaw / t.maxYawRate, -1, 1)
	end
	local steerAngle = -(steerValue :: number) * math.rad(28)
	local rayLength = t.suspensionRest + t.wheelRadius

	for _, wheel in car.wheels do
		local origin = cf:PointToWorldSpace(wheel.offset)
		local result = workspace:Raycast(origin, -up * rayLength, car.params)
		local targetHeight = if result then result.Distance - t.wheelRadius else t.suspensionRest
		-- 着地の瞬間にタイヤが瞬間移動しないよう少しだけ滑らかにする
		wheel.height += (targetHeight - wheel.height) * math.min(1, 30 * dt)
		wheel.spin = (wheel.spin + forwardSpeed / t.wheelRadius * dt) % (math.pi * 2)

		local yaw = if wheel.front then steerAngle else 0
		-- 円柱の軸は X 方向。回転は X 軸まわり(前進でタイヤが前に転がる向き)
		local wheelCFrame = cf
			* CFrame.new(wheel.offset - Vector3.new(0, wheel.height, 0))
			* CFrame.Angles(0, yaw, 0)
			* CFrame.Angles(-wheel.spin, 0, 0)
		wheel.part.CFrame = wheelCFrame
		if wheel.rim then
			wheel.rim.CFrame = wheelCFrame
		end
	end
end

local function makeEmitter(props: { [string]: any }): ParticleEmitter
	local emitter = Instance.new("ParticleEmitter")
	emitter.Enabled = false
	for key, value in props do
		(emitter :: any)[key] = value
	end
	return emitter
end

local function makeSound(id: string, parent: Instance, looped: boolean): Sound?
	if id == "" then
		return nil
	end
	local sound = Instance.new("Sound")
	sound.SoundId = id
	sound.Looped = looped
	sound.Volume = 0.5
	sound.RollOffMaxDistance = 300
	sound.Parent = parent
	return sound
end

-- 自分の車用のエフェクト一式
export type LocalEffects = {
	Update: (self: LocalEffects, dt: number, telemetry: any) -> (),
	Destroy: (self: LocalEffects) -> (),
}

function VehicleEffects.CreateLocal(model: Model): LocalEffects
	local car = createCarVisual(model)
	assert(car, "車のモデルにPrimaryPartかWheelsが見つかりません")
	local chassis = car.chassis
	local t = car.tuning
	local instances: { Instance } = {}

	-- 後輪の接地点(スキッド痕とスモーク用)
	local skidAnchors: { { part: BasePart, trail: Trail, smoke: ParticleEmitter, offset: Vector3 } } = {}
	for i = 3, 4 do
		local anchor = Instance.new("Part")
		anchor.Name = "SkidAnchor"
		anchor.Anchored = true
		anchor.CanCollide = false
		anchor.CanQuery = false
		anchor.CanTouch = false
		anchor.Transparency = 1
		anchor.Size = Vector3.new(0.2, 0.2, 0.2)

		local a0 = Instance.new("Attachment")
		a0.Position = Vector3.new(-0.5, 0, 0)
		a0.Parent = anchor
		local a1 = Instance.new("Attachment")
		a1.Position = Vector3.new(0.5, 0, 0)
		a1.Parent = anchor

		local trail = Instance.new("Trail")
		trail.Attachment0 = a0
		trail.Attachment1 = a1
		trail.Color = ColorSequence.new(Color3.fromRGB(15, 15, 15))
		trail.Transparency = NumberSequence.new(0.35, 1)
		trail.Lifetime = 4
		trail.MinLength = 0.2
		trail.FaceCamera = false
		trail.Enabled = false
		trail.Parent = anchor

		local smoke = makeEmitter({
			Color = ColorSequence.new(Color3.fromRGB(235, 235, 235)),
			Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.5), NumberSequenceKeypoint.new(1, 6) }),
			Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.55), NumberSequenceKeypoint.new(1, 1) }),
			Lifetime = NumberRange.new(0.6, 1.2),
			Rate = 40,
			Speed = NumberRange.new(2, 5),
			SpreadAngle = Vector2.new(40, 40),
			Drag = 3,
			EmissionDirection = Enum.NormalId.Top,
		})
		smoke.Parent = anchor

		anchor.Parent = workspace
		table.insert(instances, anchor)
		table.insert(skidAnchors, { part = anchor, trail = trail, smoke = smoke, offset = t.wheelOffsets[i] })
	end

	-- ニトロの炎(車体後部)
	local exhaust = Instance.new("Attachment")
	exhaust.Name = "Exhaust"
	exhaust.Position = Vector3.new(0, -0.2, t.bodySize.Z / 2 + 0.3)
	exhaust.Parent = chassis
	table.insert(instances, exhaust)
	local flame = makeEmitter({
		Color = ColorSequence.new(Color3.fromRGB(90, 170, 255), Color3.fromRGB(255, 140, 40)),
		LightEmission = 1,
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.4), NumberSequenceKeypoint.new(1, 0) }),
		Lifetime = NumberRange.new(0.08, 0.16),
		Rate = 120,
		Speed = NumberRange.new(30, 40),
		EmissionDirection = Enum.NormalId.Back,
		LockedToPart = true,
	})
	flame.Parent = exhaust

	-- スピード線(カメラの前に置いた透明パーツから手前に飛ばす)
	local linesPart = Instance.new("Part")
	linesPart.Name = "SpeedLines"
	linesPart.Anchored = true
	linesPart.CanCollide = false
	linesPart.CanQuery = false
	linesPart.CanTouch = false
	linesPart.Transparency = 1
	linesPart.Size = Vector3.new(40, 24, 1)
	linesPart.Parent = workspace
	table.insert(instances, linesPart)
	local lines = makeEmitter({
		Color = ColorSequence.new(Color3.new(1, 1, 1)),
		LightEmission = 0.6,
		Transparency = NumberSequence.new(0.6, 1),
		Size = NumberSequence.new(0.06),
		Squash = NumberSequence.new(-3),
		Lifetime = NumberRange.new(0.12, 0.2),
		Speed = NumberRange.new(160, 220),
		EmissionDirection = Enum.NormalId.Back,
		Shape = Enum.ParticleEmitterShape.Box,
		ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume,
		LockedToPart = true,
		Rate = 0,
	})
	lines.Enabled = true
	lines.Parent = linesPart

	local engine = makeSound(ENGINE_SOUND_ID, chassis, true)
	local skid = makeSound(SKID_SOUND_ID, chassis, true)
	if engine then
		engine:Play()
		table.insert(instances, engine)
	end
	if skid then
		table.insert(instances, skid)
	end

	local effects = {}

	function effects.Update(_self: LocalEffects, dt: number, telemetry: any)
		updateWheels(car, dt, telemetry.steer)

		local cf = chassis.CFrame
		local drifting = telemetry.drifting and telemetry.grounded
		for _, skidAnchor in skidAnchors do
			local origin = cf:PointToWorldSpace(skidAnchor.offset)
			local result = workspace:Raycast(origin, -cf.UpVector * (t.suspensionRest + t.wheelRadius + 0.5), car.params)
			local onGround = result ~= nil
			if result then
				local flat = (cf.LookVector - result.Normal * cf.LookVector:Dot(result.Normal)).Unit
				skidAnchor.part.CFrame = CFrame.lookAt(result.Position + result.Normal * 0.05, result.Position + flat, result.Normal)
			end
			skidAnchor.trail.Enabled = drifting and onGround
			skidAnchor.smoke.Enabled = drifting and onGround
		end

		flame.Enabled = telemetry.boosting

		local camera = workspace.CurrentCamera
		linesPart.CFrame = camera.CFrame * CFrame.new(0, 0, -18)
		local ratio = telemetry.speedRatio
		lines.Rate = if ratio > 0.55 then (ratio - 0.55) * 300 + (if telemetry.boosting then 120 else 0) else 0

		if engine then
			engine.PlaybackSpeed = 0.7 + math.min(ratio, 1.3) * 1.1
			engine.Volume = 0.35 + math.min(ratio, 1) * 0.3
		end
		if skid then
			if drifting and not skid.IsPlaying then
				skid:Play()
			elseif not drifting and skid.IsPlaying then
				skid:Stop()
			end
		end
	end

	function effects.Destroy(_self: LocalEffects)
		for _, inst in instances do
			inst:Destroy()
		end
	end

	return (effects :: any) :: LocalEffects
end

-- 他プレイヤーの車のタイヤを動かす(自分の車は除く)
function VehicleEffects.StartRemoteWheels(localUserId: number): RBXScriptConnection
	local carsFolder = workspace:WaitForChild("Cars")
	local visuals: { [Model]: CarVisual } = {}

	carsFolder.ChildRemoved:Connect(function(child)
		visuals[child :: Model] = nil
	end)

	-- 自分がレース中なら、別のレースの車と自由走行の車を薄く表示する(当たらない車だと分かるように)
	local faded: { [Model]: boolean } = {}
	local function setFade(model: Model, fade: boolean)
		if (faded[model] == true) == fade then
			return
		end
		faded[model] = fade
		for _, part in model:GetDescendants() do
			if part:IsA("BasePart") then
				part.LocalTransparencyModifier = if fade then 0.75 else 0
			end
		end
	end
	carsFolder.ChildRemoved:Connect(function(child)
		faded[child :: Model] = nil
	end)

	return RunService.PreRender:Connect(function(dt)
		local myRace: number? = nil
		for _, child in carsFolder:GetChildren() do
			if child:GetAttribute("OwnerUserId") == localUserId then
				myRace = child:GetAttribute("RaceId") :: number?
			end
		end
		for _, child in carsFolder:GetChildren() do
			if not child:IsA("Model") or child:GetAttribute("OwnerUserId") == localUserId then
				continue
			end
			setFade(child, myRace ~= nil and child:GetAttribute("RaceId") ~= myRace)
			local visual = visuals[child]
			if not visual then
				local created = createCarVisual(child)
				if not created then
					continue
				end
				visual = created
				visuals[child] = created
			end
			updateWheels(visual, dt, nil)
		end
	end)
end

return VehicleEffects
