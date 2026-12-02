--!strict
-- AIの運転。ウェイポイントの少し先を目指してハンドルを切り、速度の上限(speedFactor)を守る。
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
		index: number,
		speedFactor: number, -- 最高速に対する上限の割合
		steerGain: number,
	},
	AiDriver
))

local REACH_DISTANCE = 30
local LOOKAHEAD = 2

function AiDriver.new(chassis: BasePart, tuning: CarConfig.Tuning, waypoints: { Vector3 }): AiDriver
	-- いちばん近いウェイポイントから始める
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
		index = best % #waypoints + 1,
		speedFactor = 1,
		steerGain = 2.4,
	}, AiDriver)
end

function AiDriver.ComputeInput(self: AiDriver): VehicleController.Input
	local n = #self.waypoints
	local position = self.chassis.Position
	local flatPosition = Vector3.new(position.X, 0, position.Z)

	-- 近づいたウェイポイントは通過扱いにする
	for _ = 1, n do
		local p = self.waypoints[self.index]
		if (Vector3.new(p.X, 0, p.Z) - flatPosition).Magnitude > REACH_DISTANCE then
			break
		end
		self.index = self.index % n + 1
	end

	local target = self.waypoints[(self.index + LOOKAHEAD - 2) % n + 1]
	local localTarget = self.chassis.CFrame:PointToObjectSpace(Vector3.new(target.X, position.Y, target.Z))
	local angle = math.atan2(localTarget.X, -localTarget.Z) -- 右が正
	local steer = math.clamp(angle * self.steerGain, -1, 1)

	local speed = self.chassis.AssemblyLinearVelocity:Dot(self.chassis.CFrame.LookVector)
	local limit = self.tuning.topSpeed * self.speedFactor
	-- 急なカーブでは少し速度を落とす
	if math.abs(angle) > 0.5 then
		limit *= 0.75
	end

	local throttle = if speed < limit then 1 else 0
	local brake = if speed > limit * 1.12 then 0.4 else 0

	return {
		throttle = throttle,
		brake = brake,
		steer = steer,
		drift = false,
		nitro = false,
	}
end

return AiDriver
