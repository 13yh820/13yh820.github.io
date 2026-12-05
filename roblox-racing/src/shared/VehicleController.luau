--!strict
-- レイキャスト式サスペンションのアーケード寄り車両コントローラー。
-- 自分の車はネットワーク所有権を持っているので、クライアントが直接インパルスを与える。
--
-- 1ステップの処理:
--   1. 4輪それぞれ下向きにレイを飛ばし、ばねとダンパーで車体を支える
--   2. タイヤ位置の横滑り速度を打ち消す(グリップ)。ドリフト中は後輪のグリップを下げる
--   3. 接地していれば前方へ駆動力、ブレーキ、空気抵抗
--   4. 旋回は目標の角速度に近づける方式(速度でハンドルの切れ角を調整、ドリフト中はカウンターステアを補助)
--   5. ニトロ、ドリフトの判定、ミニブースト

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CarConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("CarConfig"))

export type Input = {
	throttle: number, -- 0〜1
	brake: number, -- 0〜1(停止中は後退)
	steer: number, -- -1〜1(右が正)
	drift: boolean,
	nitro: boolean,
}

export type WheelState = {
	grounded: boolean,
	compression: number,
	contactPoint: Vector3,
	contactNormal: Vector3,
}

export type Telemetry = {
	speed: number, -- 前方向の速度(stud/s ≒ km/h)
	speedRatio: number, -- 最高速に対する割合
	grounded: boolean,
	drifting: boolean,
	driftAngle: number, -- 度
	driftTime: number,
	nitro: number, -- 0〜1
	boosting: boolean,
	steer: number,
	slipstream: boolean,
}

local VehicleController = {}
VehicleController.__index = VehicleController

export type VehicleController = typeof(setmetatable(
	{} :: {
		model: Model,
		chassis: BasePart,
		tuning: CarConfig.Tuning,
		raycastParams: RaycastParams,
		wheels: { WheelState },
		lastCompression: { number },
		steer: number,
		nitro: number,
		drifting: boolean,
		driftTime: number,
		driftAngle: number,
		boostTimer: number,
		boosting: boolean,
		slipstream: boolean, -- 前の車の真後ろにいる(外から設定する)
		onDriftEnd: ((driftTime: number, gotMiniBoost: boolean) -> ())?,
	},
	VehicleController
))

function VehicleController.new(model: Model, tuning: CarConfig.Tuning): VehicleController
	local chassis = model.PrimaryPart :: BasePart
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local exclude: { Instance } = { model }
	local carsFolder = workspace:FindFirstChild("Cars")
	if carsFolder then
		table.insert(exclude, carsFolder) -- 他の車の上には着地判定しない
	end
	params.FilterDescendantsInstances = exclude

	local wheels = {}
	local last = {}
	for i = 1, #tuning.wheelOffsets do
		wheels[i] = {
			grounded = false,
			compression = 0,
			contactPoint = chassis.Position,
			contactNormal = Vector3.yAxis,
		}
		last[i] = 0
	end

	local self = setmetatable({
		model = model,
		chassis = chassis,
		tuning = tuning,
		raycastParams = params,
		wheels = wheels,
		lastCompression = last,
		steer = 0,
		nitro = tuning.nitroStartAmount,
		drifting = false,
		driftTime = 0,
		driftAngle = 0,
		boostTimer = 0,
		boosting = false,
		slipstream = false,
		onDriftEnd = nil,
	}, VehicleController)
	return self
end

local function moveTowards(current: number, target: number, maxDelta: number): number
	if math.abs(target - current) <= maxDelta then
		return target
	end
	return current + math.sign(target - current) * maxDelta
end

-- 外部(スタートダッシュ判定など)から一時的なブーストを与える
function VehicleController.GiveBoost(self: VehicleController, seconds: number)
	self.boostTimer = math.max(self.boostTimer, seconds)
end

function VehicleController.AddNitro(self: VehicleController, amount: number)
	self.nitro = math.clamp(self.nitro + amount, 0, 1)
end

-- 横転したときや落ちたときの復帰。向きはヨー(水平の向き)だけ残す
function VehicleController.Reset(self: VehicleController)
	local chassis = self.chassis
	local look = chassis.CFrame.LookVector * Vector3.new(1, 0, 1)
	if look.Magnitude < 0.1 then
		look = Vector3.new(0, 0, -1)
	end
	local position = chassis.Position + Vector3.new(0, 6, 0)
	chassis.AssemblyLinearVelocity = Vector3.zero
	chassis.AssemblyAngularVelocity = Vector3.zero
	self.model:PivotTo(CFrame.lookAt(position, position + look.Unit))
end

function VehicleController.Step(self: VehicleController, dt: number, input: Input)
	local t = self.tuning
	local chassis = self.chassis
	local cf = chassis.CFrame
	local up = cf.UpVector
	local forward = cf.LookVector
	local right = cf.RightVector
	local mass = chassis.AssemblyMass
	local wheelCount = #t.wheelOffsets
	local massPerWheel = mass / wheelCount
	local gravity = workspace.Gravity

	-- ハンドル値を滑らかにする(キーボードのオン/オフ入力をアナログ風に)
	local steerTarget = math.clamp(input.steer, -1, 1)
	local steerRate = if math.abs(steerTarget) < math.abs(self.steer) or math.sign(steerTarget) ~= math.sign(self.steer)
		then t.steerReturnSpeed
		else t.steerSpeed
	self.steer = moveTowards(self.steer, steerTarget, steerRate * dt)

	-- 1. サスペンション
	local omega = 2 * math.pi * t.springFrequency
	local stiffness = massPerWheel * omega * omega
	local damping = 2 * t.dampingRatio * math.sqrt(stiffness * massPerWheel)
	local rayLength = t.suspensionRest + t.wheelRadius
	local groundedCount = 0
	local groundNormal = Vector3.zero

	for i, offset in t.wheelOffsets do
		local origin = cf:PointToWorldSpace(offset)
		local result = workspace:Raycast(origin, -up * rayLength, self.raycastParams)
		local wheel = self.wheels[i]
		if result then
			local compression = rayLength - result.Distance
			local compressionVelocity = (compression - self.lastCompression[i]) / dt
			self.lastCompression[i] = compression
			local force = math.max(0, stiffness * compression + damping * compressionVelocity)
			chassis:ApplyImpulseAtPosition(up * force * dt, origin)

			wheel.grounded = true
			wheel.compression = compression
			wheel.contactPoint = result.Position
			wheel.contactNormal = result.Normal
			groundedCount += 1
			groundNormal += result.Normal
		else
			self.lastCompression[i] = 0
			wheel.grounded = false
			wheel.compression = 0
		end
	end

	local grounded = groundedCount >= 2
	local velocity = chassis.AssemblyLinearVelocity
	local forwardSpeed = velocity:Dot(forward)
	local lateralSpeed = velocity:Dot(right)
	local planarSpeed = math.sqrt(forwardSpeed * forwardSpeed + lateralSpeed * lateralSpeed)

	-- 5a. ドリフトの判定(先に決めて、グリップと旋回に反映する)
	local slipAngle = if planarSpeed > 5 then math.deg(math.atan2(lateralSpeed, math.abs(forwardSpeed))) else 0
	local wantsDrift = input.drift and grounded and forwardSpeed > t.driftMinSpeed and math.abs(self.steer) > 0.25
	if wantsDrift and not self.drifting then
		self.drifting = true
		self.driftTime = 0
	elseif self.drifting and (not input.drift or not grounded or forwardSpeed < t.driftMinSpeed * 0.6) then
		local gotBoost = self.driftTime >= t.miniBoostDriftTime
		if gotBoost then
			self:GiveBoost(t.miniBoostDuration)
		end
		if self.onDriftEnd then
			self.onDriftEnd(self.driftTime, gotBoost)
		end
		self.drifting = false
	end
	if self.drifting then
		self.driftTime += dt
	end
	self.driftAngle = slipAngle

	if grounded then
		groundNormal = groundNormal.Unit
		-- 斜面に沿った前方向
		local driveDir = (forward - groundNormal * forward:Dot(groundNormal)).Unit

		-- 2. 横グリップ(タイヤ1本ずつ)。後輪は index 3,4
		for i, wheel in self.wheels do
			if not wheel.grounded then
				continue
			end
			local pointVelocity = chassis:GetVelocityAtPosition(wheel.contactPoint)
			local lateral = pointVelocity:Dot(right)
			local grip = t.lateralGrip
			if self.drifting and i > 2 then
				grip *= t.driftRearGrip
			end
			local accel = math.clamp(-lateral * grip, -t.maxLateralAccel, t.maxLateralAccel)
			chassis:ApplyImpulseAtPosition(right * accel * massPerWheel * dt, wheel.contactPoint)
		end

		-- 3. 駆動・ブレーキ・抵抗
		self.boosting = false
		local topSpeed = t.topSpeed
		local accel = 0
		local nitroActive = input.nitro and self.nitro > 0 and input.throttle > 0.1
		if nitroActive then
			self.nitro = math.max(0, self.nitro - t.nitroDrainPerSecond * dt)
		end
		if nitroActive or self.boostTimer > 0 then
			self.boosting = true
			topSpeed *= t.nitroTopSpeedMultiplier
		end
		-- スリップストリーム: 空気抵抗が減る分、少し伸びる(後ろの車に逆転のチャンス)
		if self.slipstream then
			topSpeed *= 1.06
			accel += t.maxAccel * 0.35 * input.throttle
		end

		if input.throttle > 0 and forwardSpeed >= -2 then
			local ratio = math.clamp(forwardSpeed / topSpeed, 0, 1)
			accel += t.maxAccel * input.throttle * math.max(0, 1 - ratio ^ 1.6)
			if self.boosting then
				accel += t.nitroAccel * math.max(0, 1 - ratio ^ 3)
			end
		end
		if input.throttle > 0 and forwardSpeed < -2 then
			accel += t.brakeDecel * input.throttle -- 後退中にアクセル → まず止める
		end
		if input.brake > 0 then
			if forwardSpeed > 2 then
				accel -= t.brakeDecel * input.brake
			elseif forwardSpeed > -t.reverseTopSpeed then
				accel -= t.maxAccel * 0.6 * input.brake -- 後退
			end
		end
		if input.throttle == 0 and input.brake == 0 then
			accel -= math.sign(forwardSpeed) * math.min(math.abs(forwardSpeed) / dt, t.rollingResistance)
		end
		accel -= math.sign(forwardSpeed) * forwardSpeed * forwardSpeed * t.dragCoefficient

		chassis:ApplyImpulse(driveDir * accel * mass * dt)

		-- 4. 旋回(目標の角速度に近づける)
		local speedFactor = math.clamp(math.abs(forwardSpeed) / 18, 0, 1)
		local highSpeedScale = 1 + (t.highSpeedSteerScale - 1) * math.clamp(math.abs(forwardSpeed) / t.topSpeed, 0, 1)
		local direction = if forwardSpeed >= 0 then 1 else -1
		local targetYaw = -self.steer * t.maxYawRate * speedFactor * highSpeedScale * direction
		if self.drifting then
			targetYaw *= t.driftYawBoost
			-- 角度が付きすぎたら自動でカウンターステア
			local excess = math.abs(slipAngle) - t.maxDriftAngle
			-- (横速度が負=車の左へ流れている → 正のヨーで鼻先を左へ戻す)
			if excess > 0 then
				targetYaw += -math.sign(slipAngle) * math.rad(excess) * t.counterSteerAssist
			end
		end

		local angular = chassis.AssemblyAngularVelocity
		local currentYaw = angular:Dot(up)
		local newYaw = currentYaw + (targetYaw - currentYaw) * math.min(1, t.yawResponse * dt)
		-- ロールとピッチの揺れを少し抑える(サスペンションだけだと揺れが残る)
		local rollPitch = angular - up * currentYaw
		chassis.AssemblyAngularVelocity = up * newYaw + rollPitch * math.max(0, 1 - 3 * dt)

		-- 5b. ドリフトでニトロを貯める
		if self.drifting then
			local angleFactor = math.clamp(math.abs(slipAngle) / 30, 0, 1.5)
			self.nitro = math.min(1, self.nitro + t.nitroGainPerDriftSecond * angleFactor * dt)
		end
	else
		-- 空中: 少しだけ向きを変えられる。ゆっくり水平に戻す
		self.boosting = self.boostTimer > 0
		local angular = chassis.AssemblyAngularVelocity
		local control = (-up * self.steer * t.airControl + right * (input.brake - input.throttle) * t.airControl * 0.5) * dt
		local uprightAxis = up:Cross(Vector3.yAxis)
		chassis.AssemblyAngularVelocity = angular + control + uprightAxis * t.uprightAssist * dt
	end

	if self.boostTimer > 0 then
		self.boostTimer = math.max(0, self.boostTimer - dt)
	end

	-- 重力を少し強めにして、ジャンプがふわっとしすぎないようにする
	if not grounded then
		chassis:ApplyImpulse(-Vector3.yAxis * gravity * 0.35 * mass * dt)
	end
end

function VehicleController.GetTelemetry(self: VehicleController): Telemetry
	local velocity = self.chassis.AssemblyLinearVelocity
	local forwardSpeed = velocity:Dot(self.chassis.CFrame.LookVector)
	local grounded = 0
	for _, w in self.wheels do
		if w.grounded then
			grounded += 1
		end
	end
	return {
		speed = forwardSpeed,
		speedRatio = math.clamp(math.abs(forwardSpeed) / self.tuning.topSpeed, 0, 1.5),
		grounded = grounded >= 2,
		drifting = self.drifting,
		driftAngle = self.driftAngle,
		driftTime = self.driftTime,
		nitro = self.nitro,
		boosting = self.boosting,
		steer = self.steer,
		slipstream = self.slipstream,
	}
end

return VehicleController
