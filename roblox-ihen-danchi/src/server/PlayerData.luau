-- PlayerData
-- プレイヤーごとの保存データ（お守りの数・見つけた異変・処理済みの購入）。
-- 入室時に読み込み、変化があれば30秒ごと／退室時／サーバー終了時に保存する。
--
-- 保存形式（DataStore "IhenDanchi_Player_v1"、キー "player_<UserId>"）:
--   { charms = 2, found = { red_door = true, ... }, receipts = { "購入ID", ... }, tutorialDone = true,
--     settings = { ... }, achievements = { first_step = 解除した時刻, ... }, stats = { clears = 3, ... },
--     daily = { day = 日付番号, progress = { ... }, done = { ... }, rewarded = false },
--     login = { lastDay = 日付番号, streak = 連続日数, total = 合計日数 },
--     invite = { rewarded = { "招待で来たフレンドのUserId", ... }, welcomed = true },
--     events = { winter = { progress = 12, rewarded = false } },
--     pet = "cat"（連れて行くペット。"" なら連れて行かない、nil ならまだ選んでいない）,
--     petNames = { cat = "クロ", ... }（フィルター済みのペットの名前）,
--     petOutfits = { cat = { head = "ribbon", neck = "bell" }, ... }（ペットの着せ替え）,
--     gacha = { tickets = 3, fragments = 5, items = { leaf = true }, pets = { hitodama = true }, pulls = 12, lastClearDay = 日付番号 } }
--
-- クライアントへは player の属性で伝える:
--   "Charms"（数）/ "Found"（見つけた異変IDのJSON配列）/ "TutorialDone"（チュートリアル済みか）
--   / "Achievements"（解除した実績 { id = 時刻 } のJSON）

local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")

local PlayerData = {}

local STORE_NAME = "IhenDanchi_Player_v1"
local MAX_RECEIPTS = 50 -- 二重付与を防ぐため、最近の購入IDを覚えておく数
local AUTOSAVE_INTERVAL = 30

local store: DataStore? = nil
do
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(STORE_NAME)
	end)
	if ok then
		store = result
	else
		warn("[異変団地] プレイヤーデータを保存できません: " .. tostring(result))
	end
end

local sessions: { [Player]: any } = {}
local dirty: { [Player]: boolean } = {}

local function key(player: Player): string
	return "player_" .. player.UserId
end

local function retry(label: string, fn: () -> any): (boolean, any)
	for attempt = 1, 3 do
		local ok, result = pcall(fn)
		if ok then
			return true, result
		end
		warn(("[異変団地] %s に失敗 (%d/3): %s"):format(label, attempt, tostring(result)))
		task.wait(attempt * 2)
	end
	return false, nil
end

-- 設定画面の値を検査して、知らない項目や範囲外の値を捨てる
local SETTING_RULES = {
	bgm = { 0, 100 },
	sfx = { 0, 100 },
	ambient = { 0, 100 },
	fov = { 60, 90 },
	brightness = { -2, 3 },
}
function PlayerData.cleanSettings(raw: any): { [string]: any }
	local out = {}
	if type(raw) ~= "table" then
		return out
	end
	for name, range in pairs(SETTING_RULES) do
		local v = tonumber(raw[name])
		if v then
			out[name] = math.clamp(math.floor(v + 0.5), range[1], range[2])
		end
	end
	if type(raw.reduceFlash) == "boolean" then
		out.reduceFlash = raw.reduceFlash
	end
	return out
end

-- 画面に必要な値を属性に反映する
function PlayerData.publish(player: Player)
	local data = sessions[player]
	if not data then
		return
	end
	player:SetAttribute("Charms", data.charms)
	player:SetAttribute("TutorialDone", data.tutorialDone == true)
	player:SetAttribute("Settings", HttpService:JSONEncode(data.settings))
	player:SetAttribute("ReduceFlash", data.settings.reduceFlash == true)
	player:SetAttribute("Achievements", HttpService:JSONEncode(data.achievements))
	local found = {}
	for id in pairs(data.found) do
		table.insert(found, id)
	end
	player:SetAttribute("Found", HttpService:JSONEncode(found))
	-- ガチャ券・かけら・ガチャで手に入れたもの
	local g = data.gacha
	player:SetAttribute("Gacha", HttpService:JSONEncode({ tickets = g.tickets, fragments = g.fragments, items = g.items, pets = g.pets }))
end

function PlayerData.load(player: Player)
	local data = { charms = 0, found = {}, receipts = {}, tutorialDone = false, settings = {},
		achievements = {}, stats = {}, daily = nil, login = nil,
		invite = { rewarded = {}, welcomed = false }, events = {}, pet = nil, petNames = {}, petOutfits = {},
		gacha = { tickets = 0, fragments = 0, items = {}, pets = {}, pulls = 0, lastClearDay = -1 }, isNew = false, loaded = true }
	if store then
		local ok, saved = retry("プレイヤーデータの読み込み", function()
			return (store :: DataStore):GetAsync(key(player))
		end)
		if ok then
			if type(saved) == "table" then
				data.charms = tonumber(saved.charms) or 0
				data.found = if type(saved.found) == "table" then saved.found else {}
				data.receipts = if type(saved.receipts) == "table" then saved.receipts else {}
				data.tutorialDone = saved.tutorialDone == true
				data.settings = PlayerData.cleanSettings(saved.settings)
				data.achievements = if type(saved.achievements) == "table" then saved.achievements else {}
				data.stats = if type(saved.stats) == "table" then saved.stats else {}
				if type(saved.daily) == "table" and type(saved.daily.progress) == "table" and type(saved.daily.done) == "table" then
					data.daily = saved.daily
				end
				if type(saved.login) == "table" and tonumber(saved.login.lastDay) and tonumber(saved.login.streak) then
					data.login = saved.login
				end
				if type(saved.invite) == "table" and type(saved.invite.rewarded) == "table" then
					data.invite = { rewarded = saved.invite.rewarded, welcomed = saved.invite.welcomed == true }
				end
				data.events = if type(saved.events) == "table" then saved.events else {}
				data.pet = if type(saved.pet) == "string" then saved.pet else nil
				data.petNames = if type(saved.petNames) == "table" then saved.petNames else {}
				data.petOutfits = if type(saved.petOutfits) == "table" then saved.petOutfits else {}
				local g = saved.gacha
				if type(g) == "table" then
					data.gacha = {
						tickets = tonumber(g.tickets) or 0,
						fragments = tonumber(g.fragments) or 0,
						items = if type(g.items) == "table" then g.items else {},
						pets = if type(g.pets) == "table" then g.pets else {},
						pulls = tonumber(g.pulls) or 0,
						lastClearDay = tonumber(g.lastClearDay) or -1,
					}
				end
			elseif saved == nil then
				data.isNew = true -- 保存データがない＝はじめて遊ぶ人
			end
		else
			-- 読み込めなかったときは保存もしない（保存済みのデータを空で上書きしないため）
			data.loaded = false
		end
	else
		data.loaded = false
	end
	if not player.Parent then
		return
	end
	sessions[player] = data
	PlayerData.publish(player)
end

function PlayerData.get(player: Player)
	return sessions[player]
end

-- すぐに保存する。成功したら true
function PlayerData.save(player: Player): boolean
	local data = sessions[player]
	if not data or not data.loaded or not store then
		return false
	end
	local payload = {
		charms = data.charms,
		found = data.found,
		receipts = data.receipts,
		tutorialDone = data.tutorialDone,
		settings = data.settings,
		achievements = data.achievements,
		stats = data.stats,
		daily = data.daily,
		login = data.login,
		invite = data.invite,
		events = data.events,
		pet = data.pet,
		petNames = data.petNames,
		petOutfits = data.petOutfits,
		gacha = data.gacha,
	}
	local ok = retry("プレイヤーデータの保存", function()
		return (store :: DataStore):UpdateAsync(key(player), function()
			return payload
		end)
	end)
	if ok then
		dirty[player] = nil
	end
	return ok
end

-- あとでまとめて保存する印をつける
function PlayerData.markDirty(player: Player)
	dirty[player] = true
end

-- 購入IDを記録する（古いものから捨てる）
function PlayerData.addReceipt(data, purchaseId: string)
	table.insert(data.receipts, purchaseId)
	while #data.receipts > MAX_RECEIPTS do
		table.remove(data.receipts, 1)
	end
end

function PlayerData.hasReceipt(data, purchaseId: string): boolean
	return table.find(data.receipts, purchaseId) ~= nil
end

function PlayerData.removeReceipt(data, purchaseId: string)
	local i = table.find(data.receipts, purchaseId)
	if i then
		table.remove(data.receipts, i)
	end
end

---------------------------------------------------------------- 自動保存
task.spawn(function()
	while true do
		task.wait(AUTOSAVE_INTERVAL)
		for player in pairs(dirty) do
			if player.Parent then
				task.spawn(PlayerData.save, player)
			else
				dirty[player] = nil
			end
		end
	end
end)

Players.PlayerRemoving:Connect(function(player)
	PlayerData.save(player)
	sessions[player] = nil
	dirty[player] = nil
end)

game:BindToClose(function()
	local pending = 0
	for _, player in ipairs(Players:GetPlayers()) do
		pending += 1
		task.spawn(function()
			PlayerData.save(player)
			pending -= 1
		end)
	end
	local deadline = os.clock() + 25
	while pending > 0 and os.clock() < deadline do
		task.wait(0.2)
	end
end)

return PlayerData
