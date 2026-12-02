--!strict
-- デイリーミッション。毎日(日本時間0時)3つ出て、報酬はガレージの「ミッション」タブで受け取る。
-- 報酬の合計はバランス表の前提に合わせている:
--   コイン = いまの車のクラスのレース報酬 × 4(デイリーミッション報酬=レース4回分)
--   設計図 = 3枚(1日の設計図(ミッション)=3)

local Missions = {}

export type MissionDef = {
	id: string,
	kind: string, -- 進み方の種類(races / wins / drift / nitro / upgrades / perfect / podiums)
	target: number,
	text: string, -- %d に目標の数が入る
}

Missions.Pool = {
	{ id = "race3", kind = "races", target = 3, text = "レースを%d回走る" },
	{ id = "race5", kind = "races", target = 5, text = "レースを%d回走る" },
	{ id = "win1", kind = "wins", target = 1, text = "レースで1位を%d回取る" },
	{ id = "podium3", kind = "podiums", target = 3, text = "3位以内に%d回入る" },
	{ id = "drift30", kind = "drift", target = 30, text = "ドリフトを合計%d秒する" },
	{ id = "drift60", kind = "drift", target = 60, text = "ドリフトを合計%d秒する" },
	{ id = "nitro5", kind = "nitro", target = 5, text = "ニトロを%d回使う" },
	{ id = "upgrade2", kind = "upgrades", target = 2, text = "パーツを%d回強化する" },
	{ id = "perfect1", kind = "perfect", target = 1, text = "パーフェクトスタートを%d回決める" },
} :: { MissionDef }

Missions.PerDay = 3
Missions.RaceRewardsWorth = 4 -- 3つ合わせてレース何回分のコインか
Missions.BlueprintsPerMission = 1

-- 日本時間の日付(0時に切り替わる)
function Missions.Today(): number
	return math.floor((os.time() + 9 * 3600) / 86400)
end

-- 月曜0時(日本時間)に切り替わる週の番号
function Missions.Week(): number
	return math.floor((os.time() + 9 * 3600 - 4 * 86400) / (7 * 86400))
end

function Missions.Find(id: string): MissionDef?
	for _, def in Missions.Pool do
		if def.id == id then
			return def
		end
	end
	return nil
end

-- その日のミッションを選ぶ(同じ種類が重ならないように。日付とユーザーIDで決まるので、何度入り直しても同じ)
function Missions.PickForDay(userId: number, day: number): { string }
	local rng = Random.new(day * 7919 + userId % 100000)
	local picked: { string } = {}
	local usedKinds: { [string]: boolean } = {}
	local candidates = table.clone(Missions.Pool)
	while #picked < Missions.PerDay and #candidates > 0 do
		local index = rng:NextInteger(1, #candidates)
		local def = table.remove(candidates, index) :: MissionDef
		if not usedKinds[def.kind] then
			usedKinds[def.kind] = true
			table.insert(picked, def.id)
		end
	end
	return picked
end

return Missions
