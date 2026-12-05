--!strict
-- 車種ごとの見た目。当たり判定の車体(Chassis)は全車共通の箱で、その上に飾りのパーツを溶接する。
-- 飾りは質量なし・当たり判定なしなので、見た目が違っても性能は変わらない。
--
-- 座標は車体の中心が原点。+Y が上、-Z が前。車体は 幅5.6 × 高さ1.6 × 長さ11(上面 y=0.8、前端 z=-5.5)。
-- 本番で3Dモデルを用意したら、ここを差し替えるか CarBuilder でモデルを複製する形に変える。

local CarStyles = {}

export type Kind = "paint" | "glass" | "dark" | "accent" | "chrome" | "headlight" | "taillight" | "neon"

export type Piece = {
	kind: Kind,
	size: Vector3,
	cframe: CFrame,
	wedge: boolean,
}

export type Cabin = {
	z: number, -- キャビンの中心
	len: number, -- 屋根の長さ
	h: number, -- 高さ
	w: number, -- 幅
	front: number, -- フロントガラスの長さ
	rear: number, -- リアガラスの長さ
}

export type Style = {
	cabin: Cabin?, -- nil ならオープンカー
	accent: Color3,
	neon: Color3?,
	spoiler: "none" | "lip" | "wing" | "big",
	hoodScoop: boolean?,
	splitter: boolean?,
	skirts: boolean?,
	widebody: boolean?,
	roofRack: boolean?,
	mudflaps: boolean?,
	sideIntakes: boolean?,
	diffuser: boolean?,
	fin: boolean?,
	stripe: boolean?,
}

local TOP = 0.8
local HALF_LENGTH = 5.5
local HALF_WIDTH = 2.8

CarStyles.Styles = {
	MiniPop = {
		cabin = { z = 1.0, len = 5.0, h = 1.9, w = 5.0, front = 1.6, rear = 0.4 },
		accent = Color3.fromRGB(255, 255, 255),
		spoiler = "lip",
		stripe = true,
	},
	CityRunner = {
		cabin = { z = 0.8, len = 4.6, h = 1.6, w = 5.0, front = 1.8, rear = 0.8 },
		accent = Color3.fromRGB(40, 40, 50),
		spoiler = "none",
	},
	StreetSedan = {
		cabin = { z = 0.4, len = 3.6, h = 1.5, w = 5.0, front = 2.0, rear = 1.6 },
		accent = Color3.fromRGB(200, 200, 210),
		spoiler = "lip",
	},
	RoadsterLT = {
		cabin = nil,
		accent = Color3.fromRGB(120, 60, 40),
		spoiler = "none",
		stripe = true,
	},
	TurboCoupeR = {
		cabin = { z = 0.9, len = 3.0, h = 1.25, w = 4.8, front = 2.2, rear = 2.2 },
		accent = Color3.fromRGB(30, 30, 35),
		spoiler = "wing",
		hoodScoop = true,
		skirts = true,
		stripe = true,
	},
	RallyHatchX = {
		cabin = { z = 1.0, len = 4.2, h = 1.5, w = 5.0, front = 1.8, rear = 0.6 },
		accent = Color3.fromRGB(255, 255, 255),
		spoiler = "lip",
		roofRack = true,
		mudflaps = true,
		splitter = true,
		stripe = true,
	},
	GTBlaze = {
		cabin = { z = 1.4, len = 2.8, h = 1.15, w = 4.6, front = 2.4, rear = 2.6 },
		accent = Color3.fromRGB(25, 25, 30),
		spoiler = "wing",
		splitter = true,
		skirts = true,
		sideIntakes = true,
	},
	SliderFR = {
		cabin = { z = 1.0, len = 2.8, h = 1.2, w = 4.6, front = 2.2, rear = 2.0 },
		accent = Color3.fromRGB(255, 255, 255),
		spoiler = "big",
		widebody = true,
		splitter = true,
		stripe = true,
	},
	VeloceV8 = {
		cabin = { z = 0.2, len = 2.6, h = 1.05, w = 4.4, front = 2.6, rear = 3.0 },
		accent = Color3.fromRGB(20, 20, 25),
		spoiler = "lip",
		sideIntakes = true,
		diffuser = true,
		splitter = true,
	},
	BoltEVS = {
		cabin = { z = 0.6, len = 3.4, h = 1.1, w = 4.6, front = 2.8, rear = 2.6 },
		accent = Color3.fromRGB(230, 235, 240),
		neon = Color3.fromRGB(60, 230, 255),
		spoiler = "none",
		diffuser = true,
	},
	AstraV12 = {
		cabin = { z = 0.3, len = 2.4, h = 1.0, w = 4.2, front = 2.8, rear = 2.6 },
		accent = Color3.fromRGB(20, 20, 25),
		spoiler = "big",
		sideIntakes = true,
		diffuser = true,
		splitter = true,
		skirts = true,
	},
	ProtoLMP = {
		cabin = { z = -0.6, len = 2.6, h = 1.1, w = 3.4, front = 2.6, rear = 1.4 },
		accent = Color3.fromRGB(255, 255, 255),
		spoiler = "big",
		fin = true,
		splitter = true,
		widebody = true,
		diffuser = true,
	},
	-- プレミアムカー: ネオンの光と専用の形
	NeonCruiser = {
		cabin = { z = 0.6, len = 3.2, h = 1.2, w = 4.8, front = 2.4, rear = 2.2 },
		accent = Color3.fromRGB(20, 20, 30),
		neon = Color3.fromRGB(255, 60, 200),
		spoiler = "wing",
		skirts = true,
		diffuser = true,
	},
	PhantomGT = {
		cabin = { z = 1.0, len = 2.6, h = 1.05, w = 4.4, front = 2.6, rear = 2.6 },
		accent = Color3.fromRGB(15, 15, 20),
		neon = Color3.fromRGB(150, 90, 255),
		spoiler = "big",
		splitter = true,
		sideIntakes = true,
		widebody = true,
		stripe = true,
	},
	ZenithHyper = {
		cabin = { z = 0.0, len = 2.2, h = 0.95, w = 4.0, front = 2.9, rear = 2.8 },
		accent = Color3.fromRGB(10, 10, 15),
		neon = Color3.fromRGB(255, 200, 40),
		spoiler = "big",
		splitter = true,
		sideIntakes = true,
		diffuser = true,
		skirts = true,
		stripe = true,
	},
	-- AIの車(セダン型)
	AI = {
		cabin = { z = 0.4, len = 3.4, h = 1.4, w = 5.0, front = 2.0, rear = 1.6 },
		accent = Color3.fromRGB(240, 240, 240),
		spoiler = "lip",
		stripe = true,
	},
} :: { [string]: Style }

local function piece(list: { Piece }, kind: Kind, size: Vector3, position: Vector3, rotation: CFrame?, wedge: boolean?)
	table.insert(list, {
		kind = kind,
		size = size,
		cframe = CFrame.new(position) * (rotation or CFrame.identity),
		wedge = wedge == true,
	})
end

local FLIP = CFrame.Angles(0, math.pi, 0)

-- スタイルから飾りパーツの一覧を作る
function CarStyles.Pieces(carId: string): { Piece }
	local style = CarStyles.Styles[carId] or CarStyles.Styles.AI
	local list: { Piece } = {}

	-- ライトとバンパー(全車共通)
	for _, side in { -1, 1 } do
		piece(list, "headlight", Vector3.new(1.3, 0.4, 0.2), Vector3.new(side * 1.9, 0.25, -HALF_LENGTH - 0.05))
		piece(list, "taillight", Vector3.new(1.3, 0.35, 0.2), Vector3.new(side * 1.9, 0.3, HALF_LENGTH + 0.05))
	end
	piece(list, "dark", Vector3.new(5.4, 0.45, 0.4), Vector3.new(0, -0.55, -HALF_LENGTH - 0.15))
	piece(list, "dark", Vector3.new(5.4, 0.45, 0.4), Vector3.new(0, -0.55, HALF_LENGTH + 0.15))

	-- キャビン
	local cabin = style.cabin
	local roofTop = TOP
	if cabin then
		local y = TOP + cabin.h / 2
		roofTop = TOP + cabin.h
		piece(list, "glass", Vector3.new(cabin.w, cabin.h, cabin.len), Vector3.new(0, y, cabin.z))
		piece(list, "paint", Vector3.new(cabin.w + 0.1, 0.18, cabin.len + 0.1), Vector3.new(0, roofTop + 0.09, cabin.z))
		-- フロントガラス(前が低く後ろが高い)とリアガラス(向きを反転)
		piece(list, "glass", Vector3.new(cabin.w, cabin.h, cabin.front), Vector3.new(0, y, cabin.z - cabin.len / 2 - cabin.front / 2), nil, true)
		if cabin.rear > 0.05 then
			piece(list, "glass", Vector3.new(cabin.w, cabin.h, cabin.rear), Vector3.new(0, y, cabin.z + cabin.len / 2 + cabin.rear / 2), FLIP, true)
		end
		-- ピラー(窓枠)
		for _, side in { -1, 1 } do
			piece(list, "paint", Vector3.new(0.12, cabin.h, 0.3), Vector3.new(side * (cabin.w / 2 + 0.02), y, cabin.z))
		end
		if style.stripe then
			piece(list, "accent", Vector3.new(1.0, 0.05, cabin.len), Vector3.new(0, roofTop + 0.2, cabin.z))
		end
	else
		-- オープンカー: 低いフロントガラス、シート、ロールバー
		piece(list, "glass", Vector3.new(4.6, 0.9, 0.15), Vector3.new(0, TOP + 0.45, -0.8), CFrame.Angles(math.rad(-25), 0, 0))
		for _, side in { -1, 1 } do
			piece(list, "accent", Vector3.new(1.6, 0.5, 1.6), Vector3.new(side * 1.1, TOP + 0.25, 0.6))
			piece(list, "accent", Vector3.new(1.3, 1.1, 0.35), Vector3.new(side * 1.1, TOP + 0.55, 1.45))
		end
		piece(list, "chrome", Vector3.new(4.4, 0.18, 0.18), Vector3.new(0, TOP + 1.3, 1.8))
		for _, side in { -1, 1 } do
			piece(list, "chrome", Vector3.new(0.18, 1.3, 0.18), Vector3.new(side * 2.1, TOP + 0.65, 1.8))
		end
	end

	-- ボンネットの縦ライン
	if style.stripe then
		local hoodEnd = if cabin then cabin.z - cabin.len / 2 - cabin.front else -1
		local length = hoodEnd + HALF_LENGTH
		piece(list, "accent", Vector3.new(1.0, 0.05, length), Vector3.new(0, TOP + 0.03, -HALF_LENGTH + length / 2))
	end

	-- リアスポイラー
	if style.spoiler == "lip" then
		piece(list, "paint", Vector3.new(4.8, 0.18, 0.6), Vector3.new(0, TOP + 0.09, HALF_LENGTH - 0.3))
	elseif style.spoiler == "wing" then
		for _, side in { -1, 1 } do
			piece(list, "dark", Vector3.new(0.2, 0.75, 0.3), Vector3.new(side * 1.6, TOP + 0.37, HALF_LENGTH - 0.5))
		end
		piece(list, "accent", Vector3.new(5.0, 0.15, 1.0), Vector3.new(0, TOP + 0.8, HALF_LENGTH - 0.4))
	elseif style.spoiler == "big" then
		for _, side in { -1, 1 } do
			piece(list, "dark", Vector3.new(0.25, 1.3, 0.3), Vector3.new(side * 1.8, TOP + 0.65, HALF_LENGTH - 0.5))
			piece(list, "dark", Vector3.new(0.15, 0.8, 1.5), Vector3.new(side * 2.95, TOP + 1.3, HALF_LENGTH - 0.3))
		end
		piece(list, "accent", Vector3.new(5.8, 0.2, 1.3), Vector3.new(0, TOP + 1.35, HALF_LENGTH - 0.3))
	end

	if style.hoodScoop then
		piece(list, "dark", Vector3.new(1.4, 0.35, 1.6), Vector3.new(0, TOP + 0.17, -3.2))
	end
	if style.splitter then
		piece(list, "dark", Vector3.new(5.8, 0.12, 0.8), Vector3.new(0, -0.78, -HALF_LENGTH - 0.3))
	end
	if style.skirts then
		for _, side in { -1, 1 } do
			piece(list, "dark", Vector3.new(0.2, 0.35, 5.6), Vector3.new(side * (HALF_WIDTH + 0.1), -0.62, 0))
		end
	end
	if style.widebody then
		for _, side in { -1, 1 } do
			for _, z in { -3.6, 3.6 } do
				piece(list, "paint", Vector3.new(0.6, 0.9, 3.0), Vector3.new(side * (HALF_WIDTH + 0.25), 0.05, z))
			end
		end
	end
	if style.roofRack and cabin then
		for _, z in { cabin.z - cabin.len * 0.3, cabin.z + cabin.len * 0.3 } do
			piece(list, "dark", Vector3.new(cabin.w - 0.4, 0.12, 0.15), Vector3.new(0, roofTop + 0.35, z))
		end
		for _, side in { -1, 1 } do
			piece(list, "dark", Vector3.new(0.15, 0.25, cabin.len * 0.8), Vector3.new(side * (cabin.w / 2 - 0.3), roofTop + 0.3, cabin.z))
		end
	end
	if style.mudflaps then
		for _, side in { -1, 1 } do
			piece(list, "accent", Vector3.new(1.0, 0.7, 0.1), Vector3.new(side * 2.6, -0.9, 4.85))
		end
	end
	if style.sideIntakes then
		for _, side in { -1, 1 } do
			piece(list, "dark", Vector3.new(0.15, 0.55, 1.5), Vector3.new(side * (HALF_WIDTH + 0.02), 0.25, 1.6))
		end
	end
	if style.diffuser then
		for _, x in { -1.6, -0.55, 0.55, 1.6 } do
			piece(list, "dark", Vector3.new(0.12, 0.4, 0.8), Vector3.new(x, -0.75, HALF_LENGTH + 0.2))
		end
	end
	if style.fin and cabin then
		-- シャークフィン: 屋根の後ろから車体の後端まで、デッキに接する高さで
		local height = roofTop - TOP + 0.4
		piece(list, "paint", Vector3.new(0.15, height, 3.2), Vector3.new(0, TOP + height / 2, cabin.z + cabin.len / 2 + 1.6))
	end
	if style.neon then
		piece(list, "neon", Vector3.new(4.8, 0.12, 0.12), Vector3.new(0, 0.55, -HALF_LENGTH - 0.08))
		piece(list, "neon", Vector3.new(4.8, 0.12, 0.12), Vector3.new(0, 0.6, HALF_LENGTH + 0.08))
	end
	return list
end

function CarStyles.Accent(carId: string): Color3
	local style = CarStyles.Styles[carId] or CarStyles.Styles.AI
	return style.accent
end

function CarStyles.Neon(carId: string): Color3?
	local style = CarStyles.Styles[carId] or CarStyles.Styles.AI
	return style.neon
end

return CarStyles
