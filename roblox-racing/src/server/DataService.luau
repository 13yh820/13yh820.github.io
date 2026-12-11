--!strict
-- プレイヤーデータの読み込みと保存(DataStoreService)。
--
-- - セッションロック: 同じプレイヤーが別サーバーに入っても二重に書き込まないよう、
--   読み込み時にロックを取り、自動保存のたびに更新し、退出時に外す
-- - 自動保存は60秒ごと、退出時とサーバー終了時(BindToClose)にも保存
-- - 足りない項目は既定値で補う(後から項目を増やしても古いデータが壊れない)
-- - Studio で「APIサービスへのアクセス」が無効なときは保存せず、セッション中だけ動かす

local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local CarConfig = require(Shared:WaitForChild("CarConfig"))
local Balance = require(Shared:WaitForChild("Balance"))

local STORE_NAME = "PlayerData_v1"
local AUTOSAVE_INTERVAL = 60
local LOCK_TIMEOUT = 180 -- この秒数より古いロックは、落ちたサーバーのものとみなして奪う
local LOAD_ATTEMPTS = 5
local RETRY_DELAY = 4

export type OwnedCar = {
	parts: { [string]: number },
	stars: number,
	nickname: string,
	paint: number,
	wrap: string?, -- 付けているラッピング(""またはnilでなし)
	rim: string?, -- ホイールの色(""またはnilで標準)
}

export type PlayerData = {
	version: number,
	coins: number,
	gems: number,
	blueprints: { [string]: number }, -- クラスごと
	selectedCar: string,
	cars: { [string]: OwnedCar },
	flags: { [string]: boolean }, -- firstRaceDone, hasWon, garageTutorialDone など
	stats: { races: number, wins: number },
	-- 通算ログイン日数(連続でなくてよい。途切れても減らさない)
	login: { days: number, lastDay: number },
	pendingGifts: { string }, -- まだ通知していない贈り物の車
	firstJoinAt: number, -- 初参加の時刻(スターターパックの期限に使う)
	lastSeenAt: number, -- 最後に遊んだ時刻(おかえりパックの判定に使う)
	purchases: {
		receipts: { string }, -- 処理済みの購入ID(二重付与を防ぐ。直近100件)
		firstGemPack: { [string]: boolean }, -- 初回2倍を使ったジェムパック
		starterBought: boolean,
		starterCarPending: boolean, -- C級の解放を待っているストリートセダンの受取権
		starterPopups: number,
		starCheerUntil: number,
		starCheerLastDay: number,
		comebackUntil: number,
		comebackLastAt: number,
		vipLastDay: number,
	},
	boosts: { doubleCoinsUntil: number },
	-- デイリーミッション(day は日本時間の日付)
	missions: { day: number, list: { { id: string, progress: number, claimed: boolean } } },
	bestLaps: { [string]: number }, -- コースごとの自己ベストのラップ(ミリ秒)
	-- シーズンパス(id が今のシーズンと違えば作り直す)
	season: { id: number, xp: number, premium: boolean, claimedFree: { [string]: boolean }, claimedPremium: { [string]: boolean } },
	ownedPaints: { [string]: boolean }, -- 限定塗装(番号を文字列で)
	ownedWraps: { [string]: boolean }, -- 買ったラッピング(どの車にも付けられる)
	ownedRims: { [string]: boolean },
}

local DataService = {}

local loaded: { [Player]: PlayerData } = {}
local sessionOnly: { [Player]: boolean } = {}
local lockIds: { [Player]: string } = {}
local waiting: { [Player]: { thread } } = {}
local changedCallbacks: { (Player, PlayerData) -> () } = {}

local store: DataStore? = nil

local function newCar(): OwnedCar
	return {
		parts = { engine = 1, transmission = 1, suspension = 1, nitro = 1 },
		stars = 0,
		nickname = "",
		paint = 1,
		wrap = "",
		rim = "",
	}
end

local function defaultData(): PlayerData
	return {
		version = 1,
		coins = 0,
		gems = 0,
		blueprints = { D = 0, C = 0, B = 0, A = 0, S = 0, SS = 0 },
		selectedCar = CarConfig.DefaultCarId,
		cars = { [CarConfig.DefaultCarId] = newCar() },
		flags = {},
		stats = { races = 0, wins = 0 },
		login = { days = 0, lastDay = 0 },
		pendingGifts = {},
		firstJoinAt = 0,
		lastSeenAt = 0,
		purchases = {
			receipts = {},
			firstGemPack = {},
			starterBought = false,
			starterCarPending = false,
			starterPopups = 0,
			starCheerUntil = 0,
			starCheerLastDay = 0,
			comebackUntil = 0,
			comebackLastAt = 0,
			vipLastDay = 0,
		},
		boosts = { doubleCoinsUntil = 0 },
		missions = { day = 0, list = {} },
		bestLaps = {},
		season = { id = 0, xp = 0, premium = false, claimedFree = {}, claimedPremium = {} },
		ownedPaints = {},
		ownedWraps = {},
		ownedRims = {},
	}
end

-- 車の購入とスターターパックの納車には同じクラス解放条件を使う。
function DataService.BestOwnedPi(data: PlayerData): number
	local best = 0
	for carId, owned in data.cars do
		local def = CarConfig.Cars[carId]
		if def then
			best = math.max(best, Balance.PI(Balance.ComputeStats(def, owned.parts)))
		end
	end
	return best
end

function DataService.DeliverStarterCar(data: PlayerData)
	if not data.purchases.starterCarPending or DataService.BestOwnedPi(data) < Balance.Classes.C.unlockPi then
		return
	end
	data.purchases.starterCarPending = false
	if data.cars.StreetSedan then
		data.coins += Balance.CarPrice("C") or 0
	else
		data.cars.StreetSedan = newCar()
		table.insert(data.pendingGifts, "StreetSedan")
	end
end

-- 初参加の記録と、しばらく来ていなかった人への「おかえりパック」
local COMEBACK_ABSENT = 7 * 86400
local COMEBACK_WINDOW = 72 * 3600
local COMEBACK_COOLDOWN = 30 * 86400
local function markVisit(data: PlayerData)
	local now = os.time()
	if data.firstJoinAt == 0 then
		data.firstJoinAt = now
	end
	local p = data.purchases
	if data.lastSeenAt > 0 and now - data.lastSeenAt >= COMEBACK_ABSENT and now - p.comebackLastAt >= COMEBACK_COOLDOWN then
		p.comebackUntil = now + COMEBACK_WINDOW
		p.comebackLastAt = now
	end
	data.lastSeenAt = now
end

-- 日付が変わって初めての参加なら通算ログイン日数を増やし、7日目に車を贈る
local function countLogin(data: PlayerData)
	local today = math.floor(os.time() / 86400) -- UTCの日付
	if data.login.lastDay == today then
		return
	end
	data.login.lastDay = today
	data.login.days += 1
	local giftCar = Balance.LoginGiftCar
	if data.login.days >= Balance.LoginGiftDay and not data.cars[giftCar] then
		data.cars[giftCar] = newCar()
		table.insert(data.pendingGifts, giftCar)
	end
end

-- 既定値にある項目が無ければ補う(入れ子のテーブルも)
local function reconcile(target: { [any]: any }, template: { [any]: any })
	for key, value in template do
		if target[key] == nil then
			target[key] = if type(value) == "table" then table.clone(value) else value
		elseif type(value) == "table" and type(target[key]) == "table" then
			reconcile(target[key], value)
		end
	end
end

local function key(player: Player): string
	return "u_" .. player.UserId
end

local function strip(data: PlayerData): { [string]: any }
	local copy = table.clone(data) :: any
	copy._lock = nil
	return copy
end

local function notifyChanged(player: Player)
	local data = loaded[player]
	if data then
		for _, callback in changedCallbacks do
			task.spawn(callback, player, data)
		end
	end
end

local function load(player: Player): (PlayerData, boolean)
	if not store then
		return defaultData(), true
	end
	-- 同じサーバーに再参加した場合も、退出前の保存と区別する。
	local lockId = HttpService:GenerateGUID(false)
	for attempt = 1, LOAD_ATTEMPTS do
		local lockedByOther = false
		local ok, result = pcall(function()
			return (store :: DataStore):UpdateAsync(key(player), function(old)
				local data = old or defaultData()
				local lock = data._lock
				if lock and (lock.job ~= game.JobId or lock.id ~= lockId) and os.time() - lock.time < LOCK_TIMEOUT then
					lockedByOther = true
					return nil -- 書き込まずに中断
				end
				data._lock = { job = game.JobId, id = lockId, time = os.time() }
				return data
			end)
		end)
		if ok and result then
			lockIds[player] = lockId
			local data = strip(result) :: any
			reconcile(data, defaultData())
			return data :: PlayerData, false
		elseif not ok then
			local message = tostring(result)
			warn(("[DataService] 読み込み失敗 (%d/%d): %s"):format(attempt, LOAD_ATTEMPTS, message))
			-- Studio でAPIアクセスが無効なときは何度試しても失敗するので、すぐ保存なしで始める
			if string.find(message, "403") or string.find(message, "Studio") then
				break
			end
		elseif lockedByOther then
			warn(("[DataService] 別サーバーがデータを使用中のため待機 (%d/%d)"):format(attempt, LOAD_ATTEMPTS))
		end
		if attempt < LOAD_ATTEMPTS then
			task.wait(RETRY_DELAY)
		end
	end
	-- 読めなかった場合は保存しないモードで遊ばせる(空のデータで上書きしないため)
	warn("[DataService] データを読み込めなかったため、このセッションは保存しません: " .. player.Name)
	return defaultData(), true
end

local function save(player: Player, release: boolean): boolean
	local data = loaded[player]
	local lockId = lockIds[player]
	if not data or not lockId or not store then
		return false
	end
	local ok, result = pcall(function()
		return (store :: DataStore):UpdateAsync(key(player), function(old)
			local lock = old and old._lock
			if not lock or lock.job ~= game.JobId or lock.id ~= lockId or loaded[player] ~= data then
				return nil -- 退出後や別セッションのデータには書き込まない
			end
			-- 競合による再試行でも、残高と購入履歴を同じ時点で取得する。
			local out = strip(data)
			out.lastSeenAt = os.time()
			out._lock = if release then nil else { job = game.JobId, id = lockId, time = out.lastSeenAt }
			return out
		end)
	end)
	if not ok then
		warn("[DataService] 保存失敗: " .. tostring(result))
	end
	return ok and result ~= nil
end

-- 保存なしで購入を完了できるのは Studio のテスト購入だけ。
function DataService.SaveNow(player: Player): boolean
	if sessionOnly[player] or not store then
		return RunService:IsStudio() and loaded[player] ~= nil
	end
	return save(player, false)
end

function DataService.Get(player: Player): PlayerData?
	return loaded[player]
end

-- データの読み込みが終わるまで待つ(退出したら nil)
function DataService.Wait(player: Player): PlayerData?
	local data = loaded[player]
	if data then
		return data
	end
	if not player.Parent then
		return nil
	end
	local list = waiting[player] or {}
	waiting[player] = list
	table.insert(list, coroutine.running())
	return coroutine.yield()
end

-- データを変えたら呼ぶ(クライアントへの通知に使う)
function DataService.Changed(player: Player)
	notifyChanged(player)
end

function DataService.OnChanged(callback: (Player, PlayerData) -> ())
	table.insert(changedCallbacks, callback)
end

function DataService.IsSessionOnly(player: Player): boolean
	return sessionOnly[player] == true
end

function DataService.NewCar(): OwnedCar
	return newCar()
end

local function resume(player: Player, data: PlayerData?)
	local list = waiting[player]
	waiting[player] = nil
	if list then
		for _, thread in list do
			task.spawn(thread, data)
		end
	end
end

local function onPlayerAdded(player: Player)
	local data, onlySession = load(player)
	if not player.Parent then
		-- 読み込み中に退出した場合はロックだけ外す
		loaded[player] = data
		sessionOnly[player] = onlySession
		save(player, true)
		loaded[player] = nil
		sessionOnly[player] = nil
		lockIds[player] = nil
		resume(player, nil)
		return
	end
	countLogin(data)
	markVisit(data)
	DataService.DeliverStarterCar(data)
	loaded[player] = data
	sessionOnly[player] = onlySession
	player:SetAttribute("SessionOnlyData", onlySession)
	resume(player, data)
	notifyChanged(player)
end

local function onPlayerRemoving(player: Player)
	save(player, true)
	loaded[player] = nil
	sessionOnly[player] = nil
	lockIds[player] = nil
	resume(player, nil)
end

function DataService.Start()
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(STORE_NAME)
	end)
	if ok then
		store = result
	else
		warn("[DataService] DataStore を使えません(Studio では『APIサービスへのStudioアクセスを有効化』が必要): " .. tostring(result))
	end

	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, p in Players:GetPlayers() do
		task.spawn(onPlayerAdded, p)
	end
	Players.PlayerRemoving:Connect(onPlayerRemoving)

	task.spawn(function()
		while true do
			task.wait(AUTOSAVE_INTERVAL)
			for player in loaded do
				task.spawn(save, player, false)
			end
		end
	end)

	game:BindToClose(function()
		if RunService:IsStudio() and not store then
			return
		end
		local pending = 0
		for player in loaded do
			pending += 1
			task.spawn(function()
				save(player, true)
				pending -= 1
			end)
		end
		local started = os.clock()
		while pending > 0 and os.clock() - started < 25 do
			task.wait(0.1)
		end
	end)
end

return DataService
