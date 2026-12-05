--!strict
-- サーバーをまたいだマッチング(マルチレース)。
--
-- 流れ:
--   1. マルチの待ち列に入ったプレイヤーを MemoryStore のコース別の列(SortedMap)にも登録する
--   2. どこかのサーバーが「そのコースのマッチ係」のロックを取り、列の先頭から最大4人を取り出す。
--      2人以上いれば専用サーバーを予約し(ReserveServer)、各プレイヤーに「行き先」を書き込む
--   3. 各サーバーは自分の待ち列のプレイヤー宛ての行き先を見つけたら、同じ行き先の人をまとめてテレポートする
--   4. 専用サーバーでは、テレポートデータ(コースと参加者)を見て、全員そろうか20秒たったらレースを始める
--
-- Studio ではテレポートができないので無効(同じサーバー内のマッチングだけになる)。
-- MemoryStore が使えないときも無効になり、同じサーバー内のマッチングだけで動く。

local MemoryStoreService = game:GetService("MemoryStoreService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TeleportService = game:GetService("TeleportService")

local QUEUE_TTL = 60 -- 待ち列の登録の有効期限(待っている間は更新し続ける)
local ASSIGN_TTL = 120
local LOCK_TTL = 6
local MATCH_INTERVAL = 3
local POLL_INTERVAL = 2
local REFRESH_INTERVAL = 15
local MAX_PLAYERS = 4
local ARRIVAL_WAIT = 20 -- 専用サーバーで全員の到着を待つ最大秒数

local GlobalMatchmaking = {}

type Waiting = { courseId: string, refreshedAt: number }
local waiting: { [Player]: Waiting } = {}
local enabled = false
local assignMap: MemoryStoreHashMap
local lockMap: MemoryStoreHashMap

-- 行き先が見つかったときに呼ぶ(RaceService が待ち列から外して画面に知らせる)
local onTeleporting: ((players: { Player }) -> ())? = nil
-- 専用サーバーでレースを始めるときに呼ぶ
local onReservedRace: ((players: { Player }, courseId: string) -> ())? = nil

local function queueMap(courseId: string): MemoryStoreSortedMap
	return MemoryStoreService:GetSortedMap("MMQueue_" .. courseId)
end

function GlobalMatchmaking.IsEnabled(): boolean
	return enabled
end

function GlobalMatchmaking.Enqueue(player: Player, courseId: string)
	if not enabled then
		return
	end
	waiting[player] = { courseId = courseId, refreshedAt = 0 }
end

function GlobalMatchmaking.Dequeue(player: Player)
	local entry = waiting[player]
	waiting[player] = nil
	if not enabled or not entry then
		return
	end
	task.spawn(function()
		pcall(function()
			queueMap(entry.courseId):RemoveAsync(tostring(player.UserId))
		end)
	end)
end

-- 待っているプレイヤーの登録を定期的に更新する(期限切れで列から消えないように)
local function refreshQueue()
	local now = os.time()
	for player, entry in waiting do
		if now - entry.refreshedAt >= REFRESH_INTERVAL then
			entry.refreshedAt = now
			pcall(function()
				queueMap(entry.courseId):SetAsync(tostring(player.UserId), { job = game.JobId, t = now }, QUEUE_TTL, now)
			end)
		end
	end
end

-- そのコースのマッチ係のロックを取る(同時に2つのサーバーが同じ人を取り出さないように)
local function acquireLock(courseId: string): boolean
	local ok, got = pcall(function()
		local result = lockMap:UpdateAsync(courseId, function(old)
			local now = os.time()
			if old and old.job ~= game.JobId and old.expires > now then
				return nil
			end
			return { job = game.JobId, expires = now + LOCK_TTL }
		end, LOCK_TTL + 4)
		return result ~= nil and result.job == game.JobId
	end)
	return ok and got == true
end

local function matchCourse(courseId: string)
	if not acquireLock(courseId) then
		return
	end
	local map = queueMap(courseId)
	local ok, entries = pcall(function()
		return map:GetRangeAsync(Enum.SortDirection.Ascending, MAX_PLAYERS)
	end)
	if not ok or not entries or #entries < 2 then
		return
	end
	local okReserve, accessCode = pcall(function()
		return TeleportService:ReserveServer(game.PlaceId)
	end)
	if not okReserve then
		warn("[Matchmaking] 専用サーバーを予約できませんでした: " .. tostring(accessCode))
		return
	end
	local userIds = {}
	for _, entry in entries do
		table.insert(userIds, tonumber(entry.key))
	end
	for _, entry in entries do
		pcall(function()
			map:RemoveAsync(entry.key)
			assignMap:SetAsync(entry.key, { access = accessCode, course = courseId, users = userIds }, ASSIGN_TTL)
		end)
	end
end

-- 自分のサーバーで待っている人宛ての行き先を探し、見つかったらまとめてテレポートする
local function pollAssignments()
	local groups: { [string]: { players: { Player }, course: string, users: { number } } } = {}
	for player in waiting do
		local ok, assignment = pcall(function()
			return assignMap:GetAsync(tostring(player.UserId))
		end)
		if ok and assignment then
			pcall(function()
				assignMap:RemoveAsync(tostring(player.UserId))
				-- 待ち列の更新で入り直していたら消しておく(二重にマッチされないように)
				queueMap(assignment.course):RemoveAsync(tostring(player.UserId))
			end)
			local group = groups[assignment.access]
			if not group then
				group = { players = {}, course = assignment.course, users = assignment.users }
				groups[assignment.access] = group
			end
			table.insert(group.players, player)
		end
	end
	for accessCode, group in groups do
		for _, player in group.players do
			waiting[player] = nil
		end
		if onTeleporting then
			onTeleporting(group.players)
		end
		local options = Instance.new("TeleportOptions")
		options.ReservedServerAccessCode = accessCode
		options:SetTeleportData({ mode = "multi", course = group.course, users = group.users })
		local ok, err = pcall(function()
			TeleportService:TeleportAsync(game.PlaceId, group.players, options)
		end)
		if not ok then
			warn("[Matchmaking] テレポートに失敗しました: " .. tostring(err))
		end
	end
end

-- 専用サーバー側: テレポートで来た人を集めて、そろったらレースを始める
local function startArrivalWatcher()
	local expected: { [number]: boolean } = {}
	local arrived: { Player } = {}
	local courseId: string? = nil
	local firstArrival: number? = nil
	local started = false

	local function onPlayerAdded(player: Player)
		local joinData = player:GetJoinData()
		local data = joinData and joinData.TeleportData
		if type(data) ~= "table" or data.mode ~= "multi" or type(data.course) ~= "string" then
			return
		end
		courseId = courseId or data.course
		if type(data.users) == "table" then
			for _, id in data.users do
				if type(id) == "number" then
					expected[id] = true
				end
			end
		end
		table.insert(arrived, player)
		firstArrival = firstArrival or os.clock()
	end
	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, p in Players:GetPlayers() do
		onPlayerAdded(p)
	end

	task.spawn(function()
		while not started do
			task.wait(1)
			if not firstArrival or not courseId then
				continue
			end
			local present = {}
			for _, p in arrived do
				if p.Parent then
					table.insert(present, p)
				end
			end
			local everyone = true
			for id in expected do
				if not Players:GetPlayerByUserId(id) then
					everyone = false
				end
			end
			if #present > 0 and (everyone or os.clock() - (firstArrival :: number) > ARRIVAL_WAIT) then
				started = true
				-- 車が出るまで少し待ってから
				task.wait(3)
				if onReservedRace then
					onReservedRace(present, courseId :: string)
				end
			end
		end
	end)
end

function GlobalMatchmaking.Start(callbacks: {
	onTeleporting: (players: { Player }) -> (),
	onReservedRace: (players: { Player }, courseId: string) -> (),
})
	onTeleporting = callbacks.onTeleporting
	onReservedRace = callbacks.onReservedRace

	-- 専用サーバー(予約されたサーバー)なら、到着を待ってレースを始める
	if game.PrivateServerId ~= "" and game.PrivateServerOwnerId == 0 then
		startArrivalWatcher()
	end

	if RunService:IsStudio() then
		return -- Studio ではテレポートできない
	end
	local ok = pcall(function()
		assignMap = MemoryStoreService:GetHashMap("MMAssign")
		lockMap = MemoryStoreService:GetHashMap("MMLock")
	end)
	if not ok then
		warn("[Matchmaking] MemoryStore を使えないため、サーバーをまたいだマッチングは無効です")
		return
	end
	enabled = true

	Players.PlayerRemoving:Connect(function(player)
		GlobalMatchmaking.Dequeue(player)
	end)

	task.spawn(function()
		local matchTimer, pollTimer = 0, 0
		while true do
			task.wait(1)
			refreshQueue()
			pollTimer += 1
			if pollTimer >= POLL_INTERVAL and next(waiting) then
				pollTimer = 0
				pollAssignments()
			end
			matchTimer += 1
			if matchTimer >= MATCH_INTERVAL then
				matchTimer = 0
				-- 自分のサーバーに待っている人がいるコースだけマッチを試す
				local courses: { [string]: boolean } = {}
				for _, entry in waiting do
					courses[entry.courseId] = true
				end
				for courseId in courses do
					matchCourse(courseId)
				end
			end
		end
	end)
end

return GlobalMatchmaking
