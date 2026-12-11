--!strict
-- ガレージの操作(強化・限界突破・名前・塗装)。コストの計算と支払いはすべてサーバーで行う。
-- クライアントは Remotes.Garage(RemoteFunction)を呼び、結果として最新の状態を受け取る。
-- コインなどが別の理由(レース報酬など)で変わったときは Remotes.PlayerState で状態を送る。

local AnalyticsService = game:GetService("AnalyticsService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TextService = game:GetService("TextService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local CarConfig = require(Shared:WaitForChild("CarConfig"))
local Balance = require(Shared:WaitForChild("Balance"))
local DataService = require(script.Parent:WaitForChild("DataService"))
local CarService = require(script.Parent:WaitForChild("CarService"))
local RaceService = require(script.Parent:WaitForChild("RaceService"))
local MonetizationService = require(script.Parent:WaitForChild("MonetizationService"))
local MissionService = require(script.Parent:WaitForChild("MissionService"))
local SeasonService = require(script.Parent:WaitForChild("SeasonService"))
local Seasons = require(Shared:WaitForChild("Seasons"))
local Cosmetics = require(Shared:WaitForChild("Cosmetics"))

local NAME_MAX_LENGTH = 16
local RENAME_INTERVAL = 60
local MIN_CALL_INTERVAL = 0.1

local GarageService = {}
local lastCall: { [Player]: number } = {}
local lastRename: { [Player]: number } = {}
local stateEvent: RemoteEvent

local function logFunnel(player: Player, step: number, name: string)
	pcall(function()
		AnalyticsService:LogOnboardingFunnelStepEvent(player, step, name)
	end)
end

local function selected(data: DataService.PlayerData): (string, CarConfig.CarDef, DataService.OwnedCar)
	local carId = data.selectedCar
	local def = CarConfig.Cars[carId]
	if not def then
		carId = CarConfig.DefaultCarId
		def = CarConfig.Cars[carId]
	end
	local owned = data.cars[carId]
	if not owned then
		owned = DataService.NewCar()
		data.cars[carId] = owned
	end
	return carId, def, owned
end

local function carPi(carId: string, owned: DataService.OwnedCar?): number
	local def = CarConfig.Cars[carId]
	return Balance.PI(Balance.ComputeStats(def, if owned then owned.parts else {}))
end

type ShopEntry = {
	id: string,
	name: string,
	class: string,
	kind: string,
	owned: boolean,
	selected: boolean,
	pi: number, -- 所有していれば今のPI、なければ初期PI
	maxPi: number,
	stars: number,
	price: number?,
	gemPrice: number?, -- プレミアムカーのジェム価格
	status: string, -- "selected" | "owned" | "buy" | "locked" | "login" | "starter"
	lockText: string?,
}

-- ショップの一覧(全車種)。買えるか、なぜ買えないかもサーバーで決める
local function buildShop(data: DataService.PlayerData): { ShopEntry }
	local best = DataService.BestOwnedPi(data)
	local list = {}
	for _, carId in CarConfig.Order do
		local def = CarConfig.Cars[carId]
		local owned = data.cars[carId]
		local entry: ShopEntry = {
			id = carId,
			name = def.name,
			class = def.class,
			kind = def.kind,
			owned = owned ~= nil,
			selected = data.selectedCar == carId,
			pi = carPi(carId, owned),
			maxPi = carPi(carId, { parts = { engine = 20, transmission = 20, suspension = 20, nitro = 20 }, stars = 5, nickname = "", paint = 1 }),
			stars = if owned then owned.stars else 0,
			price = nil,
			status = "buy",
			lockText = nil,
		}
		if owned then
			entry.status = if entry.selected then "selected" else "owned"
		elseif CarConfig.Acquire[carId] == "login" then
			entry.status = "login"
			entry.lockText = ("ログイン%d日目でもらえる(あと%d日)"):format(
				Balance.LoginGiftDay,
				math.max(0, Balance.LoginGiftDay - data.login.days)
			)
		elseif CarConfig.Acquire[carId] == "starter" then
			entry.status = "starter"
		elseif carId == "StreetSedan" and data.purchases.starterCarPending then
			entry.status = "locked"
			entry.lockText = ("購入済み・PI %d で自動納車(最高 %d)"):format(Balance.Classes.C.unlockPi, best)
		else
			-- コインの車もプレミアムカーも、クラスの解放条件は同じ(課金で先のクラスへ飛ばない)
			if CarConfig.Acquire[carId] == "gems" then
				entry.status = "gems"
				entry.gemPrice = CarConfig.GemPrices[carId]
			else
				entry.price = Balance.CarPrice(def.class)
			end
			local need = Balance.Classes[def.class].unlockPi
			if best < need then
				entry.status = "locked"
				entry.lockText = ("PI %d 以上の車が必要(最高 %d)"):format(need, best)
			end
		end
		table.insert(list, entry)
	end
	return list
end

-- クライアントに渡す状態(表示に必要なものだけ。コストもここで計算して渡す)
function GarageService.BuildState(player: Player, data: DataService.PlayerData): { [string]: any }
	local carId, def, owned = selected(data)
	local cap = Balance.PartCap(owned.stars)
	local stats = Balance.ComputeStats(def, owned.parts)
	local maxStats = Balance.ComputeStats(def, { engine = 20, transmission = 20, suspension = 20, nitro = 20 })

	local parts = {}
	for _, part in Balance.Parts do
		local level = owned.parts[part.id] or 1
		table.insert(parts, {
			id = part.id,
			name = part.name,
			statName = part.statName,
			stat = (stats :: any)[part.stat],
			statBase = (def.base :: any)[part.stat],
			statMax = (def.max :: any)[part.stat],
			level = level,
			cap = cap,
			cost = if level < cap then Balance.UpgradeCost(def.class, level) else nil,
		})
	end

	return {
		coins = data.coins,
		gems = data.gems,
		blueprints = data.blueprints[def.class] or 0,
		sessionOnly = false,
		tutorialDone = data.flags.garageTutorialDone == true,
		named = owned.nickname ~= "",
		shop = buildShop(data),
		gifts = table.clone(data.pendingGifts),
		store = MonetizationService.BuildShopState(player, data),
		missions = MissionService.BuildState(player, data),
		missionsClaimable = MissionService.ClaimableCount(player, data),
		bestLaps = table.clone(data.bestLaps),
		season = SeasonService.BuildState(data),
		ownedPaints = table.clone(data.ownedPaints),
		cosmetics = (function()
			local wraps, rims = {}, {}
			for _, wrap in Cosmetics.Wraps do
				table.insert(wraps, {
					id = wrap.id,
					name = wrap.name,
					gems = wrap.gems,
					owned = data.ownedWraps[wrap.id] == true,
					equipped = owned.wrap == wrap.id,
				})
			end
			for _, rim in Cosmetics.Rims do
				table.insert(rims, {
					id = rim.id,
					name = rim.name,
					gems = rim.gems,
					color = rim.color,
					owned = data.ownedRims[rim.id] == true,
					equipped = owned.rim == rim.id,
				})
			end
			return { wraps = wraps, rims = rims }
		end)(),
		car = {
			id = carId,
			name = def.name,
			class = def.class,
			kind = def.kind,
			nickname = owned.nickname,
			paint = owned.paint,
			stars = owned.stars,
			cap = cap,
			pi = Balance.PI(stats),
			maxPi = Balance.PI(maxStats),
			parts = parts,
			limitBreak = Balance.LimitBreakCost(def.class, owned.stars),
			-- すべてのパーツが上限に届いたら限界突破を案内する
			atCap = (function()
				for _, part in Balance.Parts do
					if (owned.parts[part.id] or 1) < cap then
						return false
					end
				end
				return true
			end)(),
		},
	}
end

local function refreshCar(player: Player, data: DataService.PlayerData)
	local _, stats = CarService.ComputeSelectedStats(data)
	CarService.ApplyStats(player, stats)
end

local function filterName(player: Player, text: string): string?
	local ok, result = pcall(function()
		local filtered = TextService:FilterStringAsync(text, player.UserId)
		return filtered:GetNonChatStringForBroadcastAsync()
	end)
	if ok then
		return result
	end
	return nil
end

type Result = { ok: boolean, error: string?, state: { [string]: any }? }

local function handle(player: Player, request: any): Result
	if typeof(request) ~= "table" or type(request.action) ~= "string" then
		return { ok = false, error = "不正なリクエストです" }
	end
	-- 連打対策(状態の取得とチュートリアル完了は対象外)
	if request.action ~= "GetState" and request.action ~= "FinishTutorial" then
		local now = os.clock()
		if lastCall[player] and now - lastCall[player] < MIN_CALL_INTERVAL then
			return { ok = false, error = "少し待ってからもう一度試してください" }
		end
		lastCall[player] = now
	end

	local data = DataService.Get(player)
	if not data then
		return { ok = false, error = "データを読み込み中です" }
	end
	local _, def, owned = selected(data)
	local action = request.action

	if action == "GetState" then
		if request.opened == true then
			logFunnel(player, 5, "GarageOpened")
		end
	elseif action == "CheckPurchase" then
		if type(request.kind) ~= "string" or type(request.key) ~= "string" then
			return { ok = false, error = "不正な商品です" }
		end
		if RaceService.IsRacing(player) then
			return { ok = false, error = "レース中は購入できません" }
		end
		local err = MonetizationService.CheckPurchase(player, data, request.kind, request.key)
		if err then
			return { ok = false, error = err }
		end
	elseif action == "Upgrade" then
		local partId = request.part
		local valid = false
		for _, part in Balance.Parts do
			if part.id == partId then
				valid = true
			end
		end
		if not valid then
			return { ok = false, error = "不正なパーツです" }
		end
		local level = owned.parts[partId] or 1
		if level >= Balance.PartCap(owned.stars) then
			return { ok = false, error = "限界突破でLv上限を上げましょう" }
		end
		local cost = Balance.UpgradeCost(def.class, level) :: number
		if data.coins < cost then
			return { ok = false, error = ("コインがあと %d 足りません"):format(cost - data.coins) }
		end
		data.coins -= cost
		owned.parts[partId] = level + 1
		DataService.DeliverStarterCar(data)
		refreshCar(player, data)
		MissionService.Progress(player, "upgrades", 1)
		if data.flags.firstUpgrade ~= true then
			data.flags.firstUpgrade = true
			logFunnel(player, 6, "FirstUpgrade")
		end
		-- ★0 の上限(Lv10)に全パーツが届いた = 最初の壁。スターターパックを案内する
		if owned.stars == 0 then
			local allCapped = true
			for _, part in Balance.Parts do
				if (owned.parts[part.id] or 1) < Balance.PartCap(0) then
					allCapped = false
				end
			end
			if allCapped then
				task.delay(1.5, MonetizationService.Offer, player, "Starter")
			end
		end
	elseif action == "LimitBreak" then
		local cost = Balance.LimitBreakCost(def.class, owned.stars)
		if not cost then
			return { ok = false, error = "すでに最大まで突破しています" }
		end
		local have = data.blueprints[def.class] or 0
		if have < cost.blueprints then
			return { ok = false, error = ("設計図があと %d 枚必要です"):format(cost.blueprints - have) }
		end
		if data.coins < cost.coins then
			return { ok = false, error = ("コインがあと %d 足りません"):format(cost.coins - data.coins) }
		end
		data.blueprints[def.class] = have - cost.blueprints
		data.coins -= cost.coins
		owned.stars += 1
		if owned.stars < Balance.MaxStars then
			task.delay(1.5, MonetizationService.OnStarReached, player, data)
		end
	elseif action == "Rename" then
		if type(request.name) ~= "string" then
			return { ok = false, error = "名前を入力してください" }
		end
		local trimmed = string.gsub(request.name, "^%s+", "")
		trimmed = string.gsub(trimmed, "%s+$", "")
		local length = utf8.len(trimmed)
		if not length or length < 1 or length > NAME_MAX_LENGTH then
			return { ok = false, error = ("名前は1〜%d文字にしてください"):format(NAME_MAX_LENGTH) }
		end
		-- 他のプレイヤーに見える名前をチャット代わりに使えないよう、全車で間隔を共有する。
		local now = os.clock()
		local previous = lastRename[player]
		if previous and now - previous < RENAME_INTERVAL then
			local remaining = math.ceil(RENAME_INTERVAL - (now - previous))
			return { ok = false, error = ("名前はあと%d秒で変更できます"):format(remaining) }
		end
		lastRename[player] = now
		local filtered = filterName(player, trimmed)
		if lastRename[player] ~= now or DataService.Get(player) ~= data then
			return { ok = false, error = "名前の変更が中断されました" }
		end
		if not filtered or filtered == "" then
			lastRename[player] = previous
			return { ok = false, error = "名前を確認できませんでした。もう一度試してください" }
		end
		local firstName = owned.nickname == ""
		owned.nickname = filtered
		if data.cars[data.selectedCar] == owned then
			CarService.ApplyLook(player, owned.paint, owned.nickname)
		end
		if firstName then
			logFunnel(player, 7, "CarNamed")
		end
	elseif action == "Paint" then
		local index = request.paint
		if type(index) ~= "number" or not CarConfig.Paints[index] then
			return { ok = false, error = "不正な色です" }
		end
		if CarConfig.Paints[index].exclusive and not data.ownedPaints[tostring(index)] then
			return { ok = false, error = "シーズンパスの報酬で手に入る塗装です" }
		end
		owned.paint = index
		CarService.ApplyLook(player, owned.paint, owned.nickname)
	elseif action == "BuyCar" or action == "SelectCar" then
		local carId = request.carId
		local target = if type(carId) == "string" then CarConfig.Cars[carId] else nil
		if not target then
			return { ok = false, error = "不正な車です" }
		end
		if RaceService.IsRacing(player) then
			return { ok = false, error = "レース中は乗り換えられません" }
		end
		if action == "BuyCar" then
			if data.cars[carId] then
				return { ok = false, error = "すでに持っています" }
			end
			local entry
			for _, e in buildShop(data) do
				if e.id == carId then
					entry = e
				end
			end
			if entry and entry.status == "gems" and entry.gemPrice then
				if data.gems < entry.gemPrice then
					return { ok = false, error = ("ジェムがあと %d 足りません"):format(entry.gemPrice - data.gems) }
				end
				data.gems -= entry.gemPrice
			elseif not entry or entry.status ~= "buy" or not entry.price then
				return { ok = false, error = (entry and entry.lockText) or "この車はまだ買えません" }
			elseif data.coins < entry.price then
				return { ok = false, error = ("コインがあと %d 足りません"):format(entry.price - data.coins) }
			else
				data.coins -= entry.price
			end
			data.cars[carId] = DataService.NewCar()
			if data.flags.firstCarPurchase ~= true then
				data.flags.firstCarPurchase = true
				logFunnel(player, 8, "FirstCarPurchase")
			end
		elseif not data.cars[carId] then
			return { ok = false, error = "まだ持っていない車です" }
		end
		-- 買ったらそのまま乗り換える
		if data.selectedCar ~= carId then
			data.selectedCar = carId
			CarService.RespawnCar(player)
		end
	elseif action == "AckGifts" then
		table.clear(data.pendingGifts)
	elseif action == "ClaimMission" then
		if type(request.index) ~= "number" then
			return { ok = false, error = "不正なミッションです" }
		end
		local err = MissionService.Claim(player, data, request.index)
		if err then
			return { ok = false, error = err }
		end
		SeasonService.AddXp(player, Seasons.XpPerMission)
	elseif action == "BuyCosmetic" or action == "EquipCosmetic" then
		-- ラッピング・ホイール(type = "wrap" | "rim")。付け替えると車をその場で作り直す
		if RaceService.IsRacing(player) then
			return { ok = false, error = "レース中は付け替えられません" }
		end
		local kind, id = request.type, request.id
		if (kind ~= "wrap" and kind ~= "rim") or type(id) ~= "string" then
			return { ok = false, error = "不正な商品です" }
		end
		local def = if kind == "wrap" then Cosmetics.FindWrap(id) else Cosmetics.FindRim(id)
		local ownedSet = if kind == "wrap" then data.ownedWraps else data.ownedRims
		if action == "BuyCosmetic" then
			if not def then
				return { ok = false, error = "不正な商品です" }
			end
			if ownedSet[id] then
				return { ok = false, error = "すでに持っています" }
			end
			if data.gems < def.gems then
				return { ok = false, error = ("ジェムがあと %d 足りません"):format(def.gems - data.gems) }
			end
			data.gems -= def.gems
			ownedSet[id] = true
		elseif id ~= "" and (not def or not ownedSet[id]) then
			return { ok = false, error = "まだ持っていません" }
		end
		-- 買ったらそのまま付ける。"" なら外す
		if kind == "wrap" then
			owned.wrap = id
		else
			owned.rim = id
		end
		CarService.RespawnCar(player)
	elseif action == "ClaimSeason" then
		if type(request.tier) ~= "number" or type(request.track) ~= "string" then
			return { ok = false, error = "不正な報酬です" }
		end
		local err = SeasonService.Claim(data, request.track, request.tier)
		if err then
			return { ok = false, error = err }
		end
	elseif action == "BuyGems" then
		if type(request.item) ~= "string" then
			return { ok = false, error = "不正な商品です" }
		end
		local err = MonetizationService.BuyWithGems(player, data, request.item)
		if err then
			return { ok = false, error = err }
		end
	elseif action == "FinishTutorial" then
		local first = data.flags.garageTutorialDone ~= true
		data.flags.garageTutorialDone = true
		-- チュートリアルが終わったら(試走の前に)スターターパックを一度だけ案内
		if first then
			task.delay(2.5, MonetizationService.Offer, player, "Starter")
		end
	else
		return { ok = false, error = "不明な操作です" }
	end

	if action ~= "GetState" and action ~= "CheckPurchase" then
		DataService.Changed(player)
	end
	local state = GarageService.BuildState(player, data)
	state.sessionOnly = DataService.IsSessionOnly(player)
	return { ok = true, state = state }
end

function GarageService.Start()
	local remotes = ReplicatedStorage:FindFirstChild("Remotes") or Instance.new("Folder")
	remotes.Name = "Remotes"
	remotes.Parent = ReplicatedStorage

	local garage = Instance.new("RemoteFunction")
	garage.Name = "Garage"
	garage.OnServerInvoke = handle
	garage.Parent = remotes

	stateEvent = Instance.new("RemoteEvent")
	stateEvent.Name = "PlayerState"
	stateEvent.Parent = remotes

	-- コインなどが変わったら画面上部の表示を更新する
	DataService.OnChanged(function(player, data)
		if player.Parent then
			local state = GarageService.BuildState(player, data)
			state.sessionOnly = DataService.IsSessionOnly(player)
			stateEvent:FireClient(player, state)
		end
	end)

	game:GetService("Players").PlayerRemoving:Connect(function(player)
		lastCall[player] = nil
		lastRename[player] = nil
	end)
end

return GarageService
