--!strict
-- コースの定義と、ウェイポイント・スタート位置・進捗の計算。
-- 進捗は「スタートラインから何stud進んだか」で表し、順位とAIの速度調整に使う。

local Courses = {}

export type Course = {
	id: string,
	center: Vector3,
	radius: number, -- コースの中心線の半径
	halfWidth: number, -- 道幅の半分
	laps: number,
	points: number, -- ウェイポイントの数
	reward: number, -- 1位のコイン(バランス表のレース報酬)
}

-- 初戦: テストコースの円形コースを反時計回りに3周(約45秒)
Courses.FirstRace = {
	id = "FirstRace",
	center = Vector3.new(0, 0, 400),
	radius = 185,
	halfWidth = 35,
	laps = 3,
	points = 36,
	reward = 80, -- Dクラスのレース報酬
} :: Course

-- 順位ごとのコイン倍率(4台レース)
Courses.PlaceMultiplier = { 1.0, 0.7, 0.55, 0.4 }
Courses.FirstWinBonus = 500

-- 中心線から laneOffset だけ外側(負なら内側)にずらしたウェイポイント
function Courses.Waypoints(course: Course, laneOffset: number): { Vector3 }
	local list = {}
	local r = course.radius + laneOffset
	for i = 1, course.points do
		local theta = (i - 1) / course.points * math.pi * 2
		list[i] = course.center + Vector3.new(math.cos(theta) * r, 0, math.sin(theta) * r)
	end
	return list
end

-- スタートグリッド。slot 1 が先頭。スタートラインのすぐ手前に左右交互に並ぶ
function Courses.GridCFrame(course: Course, slot: number): CFrame
	local lane = if slot % 2 == 1 then -14 else 14
	local theta = -(0.04 + 0.075 * (slot - 1))
	local r = course.radius + lane
	local position = course.center + Vector3.new(math.cos(theta) * r, 4, math.sin(theta) * r)
	local tangent = Vector3.new(-math.sin(theta), 0, math.cos(theta))
	return CFrame.lookAt(position, position + tangent)
end

-- 進捗の追跡(閉じたコース)。最後に通過したウェイポイントから次の区間へ射影する
export type Tracker = {
	waypoints: { Vector3 },
	cumulative: { number },
	length: number,
	index: number, -- 今いる区間の始点
	completedLaps: number, -- グリッドはスタートラインの手前なので -1 から始まる
	progress: number,
}

function Courses.NewTracker(course: Course): Tracker
	local waypoints = Courses.Waypoints(course, 0)
	local cumulative = {}
	local total = 0
	for i = 1, #waypoints do
		cumulative[i] = total
		local nextPoint = waypoints[i % #waypoints + 1]
		total += (nextPoint - waypoints[i]).Magnitude
	end
	return {
		waypoints = waypoints,
		cumulative = cumulative,
		length = total,
		-- グリッドはスタートラインの手前2区間に収まるので、その手前から追い始める
		index = #waypoints - 2,
		completedLaps = -1,
		progress = 0,
	}
end

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

function Courses.UpdateTracker(tracker: Tracker, position: Vector3): number
	local points = tracker.waypoints
	local n = #points
	local p = flat(position)
	-- 1フレームで複数区間を進むこともあるので数回まで繰り返す
	for _ = 1, 4 do
		local a = flat(points[tracker.index])
		local b = flat(points[tracker.index % n + 1])
		local segment = b - a
		local t = (p - a):Dot(segment) / segment:Dot(segment)
		if t > 1 then
			tracker.index = tracker.index % n + 1
			if tracker.index == 1 then
				tracker.completedLaps += 1
			end
		elseif t < 0 and not (tracker.completedLaps < 0 and tracker.index <= n - 2) then
			-- 逆走したら区間を戻す(スタート前のグリッドより後ろには戻さない)
			if tracker.index == 1 then
				tracker.completedLaps -= 1
				tracker.index = n
			else
				tracker.index -= 1
			end
		else
			local clamped = math.clamp(t, 0, 1)
			tracker.progress = tracker.completedLaps * tracker.length
				+ tracker.cumulative[tracker.index]
				+ clamped * segment.Magnitude
			return tracker.progress
		end
	end
	return tracker.progress
end

return Courses
