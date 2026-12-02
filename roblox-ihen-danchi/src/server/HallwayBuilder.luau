-- HallwayBuilder
-- 団地の外廊下を Part だけで組み立てるモジュール。
-- 座標はすべて「廊下ローカル座標」で書き、ORIGIN を足してワールド座標にする。
--   X: 左(-)=ドア側の壁 / 右(+)=手すり側（屋外）
--   Y: 上
--   Z: 奥へ進む方向（スタート z=4 → 先の階段 z=LENGTH+10）

local Sounds = require(script.Parent.Sounds)

local Builder = {}

Builder.LENGTH = 80
Builder.WIDTH = 10
Builder.HEIGHT = 11
Builder.Z_MIN = -10
Builder.Z_MAX = Builder.LENGTH + 10
Builder.ORIGIN = Vector3.new(0, 200, 0) -- Baseplate から離れた上空に作る
Builder.SPAWN = Vector3.new(0, 3, 4)

-- 正常時の配置（異変モジュールからも参照する）
Builder.DOOR_Z = { 14, 26, 38, 50, 62, 74 }
Builder.LIGHT_Z = { -5, 5, 15, 25, 35, 45, 55, 65, 75, 85 }

local COLORS = {
	wall = Color3.fromRGB(206, 201, 186),
	floor = Color3.fromRGB(112, 112, 106),
	ceiling = Color3.fromRGB(190, 190, 184),
	parapet = Color3.fromRGB(178, 173, 162),
	rail = Color3.fromRGB(95, 95, 98),
	door = Color3.fromRGB(86, 106, 112),
	frame = Color3.fromRGB(60, 66, 70),
	knob = Color3.fromRGB(190, 175, 120),
	mat = Color3.fromRGB(55, 52, 50),
	lamp = Color3.fromRGB(255, 246, 222),
	lampLight = Color3.fromRGB(255, 236, 200),
	building = Color3.fromRGB(34, 34, 40),
	window = Color3.fromRGB(255, 214, 150),
	sign = Color3.fromRGB(0, 150, 80),
	board = Color3.fromRGB(176, 140, 96),
	dark = Color3.fromRGB(30, 30, 30),
	white = Color3.fromRGB(240, 240, 236),
}
Builder.COLORS = COLORS

function Builder.toWorld(v: Vector3): Vector3
	return Builder.ORIGIN + v
end

function Builder.toLocal(v: Vector3): Vector3
	return v - Builder.ORIGIN
end

local function at(x: number, y: number, z: number): CFrame
	return CFrame.new(Builder.ORIGIN + Vector3.new(x, y, z))
end
Builder.at = at

local function part(parent: Instance, name: string, size: Vector3, cframe: CFrame, color: Color3, material: Enum.Material?, props: { [string]: any }?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.Size = size
	p.CFrame = cframe
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	if props then
		for k, v in pairs(props) do
			(p :: any)[k] = v
		end
	end
	p.Parent = parent
	return p
end
Builder.part = part

-- Part の面に文字を貼る
local function addText(target: BasePart, face: Enum.NormalId, text: string, textColor: Color3, bgColor: Color3?): TextLabel
	local gui = Instance.new("SurfaceGui")
	gui.Face = face
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 60
	gui.LightInfluence = 1

	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = if bgColor then 0 else 1
	label.BackgroundColor3 = bgColor or Color3.new(1, 1, 1)
	label.BorderSizePixel = 0
	label.Text = text
	label.TextColor3 = textColor
	label.TextScaled = true
	label.TextWrapped = true
	label.Font = Enum.Font.GothamBold

	local pad = Instance.new("UIPadding")
	pad.PaddingTop = UDim.new(0.08, 0)
	pad.PaddingBottom = UDim.new(0.08, 0)
	pad.PaddingLeft = UDim.new(0.06, 0)
	pad.PaddingRight = UDim.new(0.06, 0)
	pad.Parent = label

	label.Parent = gui
	gui.Parent = target
	return label
end
Builder.addText = addText

-- 玄関ドア1枚（ドア・ノブ・部屋番号・玄関マット）
function Builder.makeDoor(parent: Instance, z: number, numberText: string)
	local m = Instance.new("Model")
	m.Name = "Door_" .. numberText

	local frame = part(m, "Frame", Vector3.new(0.2, 7.4, 4.2), at(-4.92, 3.7, z), COLORS.frame, Enum.Material.Metal)
	local slab = part(m, "Slab", Vector3.new(0.3, 7, 3.6), at(-4.8, 3.5, z), COLORS.door, Enum.Material.Metal)
	local knob = part(m, "Knob", Vector3.new(0.35, 0.35, 0.35), at(-4.55, 3.3, z + 1.4), COLORS.knob, Enum.Material.Metal, { Shape = Enum.PartType.Ball })
	local plate = part(m, "Plate", Vector3.new(0.1, 0.6, 1.4), at(-4.9, 7.8, z), COLORS.white)
	local label = addText(plate, Enum.NormalId.Right, numberText, COLORS.dark)
	local mat = part(m, "Mat", Vector3.new(2.2, 0.06, 3.2), at(-3.6, 0.03, z), COLORS.mat, Enum.Material.Fabric, { CanCollide = false })

	m.Parent = parent
	return { model = m, frame = frame, slab = slab, knob = knob, plate = plate, label = label, mat = mat, z = z }
end

-- 時計の針を時刻 t に合わせる（t は秒。clockSpeed が負なら逆回り）
function Builder.setClock(refs, t: number)
	local c = refs.clock
	if not c or not c.second.Parent then
		return
	end
	local function place(hand: BasePart, dx: number, angleDeg: number, len: number)
		-- 壁(+X向き)から見て時計回り = X軸まわりの負方向
		hand.CFrame = c.center * CFrame.new(dx, 0, 0) * CFrame.Angles(-math.rad(angleDeg), 0, 0) * CFrame.new(0, len / 2, 0)
	end
	place(c.hour, 0.02, 300 + t * (0.1 / 12), 0.55)
	place(c.minute, 0.04, 60 + t * 0.1, 0.85)
	place(c.second, 0.06, t * 6, 0.95)
end

-- 廊下を1フロア分つくる。戻り値: (Model, refs)
function Builder.build(parent: Instance, floorNumber: number, isGoal: boolean)
	local L, W, H = Builder.LENGTH, Builder.WIDTH, Builder.HEIGHT
	local zMin, zMax = Builder.Z_MIN, Builder.Z_MAX
	local zMid, zLen = (zMin + zMax) / 2, zMax - zMin

	local model = Instance.new("Model")
	model.Name = "Hallway_" .. floorNumber

	local refs: any = {
		floor = floorNumber,
		doors = {},
		lights = {},
		windows = {},
		parapets = {},
		clockSpeed = 1,
	}

	---------------------------------------------------------------- 構造
	part(model, "Floor", Vector3.new(W, 1, zLen), at(0, -0.5, zMid), COLORS.floor, Enum.Material.Concrete)
	refs.ceiling = part(model, "Ceiling", Vector3.new(W + 2, 1, zLen), at(1, H + 0.5, zMid), COLORS.ceiling, Enum.Material.Concrete)
	part(model, "LeftWall", Vector3.new(1, H, zLen), at(-5.5, H / 2, zMid), COLORS.wall, Enum.Material.Concrete)
	part(model, "BackWall", Vector3.new(W + 2, H + 1, 1), at(0, H / 2, zMin - 0.5), COLORS.wall, Enum.Material.Concrete)
	refs.frontWall = part(model, "FrontWall", Vector3.new(W + 2, H + 1, 1), at(0, H / 2, zMax + 0.5), COLORS.wall, Enum.Material.Concrete)

	-- 手すり側の腰壁（20スタッドごとに分割して、異変で一部だけ消せるようにする）
	for i = 0, (zLen / 20) - 1 do
		local zc = zMin + i * 20 + 10
		local seg = Instance.new("Model")
		seg.Name = "Parapet" .. (i + 1)
		part(seg, "Wall", Vector3.new(1, 3.5, 20), at(5.5, 1.75, zc), COLORS.parapet, Enum.Material.Concrete)
		part(seg, "Rail", Vector3.new(0.6, 0.25, 20), at(5.5, 3.62, zc), COLORS.rail, Enum.Material.Metal)
		seg.Parent = model
		table.insert(refs.parapets, seg)
	end
	for z = zMin, zMax, 20 do
		part(model, "Pillar", Vector3.new(1.2, H, 1.2), at(5.5, H / 2, z), COLORS.parapet, Enum.Material.Concrete)
	end

	---------------------------------------------------------------- 照明
	for i, z in ipairs(Builder.LIGHT_Z) do
		local lamp = part(model, "Lamp", Vector3.new(1.2, 0.25, 4), at(0, H - 0.125, z), COLORS.lamp, Enum.Material.Neon)
		local light = Instance.new("PointLight")
		light.Range = 16
		light.Brightness = 0.9
		light.Color = COLORS.lampLight
		light.Shadows = true
		light.Parent = lamp
		-- ジー音は1本おきに（全部鳴らすとうるさい）。少しずつピッチをずらして自然に
		local hum = if i % 2 == 1 then Sounds.loop("hum", lamp, { PlaybackSpeed = 0.97 + (i % 4) * 0.02 }) else nil
		table.insert(refs.lights, { part = lamp, light = light, hum = hum, z = z })
	end

	---------------------------------------------------------------- ドア
	for i, z in ipairs(Builder.DOOR_Z) do
		local number = tostring(floorNumber * 100 + i)
		table.insert(refs.doors, Builder.makeDoor(model, z, number))
	end

	---------------------------------------------------------------- 小物
	-- 階数プレート（スタート地点の壁）
	local floorPlate = part(model, "FloorPlate", Vector3.new(0.1, 2, 2.4), at(-4.95, 5, 2), COLORS.white)
	refs.floorLabel = addText(floorPlate, Enum.NormalId.Right, floorNumber .. "F", COLORS.dark)

	-- ルール看板（振り返ると見える位置）
	local rules = part(model, "RulesBoard", Vector3.new(0.1, 3.6, 5), at(-4.95, 4.6, -5), Color3.fromRGB(28, 36, 62))
	refs.rulesLabel = addText(
		rules,
		Enum.NormalId.Right,
		"【ご案内】\n・いつもと違うことに気づいたら、引き返してください。\n・何もおかしくなければ、そのまま先へ進んでください。\n・1階まで下りれば、外に出られます。",
		COLORS.white
	)

	-- 掲示板のお知らせ
	local board = part(model, "NoticeBoard", Vector3.new(0.1, 2.8, 3.5), at(-4.95, 4.6, 8), COLORS.board, Enum.Material.Wood)
	refs.posterLabel = addText(board, Enum.NormalId.Right, "【お知らせ】\nゴミは収集日の朝9時までに出してください。\n管理組合", COLORS.dark)

	-- 消火器と表示
	refs.extinguisher = part(model, "Extinguisher", Vector3.new(2, 0.8, 0.8), at(-4.3, 1, 20) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(200, 30, 30), Enum.Material.Plastic, { Shape = Enum.PartType.Cylinder })
	local extSign = part(model, "ExtinguisherSign", Vector3.new(0.1, 0.6, 1.2), at(-4.95, 3, 20), Color3.fromRGB(200, 30, 30))
	addText(extSign, Enum.NormalId.Right, "消火器", COLORS.white)

	-- 電気メーター
	refs.meter = part(model, "MeterBox", Vector3.new(0.6, 1.6, 1.2), at(-4.7, 6, 32), Color3.fromRGB(150, 152, 150), Enum.Material.Metal)

	-- 鉢植え
	local plant = Instance.new("Model")
	plant.Name = "Plant"
	part(plant, "Pot", Vector3.new(1.4, 1.4, 1.4), at(-4, 0.7, 44) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(150, 80, 50), Enum.Material.Plastic, { Shape = Enum.PartType.Cylinder })
	part(plant, "Leaves", Vector3.new(2.4, 2.4, 2.4), at(-4, 2.3, 44), Color3.fromRGB(60, 120, 50), Enum.Material.Grass, { Shape = Enum.PartType.Ball })
	plant.Parent = model
	refs.plant = plant

	-- 壁掛け時計
	part(model, "ClockRim", Vector3.new(0.15, 2.5, 2.5), at(-4.95, 8.4, 56), COLORS.frame, Enum.Material.Metal, { Shape = Enum.PartType.Cylinder })
	local clockFace = part(model, "ClockFace", Vector3.new(0.2, 2.2, 2.2), at(-4.9, 8.4, 56), COLORS.white, Enum.Material.SmoothPlastic, { Shape = Enum.PartType.Cylinder })
	refs.clock = {
		face = clockFace,
		tick = Sounds.make("tick", clockFace),
		center = at(-4.8, 8.4, 56),
		hour = part(model, "HourHand", Vector3.new(0.04, 0.55, 0.1), at(-4.78, 8.4, 56), COLORS.dark),
		minute = part(model, "MinuteHand", Vector3.new(0.04, 0.85, 0.07), at(-4.76, 8.4, 56), COLORS.dark),
		second = part(model, "SecondHand", Vector3.new(0.04, 0.95, 0.03), at(-4.74, 8.4, 56), Color3.fromRGB(190, 30, 30)),
	}
	Builder.setClock(refs, 0)

	---------------------------------------------------------------- 突き当たりの壁
	local frontSign = part(model, "FrontSign", Vector3.new(4, 1, 0.1), at(0, 9.8, zMax - 0.05), COLORS.sign, Enum.Material.Neon)
	refs.frontSignLabel = addText(frontSign, Enum.NormalId.Front, "非常階段", COLORS.white)
	local endPlate = part(model, "EndFloorPlate", Vector3.new(3, 1.6, 0.1), at(0, 7.8, zMax - 0.05), COLORS.white)
	refs.endFloorLabel = addText(endPlate, Enum.NormalId.Front, floorNumber .. "F", COLORS.dark)

	local backSign = part(model, "BackSign", Vector3.new(4, 1, 0.1), at(0, 9.8, zMin + 0.05), COLORS.sign, Enum.Material.Neon)
	addText(backSign, Enum.NormalId.Back, "非常階段", COLORS.white)

	if isGoal then
		-- 1階：突き当たりが外の光になっている
		refs.frontWall.Color = Color3.fromRGB(255, 255, 250)
		refs.frontWall.Material = Enum.Material.Neon
		refs.frontSignLabel.Text = "出口"
		frontSign.Size = Vector3.new(6, 1.6, 0.1)
		local glow = Instance.new("PointLight")
		glow.Range = 40
		glow.Brightness = 3
		glow.Parent = refs.frontWall
	end

	---------------------------------------------------------------- 外の景色（向かいの棟）
	part(model, "OppositeBuilding", Vector3.new(10, 100, 130), at(50, -30, zMid), COLORS.building, Enum.Material.Concrete)
	local rng = Random.new(820) -- 固定シード：毎回同じ窓が点いている（＝異変を見分けられる）
	for y = -70, 14, 7 do
		for z = -20, 100, 10 do
			if rng:NextNumber() < 0.35 then
				local win = part(model, "Window", Vector3.new(0.2, 2.5, 4), at(44.9, y, z), COLORS.window, Enum.Material.Neon, { CanCollide = false })
				table.insert(refs.windows, win)
			end
		end
	end

	model.Parent = parent
	return model, refs
end

return Builder
