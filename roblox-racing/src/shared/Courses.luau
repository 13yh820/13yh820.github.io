--!strict
-- コースの定義と、ウェイポイント・スタート位置・進捗の計算。
-- コースは中心線(閉じた折れ線)で表し、壁・路面・スタートライン・グリッド・AIの走行ラインはすべてここから作る。
-- 進捗は「スタートラインから何stud進んだか」で表し、順位とAIの速度調整に使う。

local Courses = {}

local SPACING = 25 -- ウェイポイントの間隔(stud)

export type Course = {
	id: string,
	name: string,
	halfWidth: number, -- 道幅の半分
	laps: number,
	waypoints: { Vector3 }, -- 中心線(1番目がスタートライン)
	radii: { number }, -- 各ウェイポイントのカーブの半径(直線は大きな値)
	length: number,
}

-- ===== 中心線の作り方(x,z の数値で計算し、最後に Vector3 にする) =====

type Point = { x: number, z: number }

local function circle(cx: number, cz: number, r: number): { Point }
	local n = math.max(12, math.ceil(2 * math.pi * r / 10))
	local list = {}
	for i = 0, n - 1 do
		local t = i / n * math.pi * 2
		table.insert(list, { x = cx + math.cos(t) * r, z = cz + math.sin(t) * r })
	end
	return list
end

-- 角の丸い長方形(スタジアム型)。下側の直線の中央から +x 方向へ反時計回り
local function stadium(cx: number, cz: number, straight: number, r: number): { Point }
	local list = {}
	local half = straight / 2
	local function line(x1: number, z1: number, x2: number, z2: number)
		local d = math.sqrt((x2 - x1) ^ 2 + (z2 - z1) ^ 2)
		local n = math.max(1, math.ceil(d / 10))
		for i = 0, n - 1 do
			local t = i / n
			table.insert(list, { x = x1 + (x2 - x1) * t, z = z1 + (z2 - z1) * t })
		end
	end
	local function arc(ax: number, az: number, from: number, to: number)
		local n = math.ceil(math.abs(to - from) * r / 10)
		for i = 0, n - 1 do
			local t = from + (to - from) * i / n
			table.insert(list, { x = ax + math.cos(t) * r, z = az + math.sin(t) * r })
		end
	end
	line(cx, cz - r, cx + half, cz - r)
	arc(cx + half, cz, -math.pi / 2, math.pi / 2)
	line(cx + half, cz + r, cx - half, cz + r)
	arc(cx - half, cz, math.pi / 2, math.pi * 1.5)
	line(cx - half, cz - r, cx, cz - r)
	return list
end

-- 制御点を通る滑らかな閉曲線(Catmull-Rom)
local function spline(cx: number, cz: number, controls: { { number } }): { Point }
	local list = {}
	local n = #controls
	for i = 1, n do
		local p0 = controls[(i - 2) % n + 1]
		local p1 = controls[i]
		local p2 = controls[i % n + 1]
		local p3 = controls[(i + 1) % n + 1]
		local steps = 24
		for s = 0, steps - 1 do
			local t = s / steps
			local t2, t3 = t * t, t * t * t
			local function f(a: number, b: number, c: number, d: number): number
				return 0.5 * (2 * b + (-a + c) * t + (2 * a - 5 * b + 4 * c - d) * t2 + (-a + 3 * b - 3 * c + d) * t3)
			end
			table.insert(list, {
				x = cx + f(p0[1], p1[1], p2[1], p3[1]),
				z = cz + f(p0[2], p1[2], p2[2], p3[2]),
			})
		end
	end
	return list
end

-- 閉じた折れ線を等間隔に打ち直す
local function resample(points: { Point }, spacing: number): { Point }
	local n = #points
	local total = 0
	for i = 1, n do
		local a, b = points[i], points[i % n + 1]
		total += math.sqrt((b.x - a.x) ^ 2 + (b.z - a.z) ^ 2)
	end
	local count = math.max(8, math.floor(total / spacing + 0.5))
	local step = total / count
	local out = { { x = points[1].x, z = points[1].z } }
	local i, carried = 1, 0
	local target = step
	while #out < count do
		local a, b = points[i], points[i % n + 1]
		local seg = math.sqrt((b.x - a.x) ^ 2 + (b.z - a.z) ^ 2)
		if carried + seg >= target then
			local t = (target - carried) / seg
			table.insert(out, { x = a.x + (b.x - a.x) * t, z = a.z + (b.z - a.z) * t })
			target += step
		else
			carried += seg
			i += 1
		end
	end
	return out
end

-- 3点を通る円の半径(カーブのきつさ)
local function radiusAt(a: Point, b: Point, c: Point): number
	local ab = math.sqrt((b.x - a.x) ^ 2 + (b.z - a.z) ^ 2)
	local bc = math.sqrt((c.x - b.x) ^ 2 + (c.z - b.z) ^ 2)
	local ca = math.sqrt((a.x - c.x) ^ 2 + (a.z - c.z) ^ 2)
	local cross = math.abs((b.x - a.x) * (c.z - a.z) - (b.z - a.z) * (c.x - a.x))
	if cross < 1e-6 then
		return 1e6
	end
	return ab * bc * ca / (2 * cross)
end

local function build(id: string, name: string, halfWidth: number, laps: number, raw: { Point }): Course
	local points = resample(raw, SPACING)
	local n = #points
	local waypoints, radii = {}, {}
	local length = 0
	for i, p in points do
		waypoints[i] = Vector3.new(p.x, 0, p.z)
		local prev = points[(i - 2) % n + 1]
		local nextPoint = points[i % n + 1]
		-- 隣同士だけだと細かく揺れるので、2つ離れた点で測る
		local prev2 = points[(i - 3) % n + 1]
		local next2 = points[(i + 1) % n + 1]
		radii[i] = math.min(radiusAt(prev, p, nextPoint), radiusAt(prev2, p, next2))
		length += math.sqrt((nextPoint.x - p.x) ^ 2 + (nextPoint.z - p.z) ^ 2)
	end
	return {
		id = id,
		name = name,
		halfWidth = halfWidth,
		laps = laps,
		waypoints = waypoints,
		radii = radii,
		length = length,
	}
end

-- ===== コース一覧 =====
-- 位置は TestTrack の地面(4096 x 4096、原点中心)に収まるよう配置している

Courses.List = {
	-- D: 初戦とDクラス。ドリフトを覚える円形コース
	Oval = build("Oval", "ドリフトオーバル", 35, 3, circle(0, 400, 185)),
	-- C: 長い直線で最高速を感じるスタジアム型
	Stadium = build("Stadium", "スタジアムループ", 40, 3, stadium(950, 400, 520, 150)),
	-- B / A: カーブが続くテクニカルコース
	Technical = build("Technical", "テクニカルパーク", 32, 2, spline(-1000, 450, {
		{ -400, -250 }, { 0, -340 }, { 340, -280 }, { 480, -80 }, { 440, 140 },
		{ 450, 320 }, { 240, 430 }, { 10, 360 }, { -240, 430 }, { -470, 190 },
	})),
	-- S / SS: 高速の大きなサーキット
	Grand = build("Grand", "グランドサーキット", 44, 2, spline(0, -1500, {
		{ -850, -300 }, { 0, -380 }, { 850, -300 }, { 960, 0 }, { 840, 320 },
		{ 420, 390 }, { 140, 290 }, { -160, 390 }, { -840, 320 }, { -960, 0 },
	})),
}

Courses.Order = { "Oval", "Stadium", "Technical", "Grand" }

-- 車のクラスで走るコースを決める
Courses.ByClass = {
	D = "Oval",
	C = "Stadium",
	B = "Technical",
	A = "Technical",
	S = "Grand",
	SS = "Grand",
}

Courses.FirstRace = Courses.List.Oval

-- 順位ごとのコイン倍率(4台レース)
Courses.PlaceMultiplier = { 1.0, 0.7, 0.55, 0.4 }
Courses.FirstWinBonus = 500

function Courses.ForClass(class: string): Course
	return Courses.List[Courses.ByClass[class] or "Oval"]
end

-- 進行方向に対して右向きの水平ベクトル
local function rightAt(course: Course, i: number): Vector3
	local w = course.waypoints
	local n = #w
	local a = w[(i - 2) % n + 1]
	local b = w[i % n + 1]
	local tx, tz = b.X - a.X, b.Z - a.Z
	local len = math.sqrt(tx * tx + tz * tz)
	return Vector3.new(-tz / len, 0, tx / len)
end
Courses.RightAt = rightAt

-- 中心線から laneOffset だけ右(負なら左)にずらしたウェイポイント
function Courses.Waypoints(course: Course, laneOffset: number): { Vector3 }
	local list = {}
	for i, p in course.waypoints do
		local r = rightAt(course, i)
		list[i] = Vector3.new(p.X + r.X * laneOffset, 0, p.Z + r.Z * laneOffset)
	end
	return list
end

-- スタートグリッド。slot 1 が先頭。スタートラインの手前に左右交互に並ぶ
function Courses.GridCFrame(course: Course, slot: number): CFrame
	local w = course.waypoints
	local p1, p2 = w[1], w[2]
	local fx, fz = p2.X - p1.X, p2.Z - p1.Z
	local len = math.sqrt(fx * fx + fz * fz)
	fx, fz = fx / len, fz / len
	local right = rightAt(course, 1)
	local back = 7 + 11 * (slot - 1)
	local lane = if slot % 2 == 1 then -course.halfWidth * 0.4 else course.halfWidth * 0.4
	local position = Vector3.new(p1.X - fx * back + right.X * lane, 4, p1.Z - fz * back + right.Z * lane)
	return CFrame.lookAt(position, position + Vector3.new(fx, 0, fz))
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

local GRID_SEGMENTS = 3 -- グリッドはスタートラインの手前3区間(75stud)に収まる

function Courses.NewTracker(course: Course): Tracker
	local waypoints = course.waypoints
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
		index = #waypoints - GRID_SEGMENTS + 1,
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
	for _ = 1, 6 do
		local a = flat(points[tracker.index])
		local b = flat(points[tracker.index % n + 1])
		local segment = b - a
		local t = (p - a):Dot(segment) / segment:Dot(segment)
		if t > 1 then
			tracker.index = tracker.index % n + 1
			if tracker.index == 1 then
				tracker.completedLaps += 1
			end
		elseif t < 0 and not (tracker.completedLaps < 0 and tracker.index <= n - GRID_SEGMENTS + 1) then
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
