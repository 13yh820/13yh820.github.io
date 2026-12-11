-- GameServer
-- 『異変団地』のゲーム進行。
--   ・廊下を組み立て、ランダムに異変を1つ仕込む（または仕込まない）
--   ・プレイヤーが奥まで進んだか / 引き返したかを判定
--   ・正解なら1階下へ、不正解なら最上階へ戻す
-- 1サーバー1人プレイ前提（ゲーム設定で最大人数を1にする）。

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Lighting = game:GetService("Lighting")
local StarterPlayer = game:GetService("StarterPlayer")
local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local UserService = game:GetService("UserService")

local Builder = require(script.Parent.HallwayBuilder)
local Anomalies = require(script.Parent.Anomalies)
local Sounds = require(script.Parent.Sounds)
local PlayerData = require(script.Parent.PlayerData)
local Shop = require(script.Parent.Shop)
local Achievements = require(script.Parent.Achievements)
local DailyMissions = require(script.Parent.DailyMissions)
local LoginBonus = require(script.Parent.LoginBonus)
local FriendInvite = require(script.Parent.FriendInvite)
local Events = require(script.Parent.Events)
local Pets = require(script.Parent.Pets)
local Gacha = require(script.Parent.Gacha)
local Places = require(script.Parent.Places)
local TeleportService = game:GetService("TeleportService")

---------------------------------------------------------------- 設定
local TOP_FLOOR = 10 -- スタートの階
local GOAL_FLOOR = 1 -- ここに着いたら出口がある
local NORMAL_CHANCE = 0.35 -- 異変が「ない」確率
local ARM_RATIO = 0.35 -- 廊下のこの割合まで進んだら「引き返し」判定が有効になる

---------------------------------------------------------------- ベストタイム（DataStore）
-- 保存するのは「秒（小数2桁）」。キーはプレイヤーごとに best_<UserId>。
-- 画面には player の属性 "BestTime" で伝える（クライアントはそれを表示するだけ）。
local STORE_NAME = "IhenDanchi_BestTime_v1"

local bestStore: DataStore? = nil
do
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(STORE_NAME)
	end)
	if ok then
		bestStore = result
	else
		warn("[異変団地] DataStore を使えません。ベストタイムは保存されません: " .. tostring(result))
	end
end

local function storeKey(player: Player): string
	return "best_" .. player.UserId
end

-- 失敗したら少し待って最大3回までやり直す
local function withRetry(label: string, fn: () -> any): (boolean, any)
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

local function loadBest(player: Player)
	if not bestStore then
		return
	end
	local ok, value = withRetry("ベストタイムの読み込み", function()
		return (bestStore :: DataStore):GetAsync(storeKey(player))
	end)
	if ok and typeof(value) == "number" and player.Parent then
		local current = player:GetAttribute("BestTime")
		if typeof(current) ~= "number" or value < current then
			player:SetAttribute("BestTime", value)
		end
	end
end

-- 記録を反映して保存する。今回がベストなら true
local function submitTime(player: Player, seconds: number): boolean
	seconds = math.floor(seconds * 100) / 100
	local prev = player:GetAttribute("BestTime")
	local isBest = typeof(prev) ~= "number" or seconds < prev
	if isBest then
		player:SetAttribute("BestTime", seconds)
	end
	if bestStore then
		task.spawn(function()
			local saved = seconds
			local ok = withRetry("ベストタイムの保存", function()
				return (bestStore :: DataStore):UpdateAsync(storeKey(player), function(old)
					if typeof(old) == "number" and old <= seconds then
						saved = old
						return nil -- 保存済みの記録のほうが速いので書き換えない
					end
					saved = seconds
					return seconds
				end)
			end)
			-- 保存済みの記録がもっと速かった場合（読み込みが間に合わなかった時など）は表示を合わせる
			if ok and player.Parent then
				player:SetAttribute("BestTime", saved)
			end
		end)
	end
	return isBest
end

---------------------------------------------------------------- 環境
local remote = Instance.new("RemoteEvent")
remote.Name = "IhenDanchiEvent"
remote:SetAttribute("Origin", Builder.ORIGIN) -- タイトル画面のカメラ位置に使う
-- BGM のIDをクライアントに渡す（BGMは画面に合わせてクライアントが流す）
for _, name in ipairs({ "bgm_title", "bgm_game", "bgm_clear" }) do
	remote:SetAttribute(name, Sounds.contentId(name) or "")
end

---------------------------------------------------------------- ランキング（OrderedDataStore）
-- 全プレイヤーの最速記録の上位を出す。OrderedDataStore は整数しか入らないので
-- 1/100秒単位の整数で保存する（例：3分21秒50 → 20150）。
-- クライアントには remote の属性 "Ranking"（JSON）と "RankingStatus" で渡す。
local RANKING_NAME = "IhenDanchi_Ranking_v1"
local RANKING_SIZE = 10
local RANKING_REFRESH = 60 -- 秒ごとに読み直す

local rankingStore: OrderedDataStore? = nil
do
	local ok, result = pcall(function()
		return DataStoreService:GetOrderedDataStore(RANKING_NAME)
	end)
	if ok then
		rankingStore = result
	else
		warn("[異変団地] ランキングを使えません: " .. tostring(result))
	end
end
remote:SetAttribute("Ranking", "[]")
remote:SetAttribute("RankingStatus", if rankingStore then "loading" else "unavailable")

local nameCache: { [number]: string } = {}

local function refreshRanking()
	if not rankingStore then
		return
	end
	local ok, entries = withRetry("ランキングの読み込み", function()
		return (rankingStore :: OrderedDataStore):GetSortedAsync(true, RANKING_SIZE):GetCurrentPage()
	end)
	if not ok then
		remote:SetAttribute("RankingStatus", "error")
		return
	end

	-- 表示名をまとめて取得（取得済みの人はキャッシュを使う）
	local missing = {}
	for _, entry in ipairs(entries) do
		local id = tonumber(entry.key)
		if id and not nameCache[id] then
			table.insert(missing, id)
		end
	end
	if #missing > 0 then
		local okNames, infos = pcall(function()
			return UserService:GetUserInfosByUserIdsAsync(missing)
		end)
		if okNames then
			for _, info in ipairs(infos) do
				nameCache[info.Id] = info.DisplayName
			end
		end
	end

	local list = {}
	for i, entry in ipairs(entries) do
		local id = tonumber(entry.key) or 0
		table.insert(list, {
			rank = i,
			userId = id,
			name = nameCache[id] or ("Player " .. entry.key),
			time = entry.value / 100,
		})
	end
	remote:SetAttribute("Ranking", HttpService:JSONEncode(list))
	remote:SetAttribute("RankingStatus", "ok")
end

-- ランキングに記録を出す（その人の記録より速いときだけ書き換える）
local function submitRanking(player: Player, seconds: number)
	if not rankingStore then
		return
	end
	local centis = math.floor(seconds * 100)
	task.spawn(function()
		local ok = withRetry("ランキングへの保存", function()
			return (rankingStore :: OrderedDataStore):UpdateAsync(tostring(player.UserId), function(old)
				if typeof(old) == "number" and old <= centis then
					return nil
				end
				return centis
			end)
		end)
		if ok then
			refreshRanking()
		end
	end)
end

task.spawn(function()
	while true do
		refreshRanking()
		task.wait(RANKING_REFRESH)
	end
end)
remote.Parent = ReplicatedStorage

for _, child in ipairs(Lighting:GetChildren()) do
	-- Atmosphere があると Fog が効かないので外す
	if child:IsA("Atmosphere") then
		child:Destroy()
	end
end
Lighting.ClockTime = 0
Lighting.Brightness = 0.2
Lighting.Ambient = Color3.fromRGB(30, 30, 36)
Lighting.OutdoorAmbient = Color3.fromRGB(22, 22, 30)
Lighting.FogColor = Color3.fromRGB(6, 6, 10)
Lighting.FogStart = 40
Lighting.FogEnd = 170
Lighting.GlobalShadows = true

StarterPlayer.CameraMode = Enum.CameraMode.LockFirstPerson
StarterPlayer.CharacterWalkSpeed = 10
StarterPlayer.CharacterUseJumpPower = false
StarterPlayer.CharacterJumpHeight = 0

local spawnLocation = Instance.new("SpawnLocation")
spawnLocation.Name = "IhenDanchiSpawn"
spawnLocation.Anchored = true
spawnLocation.CanCollide = false
spawnLocation.Transparency = 1
spawnLocation.Size = Vector3.new(4, 0.2, 4)
spawnLocation.CFrame = CFrame.new(Builder.toWorld(Vector3.new(0, 0.1, 4)))
spawnLocation.Neutral = true
spawnLocation.Duration = 0
spawnLocation.Parent = workspace

-- 夜の外気（ずっと流しておく）
Sounds.loop("ambience")

---------------------------------------------------------------- 状態
local rng = Random.new()
local floor = TOP_FLOOR
local hallway: Model? = nil
local refs: any = nil
local currentAnomaly: any = nil
local conns: { RBXScriptConnection } = {}
local busy = false
local started = false -- タイトル画面の間は false（判定しない）
local mode: "normal" | "tutorial" = "normal"
local tutorialStep = 0
local runStart = 0 -- 「はじめる」を押した時刻
local misses = 0 -- 今回のプレイで間違えた回数
local assisted = false -- 今回のプレイでお守りを使ったか（使ったら記録に残さない）
local streak = 0 -- 連続で正しい道を選んだ回数（デイリーミッション用）
local armed = false
local bag: { number } = {}

-- 全種類を一巡するまで同じ異変が出ないようにする
-- （音だけの異変は、その音のIDが設定されているときだけ出す）
local function nextAnomaly(): any
	if #bag == 0 then
		for i, a in ipairs(Anomalies.list) do
			if not a.enabled or a.enabled() then
				table.insert(bag, i)
			end
		end
		for i = #bag, 2, -1 do
			local j = rng:NextInteger(1, i)
			bag[i], bag[j] = bag[j], bag[i]
		end
	end
	-- 袋に入れたあとでイベントが終わった異変などは飛ばす
	while #bag > 0 do
		local a = Anomalies.list[table.remove(bag)]
		if not a.enabled or a.enabled() then
			return a
		end
	end
	return nextAnomaly()
end

local function getRoot(): (BasePart?, Player?)
	local player = Players:GetPlayers()[1]
	if not player or not player.Character then
		return nil, player
	end
	return player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?, player
end

local function clearConns()
	for _, c in ipairs(conns) do
		c:Disconnect()
	end
	table.clear(conns)
end

local function findAnomaly(id: string)
	for _, a in ipairs(Anomalies.list) do
		if a.id == id then
			return a
		end
	end
	return nil
end

-- その人が出会える異変のID（音のIDがない異変や、点滅を減らす設定で出ない異変を除く）
local function findableIds(player: Player): { [string]: boolean }
	local ids = {}
	for _, a in ipairs(Anomalies.list) do
		-- 期間限定の異変は「すべて」に数えない（期間外に取れなくなるため）
		local available = not a.event and (not a.enabled or a.enabled())
		if a.flashing and player:GetAttribute("ReduceFlash") == true then
			available = false
		end
		if available then
			ids[a.id] = true
		end
	end
	return ids
end

-- デイリーミッションとイベントの目標に出来事を記録する
-- streak（連続正解数）は「今の記録」、それ以外は増える量
local function recordProgress(player: Player, event: string, value: number?)
	DailyMissions.record(player, event, value)
	if event ~= "streak" then
		Events.record(player, event, value)
	end
end

-- forced: 異変のIDを渡すとその異変を必ず出す / false なら異変なし / nil ならいつもの抽選
local function buildFloor(forced: (string | boolean)?)
	clearConns()
	if hallway then
		hallway:Destroy()
	end
	hallway, refs = Builder.build(workspace, floor, floor == GOAL_FLOOR)
	Events.decorate(hallway)
	currentAnomaly = nil

	-- 最上階（＝毎回のスタート）と1階は必ず正常。正常な廊下を覚えてもらうため。
	local chosen = nil
	if typeof(forced) == "string" then
		chosen = findAnomaly(forced)
	elseif forced == nil and floor ~= TOP_FLOOR and floor ~= GOAL_FLOOR and rng:NextNumber() > NORMAL_CHANCE then
		chosen = nextAnomaly()
		-- 「点滅を減らす」設定なら、点滅する異変は引き直す
		local viewer = Players:GetPlayers()[1]
		local tries = 0
		while chosen and chosen.flashing and viewer and viewer:GetAttribute("ReduceFlash") == true and tries < #Anomalies.list do
			chosen = nextAnomaly()
			tries += 1
		end
	end
	if chosen then
		currentAnomaly = chosen
		local ctx = {
			floor = floor,
			rng = rng,
			model = hallway,
			onHeartbeat = function(fn)
				table.insert(conns, RunService.Heartbeat:Connect(fn))
			end,
			getRootPosition = function()
				local root = getRoot()
				return if root then Builder.toLocal(root.Position) else nil
			end,
		}
		currentAnomaly.apply(refs, ctx)
	end

	local t = 0
	local lastSecond = 0
	table.insert(
		conns,
		RunService.Heartbeat:Connect(function(dt)
			t += dt * refs.clockSpeed
			Builder.setClock(refs, t)
			local sec = math.floor(t)
			if sec ~= lastSecond then
				lastSecond = sec
				if refs.clock.tick then
					refs.clock.tick:Play()
				end
			end
		end)
	)

	armed = false
	print(("[異変団地] %dF 異変: %s"):format(floor, if currentAnomaly then currentAnomaly.id else "なし"))
end

local function placeAtSpawn(character: Model)
	local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then
		return
	end
	root.AssemblyLinearVelocity = Vector3.zero
	local pos = Builder.toWorld(Builder.SPAWN)
	character:PivotTo(CFrame.lookAt(pos, pos + Vector3.new(0, 0, 1)))
	armed = false
end

local INTRO = "10階から1階まで下りて、外へ出よう"

local function transition(player: Player, choice: "forward" | "back")
	busy = true

	-- 1階：奥の出口に着いたらクリア
	if floor == GOAL_FLOOR then
		if choice ~= "forward" then
			busy = false
			return
		end
		started = false
		local elapsed = os.clock() - runStart
		local isBest = false
		if not assisted then
			isBest = submitTime(player, elapsed)
			submitRanking(player, elapsed)
		end
		remote:FireClient(player, "clear", { time = elapsed, misses = misses, isBest = isBest, assisted = assisted })
		Sounds.play("clear")
		-- 実績
		local clears = Achievements.addStat(player, "clears")
		Achievements.award(player, "clear")
		if clears >= 3 then
			Achievements.award(player, "clear_3")
		end
		if clears >= 10 then
			Achievements.award(player, "clear_10")
		end
		if misses == 0 then
			Achievements.award(player, "clear_nomiss")
		end
		if not assisted and elapsed <= 300 then
			Achievements.award(player, "clear_fast")
		end
		recordProgress(player, "clear")
		Gacha.onClear(player)
		if not assisted then
			recordProgress(player, "clearNoCharm")
		end
		task.wait(6)
		-- タイトル画面に戻る（背景用に正常な最上階を用意しておく）
		floor = TOP_FLOOR
		table.clear(bag)
		buildFloor()
		if player.Character then
			placeAtSpawn(player.Character)
		end
		busy = false
		return
	end

	local hadAnomaly = currentAnomaly ~= nil
	local missed = currentAnomaly
	local correct = (choice == "back") == hadAnomaly

	remote:FireClient(player, "fadeOut")
	Sounds.play("stairs")
	task.wait(0.8)

	local msg, color
	local data = PlayerData.get(player)
	local awards = {} -- 暗転が明けてから解除する実績
	local daily = {} -- 暗転が明けてから記録するデイリーミッションの出来事
	if correct then
		floor -= 1
		streak += 1
		table.insert(daily, { "floor", 1 })
		table.insert(daily, { if missed then "find" else "normal", 1 })
		table.insert(daily, { "streak", streak })
		msg = floor .. "階"
		color = Color3.fromRGB(240, 240, 240)
		if floor <= 5 then
			table.insert(awards, "floor5")
		end
		if missed then
			table.insert(awards, "first_find")
			if missed.id == "shadow_figure" then
				table.insert(awards, "shadow_found")
			end
		end
		-- 引き返して見つけた異変を図鑑に記録
		if missed and data and not data.found[missed.id] then
			data.found[missed.id] = true
			PlayerData.markDirty(player)
			PlayerData.publish(player)
			if missed.event then
				msg ..= "\n期間限定の異変を発見"
			else
				local count, total = 0, 0
				for _, a in ipairs(Anomalies.list) do
					if not a.event then
						total += 1
						if data.found[a.id] then
							count += 1
						end
					end
				end
				msg ..= ("\n新しい異変を発見（%d/%d）"):format(count, total)
			end
		end
	else
		misses += 1
		streak = 0
		if choice == "back" and not hadAnomaly then
			table.insert(awards, "overthink")
		end
		local reason = if missed then ("見逃した異変：%s"):format(missed.desc) else "異変はなかった"
		if data and data.charms > 0 and player:GetAttribute("CharmEnabled") ~= false then
			-- お守りが身代わりになる：同じ階のまま
			data.charms -= 1
			assisted = true
			PlayerData.markDirty(player)
			PlayerData.publish(player)
			msg = ("お守りが身代わりになった（残り %d）\n"):format(data.charms) .. reason
			color = Color3.fromRGB(240, 200, 90)
			table.insert(awards, "charm_used")
		else
			floor = TOP_FLOOR
			msg = "最上階に戻された\n" .. reason
			color = Color3.fromRGB(255, 90, 80)
			if Achievements.addStat(player, "wrongs") >= 10 then
				table.insert(awards, "wrong_10")
			end
		end
	end

	buildFloor()
	if player.Character then
		placeAtSpawn(player.Character)
	end
	remote:FireClient(player, "fadeIn", { floor = floor, msg = msg, color = color, correct = correct })
	Sounds.play(if correct then "correct" else "wrong")
	task.delay(1.5, function()
		for _, id in ipairs(awards) do
			Achievements.award(player, id)
		end
		Achievements.checkFound(player, findableIds(player))
		for _, e in ipairs(daily) do
			recordProgress(player, e[1], e[2])
		end
	end)
	task.wait(0.5)
	busy = false
end

---------------------------------------------------------------- チュートリアル
-- 3段階の練習。記録・お守り・図鑑には関係しない。間違えても同じ段階をやり直すだけ。
local TUTORIAL = {
	{
		forced = false,
		text = "【練習 1/3】まずは「いつもの廊下」を覚えよう。\nこの廊下に異変はありません。奥の階段まで進んでください。",
		armedText = "【練習 1/3】異変がなければ、そのまま奥の階段へ。",
		correct = "正解。異変がなければ、先へ進む。",
		wrong = "この廊下に異変はなかった。\n異変がないときは、先へ進もう。",
	},
	{
		forced = "red_door",
		text = "【練習 2/3】この廊下には、異変がひとつあります。\nさっきの廊下と見比べながら歩いてみよう。",
		armedText = "【練習 2/3】異変に気づいたら、振り返って\nスタート地点まで引き返そう。",
		correct = "正解。異変に気づいたら、引き返す。",
		wrong = "見逃した異変：ドアが1枚だけ赤かった\n異変があるときは、引き返そう。",
	},
	{
		pool = { "shadow_figure", "lights_red", "plant_giant", "extinguisher_ceiling" },
		text = "【練習 3/3】ここからは自分で判断しよう。\n異変があれば引き返す。なければ先へ進む。",
		armedText = "【練習 3/3】異変はあった？ なかった？",
		correct = "正解！",
	},
}

local function buildTutorialStep()
	local step = TUTORIAL[tutorialStep]
	local forced = step.forced
	if step.pool then
		forced = if rng:NextNumber() < 0.5 then step.pool[rng:NextInteger(1, #step.pool)] else false
	end
	floor = TOP_FLOOR
	buildFloor(forced)
end

local function startTutorial(player: Player)
	busy = true
	mode = "tutorial"
	tutorialStep = 1
	buildTutorialStep()
	if player.Character then
		placeAtSpawn(player.Character)
	end
	started = true
	remote:FireClient(player, "fadeIn", { floor = floor, floorText = "練習", msg = "チュートリアル" })
	remote:FireClient(player, "tutorial", TUTORIAL[tutorialStep].text)
	busy = false
end

local function finishTutorial(player: Player)
	started = false
	mode = "normal"
	local data = PlayerData.get(player)
	if data then
		data.tutorialDone = true
		Achievements.award(player, "first_step")
		PlayerData.markDirty(player)
	end
	player:SetAttribute("TutorialDone", true)
	remote:FireClient(player, "tutorialDone")
	task.wait(4)
	floor = TOP_FLOOR
	buildFloor()
	if player.Character then
		placeAtSpawn(player.Character)
	end
end

local function tutorialTransition(player: Player, choice: "forward" | "back")
	busy = true
	local step = TUTORIAL[tutorialStep]
	local missed = currentAnomaly
	local correct = (choice == "back") == (missed ~= nil)

	remote:FireClient(player, "fadeOut")
	Sounds.play("stairs")
	task.wait(0.8)

	local msg, color
	if correct then
		msg = step.correct
		color = Color3.fromRGB(240, 240, 240)
		if tutorialStep >= #TUTORIAL then
			finishTutorial(player)
			busy = false
			return
		end
		tutorialStep += 1
	else
		msg = step.wrong
			or ((if missed then ("見逃した異変：%s"):format(missed.desc) else "この廊下に異変はなかった") .. "\nもう一度やってみよう。")
		color = Color3.fromRGB(255, 90, 80)
	end

	buildTutorialStep()
	if player.Character then
		placeAtSpawn(player.Character)
	end
	remote:FireClient(player, "fadeIn", { floor = floor, floorText = "練習", msg = msg, color = color })
	remote:FireClient(player, "tutorial", TUTORIAL[tutorialStep].text)
	Sounds.play(if correct then "correct" else "wrong")
	task.wait(0.5)
	busy = false
end

---------------------------------------------------------------- 判定ループ
RunService.Heartbeat:Connect(function()
	if busy or not started then
		return
	end
	local root, player = getRoot()
	if not root or not player then
		return
	end
	local p = Builder.toLocal(root.Position)

	if p.Y < -30 then
		-- 手すりの隙間などから落ちた：同じ階のスタートに戻す
		Achievements.award(player, "fell")
		if player.Character then
			placeAtSpawn(player.Character)
		end
		return
	end

	if not armed and p.Z > Builder.LENGTH * ARM_RATIO then
		armed = true
		if mode == "tutorial" then
			remote:FireClient(player, "tutorial", TUTORIAL[tutorialStep].armedText)
		end
	end
	if armed then
		if p.Z > Builder.LENGTH + 4 then
			task.spawn(if mode == "tutorial" then tutorialTransition else transition, player, "forward")
		elseif p.Z < -3 and floor ~= GOAL_FLOOR then
			task.spawn(if mode == "tutorial" then tutorialTransition else transition, player, "back")
		end
	end
end)

---------------------------------------------------------------- ショップ・図鑑
Shop.init(remote)
Achievements.init(remote)
DailyMissions.init(remote)
LoginBonus.init(remote)
FriendInvite.init(remote)
Events.init(remote)
Pets.init(remote)
Gacha.init(remote)
-- ペットのゲームパスを買ったら、すぐに連れて行く
-- 着せ替えアイテムを買ったら、いま連れているペットにすぐ付ける
Shop.onPassPurchased = function(player, pass)
	if pass.pet then
		Pets.equip(player, pass.pet)
	elseif pass.item then
		Pets.wearNow(player, pass.item)
	end
end
do
	local list = {}
	for _, a in ipairs(Anomalies.list) do
		table.insert(list, { id = a.id, desc = a.desc, event = a.event })
	end
	remote:SetAttribute("AnomalyList", HttpService:JSONEncode(list))
end

---------------------------------------------------------------- プレイヤー
local function onPlayer(player: Player)
	player.CameraMode = Enum.CameraMode.LockFirstPerson
	task.spawn(loadBest, player)
	task.spawn(function()
		PlayerData.load(player)
		-- 以前のデータから条件を満たしている実績があれば解除する
		Achievements.checkFound(player, findableIds(player))
		Achievements.syncBadges(player)
		DailyMissions.publish(player)
		LoginBonus.publish(player)
		FriendInvite.onLoaded(player)
		Events.publishPlayer(player)
		Pets.publish(player)
		Gacha.checkPolicy(player)
	end)
	player:SetAttribute("CharmEnabled", true)
	local function onCharacter(character: Model)
		character:WaitForChild("HumanoidRootPart")
		task.wait()
		placeAtSpawn(character)
	end
	player.CharacterAdded:Connect(onCharacter)
	if player.Character then
		task.spawn(onCharacter, player.Character)
	end
end
Players.PlayerAdded:Connect(onPlayer)
for _, player in ipairs(Players:GetPlayers()) do
	onPlayer(player)
end

-- トレード広場へ移動する。先に保存して「使用中」の印を外してから飛ぶ（PlayerData のセッションロック）
local plazaLeaving: { [Player]: boolean } = {}
local function goPlaza(player: Player)
	if plazaLeaving[player] then
		return
	end
	if Places.PLAZA == 0 then
		remote:FireClient(player, "plazaNotice", { name = "準備中です", desc = "トレード広場はまだ開いていません" })
		return
	end
	local data = PlayerData.get(player)
	if not data or not data.loaded then
		remote:FireClient(player, "plazaNotice", { name = "読み込み中です", desc = "少し待ってからもう一度ためしてください" })
		return
	end
	plazaLeaving[player] = true
	if not PlayerData.release(player) then
		plazaLeaving[player] = nil
		remote:FireClient(player, "plazaNotice", { name = "保存に失敗しました", desc = "少し待ってからもう一度ためしてください" })
		return
	end
	remote:FireClient(player, "fadeOut")
	local ok, err = pcall(function()
		TeleportService:TeleportAsync(Places.PLAZA, { player })
	end)
	if not ok then
		warn("[異変団地] トレード広場へのテレポートに失敗: " .. tostring(err))
		PlayerData.reacquire(player)
		plazaLeaving[player] = nil
		remote:FireClient(player, "plazaNotice", { name = "移動できませんでした", desc = "もう一度ためしてください", restore = true })
	end
end
TeleportService.TeleportInitFailed:Connect(function(player)
	if plazaLeaving[player] then
		PlayerData.reacquire(player)
		plazaLeaving[player] = nil
		remote:FireClient(player, "plazaNotice", { name = "移動できませんでした", desc = "もう一度ためしてください", restore = true })
	end
end)

remote.OnServerEvent:Connect(function(player, action, value)
	-- ショップの「お守りを使う」切り替え
	-- 設定画面の内容を保存
	if action == "saveSettings" then
		local data = PlayerData.get(player)
		local clean = PlayerData.cleanSettings(value)
		player:SetAttribute("ReduceFlash", clean.reduceFlash == true)
		if data then
			data.settings = clean
			PlayerData.markDirty(player)
		end
		return
	end
	if action == "gachaPull" then
		Gacha.pull(player, value)
		return
	end
	if action == "gachaExchange" then
		Gacha.exchange(player, value)
		return
	end
	if action == "petOutfit" then
		Pets.setOutfit(player, value)
		return
	end
	if action == "renamePet" then
		Pets.rename(player, value)
		return
	end
	if action == "equipPet" then
		Pets.equip(player, value)
		return
	end
	if action == "claimLogin" then
		LoginBonus.claim(player)
		return
	end
	-- タイトル画面から、トレード広場（別の場所）へ移動する
	if action == "goPlaza" and not started and not busy then
		goPlaza(player)
		return
	end
	if action == "setCharm" then
		player:SetAttribute("CharmEnabled", value == true)
		return
	end
	-- タイトル画面で「はじめる」を押した
	-- チュートリアルを始める
	if action == "tutorial" and not started and not busy then
		startTutorial(player)
		return
	end
	if action == "start" and not started and not busy then
		busy = true
		mode = "normal"
		floor = TOP_FLOOR
		table.clear(bag)
		buildFloor()
		if player.Character then
			placeAtSpawn(player.Character)
		end
		started = true
		runStart = os.clock()
		misses = 0
		assisted = false
		streak = 0
		remote:FireClient(player, "fadeIn", { floor = floor, msg = INTRO })
		busy = false
	end
end)

buildFloor()
