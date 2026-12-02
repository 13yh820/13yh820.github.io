--!strict
-- デイリーミッションの進行と報酬の受け取り。
-- 進み方はサーバーで分かるもの(レース数・順位・強化)はサーバーで、
-- 走り方(ドリフト秒数・ニトロ回数・パーフェクトスタート)はレース後にクライアントが報告し、上限をかけて受け付ける。

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local CarConfig = require(Shared:WaitForChild("CarConfig"))
local Balance = require(Shared:WaitForChild("Balance"))
local Missions = require(Shared:WaitForChild("Missions"))
local DataService = require(script.Parent:WaitForChild("DataService"))

local MissionService = {}

-- 日付が変わっていたら新しいミッションに入れ替える
local function ensureToday(player: Player, data: DataService.PlayerData)
	local today = Missions.Today()
	if data.missions.day == today then
		return
	end
	data.missions.day = today
	data.missions.list = {}
	for _, id in Missions.PickForDay(player.UserId, today) do
		table.insert(data.missions.list, { id = id, progress = 0, claimed = false })
	end
end

local function rewardCoins(data: DataService.PlayerData): number
	local def = CarConfig.Cars[data.selectedCar] or CarConfig.Cars[CarConfig.DefaultCarId]
	local total = Balance.Classes[def.class].raceReward * Missions.RaceRewardsWorth
	return math.floor(total / Missions.PerDay / 10 + 0.5) * 10
end

-- 画面用の一覧
function MissionService.BuildState(player: Player, data: DataService.PlayerData): { { [string]: any } }
	ensureToday(player, data)
	local coins = rewardCoins(data)
	local list = {}
	for index, entry in data.missions.list do
		local def = Missions.Find(entry.id)
		if def then
			table.insert(list, {
				index = index,
				text = def.text:format(def.target),
				progress = math.min(entry.progress, def.target),
				target = def.target,
				done = entry.progress >= def.target,
				claimed = entry.claimed,
				coins = coins,
				blueprints = Missions.BlueprintsPerMission,
			})
		end
	end
	return list
end

-- 進める。達成した瞬間のミッションの文言を返す(結果画面で知らせるため)
function MissionService.Progress(player: Player, kind: string, amount: number): { string }
	local completed = {}
	local data = DataService.Get(player)
	if not data or amount <= 0 then
		return completed
	end
	ensureToday(player, data)
	for _, entry in data.missions.list do
		local def = Missions.Find(entry.id)
		if def and def.kind == kind and entry.progress < def.target then
			entry.progress = math.min(def.target, entry.progress + amount)
			if entry.progress >= def.target then
				table.insert(completed, def.text:format(def.target))
			end
		end
	end
	return completed
end

-- 受け取り。成功なら nil、失敗ならエラー文
function MissionService.Claim(player: Player, data: DataService.PlayerData, index: number): string?
	ensureToday(player, data)
	local entry = data.missions.list[index]
	if not entry then
		return "ミッションが見つかりません"
	end
	local def = Missions.Find(entry.id)
	if not def or entry.progress < def.target then
		return "まだ達成していません"
	end
	if entry.claimed then
		return "受け取り済みです"
	end
	entry.claimed = true
	data.coins += rewardCoins(data)
	local class = (CarConfig.Cars[data.selectedCar] or CarConfig.Cars[CarConfig.DefaultCarId]).class
	data.blueprints[class] = (data.blueprints[class] or 0) + Missions.BlueprintsPerMission
	return nil
end

function MissionService.ClaimableCount(player: Player, data: DataService.PlayerData): number
	ensureToday(player, data)
	local count = 0
	for _, entry in data.missions.list do
		local def = Missions.Find(entry.id)
		if def and entry.progress >= def.target and not entry.claimed then
			count += 1
		end
	end
	return count
end

return MissionService
