--!strict
-- 車の物理チューニングと、バランス表(車種マスタ)のステータスから物理値への変換。
-- 単位: 距離=stud、速度=stud/s(1 stud/s ≒ 1 km/h として表示)、加速度=stud/s^2。
-- 力は「加速度 × 車の質量」で掛けるので、質量を変えても挙動は変わらない。

local CarConfig = {}

export type Stats = {
	speed: number, -- 最高速(バランス表の値、おおむね 100〜1200)
	accel: number, -- 加速
	handling: number, -- ハンドリング
	nitro: number, -- ニトロ
}

export type Tuning = {
	-- 車体
	bodySize: Vector3,
	wheelOffsets: { Vector3 }, -- 車体中心からの位置。順番は 左前, 右前, 左後, 右後
	wheelRadius: number,

	-- サスペンション(質量に依存しないよう固有振動数と減衰比で指定)
	suspensionRest: number,
	springFrequency: number, -- Hz
	dampingRatio: number,

	-- 駆動
	topSpeed: number,
	maxAccel: number,
	brakeDecel: number,
	reverseTopSpeed: number,
	dragCoefficient: number,
	rollingResistance: number,

	-- グリップと旋回
	lateralGrip: number, -- 横滑りを打ち消す強さ(1/s)
	maxLateralAccel: number,
	maxYawRate: number, -- rad/s
	yawResponse: number,
	highSpeedSteerScale: number, -- 最高速のときの旋回率の倍率(高速ほど穏やか)
	steerSpeed: number, -- キー入力をハンドル値に近づける速さ
	steerReturnSpeed: number,

	-- ドリフト
	driftMinSpeed: number,
	driftRearGrip: number, -- ドリフト中の後輪グリップの倍率
	driftYawBoost: number,
	maxDriftAngle: number, -- これを超える角度はカウンターステア補助で戻す(度)
	counterSteerAssist: number,
	miniBoostDriftTime: number, -- この秒数以上ドリフトしたら離した瞬間にミニブースト
	miniBoostDuration: number,

	-- ニトロ
	nitroAccel: number,
	nitroTopSpeedMultiplier: number,
	nitroDrainPerSecond: number,
	nitroGainPerDriftSecond: number, -- 30度でドリフトしたときの1秒あたりの増加量
	nitroStartAmount: number,

	-- 空中
	airControl: number,
	uprightAssist: number,
}

CarConfig.Base = {
	bodySize = Vector3.new(5.6, 1.6, 11),
	wheelOffsets = {
		Vector3.new(-2.6, -0.6, -3.6),
		Vector3.new(2.6, -0.6, -3.6),
		Vector3.new(-2.6, -0.6, 3.6),
		Vector3.new(2.6, -0.6, 3.6),
	},
	wheelRadius = 1.15,

	suspensionRest = 1.6,
	springFrequency = 2.4,
	dampingRatio = 0.6,

	topSpeed = 160,
	maxAccel = 55,
	brakeDecel = 110,
	reverseTopSpeed = 40,
	dragCoefficient = 0.0004,
	rollingResistance = 3,

	lateralGrip = 14,
	maxLateralAccel = 260,
	maxYawRate = 2.6,
	yawResponse = 10,
	highSpeedSteerScale = 0.45,
	steerSpeed = 6,
	steerReturnSpeed = 10,

	driftMinSpeed = 35,
	driftRearGrip = 0.22,
	driftYawBoost = 1.35,
	maxDriftAngle = 38,
	counterSteerAssist = 5,
	miniBoostDriftTime = 1.2,
	miniBoostDuration = 0.7,

	nitroAccel = 70,
	nitroTopSpeedMultiplier = 1.25,
	nitroDrainPerSecond = 0.33,
	nitroGainPerDriftSecond = 0.22,
	nitroStartAmount = 0.35,

	airControl = 2.5,
	uprightAssist = 4,
} :: Tuning

export type CarDef = {
	name: string,
	class: string,
	kind: string,
	base: Stats, -- 全パーツ Lv1
	max: Stats, -- 全パーツ Lv20
}

-- バランス表「車種マスタ」と同じ値
CarConfig.Cars = {
	MiniPop = { name = "ミニポップ", class = "D", kind = "軽ハッチ/旋回型", base = { speed = 128, accel = 158, handling = 172, nitro = 142 }, max = { speed = 289, accel = 357, handling = 391, nitro = 323 } },
	CityRunner = { name = "シティランナー", class = "D", kind = "コンパクト/バランス型", base = { speed = 165, accel = 142, handling = 142, nitro = 150 }, max = { speed = 374, accel = 323, handling = 323, nitro = 340 } },
	StreetSedan = { name = "ストリートセダン", class = "C", kind = "セダン/バランス型", base = { speed = 326, accel = 310, handling = 294, nitro = 310 }, max = { speed = 525, accel = 500, handling = 475, nitro = 500 } },
	RoadsterLT = { name = "ロードスターLT", class = "C", kind = "オープン2シーター/旋回型", base = { speed = 279, accel = 310, handling = 372, nitro = 279 }, max = { speed = 450, accel = 500, handling = 600, nitro = 450 } },
	TurboCoupeR = { name = "ターボクーペR", class = "B", kind = "ターボクーペ/加速型", base = { speed = 494, accel = 540, handling = 423, nitro = 423 }, max = { speed = 693, accel = 759, handling = 594, nitro = 594 } },
	RallyHatchX = { name = "ラリーハッチX", class = "B", kind = "ラリー/旋回型", base = { speed = 423, accel = 494, handling = 517, nitro = 446 }, max = { speed = 594, accel = 693, handling = 726, nitro = 627 } },
	GTBlaze = { name = "GTブレイズ", class = "A", kind = "GTクーペ/最高速型", base = { speed = 713, accel = 620, handling = 558, nitro = 589 }, max = { speed = 931, accel = 810, handling = 729, nitro = 770 } },
	SliderFR = { name = "スライダーFR", class = "A", kind = "FRスポーツ/ドリフト型", base = { speed = 589, accel = 589, handling = 744, nitro = 558 }, max = { speed = 770, accel = 770, handling = 972, nitro = 729 } },
	VeloceV8 = { name = "ヴェローチェV8", class = "S", kind = "スーパーカー/最高速型", base = { speed = 847, accel = 808, handling = 732, nitro = 693 }, max = { speed = 1045, accel = 998, handling = 902, nitro = 855 } },
	BoltEVS = { name = "ボルトEV-S", class = "S", kind = "EVスーパー/加速型", base = { speed = 693, accel = 924, handling = 732, nitro = 732 }, max = { speed = 855, accel = 1140, handling = 902, nitro = 902 } },
	AstraV12 = { name = "アストラV12", class = "SS", kind = "ハイパーカー/最高速型", base = { speed = 990, accel = 900, handling = 855, nitro = 855 }, max = { speed = 1188, accel = 1080, handling = 1026, nitro = 1026 } },
	ProtoLMP = { name = "プロトLMP", class = "SS", kind = "プロトタイプ/旋回型", base = { speed = 900, accel = 900, handling = 990, nitro = 810 }, max = { speed = 1080, accel = 1080, handling = 1188, nitro = 972 } },
	-- プレミアムカー(ジェムで購入)。性能の上限(MAX時のPI)は同じクラスの無課金車と同じ。違うのは見た目だけ
	NeonCruiser = { name = "ネオンクルーザー", class = "C", kind = "プレミアム/バランス型", base = { speed = 310, accel = 310, handling = 310, nitro = 310 }, max = { speed = 500, accel = 500, handling = 500, nitro = 500 } },
	PhantomGT = { name = "ファントムGT", class = "A", kind = "プレミアム/最高速型", base = { speed = 650, accel = 620, handling = 600, nitro = 610 }, max = { speed = 840, accel = 810, handling = 790, nitro = 800 } },
	ZenithHyper = { name = "ゼニスハイパー", class = "SS", kind = "プレミアム/加速型", base = { speed = 890, accel = 940, handling = 880, nitro = 890 }, max = { speed = 1070, accel = 1120, handling = 1060, nitro = 1070 } },
} :: { [string]: CarDef }

CarConfig.DefaultCarId = "MiniPop"

-- ショップでの並び順
CarConfig.Order = {
	"MiniPop", "CityRunner",
	"StreetSedan", "RoadsterLT",
	"TurboCoupeR", "RallyHatchX",
	"GTBlaze", "SliderFR",
	"VeloceV8", "BoltEVS",
	"AstraV12", "ProtoLMP",
	"NeonCruiser", "PhantomGT", "ZenithHyper",
}

-- コイン以外で手に入る車(それ以外はショップでコイン購入)
CarConfig.Acquire = {
	MiniPop = "starter",
	CityRunner = "login",
	NeonCruiser = "gems",
	PhantomGT = "gems",
	ZenithHyper = "gems",
} :: { [string]: string }

-- プレミアムカーのジェム価格(Sheet「課金商品」のプレミアムカー C 400 / A 1,200 / SS 3,000)
CarConfig.GemPrices = {
	NeonCruiser = 400,
	PhantomGT = 1200,
	ZenithHyper = 3000,
} :: { [string]: number }

-- 塗装の色(ガレージで選べる。番号で保存する)
CarConfig.Paints = {
	{ name = "レッド", color = Color3.fromRGB(230, 70, 60) },
	{ name = "ブルー", color = Color3.fromRGB(50, 120, 235) },
	{ name = "イエロー", color = Color3.fromRGB(250, 205, 40) },
	{ name = "グリーン", color = Color3.fromRGB(60, 190, 110) },
	{ name = "ホワイト", color = Color3.fromRGB(240, 240, 240) },
	{ name = "ブラック", color = Color3.fromRGB(35, 35, 40) },
	{ name = "オレンジ", color = Color3.fromRGB(250, 130, 30) },
	{ name = "パープル", color = Color3.fromRGB(140, 80, 220) },
	-- 9〜11: シーズンパスの限定塗装(持っている人だけ選べる。素材も変わる)
	{ name = "ネオンブルー", color = Color3.fromRGB(60, 200, 255), material = Enum.Material.Neon, exclusive = true },
	{ name = "ゴールド", color = Color3.fromRGB(230, 180, 60), material = Enum.Material.Foil, exclusive = true },
	{ name = "カーボン", color = Color3.fromRGB(40, 42, 48), material = Enum.Material.Fabric, exclusive = true },
} :: { { name: string, color: Color3, material: Enum.Material?, exclusive: boolean? } }

local function lerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end

-- ステータス(0〜1200程度)を物理値に変換する。
-- 最高速 128 → 約 130 km/h、990 → 約 345 km/h になるよう線形に対応させている。
function CarConfig.BuildTuning(stats: Stats): Tuning
	local t = table.clone(CarConfig.Base)
	local s = math.clamp(stats.speed / 1000, 0, 1.3)
	local a = math.clamp(stats.accel / 1000, 0, 1.3)
	local h = math.clamp(stats.handling / 1000, 0, 1.3)
	local n = math.clamp(stats.nitro / 1000, 0, 1.3)

	t.topSpeed = 98 + stats.speed * 0.25
	t.maxAccel = lerp(48, 120, a)
	t.lateralGrip = lerp(12, 20, h)
	t.maxLateralAccel = lerp(230, 340, h)
	t.maxYawRate = lerp(2.4, 3.0, h)
	t.nitroAccel = lerp(60, 130, n)
	t.nitroDrainPerSecond = lerp(0.36, 0.26, n) -- ニトロが高いほど長持ち
	t.nitroGainPerDriftSecond = lerp(0.2, 0.3, n)
	t.dragCoefficient = 0.0004 * lerp(1, 0.75, s)
	return t
end

-- サーバー側のチート検知に使う理論上の最高速度(ジャンプや坂の余裕を含む)
function CarConfig.MaxPlausibleSpeed(stats: Stats): number
	local tuning = CarConfig.BuildTuning(stats)
	return tuning.topSpeed * tuning.nitroTopSpeedMultiplier * 1.35 + 30
end

return CarConfig
