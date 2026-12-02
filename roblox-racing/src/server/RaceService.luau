--!strict
-- レースの進行(グリッド → カウントダウン → レース → 結果)を管理する。
--
-- 初戦(オンボーディング)の演出:
--   - プレイヤーは最後尾(4番グリッド)からスタート。前の車を抜いていく体験を作る
--   - 先頭のAI(リーダー)は残り2割まではプレイヤーの少し前を走り、最後に少しペースを落とす
--     → 最終周で抜けて「ギリギリで勝てた」になる
--   - 他の2台はプレイヤーの少し後ろを走る。プレイヤーが大きく遅れたら全員が待つ
-- 2戦目以降(scripted = false)は速度調整を弱めて、普通に競える状態にする。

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
local VehicleController = require(Shared:WaitForChild("VehicleController"))
local CarBuilder = require(script.Parent:WaitForChild("CarBuilder"))
local CarService = require(script.Parent:WaitForChild("CarService"))
local AiDriver = require(script.Parent:WaitForChild("AiDriver"))

local COUNTDOWN_SECONDS = 4
local STATUS_INTERVAL = 0.2
local CLEANUP_DELAY = 6
local AI_NAMES = { "Rival", "Blitz", "Comet" }
local AI_COLORS = { Color3.fromRGB(60, 130, 240), Color3.fromRGB(250, 200, 40), Color3.fromRGB(80, 200, 120) }

type AiRacer = {
	model: Model,
	controller: VehicleController.VehicleController,
	driver: AiDriver.AiDriver,
	tracker: Courses.Tracker,
	role: "leader" | "pack",
	packGap: number,
	finished: boolean,
}

type Race = {
	player: Player,
	course: Courses.Course,
	scripted: boolean,
	state: "countdown" | "racing" | "finished",
	goTime: number,
	playerTracker: Courses.Tracker,
	ais: { AiRacer },
	statusTimer: number,
	stats: CarConfig.Stats,
	lastLaps: number, -- 前回見たときの完了周回数(ラップの区切りを見つけるため)
	lapStart: number?,
	bestLap: number?, -- 秒
	finishedAt: number?,
	statsReported: boolean,
}

local RaceService = {}
local races: { [Player]: Race } = {}
local remote: RemoteEvent

local function logFunnel(player: Player, step: number, name: string)
	pcall(function()
		AnalyticsService:LogOnboardingFunnelStepEvent(player, step, name)
	end)
end

local function now(): number
	return workspace:GetServerTimeNow()
end

local function destroyRace(race: Race)
	for _, ai in race.ais do
		ai.model:Destroy()
	end
	table.clear(race.ais)
	if races[race.player] == race then
		races[race.player] = nil
	end
end

local function spawnAi(race: Race, slot: number, index: number, stats: CarConfig.Stats): AiRacer
	local course = race.course
	local model, chassis = CarBuilder.Build({
		name = "AI_" .. AI_NAMES[index] .. "_" .. race.player.UserId,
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
	CarService.SetGhost(chassis, 5)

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

-- プレイヤーとの差(stud)から、AIの速度上限を決める
local function rubberBand(race: Race, ai: AiRacer, playerProgress: number): number
	local gap = ai.tracker.progress - playerProgress
	local total = race.course.laps * race.playerTracker.length
	local fraction = playerProgress / total

	if not race.scripted then
		-- 通常のレース: 大きく離れたときだけ少し調整する
		return math.clamp(1 - gap / 600, 0.9, 1.04)
	end

	if ai.role == "leader" then
		if fraction >= 0.8 and gap > -150 and gap < 200 then
			return 0.86 -- 最終盤はペースを落として抜かせる
		end
		return math.clamp(1 - (gap - 25) / 200, 0.6, 1.02)
	end
	return math.clamp(0.97 - (gap - ai.packGap) / 150, 0.6, 0.97)
end

local function finishRace(race: Race, raceTime: number)
	race.state = "finished"
	local player = race.player
	local position = 1
	for _, ai in race.ais do
		if ai.finished then
			position += 1
		end
	end

	local data = DataService.Get(player)
	if not data then
		destroyRace(race)
		return
	end

	-- 報酬はいま乗っている車のクラスで決まる(バランス表のレース報酬 × 順位倍率)
	local car = CarService.GetCar(player)
	local carDef = CarConfig.Cars[(car and car:GetAttribute("CarId") :: string?) or CarConfig.DefaultCarId]
		or CarConfig.Cars[CarConfig.DefaultCarId]
	local classInfo = Balance.Classes[carDef.class]
	local firstWin = position == 1 and data.flags.hasWon ~= true
	-- パスやブーストの倍率(初勝利ボーナスには掛けない)
	local coinMult, blueprintMult, bonusNotes = MonetizationService.RewardMultipliers(player, data)
	local coins = math.floor(classInfo.raceReward * Courses.PlaceMultiplier[position] * coinMult + 0.5)
	if firstWin then
		coins += Courses.FirstWinBonus
		data.flags.hasWon = true
	end
	local blueprints = (Balance.BlueprintsByPlace[position] or 0) * blueprintMult

	data.coins += coins
	data.blueprints[carDef.class] = (data.blueprints[carDef.class] or 0) + blueprints
	data.stats.races += 1
	if position == 1 then
		data.stats.wins += 1
	end

	if race.scripted then
		data.flags.firstRaceDone = true
		logFunnel(player, 3, "FirstRaceFinished")
		if position == 1 then
			logFunnel(player, 4, "FirstRaceWon")
		end
	end
	-- デイリーミッション
	local missionsDone = {}
	for _, text in MissionService.Progress(player, "races", 1) do
		table.insert(missionsDone, text)
	end
	if position == 1 then
		for _, text in MissionService.Progress(player, "wins", 1) do
			table.insert(missionsDone, text)
		end
	end
	if position <= 3 then
		for _, text in MissionService.Progress(player, "podiums", 1) do
			table.insert(missionsDone, text)
		end
	end

	-- ベストラップ(自己ベストとランキング)
	local bestLap = race.bestLap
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
	race.finishedAt = now()
	DataService.Changed(player)

	remote:FireClient(player, {
		kind = "Finish",
		bestLap = bestLap,
		newRecord = newRecord,
		courseName = race.course.name,
		missionsDone = missionsDone,
		position = position,
		total = #race.ais + 1,
		time = raceTime,
		coins = coins,
		blueprints = blueprints,
		firstWin = firstWin,
		firstRace = race.scripted,
		bonusText = if #bonusNotes > 0 then table.concat(bonusNotes, "・") .. " 適用中" else nil,
		totalCoins = data.coins,
	})

	task.delay(CLEANUP_DELAY, function()
		destroyRace(race)
	end)
end

-- カウントダウン中かレース中か(結果表示中は含まない)
function RaceService.IsRacing(player: Player): boolean
	local race = races[player]
	return race ~= nil and race.state ~= "finished"
end

function RaceService.StartRace(player: Player, scripted: boolean)
	local existing = races[player]
	if existing then
		destroyRace(existing)
	end
	local car = CarService.GetCar(player)
	if not car then
		return
	end

	-- 初戦はオーバル。それ以降は乗っている車のクラスに合ったコース
	local carDef = CarConfig.Cars[car:GetAttribute("CarId") :: string] or CarConfig.Cars[CarConfig.DefaultCarId]
	local course = if scripted then Courses.FirstRace else Courses.ForClass(carDef.class)
	local race: Race = {
		player = player,
		course = course,
		scripted = scripted,
		state = "countdown",
		goTime = now() + COUNTDOWN_SECONDS + 0.5,
		playerTracker = Courses.NewTracker(course),
		ais = {},
		statusTimer = 0,
		stats = {
			speed = car:GetAttribute("Speed") :: number,
			accel = car:GetAttribute("Accel") :: number,
			handling = car:GetAttribute("Handling") :: number,
			nitro = car:GetAttribute("Nitro") :: number,
		},
		lastLaps = -1,
		lapStart = nil,
		bestLap = nil,
		finishedAt = nil,
		statsReported = false,
	}
	races[player] = race

	-- AIはプレイヤーと同じ車の性能。初戦の差は速度の上限だけで作る
	local stats = race.stats
	for i = 1, 3 do
		table.insert(race.ais, spawnAi(race, i, i, stats))
	end
	CarService.Teleport(player, Courses.GridCFrame(course, 4))
	CarService.SetGhost(car.PrimaryPart :: BasePart, COUNTDOWN_SECONDS + 4)

	remote:FireClient(player, {
		kind = "Countdown",
		goTime = race.goTime,
		laps = course.laps,
		courseName = course.name,
		scripted = scripted,
	})
	if scripted then
		logFunnel(player, 2, "FirstRaceCountdown")
	end
end

local function stepRaces(dt: number)
	for _, race in races do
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

local function updateRaces(dt: number)
	for player, race in races do
		local car = CarService.GetCar(player)
		if not car or not car.PrimaryPart or not player.Parent then
			destroyRace(race)
			continue
		end

		if race.state == "countdown" and now() >= race.goTime then
			race.state = "racing"
		end
		if race.state ~= "racing" then
			continue
		end

		local playerProgress = Courses.UpdateTracker(race.playerTracker, car.PrimaryPart.Position)
		local laps = race.course.laps
		for _, ai in race.ais do
			if not ai.model.Parent or not ai.model.PrimaryPart then
				continue
			end
			Courses.UpdateTracker(ai.tracker, (ai.model.PrimaryPart :: BasePart).Position)
			if not ai.finished and ai.tracker.completedLaps >= laps then
				ai.finished = true
			end
			ai.driver.speedFactor = rubberBand(race, ai, playerProgress)
		end

		-- ラップの区切り(スタートラインを越えた瞬間)でラップタイムを測る
		local completed = race.playerTracker.completedLaps
		if completed > race.lastLaps then
			local t = now()
			if race.lastLaps >= 0 and race.lapStart then
				local lap = t - race.lapStart
				local maxSpeed = CarConfig.MaxPlausibleSpeed(race.stats)
				if LeaderboardService.IsPlausible(race.course, lap, maxSpeed) then
					race.bestLap = if race.bestLap then math.min(race.bestLap, lap) else lap
				end
			end
			race.lapStart = t
			race.lastLaps = completed
		end

		if race.playerTracker.completedLaps >= laps then
			finishRace(race, now() - race.goTime)
			continue
		end

		race.statusTimer += dt
		if race.statusTimer >= STATUS_INTERVAL then
			race.statusTimer = 0
			local position = 1
			for _, ai in race.ais do
				if ai.finished or ai.tracker.progress > playerProgress then
					position += 1
				end
			end
			remote:FireClient(player, {
				kind = "Status",
				position = position,
				total = #race.ais + 1,
				lap = math.clamp(race.playerTracker.completedLaps + 1, 1, laps),
				laps = laps,
				elapsed = now() - race.goTime,
			})
		end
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
		-- 結果画面の「もう一度走る」
		if message.kind == "Rematch" then
			local race = races[player]
			if race and race.state ~= "finished" then
				return
			end
			RaceService.StartRace(player, false)
		elseif message.kind == "RaceStats" then
			-- レース後の走り方の報告(ドリフト秒数・ニトロ回数・パーフェクトスタート)。1レース1回、上限つき
			local race = races[player]
			if not race or race.state ~= "finished" or race.statsReported or not race.finishedAt then
				return
			end
			race.statsReported = true
			local duration = race.finishedAt - race.goTime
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

	RunService.PreSimulation:Connect(stepRaces)
	RunService.Heartbeat:Connect(updateRaces)
	Players.PlayerRemoving:Connect(function(player)
		local race = races[player]
		if race then
			destroyRace(race)
		end
	end)
end

return RaceService
