--!strict
-- プレイヤーごとに車を生成して座らせ、物理のネットワーク所有権をそのプレイヤーに渡す。
-- 操作はクライアント側で処理するので入力の遅延はない。サーバーは速度と位置の妥当性だけを監視する。

local Players = game:GetService("Players")
local PhysicsService = game:GetService("PhysicsService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local CarConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("CarConfig"))

local GHOST_SECONDS = 5
local CHECK_INTERVAL = 0.5
local STRIKES_TO_RESET = 3

local carsFolder = workspace:FindFirstChild("Cars") or Instance.new("Folder")
carsFolder.Name = "Cars"
carsFolder.Parent = workspace

-- 衝突グループ: スタート直後とリスポーン直後は他の車をすり抜ける
PhysicsService:RegisterCollisionGroup("Car")
PhysicsService:RegisterCollisionGroup("CarGhost")
PhysicsService:CollisionGroupSetCollidable("Car", "CarGhost", false)
PhysicsService:CollisionGroupSetCollidable("CarGhost", "CarGhost", false)

type CarRecord = {
	model: Model,
	chassis: BasePart,
	stats: CarConfig.Stats,
	lastPosition: Vector3,
	lastValidCFrame: CFrame,
	strikes: number,
	elapsed: number,
}

local records: { [Player]: CarRecord } = {}

local function makePart(props: { [string]: any }): Part
	local part = Instance.new("Part")
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	for key, value in props do
		(part :: any)[key] = value
	end
	return part
end

local function weld(a: BasePart, b: BasePart)
	local w = Instance.new("WeldConstraint")
	w.Part0 = a
	w.Part1 = b
	w.Parent = a
end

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

local function buildCar(player: Player, carId: string, stats: CarConfig.Stats): (Model, BasePart, Seat)
	local tuning = CarConfig.BuildTuning(stats)
	local model = Instance.new("Model")
	model.Name = "Car_" .. player.UserId

	-- 当たり判定を担う車体。摩擦を低くして、壁にこすっても急に止まらないようにする
	local chassis = makePart({
		Name = "Chassis",
		Size = tuning.bodySize,
		Color = Color3.fromRGB(230, 70, 60),
		Material = Enum.Material.SmoothPlastic,
		CustomPhysicalProperties = PhysicalProperties.new(0.7, 0.15, 0.1, 100, 1),
		CollisionGroup = "CarGhost",
	})
	chassis.Parent = model

	local cabin = makePart({
		Name = "Cabin",
		Size = Vector3.new(tuning.bodySize.X - 0.6, 1.4, tuning.bodySize.Z * 0.45),
		Color = Color3.fromRGB(30, 30, 40),
		Material = Enum.Material.Glass,
		Transparency = 0.2,
		Massless = true,
		CanCollide = false,
		CanQuery = false,
	})
	cabin.CFrame = chassis.CFrame * CFrame.new(0, tuning.bodySize.Y / 2 + 0.7, 0.6)
	cabin.Parent = model
	weld(chassis, cabin)

	local seat = Instance.new("Seat")
	seat.Name = "DriverSeat"
	seat.Size = Vector3.new(2, 0.4, 2)
	seat.Transparency = 1
	seat.CanCollide = false
	seat.Massless = true
	seat.CFrame = chassis.CFrame * CFrame.new(-1.2, 0.1, 0.8)
	seat.Parent = model
	weld(chassis, seat)

	-- 見た目のタイヤ。物理には含めず、各クライアントがレイキャストの結果に合わせて動かす
	local wheels = Instance.new("Folder")
	wheels.Name = "Wheels"
	wheels.Parent = model
	for i, offset in tuning.wheelOffsets do
		local wheel = makePart({
			Name = "Wheel" .. i,
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(1.1, tuning.wheelRadius * 2, tuning.wheelRadius * 2),
			Color = Color3.fromRGB(25, 25, 25),
			Material = Enum.Material.SmoothPlastic,
			Anchored = true,
			CanCollide = false,
			CanQuery = false,
			CanTouch = false,
		})
		wheel.CFrame = chassis.CFrame * CFrame.new(offset)
		wheel:SetAttribute("Index", i)
		wheel.Parent = wheels
	end

	model.PrimaryPart = chassis
	model:SetAttribute("OwnerUserId", player.UserId)
	model:SetAttribute("CarId", carId)
	model:SetAttribute("Speed", stats.speed)
	model:SetAttribute("Accel", stats.accel)
	model:SetAttribute("Handling", stats.handling)
	model:SetAttribute("Nitro", stats.nitro)
	model:PivotTo(getSpawnCFrame(player))
	model.Parent = carsFolder
	return model, chassis, seat
end

local function setGhost(chassis: BasePart, ghost: boolean)
	chassis.CollisionGroup = if ghost then "CarGhost" else "Car"
end

local function prepareCharacter(character: Model)
	for _, d in character:GetDescendants() do
		if d:IsA("BasePart") then
			d.Massless = true
			d.CanCollide = false
		end
	end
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

	local model, chassis, seat = buildCar(player, carId, stats)
	prepareCharacter(character)
	seat:Sit(humanoid)
	task.wait() -- SeatWeld が作られてから所有権を渡す
	chassis:SetNetworkOwner(player)

	records[player] = {
		model = model,
		chassis = chassis,
		stats = stats,
		lastPosition = chassis.Position,
		lastValidCFrame = chassis.CFrame,
		strikes = 0,
		elapsed = 0,
	}

	task.delay(GHOST_SECONDS, function()
		if chassis.Parent then
			setGhost(chassis, false)
		end
	end)

	-- 車から降りられないようにし、降りた場合は座らせ直す
	seat:GetPropertyChangedSignal("Occupant"):Connect(function()
		if seat.Occupant == nil and humanoid.Health > 0 and model.Parent then
			task.wait(0.2)
			if model.Parent and humanoid.Parent then
				seat:Sit(humanoid)
			end
		end
	end)
end

local function onPlayerAdded(player: Player)
	player.CharacterAdded:Connect(function(character)
		spawnCar(player, character)
	end)
	if player.Character then
		spawnCar(player, player.Character)
	end
end

Players.PlayerAdded:Connect(onPlayerAdded)
for _, p in Players:GetPlayers() do
	task.spawn(onPlayerAdded, p)
end
Players.PlayerRemoving:Connect(removeCar)

-- 速度と瞬間移動のチェック(クライアント所有の物理を信用しすぎないため)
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
				chassis:SetNetworkOwner(nil)
				chassis.AssemblyLinearVelocity = Vector3.zero
				chassis.AssemblyAngularVelocity = Vector3.zero
				record.model:PivotTo(record.lastValidCFrame)
				task.defer(function()
					if chassis.Parent and player.Parent then
						chassis:SetNetworkOwner(player)
					end
				end)
				record.strikes = 0
				position = chassis.Position
			end
		end
		record.lastPosition = position
	end
end)
