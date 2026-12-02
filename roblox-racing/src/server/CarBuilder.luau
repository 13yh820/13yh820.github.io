--!strict
-- 車のモデルを組み立てる(プレイヤーの車とAIの車で共通)。
-- 本番では車種ごとのモデルを ServerStorage に置き、ここで複製して当たり判定とタイヤを差し込む想定。

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CarConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("CarConfig"))

local CarBuilder = {}

export type BuildOptions = {
	name: string,
	ownerUserId: number, -- AIは 0
	carId: string,
	stats: CarConfig.Stats,
	color: Color3,
	withSeat: boolean,
}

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

function CarBuilder.Build(options: BuildOptions): (Model, BasePart, Seat?)
	local tuning = CarConfig.BuildTuning(options.stats)
	local model = Instance.new("Model")
	model.Name = options.name

	-- 当たり判定を担う車体。摩擦を低くして、壁にこすっても急に止まらないようにする
	local chassis = makePart({
		Name = "Chassis",
		Size = tuning.bodySize,
		Color = options.color,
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

	local seat: Seat? = nil
	if options.withSeat then
		local s = Instance.new("Seat")
		s.Name = "DriverSeat"
		s.Size = Vector3.new(2, 0.4, 2)
		s.Transparency = 1
		s.CanCollide = false
		s.Massless = true
		s.CFrame = chassis.CFrame * CFrame.new(-1.2, 0.1, 0.8)
		s.Parent = model
		weld(chassis, s)
		seat = s
	end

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
	model:SetAttribute("OwnerUserId", options.ownerUserId)
	model:SetAttribute("CarId", options.carId)
	model:SetAttribute("Speed", options.stats.speed)
	model:SetAttribute("Accel", options.stats.accel)
	model:SetAttribute("Handling", options.stats.handling)
	model:SetAttribute("Nitro", options.stats.nitro)
	return model, chassis, seat
end

-- 車体とタイヤをまとめて動かす(タイヤはアンカー済みなので別に動かす必要がある)
function CarBuilder.Teleport(model: Model, cframe: CFrame)
	local chassis = model.PrimaryPart :: BasePart
	chassis.AssemblyLinearVelocity = Vector3.zero
	chassis.AssemblyAngularVelocity = Vector3.zero
	model:PivotTo(cframe)
end

return CarBuilder
