--!strict
-- 車のモデルを組み立てる(プレイヤーの車とAIの車で共通)。
-- 本番では車種ごとのモデルを ServerStorage に置き、ここで複製して当たり判定とタイヤを差し込む想定。

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CarConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("CarConfig"))
local CarStyles = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("CarStyles"))
local Cosmetics = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Cosmetics"))

local CarBuilder = {}

-- 飾りパーツの種類ごとの質感
local LOOKS: { [string]: { material: Enum.Material, color: Color3, transparency: number, reflectance: number } } = {
	paint = { material = Enum.Material.SmoothPlastic, color = Color3.new(1, 1, 1), transparency = 0, reflectance = 0.08 },
	glass = { material = Enum.Material.Glass, color = Color3.fromRGB(25, 30, 40), transparency = 0.25, reflectance = 0.15 },
	dark = { material = Enum.Material.SmoothPlastic, color = Color3.fromRGB(22, 22, 26), transparency = 0, reflectance = 0 },
	accent = { material = Enum.Material.SmoothPlastic, color = Color3.new(1, 1, 1), transparency = 0, reflectance = 0.05 },
	chrome = { material = Enum.Material.Metal, color = Color3.fromRGB(200, 205, 215), transparency = 0, reflectance = 0.3 },
	headlight = { material = Enum.Material.Neon, color = Color3.fromRGB(255, 250, 225), transparency = 0, reflectance = 0 },
	taillight = { material = Enum.Material.Neon, color = Color3.fromRGB(255, 40, 40), transparency = 0, reflectance = 0 },
	neon = { material = Enum.Material.Neon, color = Color3.new(1, 1, 1), transparency = 0, reflectance = 0 },
}

export type BuildOptions = {
	name: string,
	ownerUserId: number, -- AIは 0
	carId: string,
	stats: CarConfig.Stats,
	color: Color3,
	paintMaterial: Enum.Material?, -- 限定塗装の素材(ネオン・フォイルなど)
	wrap: string?, -- ラッピングのID
	rim: string?, -- ホイールの色のID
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
		Material = options.paintMaterial or Enum.Material.SmoothPlastic,
		CustomPhysicalProperties = PhysicalProperties.new(0.7, 0.15, 0.1, 100, 1),
		CollisionGroup = "CarGhost",
	})
	chassis:SetAttribute("Paint", true)
	chassis.Parent = model

	-- 車種ごとの見た目(質量なし・当たり判定なしの飾りを溶接する)
	local body = Instance.new("Model")
	body.Name = "Body"
	body.Parent = model
	local accent = CarStyles.Accent(options.carId)
	local neon = CarStyles.Neon(options.carId) or Color3.fromRGB(80, 220, 255)
	for i, p in CarStyles.Pieces(options.carId) do
		local look = LOOKS[p.kind]
		local part: BasePart = if p.wedge then Instance.new("WedgePart") else Instance.new("Part")
		part.Name = p.kind .. i
		part.Size = p.size
		part.CFrame = chassis.CFrame * p.cframe
		part.Material = if p.kind == "paint" and options.paintMaterial then options.paintMaterial else look.material
		part.Transparency = look.transparency
		part.Reflectance = look.reflectance
		part.Color = if p.kind == "paint" then options.color
			elseif p.kind == "accent" then accent
			elseif p.kind == "neon" then neon
			else look.color
		part.TopSurface = Enum.SurfaceType.Smooth
		part.BottomSurface = Enum.SurfaceType.Smooth
		part.Massless = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		if p.kind == "paint" then
			part:SetAttribute("Paint", true) -- 塗装を変えたときに塗り直す
		end
		part.Parent = body
		weld(chassis, part)
	end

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
		-- リム(タイヤより少し幅広で径の小さい円柱。クライアントがタイヤと一緒に動かす)
		local rimDef = Cosmetics.FindRim(options.rim)
		local rim = makePart({
			Name = "Rim",
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(1.16, tuning.wheelRadius * 1.25, tuning.wheelRadius * 1.25),
			Color = if rimDef then rimDef.color else Color3.fromRGB(90, 92, 98),
			Material = if rimDef then rimDef.material else Enum.Material.Metal,
			Anchored = true,
			CanCollide = false,
			CanQuery = false,
			CanTouch = false,
		})
		rim.CFrame = wheel.CFrame
		rim.Parent = wheel
		wheel.Parent = wheels
	end

	-- ラッピング(車体に貼る薄い模様。性能には関係しない)
	local wrapDef = Cosmetics.FindWrap(options.wrap)
	if wrapDef then
		for i, p in Cosmetics.WrapPieces(wrapDef.id) do
			local part = makePart({
				Name = "Wrap" .. i,
				Size = p.size,
				Color = if p.second and wrapDef.color2 then wrapDef.color2 else wrapDef.color,
				Material = Enum.Material.SmoothPlastic,
				Massless = true,
				CanCollide = false,
				CanQuery = false,
				CanTouch = false,
			})
			part.CFrame = chassis.CFrame * p.cframe
			part.Parent = body
			weld(chassis, part)
		end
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
