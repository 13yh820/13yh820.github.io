--!strict
-- プレイヤーごとに車を生成して座らせ、物理のネットワーク所有権をそのプレイヤーに渡す。
-- 操作はクライアント側で処理するので入力の遅延はない。サーバーは速度と位置の妥当性だけを監視する。

local Players = game:GetService("Players")
local PhysicsService = game:GetService("PhysicsService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local CarConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("CarConfig"))
local CarBuilder = require(script.Parent:WaitForChild("CarBuilder"))

local GHOST_SECONDS = 5
local CHECK_INTERVAL = 0.5
local STRIKES_TO_RESET = 3

local CarService = {}

type CarRecord = {
	model: Model,
	chassis: BasePart,
	stats: CarConfig.Stats,
	lastPosition: Vector3,
	lastValidCFrame: CFrame,
	strikes: number,
}

local records: { [Player]: CarRecord } = {}
local spawnedCallbacks: { (Player, Model) -> () } = {}

local carsFolder = workspace:FindFirstChild("Cars") or Instance.new("Folder")
carsFolder.Name = "Cars"
carsFolder.Parent = workspace

local function getSpawnCFrame(player: Player): CFrame
	local spawns = workspace:FindFirstChild("CarSpawns")
	if spawns then
		local list = spawns:GetChildren()
		if #list > 0 then
			local index = (player.UserId % #list) + 1
			local spawnPart = list[index] :: BasePart
			return spawnPart.CFrame + Vector3.new(0, 4, 0)
		end
	end
	local offset = (#Players:GetPlayers() - 1) * 12
	return CFrame.new(offset, 6, 0)
end

local function prepareCharacter(character: Model)
	for _, d in character:GetDescendants() do
		if d:IsA("BasePart") then
			d.Massless = true
			d.CanCollide = false
		end
	end
end

-- 一定時間だけ他の車をすり抜ける(スタート直後・リスポーン直後)
function CarService.SetGhost(chassis: BasePart, seconds: number)
	chassis.CollisionGroup = "CarGhost"
	local token = (chassis:GetAttribute("GhostToken") :: number? or 0) + 1
	chassis:SetAttribute("GhostToken", token)
	task.delay(seconds, function()
		if chassis.Parent and chassis:GetAttribute("GhostToken") == token then
			chassis.CollisionGroup = "Car"
		end
	end)
end

function CarService.GetCar(player: Player): Model?
	local record = records[player]
	return if record then record.model else nil
end

function CarService.OnCarSpawned(callback: (Player, Model) -> ())
	table.insert(spawnedCallbacks, callback)
end

-- サーバーから車を動かす(レースのグリッドへ移すときなど)。
-- 所有権を一度サーバーに戻してから動かし、チート検知の基準位置も更新する
function CarService.Teleport(player: Player, cframe: CFrame)
	local record = records[player]
	if not record then
		return
	end
	local chassis = record.chassis
	chassis:SetNetworkOwner(nil)
	CarBuilder.Teleport(record.model, cframe)
	record.lastPosition = cframe.Position
	record.lastValidCFrame = cframe
	record.strikes = 0
	task.delay(0.1, function()
		if chassis.Parent and player.Parent then
			chassis:SetNetworkOwner(player)
		end
	end)
end

local function removeCar(player: Player)
	local record = records[player]
	if record then
		record.model:Destroy()
		records[player] = nil
	end
end

local function spawnCar(player: Player, character: Model)
	removeCar(player)
	local humanoid = character:WaitForChild("Humanoid") :: Humanoid
	local carId = CarConfig.DefaultCarId -- TODO: DataStoreから選択中の車と強化後のステータスを読む
	local base = CarConfig.Cars[carId]
	local stats: CarConfig.Stats = {
		speed = base.speed,
		accel = base.accel,
		handling = base.handling,
		nitro = base.nitro,
	}

	local model, chassis, seat = CarBuilder.Build({
		name = "Car_" .. player.UserId,
		ownerUserId = player.UserId,
		carId = carId,
		stats = stats,
		color = Color3.fromRGB(230, 70, 60),
		withSeat = true,
	})
	model:PivotTo(getSpawnCFrame(player))
	model.Parent = carsFolder

	local driverSeat = seat :: Seat
	prepareCharacter(character)
	driverSeat:Sit(humanoid)
	task.wait() -- SeatWeld が作られてから所有権を渡す
	chassis:SetNetworkOwner(player)

	records[player] = {
		model = model,
		chassis = chassis,
		stats = stats,
		lastPosition = chassis.Position,
		lastValidCFrame = chassis.CFrame,
		strikes = 0,
	}
	CarService.SetGhost(chassis, GHOST_SECONDS)

	-- 車から降りられないようにし、降りた場合は座らせ直す
	driverSeat:GetPropertyChangedSignal("Occupant"):Connect(function()
		if driverSeat.Occupant == nil and humanoid.Health > 0 and model.Parent then
			task.wait(0.2)
			if model.Parent and humanoid.Parent then
				driverSeat:Sit(humanoid)
			end
		end
	end)

	for _, callback in spawnedCallbacks do
		task.spawn(callback, player, model)
	end
end

local function onPlayerAdded(player: Player)
	player.CharacterAdded:Connect(function(character)
		spawnCar(player, character)
	end)
	if player.Character then
		spawnCar(player, player.Character)
	end
end

-- 速度と瞬間移動のチェック(クライアント所有の物理を信用しすぎないため)
local function startCheatCheck()
	local accumulator = 0
	RunService.Heartbeat:Connect(function(dt)
		accumulator += dt
		if accumulator < CHECK_INTERVAL then
			return
		end
		local interval = accumulator
		accumulator = 0

		for player, record in records do
			local chassis = record.chassis
			if not chassis.Parent then
				continue
			end
			local position = chassis.Position
			local travelled = (position - record.lastPosition).Magnitude
			local maxSpeed = CarConfig.MaxPlausibleSpeed(record.stats)
			local plausible = travelled <= maxSpeed * interval + 8
				and chassis.AssemblyLinearVelocity.Magnitude <= maxSpeed

			if plausible then
				record.strikes = math.max(0, record.strikes - 1)
				record.lastValidCFrame = chassis.CFrame
			else
				record.strikes += 1
				if record.strikes >= STRIKES_TO_RESET then
					warn(("[CarService] %s の速度が異常なため位置を戻しました"):format(player.Name))
					CarService.Teleport(player, record.lastValidCFrame)
					position = record.lastValidCFrame.Position
				end
			end
			record.lastPosition = position
		end
	end)
end

function CarService.Start()
	-- 衝突グループ: すり抜け中の車は他の車と当たらない
	PhysicsService:RegisterCollisionGroup("Car")
	PhysicsService:RegisterCollisionGroup("CarGhost")
	PhysicsService:CollisionGroupSetCollidable("Car", "CarGhost", false)
	PhysicsService:CollisionGroupSetCollidable("CarGhost", "CarGhost", false)

	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, p in Players:GetPlayers() do
		task.spawn(onPlayerAdded, p)
	end
	Players.PlayerRemoving:Connect(removeCar)
	startCheatCheck()
end

return CarService
