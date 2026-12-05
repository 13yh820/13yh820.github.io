--!strict
-- シーズンパス。28日ごとのシーズンで、レースとミッションでXPを貯めると段(ティア)が上がり、報酬を受け取れる。
-- 無料ラインは誰でも、プレミアムラインはシーズンパス(Developer Product)を買った人が受け取れる。
--
-- 量の目安(バランス表の前提と合わせる):
--   1日30分(12レース+ミッション3つ)で約2,000XP → 無課金でも約15日で30段に届く
--   プレミアムの合計: ジェム300・設計図150枚・シーズン限定の塗装3色(Sheet「シーズンパス」の中身)

local Seasons = {}

Seasons.Days = 28
Seasons.Tiers = 30
Seasons.XpPerTier = 1000

-- XPの入り方
Seasons.XpPerRace = 100
Seasons.XpByPlace = { 60, 40, 20, 0 } -- 順位のボーナス
Seasons.XpPerMission = 150
Seasons.PlusTierSkip = 10 -- シーズンパス+ で進む段数

-- シーズン限定の塗装(CarConfig.Paints の番号)
Seasons.ExclusivePaints = { [10] = 9, [20] = 10, [30] = 11 }

export type Reward = {
	coinDays: number?, -- いまの車のクラスの「1日分のコイン」の何日分か
	blueprints: number?,
	gems: number?,
	paint: number?,
}

-- 日本時間の0時に切り替わる。2026年1月1日を起点に28日ごと
local ORIGIN = 1767193200 -- 2026-01-01 00:00 JST

function Seasons.Current(): (number, number)
	local now = os.time()
	local index = math.floor((now - ORIGIN) / (Seasons.Days * 86400))
	local endsAt = ORIGIN + (index + 1) * Seasons.Days * 86400
	return index + 1, endsAt
end

function Seasons.FreeReward(tier: number): Reward
	if tier % 3 == 0 then
		return { blueprints = 3 }
	end
	return { coinDays = 0.25 } -- 1シーズンで合計5日分(進行が速くなりすぎないよう控えめ)
end

function Seasons.PremiumReward(tier: number): Reward
	local paint = Seasons.ExclusivePaints[tier]
	if paint then
		return { paint = paint }
	end
	if tier == 5 or tier == 15 or tier == 25 then
		return { gems = 100 }
	end
	-- 残り24段で設計図150枚(1段目だけ多め)
	return { blueprints = if tier == 1 then 12 else 6 }
end

function Seasons.TierOf(xp: number): number
	return math.min(Seasons.Tiers, math.floor(xp / Seasons.XpPerTier))
end

return Seasons
