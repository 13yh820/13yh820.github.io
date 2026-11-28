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

-- 車種マスタの「初期ステータス」と同じ値。強化後の値はサーバーが渡す。
CarConfig.Cars = {
	MiniPop = { name = "ミニポップ", class = "D", speed = 128, accel = 158, handling = 172, nitro = 142 },
	CityRunner = { name = "シティランナー", class = "D", speed = 165, accel = 142, handling = 142, nitro = 150 },
	StreetSedan = { name = "ストリートセダン", class = "C", speed = 326, accel = 310, handling = 294, nitro = 310 },
	TurboCoupeR = { name = "ターボクーペR", class = "B", speed = 494, accel = 540, handling = 423, nitro = 423 },
	GTBlaze = { name = "GTブレイズ", class = "A", speed = 713, accel = 620, handling = 558, nitro = 589 },
	VeloceV8 = { name = "ヴェローチェV8", class = "S", speed = 847, accel = 808, handling = 732, nitro = 693 },
	AstraV12 = { name = "アストラV12", class = "SS", speed = 990, accel = 900, handling = 855, nitro = 855 },
}

CarConfig.DefaultCarId = "MiniPop"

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
