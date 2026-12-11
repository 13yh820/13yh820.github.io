--!strict
-- 課金まわり: Developer Product の付与(ProcessReceipt)、Game Pass の所有確認、
-- 報酬の倍率、ジェムでの買い物、期間限定オファーの判定と表示。
--
-- 付与の安全策:
--   - 処理済みの購入ID(PurchaseId)を保存データに記録し、同じ購入を二度付与しない
--   - 付与したら即保存し、保存できたときだけ PurchaseGranted を返す
--     (保存に失敗したら NotProcessedYet → Roblox が後で再送し、記録済みのIDで二重付与を防ぐ)
--   - プレイヤーがサーバーにいない・データ未読み込みのときは NotProcessedYet

local AnalyticsService = game:GetService("AnalyticsService")
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local CarConfig = require(Shared:WaitForChild("CarConfig"))
local Balance = require(Shared:WaitForChild("Balance"))
local Products = require(Shared:WaitForChild("Products"))
local DataService = require(script.Parent:WaitForChild("DataService"))
local CarService = require(script.Parent:WaitForChild("CarService"))
local SeasonService = require(script.Parent:WaitForChild("SeasonService"))

local MAX_RECEIPTS = 100

local MonetizationService = {}
local offerEvent: RemoteEvent

local function today(): number
	return math.floor(os.time() / 86400)
end

local function logEconomy(player: Player, flow: Enum.AnalyticsEconomyFlowType, currency: string, amount: number, balance: number, transaction: string, sku: string)
	pcall(function()
		AnalyticsService:LogEconomyEvent(player, flow, currency, amount, balance, transaction, sku)
	end)
end

local function selectedClass(data: DataService.PlayerData): string
	local def = CarConfig.Cars[data.selectedCar] or CarConfig.Cars[CarConfig.DefaultCarId]
	return def.class
end

local function dailyCoins(class: string): number
	return math.floor(Balance.Classes[class].raceReward * Balance.DailyRaceFactor + 0.5)
end

-- Game Pass の所有状況(プレイヤーの属性に持つ。クライアントからも見える)
function MonetizationService.HasPass(player: Player, key: string): boolean
	return player:GetAttribute("Pass_" .. key) == true
end

local function setPass(player: Player, key: string, owned: boolean)
	player:SetAttribute("Pass_" .. key, owned)
	if key == "VIP" then
		local car = CarService.GetCar(player)
		if car then
			car:SetAttribute("VIP", owned)
		end
	end
end

-- レース報酬の倍率と、結果画面に出す内訳
function MonetizationService.RewardMultipliers(player: Player, data: DataService.PlayerData): (number, number, { string })
	local coin, blueprint = 1, 1
	local notes = {}
	local double = MonetizationService.HasPass(player, "DoubleRewards")
	if double then
		coin *= Products.DoubleRewardsCoin
		blueprint *= Products.DoubleRewardsBlueprint
		table.insert(notes, "2倍報酬パス")
	elseif data.boosts.doubleCoinsUntil > os.time() then
		coin *= 2
		table.insert(notes, "コイン2倍ブースト")
	end
	if MonetizationService.HasPass(player, "VIP") then
		coin *= Products.VipCoin
		table.insert(notes, "VIP")
	end
	return coin, blueprint, notes
end

-- VIP の毎日の設計図
local function grantVipDaily(player: Player, data: DataService.PlayerData)
	if not MonetizationService.HasPass(player, "VIP") then
		return
	end
	if data.purchases.vipLastDay == today() then
		return
	end
	data.purchases.vipLastDay = today()
	local class = selectedClass(data)
	data.blueprints[class] = (data.blueprints[class] or 0) + Products.VipDailyBlueprints
	DataService.Changed(player)
end

-- 期間限定オファーのうち、いま買えるもの(キー → 残り秒数)
function MonetizationService.ActiveOffers(data: DataService.PlayerData): { [string]: number }
	local now = os.time()
	local p = data.purchases
	local offers = {}
	local starterEnd = data.firstJoinAt + Products.StarterWindowHours * 3600
	if not p.starterBought and data.firstJoinAt > 0 and now < starterEnd then
		offers.Starter = starterEnd - now
	end
	if now < p.starCheerUntil and p.starCheerLastDay ~= today() then
		offers.StarCheer = p.starCheerUntil - now
	end
	if now < p.comebackUntil then
		offers.Comeback = p.comebackUntil - now
	end
	return offers
end

local function canSavePurchase(player: Player): boolean
	return not DataService.IsSessionOnly(player) or RunService:IsStudio()
end

-- ショップを開いたまま期限を過ぎた場合も、購入画面を開く直前に再判定する。
-- 決済済みのレシートは配信が遅れても付与するため、ここでは購入開始だけを制限する。
function MonetizationService.CheckPurchase(player: Player, data: DataService.PlayerData, kind: string, key: string): string?
	if not canSavePurchase(player) then
		return "データを保存できないため、入り直してから購入してください"
	end
	if kind == "pass" then
		local pass = Products.GamePasses[key]
		if not pass or pass.id == 0 then
			return "このパスは購入できません"
		end
		return if MonetizationService.HasPass(player, key) then "購入済みです" else nil
	end
	local product = Products.DevProducts[key]
	if kind ~= "product" or not product or product.id == 0 then
		return "この商品は購入できません"
	end
	if key == "SeasonPass" or key == "SeasonPassPlus" then
		local season = SeasonService.BuildState(data)
		if season.premium then
			return "今シーズンのパスは購入済みです"
		end
		if key == "SeasonPassPlus" and season.plusTierSkip == 0 then
			return "すでに最高段に到達しています。通常のシーズンパスをご利用ください"
		end
	elseif not product.gems and not MonetizationService.ActiveOffers(data)[key] then
		return "このオファーは終了しました"
	end
	return nil
end

-- ショップ画面用の状態
function MonetizationService.BuildShopState(player: Player, data: DataService.PlayerData): { [string]: any }
	local passes = {}
	for key in Products.GamePasses do
		passes[key] = MonetizationService.HasPass(player, key)
	end
	return {
		passes = passes,
		offers = MonetizationService.ActiveOffers(data),
		firstGemPack = table.clone(data.purchases.firstGemPack),
		boostUntil = data.boosts.doubleCoinsUntil,
		classForItems = selectedClass(data),
		dailyCoins = dailyCoins(selectedClass(data)),
	}
end

-- オファーをポップアップで出す(期限内・回数制限内のときだけ)
function MonetizationService.Offer(player: Player, key: string)
	local data = DataService.Get(player)
	local product = Products.DevProducts[key]
	if not data or not product or product.id == 0 or not canSavePurchase(player) then
		return
	end
	local offers = MonetizationService.ActiveOffers(data)
	if not offers[key] then
		return
	end
	if key == "Starter" then
		if data.purchases.starterPopups >= Products.StarterMaxPopups then
			return
		end
		data.purchases.starterPopups += 1
	end
	offerEvent:FireClient(player, { kind = "Offer", key = key, secondsLeft = offers[key] })
end

-- ★を上げたら24時間だけ★応援パックを出せるようにする
function MonetizationService.OnStarReached(player: Player, data: DataService.PlayerData)
	data.purchases.starCheerUntil = os.time() + Products.StarCheerWindowHours * 3600
	MonetizationService.Offer(player, "StarCheer")
end

-- 商品の中身を付与する。付与できない状態なら false
local grants: { [string]: (Player, DataService.PlayerData) -> boolean } = {}

grants.Starter = function(player, data)
	data.purchases.starterBought = true
	if data.purchases.starterCarPending then
		-- 受取待ちの間に別の決済が届いた場合も、2台目は車両価格分のコインにする。
		data.coins += Balance.CarPrice("C") or 0
	else
		data.purchases.starterCarPending = true
		DataService.DeliverStarterCar(data)
	end
	data.blueprints.D = (data.blueprints.D or 0) + 30
	data.gems += 200
	data.boosts.doubleCoinsUntil = math.max(data.boosts.doubleCoinsUntil, os.time()) + Products.StarterBoostHours * 3600
	logEconomy(player, Enum.AnalyticsEconomyFlowType.Source, "Gems", 200, data.gems, Enum.AnalyticsEconomyTransactionType.IAP.Name, "Starter")
	return true
end

grants.StarCheer = function(player, data)
	local def = CarConfig.Cars[data.selectedCar] or CarConfig.Cars[CarConfig.DefaultCarId]
	local owned = data.cars[data.selectedCar]
	local cost = owned and Balance.LimitBreakCost(def.class, owned.stars)
	local amount = if cost then math.ceil(cost.blueprints / 2) else 20
	data.blueprints[def.class] = (data.blueprints[def.class] or 0) + amount
	data.purchases.starCheerLastDay = today()
	return true
end

grants.Comeback = function(player, data)
	local class = selectedClass(data)
	data.blueprints[class] = (data.blueprints[class] or 0) + 20
	data.coins += dailyCoins(class) * 2
	data.gems += 100
	data.purchases.comebackUntil = 0
	logEconomy(player, Enum.AnalyticsEconomyFlowType.Source, "Gems", 100, data.gems, Enum.AnalyticsEconomyTransactionType.IAP.Name, "Comeback")
	return true
end

grants.SeasonPass = function(_player, data)
	SeasonService.UnlockPremium(data, false)
	return true
end

grants.SeasonPassPlus = function(_player, data)
	SeasonService.UnlockPremium(data, true)
	return true
end

for _, key in Products.GemPackOrder do
	grants[key] = function(player, data)
		local amount = Products.DevProducts[key].gems :: number
		if not data.purchases.firstGemPack[key] then
			data.purchases.firstGemPack[key] = true
			amount *= 2 -- 各パック初回は2倍
		end
		data.gems += amount
		logEconomy(player, Enum.AnalyticsEconomyFlowType.Source, "Gems", amount, data.gems, Enum.AnalyticsEconomyTransactionType.IAP.Name, key)
		return true
	end
end

local function processReceipt(info: { [string]: any }): Enum.ProductPurchaseDecision
	local player = Players:GetPlayerByUserId(info.PlayerId)
	if not player then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local data = DataService.Wait(player)
	if not data or not canSavePurchase(player) then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local purchaseId = tostring(info.PurchaseId)
	if table.find(data.purchases.receipts, purchaseId) then
		-- すでに付与済み(前回は保存に失敗して再送された、など)。保存できたら完了にする
		return if DataService.SaveNow(player)
			then Enum.ProductPurchaseDecision.PurchaseGranted
			else Enum.ProductPurchaseDecision.NotProcessedYet
	end

	local key = Products.FindDevProduct(info.ProductId)
	local grant = key and grants[key]
	if not grant then
		warn("[Monetization] 未登録の商品ID: " .. tostring(info.ProductId))
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	if not grant(player, data) then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	table.insert(data.purchases.receipts, purchaseId)
	while #data.purchases.receipts > MAX_RECEIPTS do
		table.remove(data.purchases.receipts, 1)
	end
	DataService.Changed(player)
	if not DataService.SaveNow(player) then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	return Enum.ProductPurchaseDecision.PurchaseGranted
end

-- ジェムで買う(GarageService から呼ばれる)。成功したら nil、失敗したらエラー文
function MonetizationService.BuyWithGems(player: Player, data: DataService.PlayerData, itemKey: string): string?
	local item = Products.GemItems[itemKey]
	if not item then
		return "不正な商品です"
	end
	if data.gems < item.gems then
		return ("ジェムがあと %d 足りません"):format(item.gems - data.gems)
	end
	data.gems -= item.gems
	local class = selectedClass(data)
	if item.blueprints then
		data.blueprints[class] = (data.blueprints[class] or 0) + item.blueprints
	end
	if item.coinDays then
		data.coins += dailyCoins(class) * item.coinDays
	end
	logEconomy(player, Enum.AnalyticsEconomyFlowType.Sink, "Gems", item.gems, data.gems, Enum.AnalyticsEconomyTransactionType.Shop.Name, itemKey)
	return nil
end

local function checkPasses(player: Player)
	for key, pass in Products.GamePasses do
		if pass.id ~= 0 then
			local ok, owned = pcall(function()
				return MarketplaceService:UserOwnsGamePassAsync(player.UserId, pass.id)
			end)
			setPass(player, key, ok and owned == true)
		else
			setPass(player, key, false)
		end
	end
	local data = DataService.Wait(player)
	if data then
		grantVipDaily(player, data)
		-- 戻ってきた人には最初におかえりパックを見せる
		task.delay(6, function()
			if player.Parent then
				MonetizationService.Offer(player, "Comeback")
			end
		end)
	end
end

function MonetizationService.Start()
	local remotes = ReplicatedStorage:FindFirstChild("Remotes") or Instance.new("Folder")
	remotes.Name = "Remotes"
	remotes.Parent = ReplicatedStorage
	offerEvent = Instance.new("RemoteEvent")
	offerEvent.Name = "Offer"
	offerEvent.Parent = remotes

	MarketplaceService.ProcessReceipt = processReceipt
	MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player, passId, purchased)
		local key = Products.FindPass(passId)
		if purchased and key then
			setPass(player, key, true)
			local data = DataService.Get(player)
			if data then
				grantVipDaily(player, data)
				DataService.Changed(player)
			end
		end
	end)

	-- 車が作り直されたら VIP の表示を付け直す
	CarService.OnCarSpawned(function(player, model)
		model:SetAttribute("VIP", MonetizationService.HasPass(player, "VIP"))
	end)

	Players.PlayerAdded:Connect(checkPasses)
	for _, p in Players:GetPlayers() do
		task.spawn(checkPasses, p)
	end
end

return MonetizationService
