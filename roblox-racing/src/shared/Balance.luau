--!strict
-- バランス表(Sheet「車育成バランス表」)の計算式をそのまま移したもの。
-- 数値を変えるときは、先にSheetで調整してからここを合わせる。

local CarConfig = require(script.Parent:WaitForChild("CarConfig"))

local Balance = {}

-- 前提シート
Balance.PartMaxLevel = 20
Balance.BaseUpgradeCost = 10 -- Lv1→2 基本強化コスト
Balance.UpgradeGrowth = 1.2 -- 強化コスト上昇率

-- クラス別パラメータ
-- priceDays: 車両価格を「前のクラスの1日分のコイン × 日数」で決める(Sheetの車両価格)
-- unlockPi: そのクラスの車を買えるようになる条件(手持ちの車でこのPI以上。Sheetの参加PI下限)
Balance.Classes = {
	D = { raceReward = 80, costCoef = 1, blueprintMult = 0.8, priceDays = 0, unlockPi = 0 },
	C = { raceReward = 130, costCoef = 3, blueprintMult = 1.4, priceDays = 3, unlockPi = 300 },
	B = { raceReward = 210, costCoef = 8, blueprintMult = 2.5, priceDays = 4, unlockPi = 460 },
	A = { raceReward = 340, costCoef = 20, blueprintMult = 4, priceDays = 5, unlockPi = 610 },
	S = { raceReward = 550, costCoef = 50, blueprintMult = 6, priceDays = 6, unlockPi = 760 },
	SS = { raceReward = 880, costCoef = 120, blueprintMult = 9, priceDays = 7, unlockPi = 890 },
}
Balance.ClassOrder = { "D", "C", "B", "A", "S", "SS" }

-- 1日のコイン = レース報酬 × (12レース × 平均順位係数0.75 + デイリーミッション4レース分)
Balance.DailyRaceFactor = 12 * 0.75 + 4

-- 車両価格(100単位に丸める)。Dクラスは購入不可(初期配布とログインボーナス)
function Balance.CarPrice(class: string): number?
	local index = table.find(Balance.ClassOrder, class)
	if not index or index == 1 then
		return nil
	end
	local previous = Balance.Classes[Balance.ClassOrder[index - 1]]
	local days = Balance.Classes[class].priceDays
	return math.floor(previous.raceReward * Balance.DailyRaceFactor * days / 100 + 0.5) * 100
end

-- ログインボーナスで車がもらえる日(通算ログイン日数)
Balance.LoginGiftDay = 7
Balance.LoginGiftCar = "CityRunner"

-- 限界突破(★0〜★5)。index 1 が★0
Balance.StarCaps = { 10, 12, 14, 16, 18, 20 }
Balance.StarBlueprints = { 0, 5, 10, 15, 25, 40 } -- その★に上げるのに必要な設計図(基準)
Balance.StarCoins = { 0, 100, 200, 300, 500, 800 }
Balance.MaxStars = 5

-- パーツ。どのステータスを伸ばすか
export type PartId = "engine" | "transmission" | "suspension" | "nitro"
Balance.Parts = {
	{ id = "engine" :: PartId, name = "エンジン", stat = "accel", statName = "加速" },
	{ id = "transmission" :: PartId, name = "ミッション", stat = "speed", statName = "最高速" },
	{ id = "suspension" :: PartId, name = "足回り", stat = "handling", statName = "ハンドリング" },
	{ id = "nitro" :: PartId, name = "ニトロ", stat = "nitro", statName = "ニトロ" },
}

local function roundTo10(x: number): number
	return math.floor(x / 10 + 0.5) * 10
end

-- 今のLvから次のLvへ上げるコイン。最大Lvなら nil
function Balance.UpgradeCost(class: string, currentLevel: number): number?
	if currentLevel >= Balance.PartMaxLevel then
		return nil
	end
	local coef = Balance.Classes[class].costCoef
	return math.max(10, roundTo10(Balance.BaseUpgradeCost * coef * Balance.UpgradeGrowth ^ (currentLevel - 1)))
end

-- ★の数で決まるパーツLvの上限
function Balance.PartCap(stars: number): number
	return Balance.StarCaps[math.clamp(stars, 0, Balance.MaxStars) + 1]
end

-- 次の★に上げるコスト。★5なら nil
function Balance.LimitBreakCost(class: string, stars: number): { blueprints: number, coins: number }?
	if stars >= Balance.MaxStars then
		return nil
	end
	local c = Balance.Classes[class]
	local nextIndex = stars + 2
	return {
		blueprints = math.floor(Balance.StarBlueprints[nextIndex] * c.blueprintMult + 0.5),
		coins = Balance.StarCoins[nextIndex] * c.costCoef,
	}
end

-- パーツLvからステータスを計算する(Lv1=初期値、Lv20=MAX を線形に結ぶ)
function Balance.ComputeStats(car: CarConfig.CarDef, parts: { [string]: number }): CarConfig.Stats
	local stats = table.clone(car.base) :: { [string]: number }
	for _, part in Balance.Parts do
		local level = parts[part.id] or 1
		local t = (level - 1) / (Balance.PartMaxLevel - 1)
		local base = (car.base :: any)[part.stat] :: number
		local max = (car.max :: any)[part.stat] :: number
		stats[part.stat] = math.floor(base + (max - base) * t + 0.5)
	end
	return (stats :: any) :: CarConfig.Stats
end

function Balance.PI(stats: CarConfig.Stats): number
	return math.floor((stats.speed + stats.accel + stats.handling + stats.nitro) / 4 + 0.5)
end

-- レースの設計図ドロップ(1〜2位で1枚。4台レースで平均0.5枚 = Sheetの前提)
Balance.BlueprintsByPlace = { 1, 1, 0, 0 }

return Balance
