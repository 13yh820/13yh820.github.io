--!strict
-- ベストラップのランキング。コースごとに「今週」(月曜0時・日本時間で切り替え)と「歴代」を記録し、
-- スタート地点の看板に今週のトップ10を表示する(全プレイヤーに見える)。
--
-- - 記録は OrderedDataStore(値はミリ秒。小さいほど上位)
-- - 送るのはレースごとに1回(そのレースのベストラップ)。自己ベストより遅ければ書き換えない
-- - ありえない速さのラップ(コース長 ÷ 理論上の最高速より速い)は受け付けない
-- - 本番のマップに "Leaderboards" フォルダがあり、コースIDと同じ名前のパーツがあればそこに表示する。無ければ作る

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Courses = require(Shared:WaitForChild("Courses"))
local Missions = require(Shared:WaitForChild("Missions"))

local REFRESH_INTERVAL = 60
local TOP_COUNT = 10

local LeaderboardService = {}

local names: { [number]: string } = {}
local boards: { [string]: { title: TextLabel, rows: { TextLabel } } } = {}
local available = true

local function weeklyStore(courseId: string): OrderedDataStore
	return DataStoreService:GetOrderedDataStore(("WeeklyLap_%s_%d"):format(courseId, Missions.Week()))
end

local function allTimeStore(courseId: string): OrderedDataStore
	return DataStoreService:GetOrderedDataStore("BestLap_" .. courseId)
end

local function formatMs(ms: number): string
	local seconds = ms / 1000
	local m = math.floor(seconds / 60)
	return ("%d:%05.2f"):format(m, seconds - m * 60)
end

local function nameOf(userId: number): string
	local cached = names[userId]
	if cached then
		return cached
	end
	local player = Players:GetPlayerByUserId(userId)
	local name = if player then player.Name else nil
	if not name then
		local ok, result = pcall(function()
			return Players:GetNameFromUserIdAsync(userId)
		end)
		name = if ok then result else "???"
	end
	names[userId] = name :: string
	return name :: string
end

-- ありえない速さでないか(理論上の最高速で走っても出せないタイムは弾く)
function LeaderboardService.IsPlausible(course: Courses.Course, lapSeconds: number, maxSpeed: number): boolean
	return lapSeconds >= course.length / maxSpeed
end

-- レースのベストラップを送る。週間・歴代とも、前の記録より速いときだけ書き換える
function LeaderboardService.Submit(player: Player, courseId: string, ms: number)
	if not available then
		return
	end
	local value = math.floor(ms)
	local key = tostring(player.UserId)
	task.spawn(function()
		for _, store in { weeklyStore(courseId), allTimeStore(courseId) } do
			local ok, err = pcall(function()
				store:UpdateAsync(key, function(old)
					if old ~= nil and old <= value then
						return nil -- 前の記録のほうが速い
					end
					return value
				end)
			end)
			if not ok then
				warn("[Leaderboard] 記録の送信に失敗: " .. tostring(err))
			end
		end
	end)
end

local function buildBoard(course: Courses.Course, index: number): (TextLabel, { TextLabel })
	local folder = workspace:FindFirstChild("Leaderboards")
	local part = folder and folder:FindFirstChild(course.id) :: BasePart?
	if not part then
		if not folder then
			folder = Instance.new("Folder")
			folder.Name = "Leaderboards"
			folder.Parent = workspace
		end
		-- スタート地点の前(z = -40)に横に並べ、出現位置の方を向ける
		local x = (index - (#Courses.Order + 1) / 2) * 34
		local board = Instance.new("Part")
		board.Name = course.id
		board.Anchored = true
		board.Size = Vector3.new(30, 22, 1)
		board.CFrame = CFrame.lookAt(Vector3.new(x, 13, -45), Vector3.new(x, 13, 0))
		board.Color = Color3.fromRGB(18, 20, 28)
		board.Material = Enum.Material.SmoothPlastic
		board.Parent = folder
		part = board
	end

	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.PixelsPerStud = 25
	gui.Parent = part
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0.01, 0)
	layout.Parent = gui

	local function row(textSize: number, color: Color3): TextLabel
		local l = Instance.new("TextLabel")
		l.BackgroundTransparency = 1
		l.Size = UDim2.fromScale(1, textSize)
		l.Font = Enum.Font.GothamBold
		l.TextScaled = true
		l.TextColor3 = color
		l.Text = ""
		l.Parent = gui
		return l
	end
	local title = row(0.13, Color3.fromRGB(255, 210, 70))
	title.Font = Enum.Font.GothamBlack
	local rows = {}
	for _ = 1, TOP_COUNT do
		table.insert(rows, row(0.075, Color3.new(1, 1, 1)))
	end
	return title, rows
end

local function refresh(course: Courses.Course)
	local board = boards[course.id]
	if not board then
		return
	end
	board.title.Text = ("今週のベストラップ  %s"):format(course.name)
	if not available then
		board.rows[1].Text = "ランキングは公開サーバーで表示されます"
		return
	end
	local ok, pages = pcall(function()
		return weeklyStore(course.id):GetSortedAsync(true, TOP_COUNT)
	end)
	if not ok then
		board.rows[1].Text = "ランキングを読み込めませんでした"
		return
	end
	local entries = (pages :: DataStorePages):GetCurrentPage()
	for i = 1, TOP_COUNT do
		local entry = entries[i]
		if entry then
			local userId = tonumber(entry.key) or 0
			board.rows[i].Text = ("%d. %s  %s"):format(i, nameOf(userId), formatMs(entry.value))
		else
			board.rows[i].Text = if i == 1 then "まだ記録がありません。一番乗りを狙おう!" else ""
		end
	end
end

function LeaderboardService.Start()
	for index, id in Courses.Order do
		local course = Courses.List[id]
		local title, rows = buildBoard(course, index)
		boards[id] = { title = title, rows = rows }
	end

	-- 使えるかの確認は待ち時間がかかるので、車の出現を止めないよう別スレッドで
	task.spawn(function()
		local ok = pcall(function()
			DataStoreService:GetOrderedDataStore("BestLap_Probe"):GetSortedAsync(true, 1)
		end)
		available = ok
		if not ok then
			warn("[Leaderboard] OrderedDataStore を使えないため、ランキングは表示しません(Studioでは API アクセスを有効にすると使えます)")
		end
		while true do
			for _, id in Courses.Order do
				refresh(Courses.List[id])
				task.wait(1)
			end
			task.wait(REFRESH_INTERVAL)
		end
	end)
end

return LeaderboardService
