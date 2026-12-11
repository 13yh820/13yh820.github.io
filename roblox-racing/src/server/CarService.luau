--!strict
-- プレイヤーごとに車を生成して座らせ、物理のネットワーク所有権をそのプレイヤーに渡す。
-- 操作はクライアント側で処理するので入力の遅延はない。サーバーは速度と位置の妥当性だけを監視する。

local Players = game:GetService("Players")
local PhysicsService = game:GetService("PhysicsService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local CarConfig = require(Shared:WaitForChild("CarConfig"))
local Balance = require(Shared:WaitForChild("Balance"))
local CarBuilder = require(script.Parent:WaitForChild("CarBuilder"))
local DataService = require(script.Parent:WaitForChild("DataService"))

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

-- 運転中のキャラクターは見せない(キャビンが低い車で頭が屋根を突き抜けるため)。
-- 名前は車の上の表示(愛車の名前)に任せる
local function prepareCharacter(character: Model)
	for _, d in character:GetDescendants() do
		if d:IsA("BasePart") then
			d.Massless = true
			d.CanCollide = false
			d.Transparency = 1
		elseif d:IsA("Decal") then
			d.Transparency = 1
		end
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	end
end

-- 一定時間だけ他の車をすり抜ける(スタート直後・リスポーン直後)
-- レースごとの衝突グループ。同じレースの車どうしだけが当たり、
-- 別のレースの車や自由走行の車とはすり抜ける(同じコースで別々のレースが重なっても邪魔にならない)
CarService.RaceGroupCount = 8
local function raceGroupName(index: number): string
	return "Race" .. index
end

-- すり抜けが終わったあとに戻す衝突グループ
local function baseGroup(chassis: BasePart): string
	return chassis:GetAttribute("BaseGroup") :: string? or "Car"
end

-- 一定時間だけ他の車をすり抜ける(スタート直後・リスポーン直後)
function CarService.SetGhost(chassis: BasePart, seconds: number)
	chassis.CollisionGroup = "CarGhost"
	local token = (chassis:GetAttribute("GhostToken") :: number? or 0) + 1
	chassis:SetAttribute("GhostToken", token)
	task.delay(seconds, function()
		if chassis.Parent and chassis:GetAttribute("GhostToken") == token then
			chassis.CollisionGroup = baseGroup(chassis)
		end
	end)
end

-- 車をレースの衝突グループに入れる(nil で自由走行に戻す)。
-- モデルの RaceId 属性はクライアントが「自分のレース以外の車を薄く表示する」のに使う
function CarService.SetRaceGroup(model: Model, index: number?)
	local chassis = model.PrimaryPart
	if not chassis then
		return
	end
	local group = if index then raceGroupName(index) else "Car"
	chassis:SetAttribute("BaseGroup", group)
	if chassis.CollisionGroup ~= "CarGhost" then
		chassis.CollisionGroup = group
	end
	model:SetAttribute("RaceId", index)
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

-- 選択中の車の強化後ステータス(保存データから計算)
function CarService.ComputeSelectedStats(data: DataService.PlayerData): (string, CarConfig.Stats)
	local carId = data.selectedCar
	local def = CarConfig.Cars[carId]
	if not def then
		carId = CarConfig.DefaultCarId
		def = CarConfig.Cars[carId]
	end
	local owned = data.cars[carId] or DataService.NewCar()
	return carId, Balance.ComputeStats(def, owned.parts)
end

-- 強化の結果を走っている車に反映する(クライアントは属性の変化を見てチューニングを作り直す)
function CarService.ApplyStats(player: Player, stats: CarConfig.Stats)
	local record = records[player]
	if not record then
		return
	end
	record.stats = stats
	record.model:SetAttribute("Speed", stats.speed)
	record.model:SetAttribute("Accel", stats.accel)
	record.model:SetAttribute("Handling", stats.handling)
	record.model:SetAttribute("Nitro", stats.nitro)
end

function CarService.ApplyLook(player: Player, paint: number, nickname: string)
	local record = records[player]
	if not record then
		return
	end
	local entry = CarConfig.Paints[paint] or CarConfig.Paints[1]
	for _, part in record.model:GetDescendants() do
		if part:IsA("BasePart") and part:GetAttribute("Paint") == true then
			part.Color = entry.color
			part.Material = entry.material or Enum.Material.SmoothPlastic
		end
	end
	record.model:SetAttribute("Nickname", nickname)
end

-- 車の上に愛車の名前を表示する(全員に見える)
local function addNameplate(model: Model, chassis: BasePart)
	local billboard = Instance.new("BillboardGui")
	billboard.Name = "Nameplate"
	billboard.Size = UDim2.fromOffset(200, 32)
	billboard.StudsOffset = Vector3.new(0, 4.5, 0)
	billboard.MaxDistance = 120
	billboard.AlwaysOnTop = false
	local text = Instance.new("TextLabel")
	text.BackgroundTransparency = 1
	text.Size = UDim2.fromScale(1, 1)
	text.Font = Enum.Font.GothamBold
	text.TextScaled = true
	text.TextColor3 = Color3.new(1, 1, 1)
	text.TextStrokeTransparency = 0.4
	text.Parent = billboard
	local function refresh()
		local nickname = model:GetAttribute("Nickname") :: string?
		text.Text = nickname or ""
		billboard.Enabled = nickname ~= nil and nickname ~= ""
		-- VIP は名前が金色
		text.TextColor3 = if model:GetAttribute("VIP") == true then Color3.fromRGB(255, 210, 70) else Color3.new(1, 1, 1)
	end
	model:GetAttributeChangedSignal("Nickname"):Connect(refresh)
	model:GetAttributeChangedSignal("VIP"):Connect(refresh)
	refresh()
	billboard.Adornee = chassis
	billboard.Parent = chassis
end

local function removeCar(player: Player)
	local record = records[player]
	if record then
		record.model:Destroy()
		records[player] = nil
	end
end

local function spawnCar(player: Player, character: Model, atCFrame: CFrame?)
	local humanoid = character:WaitForChild("Humanoid") :: Humanoid
	local data = DataService.Wait(player)
	-- CharacterAdded の直後はまだ Workspace に配置されていないことがある。
	while player.Parent and player.Character == character and not character:IsDescendantOf(workspace) do
		RunService.Heartbeat:Wait()
	end
	if not data or not player.Parent or player.Character ~= character or not humanoid.Parent then
		return
	end
	removeCar(player)
	local carId, stats = CarService.ComputeSelectedStats(data)
	local owned = data.cars[carId] or DataService.NewCar()
	local paint = CarConfig.Paints[owned.paint] or CarConfig.Paints[1]

	local model, chassis, seat = CarBuilder.Build({
		name = "Car_" .. player.UserId,
		ownerUserId = player.UserId,
		carId = carId,
		stats = stats,
		color = paint.color,
		paintMaterial = paint.material,
		wrap = owned.wrap,
		rim = owned.rim,
		withSeat = true,
	})
	if owned.nickname ~= "" then
		model:SetAttribute("Nickname", owned.nickname)
	end
	addNameplate(model, chassis)
	model:PivotTo(atCFrame or getSpawnCFrame(player))
	model.Parent = carsFolder

	local driverSeat = seat :: Seat
	prepareCharacter(character)
	driverSeat:Sit(humanoid)
	task.wait() -- SeatWeld が作られてから所有権を渡す
	if not player.Parent or player.Character ~= character or not chassis.Parent then
		model:Destroy()
		return
	end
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

-- 乗り換え: 今の車の位置と向きのまま、選択中の車で作り直す
function CarService.RespawnCar(player: Player)
	local character = player.Character
	if not character then
		return
	end
	local record = records[player]
	local at: CFrame? = nil
	if record then
		local cf = record.chassis.CFrame
		local look = cf.LookVector * Vector3.new(1, 0, 1)
		if look.Magnitude < 0.1 then
			look = Vector3.new(0, 0, -1)
		end
		local position = cf.Position + Vector3.new(0, 3, 0)
		at = CFrame.lookAt(position, position + look.Unit)
	end
	spawnCar(player, character, at)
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
	for i = 1, CarService.RaceGroupCount do
		local name = raceGroupName(i)
		PhysicsService:RegisterCollisionGroup(name)
		PhysicsService:CollisionGroupSetCollidable(name, "Car", false)
		PhysicsService:CollisionGroupSetCollidable(name, "CarGhost", false)
		for j = 1, i - 1 do
			PhysicsService:CollisionGroupSetCollidable(name, raceGroupName(j), false)
		end
	end

	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, p in Players:GetPlayers() do
		task.spawn(onPlayerAdded, p)
	end
	Players.PlayerRemoving:Connect(removeCar)
	startCheatCheck()
end

return CarService
