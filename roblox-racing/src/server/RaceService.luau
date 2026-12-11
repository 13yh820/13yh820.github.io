--!strict
-- レースの進行(マッチング → グリッド → カウントダウン → レース → 結果)を管理する。
--
-- レースの種類:
--   - 初戦(scripted): オンボーディング用。AI 3台と。プレイヤーが最後に抜いて勝てる演出
--   - ソロ: AI 3台と。大きく離れたときだけAIの速度を少し調整する
--   - マルチ: 同じサーバーのプレイヤーと最大4人。空いた枠はAIで埋める
--
-- マルチのマッチング:
--   - 乗っている車のクラスのコースごとに待ち列を作る
--   - 2人そろったら12秒待って開始(その間に3人目・4人目が入れる)。4人そろったらすぐ開始
--   - 1人のまま25秒たったら、AIと走り始める(待たされ続けないように)
--
-- 初戦の演出:
--   - プレイヤーは最後尾(4番グリッド)からスタート。前の車を抜いていく体験を作る
--   - 先頭のAI(リーダー)は残り2割まではプレイヤーの少し前を走り、最後に少しペースを落とす
--   - 他の2台はプレイヤーの少し後ろを走る。プレイヤーが大きく遅れたら全員が待つ

local AnalyticsService = game:GetService("AnalyticsService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local CarConfig = require(Shared:WaitForChild("CarConfig"))
local Balance = require(Shared:WaitForChild("Balance"))
local Courses = require(Shared:WaitForChild("Courses"))
local DataService = require(script.Parent:WaitForChild("DataService"))
local MonetizationService = require(script.Parent:WaitForChild("MonetizationService"))
local MissionService = require(script.Parent:WaitForChild("MissionService"))
local LeaderboardService = require(script.Parent:WaitForChild("LeaderboardService"))
local SeasonService = require(script.Parent:WaitForChild("SeasonService"))
local VehicleController = require(Shared:WaitForChild("VehicleController"))
local CarBuilder = require(script.Parent:WaitForChild("CarBuilder"))
local CarService = require(script.Parent:WaitForChild("CarService"))
local AiDriver = require(script.Parent:WaitForChild("AiDriver"))
local GlobalMatchmaking = require(script.Parent:WaitForChild("GlobalMatchmaking"))

local COUNTDOWN_SECONDS = 4
local STATUS_INTERVAL = 0.2
local CLEANUP_DELAY = 6
local FINISH_TIMEOUT = 40 -- 最初の人がゴールしてから、残りの人を待つ秒数
local MAX_RACERS = 4
local LOBBY_WAIT = 12 -- 2人そろってから開始までの待ち時間
local ALONE_WAIT = 25 -- 1人のまま待つ最大時間
local ALONE_WAIT_GLOBAL = 40 -- ほかのサーバーからも探せるときは少し長く待つ
local AI_NAMES = { "Rival", "Blitz", "Comet" }
local AI_COLORS = { Color3.fromRGB(60, 130, 240), Color3.fromRGB(250, 200, 40), Color3.fromRGB(80, 200, 120) }

type Mode = "first" | "solo" | "multi"

type AiRacer = {
	model: Model,
	controller: VehicleController.VehicleController,
	driver: AiDriver.AiDriver,
	tracker: Courses.Tracker,
	role: "leader" | "pack",
	packGap: number,
	finished: boolean,
}

type Human = {
	player: Player,
	tracker: Courses.Tracker,
	stats: CarConfig.Stats,
	lastLaps: number, -- 前回見たときの完了周回数(ラップの区切りを見つけるため)
	lapStart: number?,
	bestLap: number?, -- 秒
	finished: boolean,
	finishedAt: number?,
	statsReported: boolean,
}

type Race = {
	course: Courses.Course,
	mode: Mode,
	state: "countdown" | "racing" | "finished",
	goTime: number,
	humans: { [Player]: Human },
	ais: { AiRacer },
	finishCount: number, -- ゴールした台数(AIを含む)
	firstFinishAt: number?,
	statusTimer: number,
	total: number,
	group: number?, -- 衝突グループの番号(同じレースの車だけが当たる)
}

type Queue = {
	course: Courses.Course,
	players: { Player },
	aloneSince: number,
	startAt: number?, -- 2人以上そろったときの開始時刻
}

local RaceService = {}
local races: { [Race]: boolean } = {}
local playerRace: { [Player]: Race } = {}
local queues: { [string]: Queue } = {}
local remote: RemoteEvent

local function logFunnel(player: Player, step: number, name: string)
	pcall(function()
		AnalyticsService:LogOnboardingFunnelStepEvent(player, step, name)
	end)
end

local function now(): number
	return workspace:GetServerTimeNow()
end

local function carStats(car: Model): CarConfig.Stats
	return {
		speed = car:GetAttribute("Speed") :: number,
		accel = car:GetAttribute("Accel") :: number,
		handling = car:GetAttribute("Handling") :: number,
		nitro = car:GetAttribute("Nitro") :: number,
	}
end

local function carClass(player: Player): string
	local car = CarService.GetCar(player)
	local def = car and CarConfig.Cars[car:GetAttribute("CarId") :: string]
	return (def or CarConfig.Cars[CarConfig.DefaultCarId]).class
end

local function releaseCar(player: Player)
	local car = CarService.GetCar(player)
	if car then
		CarService.SetRaceGroup(car, nil)
	end
end

local function destroyRace(race: Race)
	for _, ai in race.ais do
		ai.model:Destroy()
	end
	table.clear(race.ais)
	for player in race.humans do
		if playerRace[player] == race then
			playerRace[player] = nil
			releaseCar(player)
		end
	end
	races[race] = nil
end

-- 空いている衝突グループの番号(使い切ったら nil = 他の車とも当たる)
local function freeGroup(): number?
	local used = {}
	for race in races do
		if race.group then
			used[race.group] = true
		end
	end
	for i = 1, CarService.RaceGroupCount do
		if not used[i] then
			return i
		end
	end
	return nil
end

-- プレイヤーをレースから外す(次のレースに出るとき・退出したとき)
local function detach(player: Player)
	local race = playerRace[player]
	if not race then
		return
	end
	race.humans[player] = nil
	playerRace[player] = nil
	releaseCar(player)
	if next(race.humans) == nil then
		destroyRace(race)
	end
end

local function spawnAi(race: Race, slot: number, index: number, stats: CarConfig.Stats): AiRacer
	local course = race.course
	local model, chassis = CarBuilder.Build({
		name = "AI_" .. AI_NAMES[index] .. "_" .. tostring(math.random(1, 1e6)),
		ownerUserId = 0,
		carId = "AI",
		stats = stats,
		color = AI_COLORS[index],
		withSeat = false,
	})
	model:SetAttribute("AI", true)
	model:SetAttribute("DisplayName", AI_NAMES[index])
	model:PivotTo(Courses.GridCFrame(course, slot))
	model.Parent = workspace:WaitForChild("Cars")
	chassis:SetNetworkOwner(nil)
	CarService.SetGhost(chassis, COUNTDOWN_SECONDS + 4)

	local tuning = CarConfig.BuildTuning(stats)
	local lane = (index - 2) * course.halfWidth * 0.4 -- AIごとに走るラインを少しずらす
	local driver = AiDriver.new(chassis, tuning, Courses.Waypoints(course, lane), course.radii)
	return {
		model = model,
		controller = VehicleController.new(model, tuning),
		driver = driver,
		tracker = Courses.NewTracker(course),
		role = if index == 1 then "leader" else "pack",
		packGap = -40 - (index - 2) * 35,
		finished = false,
	}
end

-- AIの速度上限。基準はプレイヤー(マルチでは先頭のプレイヤー)との差(stud)
local function rubberBand(race: Race, ai: AiRacer, referenceProgress: number, referenceLength: number): number
	local gap = ai.tracker.progress - referenceProgress
	if race.mode ~= "first" then
		-- 通常のレース: 大きく離れたときだけ少し調整する
		return math.clamp(1 - gap / 600, 0.9, 1.04)
	end
	local fraction = referenceProgress / (race.course.laps * referenceLength)
	if ai.role == "leader" then
		if fraction >= 0.8 and gap > -150 and gap < 200 then
			return 0.86 -- 最終盤はペースを落として抜かせる
		end
		return math.clamp(1 - (gap - 25) / 200, 0.6, 1.02)
	end
	return math.clamp(0.97 - (gap - ai.packGap) / 150, 0.6, 0.97)
end

-- 1人分のゴール処理(報酬・ミッション・ベストラップ・結果の通知)
local function finishHuman(race: Race, human: Human, position: number)
	human.finished = true
	human.finishedAt = now()
	local player = human.player
	local data = DataService.Get(player)
	if not data then
		return
	end

	-- 報酬はいま乗っている車のクラスで決まる(バランス表のレース報酬 × 順位倍率)
	local class = carClass(player)
	local classInfo = Balance.Classes[class]
	local firstWin = position == 1 and data.flags.hasWon ~= true
	-- パスやブーストの倍率(初勝利ボーナスには掛けない)
	local coinMult, blueprintMult, bonusNotes = MonetizationService.RewardMultipliers(player, data)
	local placeMult = Courses.PlaceMultiplier[math.min(position, #Courses.PlaceMultiplier)]
	local coins = math.floor(classInfo.raceReward * placeMult * coinMult + 0.5)
	if firstWin then
		coins += Courses.FirstWinBonus
		data.flags.hasWon = true
	end
	local blueprints = (Balance.BlueprintsByPlace[position] or 0) * blueprintMult

	data.coins += coins
	data.blueprints[class] = (data.blueprints[class] or 0) + blueprints
	data.stats.races += 1
	if position == 1 then
		data.stats.wins += 1
	end

	if race.mode == "first" then
		data.flags.firstRaceDone = true
		logFunnel(player, 3, "FirstRaceFinished")
		if position == 1 then
			logFunnel(player, 4, "FirstRaceWon")
		end
	end
	-- デイリーミッション
	local missionsDone = {}
	local function progress(kind: string)
		for _, text in MissionService.Progress(player, kind, 1) do
			table.insert(missionsDone, text)
		end
	end
	progress("races")
	if position == 1 then
		progress("wins")
	end
	if position <= 3 then
		progress("podiums")
	end

	-- シーズンパスのXP
	local seasonXp = SeasonService.RaceXp(position)
	local tierUps = SeasonService.AddXp(player, seasonXp)

	-- ベストラップ(自己ベストとランキング)
	local bestLap = human.bestLap
	local newRecord = false
	if bestLap then
		local ms = math.floor(bestLap * 1000)
		local previous = data.bestLaps[race.course.id]
		if previous == nil or ms < previous then
			data.bestLaps[race.course.id] = ms
			newRecord = previous ~= nil
		end
		LeaderboardService.Submit(player, race.course.id, ms)
	end
	DataService.Changed(player)

	remote:FireClient(player, {
		kind = "Finish",
		mode = race.mode,
		seasonXp = seasonXp,
		tierUps = tierUps,
		bestLap = bestLap,
		newRecord = newRecord,
		courseName = race.course.name,
		missionsDone = missionsDone,
		position = position,
		total = race.total,
		time = (human.finishedAt :: number) - race.goTime,
		coins = coins,
		blueprints = blueprints,
		firstWin = firstWin,
		firstRace = race.mode == "first",
		bonusText = if #bonusNotes > 0 then table.concat(bonusNotes, "・") .. " 適用中" else nil,
		totalCoins = data.coins,
	})
end

local function endRace(race: Race)
	race.state = "finished"
	task.delay(CLEANUP_DELAY, function()
		if races[race] then
			destroyRace(race)
		end
	end)
end

-- カウントダウン中かレース中か(ゴール後・結果表示中は含まない)
function RaceService.IsRacing(player: Player): boolean
	local race = playerRace[player]
	if not race or race.state == "finished" then
		return false
	end
	local human = race.humans[player]
	return human ~= nil and not human.finished
end

local function leaveQueue(player: Player, notify: boolean)
	GlobalMatchmaking.Dequeue(player)
	for id, queue in queues do
		local index = table.find(queue.players, player)
		if index then
			table.remove(queue.players, index)
			if #queue.players == 0 then
				queues[id] = nil
			elseif #queue.players < 2 then
				queue.startAt = nil
				queue.aloneSince = now()
			end
		end
	end
	if notify and player.Parent then
		remote:FireClient(player, { kind = "QueueLeft" })
	end
end

-- レースを始める。players の順にグリッドの後ろから並べ、空いた前の枠をAIで埋める
local function startRace(players: { Player }, course: Courses.Course, mode: Mode)
	local entrants: { { player: Player, car: Model } } = {}
	for _, player in players do
		leaveQueue(player, false)
		detach(player)
		local car = CarService.GetCar(player)
		if car and car.PrimaryPart and player.Parent then
			table.insert(entrants, { player = player, car = car })
		end
	end
	if #entrants == 0 then
		return
	end

	local race: Race = {
		course = course,
		mode = mode,
		state = "countdown",
		goTime = now() + COUNTDOWN_SECONDS + 0.5,
		humans = {},
		ais = {},
		finishCount = 0,
		firstFinishAt = nil,
		statusTimer = 0,
		total = MAX_RACERS,
		group = freeGroup(),
	}
	races[race] = true

	-- プレイヤーは後ろのグリッドから(初戦は最後尾から追い上げる体験のため)
	local slot = MAX_RACERS
	local aiStats: CarConfig.Stats? = nil
	for _, entrant in entrants do
		local stats = carStats(entrant.car)
		aiStats = aiStats or stats
		race.humans[entrant.player] = {
			player = entrant.player,
			tracker = Courses.NewTracker(course),
			stats = stats,
			lastLaps = -1,
			lapStart = nil,
			bestLap = nil,
			finished = false,
			finishedAt = nil,
			statsReported = false,
		}
		playerRace[entrant.player] = race
		CarService.SetRaceGroup(entrant.car, race.group)
		CarService.Teleport(entrant.player, Courses.GridCFrame(course, slot))
		CarService.SetGhost(entrant.car.PrimaryPart :: BasePart, COUNTDOWN_SECONDS + 4)
		slot -= 1
	end
	-- AIは最初のプレイヤーと同じ車の性能。差は速度の上限だけで作る
	for i = 1, slot do
		local ai = spawnAi(race, i, i, aiStats :: CarConfig.Stats)
		CarService.SetRaceGroup(ai.model, race.group)
		table.insert(race.ais, ai)
	end

	for player in race.humans do
		remote:FireClient(player, {
			kind = "Countdown",
			goTime = race.goTime,
			laps = course.laps,
			courseName = course.name,
			scripted = mode == "first",
			mode = mode,
			humans = #entrants,
		})
		if mode == "first" then
			logFunnel(player, 2, "FirstRaceCountdown")
		end
	end
end

function RaceService.StartRace(player: Player, scripted: boolean)
	local course = if scripted then Courses.FirstRace else Courses.ForClass(carClass(player))
	startRace({ player }, course, if scripted then "first" else "solo")
end

-- マルチの待ち列に入る
local function joinQueue(player: Player)
	if RaceService.IsRacing(player) then
		return
	end
	leaveQueue(player, false)
	local course = Courses.ForClass(carClass(player))
	local queue = queues[course.id]
	if not queue then
		queue = { course = course, players = {}, aloneSince = now(), startAt = nil }
		queues[course.id] = queue
	end
	table.insert(queue.players, player)
	GlobalMatchmaking.Enqueue(player, course.id)
	if #queue.players >= 2 and not queue.startAt then
		queue.startAt = now() + LOBBY_WAIT
	end
end

local function updateQueues()
	local overflow: { Player } = {}
	for id, queue in queues do
		-- 退出したプレイヤーを除く
		for i = #queue.players, 1, -1 do
			if not queue.players[i].Parent then
				table.remove(queue.players, i)
			end
		end
		local count = #queue.players
		if count == 0 then
			queues[id] = nil
			continue
		end
		local startAt = if count >= MAX_RACERS then now()
			elseif count >= 2 then queue.startAt or now() + LOBBY_WAIT
			else queue.aloneSince + (if GlobalMatchmaking.IsEnabled() then ALONE_WAIT_GLOBAL else ALONE_WAIT)
		if now() >= startAt then
			queues[id] = nil
			local entrants = {}
			for i = 1, math.min(count, MAX_RACERS) do
				table.insert(entrants, queue.players[i])
			end
			-- 5人目以降は次の待ち列へ(ループの後で入れ直す)
			for i = MAX_RACERS + 1, count do
				table.insert(overflow, queue.players[i])
			end
			startRace(entrants, queue.course, "multi")
			continue
		end
		for _, player in queue.players do
			remote:FireClient(player, {
				kind = "Queue",
				courseName = queue.course.name,
				count = count,
				max = MAX_RACERS,
				startsIn = math.max(0, math.ceil(startAt - now())),
				alone = count < 2,
				global = GlobalMatchmaking.IsEnabled(),
			})
		end
	end
	for _, player in overflow do
		joinQueue(player)
	end
end

local function stepRaces(dt: number)
	for race in races do
		local racing = race.state == "racing"
		for _, ai in race.ais do
			if not ai.model.Parent then
				continue
			end
			local input: VehicleController.Input = if racing and not ai.finished
				then ai.driver:ComputeInput()
				else { throttle = 0, brake = if ai.finished then 0.3 else 0, steer = 0, drift = false, nitro = false }
			ai.controller:Step(dt, input)
		end
	end
end

local function updateRace(race: Race, dt: number)
	-- いなくなったプレイヤーを外す
	for player, human in race.humans do
		local car = CarService.GetCar(player)
		if not player.Parent or not car or not car.PrimaryPart then
			race.humans[player] = nil
			if playerRace[player] == race then
				playerRace[player] = nil
				if player.Parent and not human.finished then
					remote:FireClient(player, { kind = "Cancelled" })
				end
			end
		end
	end
	if next(race.humans) == nil then
		destroyRace(race)
		return
	end

	if race.state == "countdown" and now() >= race.goTime then
		race.state = "racing"
	end
	if race.state ~= "racing" then
		return
	end

	local laps = race.course.laps
	-- プレイヤーの進捗とラップタイム
	local leaderProgress, leaderLength = -math.huge, 1
	for player, human in race.humans do
		if human.finished then
			continue
		end
		local car = CarService.GetCar(player) :: Model
		local progress = Courses.UpdateTracker(human.tracker, (car.PrimaryPart :: BasePart).Position)
		if progress > leaderProgress then
			leaderProgress, leaderLength = progress, human.tracker.length
		end
		-- ラップの区切り(スタートラインを越えた瞬間)でラップタイムを測る
		local completed = human.tracker.completedLaps
		if completed > human.lastLaps then
			local t = now()
			if human.lastLaps >= 0 and human.lapStart then
				local lap = t - human.lapStart
				if LeaderboardService.IsPlausible(race.course, lap, CarConfig.MaxPlausibleSpeed(human.stats)) then
					human.bestLap = if human.bestLap then math.min(human.bestLap, lap) else lap
				end
			end
			human.lapStart = t
			human.lastLaps = completed
		end
		if completed >= laps then
			race.finishCount += 1
			race.firstFinishAt = race.firstFinishAt or now()
			finishHuman(race, human, race.finishCount)
		end
	end

	-- AIの進捗と速度調整(全員ゴール済みなら最後の基準のまま)
	for _, ai in race.ais do
		if not ai.model.Parent or not ai.model.PrimaryPart then
			continue
		end
		Courses.UpdateTracker(ai.tracker, (ai.model.PrimaryPart :: BasePart).Position)
		if not ai.finished and ai.tracker.completedLaps >= laps then
			ai.finished = true
			race.finishCount += 1
			race.firstFinishAt = race.firstFinishAt or now()
		end
		if leaderProgress > -math.huge then
			ai.driver.speedFactor = rubberBand(race, ai, leaderProgress, leaderLength)
		end
	end

	-- 全員ゴール、または最初のゴールから時間切れなら終了(残った人は今の順位で確定)
	local remaining = {}
	for _, human in race.humans do
		if not human.finished then
			table.insert(remaining, human)
		end
	end
	if #remaining == 0 then
		endRace(race)
		return
	end
	if race.firstFinishAt and now() - race.firstFinishAt > FINISH_TIMEOUT and race.mode == "multi" then
		table.sort(remaining, function(a, b)
			return a.tracker.progress > b.tracker.progress
		end)
		for _, human in remaining do
			race.finishCount += 1
			finishHuman(race, human, math.min(race.finishCount, race.total))
		end
		endRace(race)
		return
	end

	-- 順位と周回をそれぞれに送る
	race.statusTimer += dt
	if race.statusTimer >= STATUS_INTERVAL then
		race.statusTimer = 0
		for player, human in race.humans do
			if human.finished then
				continue
			end
			local position = 1 + race.finishCount
			for _, ai in race.ais do
				if not ai.finished and ai.tracker.progress > human.tracker.progress then
					position += 1
				end
			end
			for _, other in race.humans do
				if other ~= human and not other.finished and other.tracker.progress > human.tracker.progress then
					position += 1
				end
			end
			remote:FireClient(player, {
				kind = "Status",
				position = position,
				total = race.total,
				lap = math.clamp(human.tracker.completedLaps + 1, 1, laps),
				laps = laps,
				elapsed = now() - race.goTime,
			})
		end
	end
end

local queueTimer = 0
local function updateAll(dt: number)
	for race in races do
		updateRace(race, dt)
	end
	queueTimer += dt
	if queueTimer >= 0.5 then
		queueTimer = 0
		updateQueues()
	end
end

-- レース後の走り方の報告(ドリフト秒数・ニトロ回数・パーフェクトスタート)。1レース1回、上限つき
local function onRaceStats(player: Player, message: { [string]: any })
	local race = playerRace[player]
	local human = race and race.humans[player]
	if not race or not human or not human.finished or human.statsReported or not human.finishedAt then
		return
	end
	human.statsReported = true
	local duration = (human.finishedAt :: number) - race.goTime
	local drift = if type(message.drift) == "number" then math.clamp(message.drift, 0, duration) else 0
	local nitro = if type(message.nitro) == "number" then math.clamp(math.floor(message.nitro), 0, 30) else 0
	local done = {}
	for _, text in MissionService.Progress(player, "drift", math.floor(drift)) do
		table.insert(done, text)
	end
	for _, text in MissionService.Progress(player, "nitro", nitro) do
		table.insert(done, text)
	end
	if message.perfect == true then
		for _, text in MissionService.Progress(player, "perfect", 1) do
			table.insert(done, text)
		end
	end
	DataService.Changed(player)
	if #done > 0 then
		remote:FireClient(player, { kind = "Missions", completed = done })
	end
end

function RaceService.Start()
	local remotes = ReplicatedStorage:FindFirstChild("Remotes") or Instance.new("Folder")
	remotes.Name = "Remotes"
	remotes.Parent = ReplicatedStorage
	remote = Instance.new("RemoteEvent")
	remote.Name = "Race"
	remote.Parent = remotes

	remote.OnServerEvent:Connect(function(player, message)
		if typeof(message) ~= "table" then
			return
		end
		if message.kind == "Rematch" or (message.kind == "Queue" and message.mode == "solo") then
			-- ソロ(AIと)。走っている途中なら受け付けない
			if RaceService.IsRacing(player) then
				return
			end
			leaveQueue(player, true)
			RaceService.StartRace(player, false)
		elseif message.kind == "Queue" and message.mode == "multi" then
			joinQueue(player)
		elseif message.kind == "LeaveQueue" then
			leaveQueue(player, true)
		elseif message.kind == "RaceStats" then
			onRaceStats(player, message)
		end
	end)

	CarService.OnCarSpawned(function(player, _model)
		local data = DataService.Get(player)
		if data and data.flags.firstRaceDone ~= true then
			logFunnel(player, 1, "CarSpawned")
			task.wait(1.5) -- クライアントの準備を待つ
			if player.Parent then
				RaceService.StartRace(player, true)
			end
		end
	end)

	GlobalMatchmaking.Start({
		-- ほかのサーバーの人とマッチした: 待ち列から外し、移動することを知らせる
		onTeleporting = function(players)
			for _, player in players do
				leaveQueue(player, false)
				remote:FireClient(player, { kind = "Teleporting" })
			end
		end,
		-- 専用サーバーに全員そろった: マルチレースを始める
		onReservedRace = function(players, courseId)
			local course = Courses.List[courseId] or Courses.FirstRace
			-- データの読み込みが遅い人もいるので、全員の車が出るまで最大15秒待つ
			local deadline = os.clock() + 15
			while os.clock() < deadline do
				local ready = true
				for _, player in players do
					if player.Parent and not CarService.GetCar(player) then
						ready = false
					end
				end
				if ready then
					break
				end
				task.wait(0.5)
			end
			startRace(players, course, "multi")
		end,
	})

	RunService.PreSimulation:Connect(stepRaces)
	RunService.Heartbeat:Connect(updateAll)
	Players.PlayerRemoving:Connect(function(player)
		leaveQueue(player, false)
		detach(player)
	end)
end

return RaceService
