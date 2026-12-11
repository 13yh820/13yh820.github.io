--!strict
-- テスト用のワールド。workspace に "Track" が無いときだけ自動で作る。
-- コースの壁・路面・スタートラインは shared/Courses の中心線から作るので、コースを変えたらここも自動で変わる。
-- 本番で手作りのマップを置く場合は、"Track" という名前のモデルを置けばこのスクリプトは何もしない。

local ReplicatedStorage = game:GetService("ReplicatedStorage")

if workspace:FindFirstChild("Track") then
	return
end

local Courses = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Courses"))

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

-- 1パーツの上限は一辺2048 stud。4枚で全コースを支える。
for _, x in { -1024, 1024 } do
	for _, z in { -1024, 1024 } do
		block({
			Name = "Ground",
			Size = Vector3.new(2048, 4, 2048),
			CFrame = CFrame.new(x, -2, z),
			Color = Color3.fromRGB(70, 92, 62),
			Material = Enum.Material.Grass,
		})
	end
end

-- 2点の間に細長いパーツを置く
local function span(a: Vector3, b: Vector3, width: number, height: number, y: number, props: { [string]: any }): BasePart
	local mid = (a + b) / 2
	local length = (b - a).Magnitude
	local cf = CFrame.lookAt(Vector3.new(mid.X, y, mid.Z), Vector3.new(b.X, y, b.Z))
	props.Size = Vector3.new(width, height, length + 1)
	props.CFrame = cf
	return block(props)
end

local COURSE_COLORS = {
	Oval = Color3.fromRGB(220, 40, 40),
	Stadium = Color3.fromRGB(40, 120, 230),
	Technical = Color3.fromRGB(240, 170, 30),
	Grand = Color3.fromRGB(150, 60, 220),
}

for _, id in Courses.Order do
	local course = Courses.List[id]
	local n = #course.waypoints
	local accent = COURSE_COLORS[id] or Color3.fromRGB(220, 40, 40)

	-- 路面(見た目だけ。当たり判定とレイキャストは下の地面が受け持つので段差ができない)
	local roadHalfWidth = course.halfWidth + 2
	for i = 1, n do
		local a, b = course.waypoints[i], course.waypoints[i % n + 1]
		-- カーブの外側で地面が見えないよう、両端を隣の路面との角の二等分線まで延ばす。
		local direction = (b - a).Unit
		local startAngle = direction:Angle(a - course.waypoints[(i - 2) % n + 1])
		local endAngle = direction:Angle(course.waypoints[(i + 1) % n + 1] - b)
		local roadStart = a - direction * (roadHalfWidth * math.tan(startAngle / 2))
		local roadEnd = b + direction * (roadHalfWidth * math.tan(endAngle / 2))
		span(roadStart, roadEnd, roadHalfWidth * 2, 0.2, -0.05, {
			Name = "Road",
			Color = Color3.fromRGB(52, 54, 62),
			Material = Enum.Material.Asphalt,
			CanCollide = false,
			CanQuery = false,
			CanTouch = false,
		})
	end

	-- 両側の壁(紅白の縁石の色を交互に)
	for _, side in { -1, 1 } do
		local edge = Courses.Waypoints(course, side * (course.halfWidth + 1))
		for i = 1, n do
			span(edge[i], edge[i % n + 1], 2, 4, 2, {
				Name = "Wall",
				Color = if i % 2 == 0 then accent else Color3.new(1, 1, 1),
				Material = Enum.Material.SmoothPlastic,
			})
		end
	end

	-- スタート/ゴールライン(市松模様)
	local start = course.waypoints[1]
	local right = Courses.RightAt(course, 1)
	local forward = Vector3.new(-right.Z, 0, right.X) * -1
	local squares = math.floor(course.halfWidth * 2 / 5)
	for row = 0, 1 do
		for i = 0, squares - 1 do
			local lateral = -course.halfWidth + 2.5 + i * 5
			local position = start + right * lateral + forward * (row * 2.5 - 1.25)
			block({
				Name = "StartLine",
				Size = Vector3.new(5, 0.2, 2.5),
				CFrame = CFrame.lookAt(Vector3.new(position.X, 0.1, position.Z), Vector3.new(position.X, 0.1, position.Z) + forward),
				Color = if (i + row) % 2 == 0 then Color3.new(1, 1, 1) else Color3.new(0.05, 0.05, 0.05),
				Material = Enum.Material.SmoothPlastic,
				CanCollide = false,
				CanQuery = false,
			})
		end
	end

	-- コース名の看板
	local signPart = block({
		Name = "Sign",
		Size = Vector3.new(30, 8, 1),
		CFrame = CFrame.lookAt(start + right * (course.halfWidth + 12) + Vector3.new(0, 8, 0), start + Vector3.new(0, 8, 0)),
		Color = accent,
		Material = Enum.Material.SmoothPlastic,
	})
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.PixelsPerStud = 20
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBlack
	label.TextScaled = true
	label.TextColor3 = Color3.new(1, 1, 1)
	label.Text = course.name
	label.Parent = gui
	gui.Parent = signPart
end

-- 自由走行用: ジャンプ台とコーンのスラローム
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

-- 参加したときの出現位置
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
