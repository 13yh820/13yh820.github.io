--!strict
-- AIの運転。走行ラインの少し先を目指してハンドルを切り、速度の上限(speedFactor)を守る。
-- - 先読みの距離は速度に比例させる(高速で蛇行しないように)
-- - この先のカーブの半径から曲がれる速度を求め、手前で減速する
-- 速度の上限はレース側(RaceService)が、プレイヤーとの差に応じて毎フレーム調整する。

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local CarConfig = require(Shared:WaitForChild("CarConfig"))
local VehicleController = require(Shared:WaitForChild("VehicleController"))

local AiDriver = {}
AiDriver.__index = AiDriver

export type AiDriver = typeof(setmetatable(
	{} :: {
		chassis: BasePart,
		tuning: CarConfig.Tuning,
		waypoints: { Vector3 },
		radii: { number },
		index: number,
		speedFactor: number, -- 最高速に対する上限の割合
		steerGain: number,
	},
	AiDriver
))

local REACH_DISTANCE = 20
local CORNER_GRIP = 0.55 -- 横方向のグリップのうちAIが使う割合(余裕を残す)

function AiDriver.new(chassis: BasePart, tuning: CarConfig.Tuning, waypoints: { Vector3 }, radii: { number }): AiDriver
	-- いちばん近いウェイポイントの次から始める
	local best, bestDistance = 1, math.huge
	for i, p in waypoints do
		local d = (p - chassis.Position).Magnitude
		if d < bestDistance then
			best, bestDistance = i, d
		end
	end
	return setmetatable({
		chassis = chassis,
		tuning = tuning,
		waypoints = waypoints,
		radii = radii,
		index = best % #waypoints + 1,
		speedFactor = 1,
		steerGain = 2.2,
	}, AiDriver)
end

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

function AiDriver.ComputeInput(self: AiDriver): VehicleController.Input
	local n = #self.waypoints
	local position = self.chassis.Position
	local here = flat(position)
	local cf = self.chassis.CFrame
	local speed = self.chassis.AssemblyLinearVelocity:Dot(cf.LookVector)

	-- 近づいた・追い越したウェイポイントは通過扱いにする
	for _ = 1, n do
		local p = flat(self.waypoints[self.index])
		local nextP = flat(self.waypoints[self.index % n + 1])
		local passed = (here - p):Dot(nextP - p) > 0
		if (p - here).Magnitude > REACH_DISTANCE and not passed then
			break
		end
		self.index = self.index % n + 1
	end

	-- 速度に応じた距離だけ先の点を狙う
	local lookDistance = math.max(30, math.abs(speed) * 0.45)
	local targetIndex = self.index
	for _ = 1, n do
		if (flat(self.waypoints[targetIndex]) - here).Magnitude >= lookDistance then
			break
		end
		targetIndex = targetIndex % n + 1
	end
	local target = self.waypoints[targetIndex]
	local localTarget = cf:PointToObjectSpace(Vector3.new(target.X, position.Y, target.Z))
	local angle = math.atan2(localTarget.X, -localTarget.Z) -- 右が正
	local steer = math.clamp(angle * self.steerGain, -1, 1)

	-- この先(止まるのに必要な距離+余裕)にあるカーブで曲がれる速度
	local limit = self.tuning.topSpeed * self.speedFactor
	local brakeDistance = speed * speed / (2 * self.tuning.brakeDecel) + 40
	local distance = 0
	local i = self.index
	local previous = here
	for _ = 1, n do
		local p = flat(self.waypoints[i])
		distance += (p - previous).Magnitude
		previous = p
		if distance > brakeDistance then
			break
		end
		local cornerSpeed = math.sqrt(self.tuning.maxLateralAccel * CORNER_GRIP * self.radii[i])
		limit = math.min(limit, cornerSpeed)
		i = i % n + 1
	end
	-- 向きが大きくずれているとき(壁に当たった後など)は落ち着かせる
	if math.abs(angle) > 0.8 then
		limit = math.min(limit, 45)
	end

	local throttle = if speed < limit then 1 else 0
	local brake = if speed > limit * 1.08 then math.clamp((speed - limit) / 30, 0.3, 1) else 0

	return {
		throttle = throttle,
		brake = brake,
		steer = steer,
		drift = false,
		nitro = false,
	}
end

return AiDriver
