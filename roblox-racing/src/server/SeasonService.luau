--!strict
-- シーズンパスの進行(XP・段)と報酬の受け取り、プレミアムの解放。

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local CarConfig = require(Shared:WaitForChild("CarConfig"))
local Balance = require(Shared:WaitForChild("Balance"))
local Seasons = require(Shared:WaitForChild("Seasons"))
local DataService = require(script.Parent:WaitForChild("DataService"))

local SeasonService = {}

-- シーズンが変わっていたら新しいシーズンの記録にする(前のシーズンの段や報酬は持ち越さない)
local function ensureCurrent(data: DataService.PlayerData)
	local id = Seasons.Current()
	if data.season.id ~= id then
		data.season = { id = id, xp = 0, premium = false, claimedFree = {}, claimedPremium = {} }
	end
end

local function selectedClass(data: DataService.PlayerData): string
	return (CarConfig.Cars[data.selectedCar] or CarConfig.Cars[CarConfig.DefaultCarId]).class
end

local function dailyCoins(class: string): number
	return math.floor(Balance.Classes[class].raceReward * Balance.DailyRaceFactor + 0.5)
end

-- XPを足す。上がった段数を返す
function SeasonService.AddXp(player: Player, amount: number): number
	local data = DataService.Get(player)
	if not data or amount <= 0 then
		return 0
	end
	ensureCurrent(data)
	local before = Seasons.TierOf(data.season.xp)
	data.season.xp += amount
	return Seasons.TierOf(data.season.xp) - before
end

-- レースのXP(走っただけで100、順位でボーナス)
function SeasonService.RaceXp(position: number): number
	return Seasons.XpPerRace + (Seasons.XpByPlace[position] or 0)
end

-- プレミアムを解放する(シーズンパスの購入)。plus なら段も進める
function SeasonService.UnlockPremium(data: DataService.PlayerData, plus: boolean)
	ensureCurrent(data)
	data.season.premium = true
	if plus then
		data.season.xp += Seasons.PlusTierSkip * Seasons.XpPerTier
	end
end

local function describe(reward: Seasons.Reward, class: string): string
	if reward.paint then
		local paint = CarConfig.Paints[reward.paint]
		return ("限定塗装「%s」"):format(paint and paint.name or "?")
	elseif reward.gems then
		return ("ジェム %d"):format(reward.gems)
	elseif reward.blueprints then
		return ("設計図 %d枚"):format(reward.blueprints)
	elseif reward.coinDays then
		return ("コイン %d"):format(math.floor(dailyCoins(class) * reward.coinDays))
	end
	return ""
end

function SeasonService.BuildState(data: DataService.PlayerData): { [string]: any }
	ensureCurrent(data)
	local id, endsAt = Seasons.Current()
	local class = selectedClass(data)
	local tier = Seasons.TierOf(data.season.xp)
	local tiers = {}
	local claimable = 0
	for t = 1, Seasons.Tiers do
		local key = tostring(t)
		local reached = t <= tier
		local freeClaimed = data.season.claimedFree[key] == true
		local premiumClaimed = data.season.claimedPremium[key] == true
		if reached and not freeClaimed then
			claimable += 1
		end
		if reached and data.season.premium and not premiumClaimed then
			claimable += 1
		end
		table.insert(tiers, {
			tier = t,
			reached = reached,
			free = describe(Seasons.FreeReward(t), class),
			premium = describe(Seasons.PremiumReward(t), class),
			freeClaimed = freeClaimed,
			premiumClaimed = premiumClaimed,
		})
	end
	return {
		id = id,
		secondsLeft = endsAt - os.time(),
		xp = data.season.xp,
		tier = tier,
		xpPerTier = Seasons.XpPerTier,
		maxTier = Seasons.Tiers,
		plusTierSkip = math.min(Seasons.PlusTierSkip, Seasons.Tiers - tier),
		premium = data.season.premium,
		tiers = tiers,
		claimable = claimable,
	}
end

-- 受け取り。成功なら nil、失敗ならエラー文
function SeasonService.Claim(data: DataService.PlayerData, track: string, tier: number): string?
	ensureCurrent(data)
	if tier < 1 or tier > Seasons.Tiers or tier % 1 ~= 0 then
		return "不正な段です"
	end
	if tier > Seasons.TierOf(data.season.xp) then
		return "まだこの段に届いていません"
	end
	local key = tostring(tier)
	local reward: Seasons.Reward
	if track == "free" then
		if data.season.claimedFree[key] then
			return "受け取り済みです"
		end
		data.season.claimedFree[key] = true
		reward = Seasons.FreeReward(tier)
	elseif track == "premium" then
		if not data.season.premium then
			return "シーズンパスで受け取れます"
		end
		if data.season.claimedPremium[key] then
			return "受け取り済みです"
		end
		data.season.claimedPremium[key] = true
		reward = Seasons.PremiumReward(tier)
	else
		return "不正な報酬です"
	end

	local class = selectedClass(data)
	if reward.coinDays then
		data.coins += math.floor(dailyCoins(class) * reward.coinDays)
	end
	if reward.blueprints then
		data.blueprints[class] = (data.blueprints[class] or 0) + reward.blueprints
	end
	if reward.gems then
		data.gems += reward.gems
	end
	if reward.paint then
		data.ownedPaints[tostring(reward.paint)] = true
	end
	return nil
end

return SeasonService
