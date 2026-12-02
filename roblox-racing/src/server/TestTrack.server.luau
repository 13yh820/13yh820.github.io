--!strict
-- 操作感を確かめるためのテストコース。workspace に "Track" が無いときだけ自動で作る。
-- 本番のコースを置いたら、このスクリプトは削除してよい。

if workspace:FindFirstChild("Track") then
	return
end

local track = Instance.new("Model")
track.Name = "Track"

local function block(props: { [string]: any }): BasePart
	local className = props.ClassName or "Part"
	props.ClassName = nil
	local part = Instance.new(className) :: BasePart
	part.Anchored = true
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	for key, value in props do
		(part :: any)[key] = value
	end
	part.Parent = track
	return part
end

-- 地面
block({
	Name = "Ground",
	Size = Vector3.new(2048, 4, 2048),
	CFrame = CFrame.new(0, -2, 0),
	Color = Color3.fromRGB(60, 62, 70),
	Material = Enum.Material.Asphalt,
})

-- ドリフト練習用の円形コース(半径 220 の外壁と半径 150 の内壁)
local function ring(radius: number, segments: number, color: Color3)
	for i = 1, segments do
		local angle = (i / segments) * math.pi * 2
		local length = 2 * math.pi * radius / segments + 1
		block({
			Name = "Wall",
			Size = Vector3.new(2, 4, length),
			CFrame = CFrame.new(math.cos(angle) * radius, 2, math.sin(angle) * radius + 400)
				* CFrame.Angles(0, -angle, 0),
			Color = if i % 2 == 0 then color else Color3.new(1, 1, 1),
			Material = Enum.Material.SmoothPlastic,
		})
	end
end
ring(220, 72, Color3.fromRGB(220, 40, 40))
ring(150, 48, Color3.fromRGB(220, 40, 40))

-- スタート/ゴールライン(円形コースの角度0の位置、Courses.FirstRace と合わせる)
for row = 0, 1 do
	for i = 0, 13 do
		block({
			Name = "StartLine",
			Size = Vector3.new(5, 0.2, 2.5),
			CFrame = CFrame.new(150 + 2.5 + i * 5, 0.1, 400 - 1.25 + row * 2.5),
			Color = if (i + row) % 2 == 0 then Color3.new(1, 1, 1) else Color3.new(0.05, 0.05, 0.05),
			Material = Enum.Material.SmoothPlastic,
			CanCollide = false,
			CanQuery = false,
		})
	end
end

-- ジャンプ台
for i, z in { -250, -400, -550 } do
	block({
		ClassName = "WedgePart",
		Name = "Ramp",
		Size = Vector3.new(30, 4 + i * 2, 40),
		CFrame = CFrame.new(0, (4 + i * 2) / 2, z) * CFrame.Angles(0, math.pi, 0),
		Color = Color3.fromRGB(240, 180, 40),
		Material = Enum.Material.SmoothPlastic,
	})
end

-- スラローム用のコーン(当たると飛ぶ)
for i = 1, 12 do
	local cone = block({
		Name = "Cone",
		Size = Vector3.new(1.5, 3, 1.5),
		CFrame = CFrame.new(if i % 2 == 0 then 120 else 135, 1.5, -100 - i * 35),
		Color = Color3.fromRGB(255, 120, 20),
		Material = Enum.Material.SmoothPlastic,
	})
	cone.Anchored = false
	cone.CustomPhysicalProperties = PhysicalProperties.new(0.2, 0.3, 0.5)
end

-- スタート位置
local spawns = Instance.new("Folder")
spawns.Name = "CarSpawns"
for i = 0, 7 do
	local spawnPart = Instance.new("Part")
	spawnPart.Name = "Spawn" .. i
	spawnPart.Anchored = true
	spawnPart.CanCollide = false
	spawnPart.CanQuery = false
	spawnPart.Transparency = 1
	spawnPart.Size = Vector3.new(6, 1, 10)
	spawnPart.CFrame = CFrame.new((i % 4) * 12 - 18, 1, math.floor(i / 4) * 16)
	spawnPart.Parent = spawns
end
spawns.Parent = workspace

track.Parent = workspace
