-- Events
-- 期間限定のゲーム内イベント。
--
-- SCHEDULE に開催期間を書いておくと、その期間だけ自動で始まり、自動で終わる（日本時間）。
-- イベント中は:
--   ・廊下に飾りがつく（全部の階で同じなので、異変ではない）
--   ・そのイベントだけの異変が出る（Anomalies.luau で event = "イベントID" を付けたもの）
--   ・期間中の目標を達成すると、お守りがもらえる（1回だけ）
--   ・デイリーミッションを3つ達成したときのお守りが dailyBonus 個ふえる
--
-- 進み具合は PlayerData の events に保存: { winter = { progress = 12, rewarded = false } }
-- クライアントへ: remote の属性 "Event"（開催中・次回のイベント）、player の属性 "EventProgress"

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")

local Builder = require(script.Parent.HallwayBuilder)
local PlayerData = require(script.Parent.PlayerData)
local Achievements = require(script.Parent.Achievements)

local Events = {}

-- Studio で試すとき：イベントIDを入れると、日付に関係なく開催中になる（公開前に "" に戻す）
Events.FORCE = ""

local JST = 9 * 3600

-- 開催予定。start と finish は日本時間の日付（finish の日の23:59まで）。
-- goal.event は GameServer から届く出来事の名前（find / normal / floor / clear / clearNoCharm）
Events.SCHEDULE = {
	{
		id = "winter",
		name = "冬の団地",
		desc = "団地に雪が降っています。この時期だけの異変が紛れ込んでいるようです。",
		start = "2026-12-20",
		finish = "2027-01-07",
		color = { 150, 200, 255 },
		decoration = "snow",
		goal = { event = "find", target = 20, text = "期間中に異変を20回見つける" },
		rewardCharms = 3,
		dailyBonus = 1,
	},
	-- 例：新しいイベントを足すときは、この形で1つ書く
	-- {
	-- 	id = "summer",
	-- 	name = "夏の夜",
	-- 	desc = "説明",
	-- 	start = "2027-08-08",
	-- 	finish = "2027-08-20",
	-- 	color = { 255, 170, 90 },
	-- 	decoration = nil,
	-- 	goal = { event = "clear", target = 3, text = "期間中に3回クリアする" },
	-- 	rewardCharms = 3,
	-- 	dailyBonus = 0,
	-- },
}

-- "2026-12-20" → その日の日本時間0時（Unix時間）
local function parseDate(s: string): number
	local y, m, d = s:match("^(%d+)-(%d+)-(%d+)$")
	assert(y, "日付は 2026-12-20 の形で書いてください: " .. tostring(s))
	return DateTime.fromUniversalTime(tonumber(y), tonumber(m), tonumber(d)).UnixTimestamp - JST
end

for _, e in ipairs(Events.SCHEDULE) do
	e.startsAt = parseDate(e.start)
	e.endsAt = parseDate(e.finish) + 86400
end

local remote: RemoteEvent? = nil

-- 開催中のイベント（なければ nil）
function Events.active()
	local now = os.time()
	for _, e in ipairs(Events.SCHEDULE) do
		if e.id == Events.FORCE or (now >= e.startsAt and now < e.endsAt) then
			return e
		end
	end
	return nil
end

function Events.isActive(id: string): boolean
	local e = Events.active()
	return e ~= nil and e.id == id
end

-- デイリーミッションに上乗せするお守りの数
function Events.dailyBonus(): number
	local e = Events.active()
	return if e then e.dailyBonus or 0 else 0
end

-- 次に始まるイベント（開催中のものを除く）
local function upcoming()
	local now = os.time()
	local best = nil
	for _, e in ipairs(Events.SCHEDULE) do
		if e.startsAt > now and (not best or e.startsAt < best.startsAt) then
			best = e
		end
	end
	return best
end

---------------------------------------------------------------- 飾り
-- 腰壁の外側（＝廊下の外）に雪を降らせる。どの階でも同じ見た目。
local function addSnow(model: Model, inside: boolean)
	local builder = Builder
	local L = builder.LENGTH
	local pos = if inside then Vector3.new(0, builder.HEIGHT - 0.6, L / 2) else Vector3.new(16, builder.HEIGHT + 6, L / 2)
	local size = if inside then Vector3.new(builder.WIDTH - 1, 0.2, L - 4) else Vector3.new(18, 0.2, L + 40)
	local p = Instance.new("Part")
	p.Name = if inside then "SnowInside" else "SnowOutside"
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Transparency = 1
	p.Size = size
	p.CFrame = CFrame.new(builder.toWorld(pos))
	local snow = Instance.new("ParticleEmitter")
	snow.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	snow.Color = ColorSequence.new(Color3.fromRGB(240, 245, 255))
	snow.LightEmission = 0.3
	snow.Size = NumberSequence.new(0.18)
	snow.Transparency = NumberSequence.new(0.15)
	snow.Lifetime = NumberRange.new(5, 7)
	snow.Rate = if inside then 60 else 160
	snow.Speed = NumberRange.new(3, 5)
	snow.SpreadAngle = Vector2.new(12, 12)
	snow.Acceleration = Vector3.new(0.4, 0, 0)
	snow.EmissionDirection = Enum.NormalId.Bottom
	snow.Parent = p
	p.Parent = model
	return p
end
Events.addSnow = addSnow

-- 廊下を作った直後に呼ぶ
function Events.decorate(model: Model)
	local e = Events.active()
	if not e then
		return
	end
	if e.decoration == "snow" then
		addSnow(model, false)
	end
end

---------------------------------------------------------------- 進み具合
local function progressOf(data, id: string)
	if type(data.events) ~= "table" then
		data.events = {}
	end
	local p = data.events[id]
	if type(p) ~= "table" then
		p = { progress = 0, rewarded = false }
		data.events[id] = p
	end
	return p
end

function Events.publishPlayer(player: Player)
	local data = PlayerData.get(player)
	local e = Events.active()
	if not data or not e then
		player:SetAttribute("EventProgress", nil)
		return
	end
	local p = progressOf(data, e.id)
	player:SetAttribute(
		"EventProgress",
		HttpService:JSONEncode({ id = e.id, progress = math.min(p.progress, e.goal.target), rewarded = p.rewarded == true })
	)
end

function Events.record(player: Player, event: string, amount: number?)
	local e = Events.active()
	local data = PlayerData.get(player)
	if not e or not data or e.goal.event ~= event then
		return
	end
	local p = progressOf(data, e.id)
	if p.rewarded then
		return
	end
	p.progress += amount or 1
	if p.progress >= e.goal.target then
		p.rewarded = true
		data.charms += e.rewardCharms
		PlayerData.publish(player)
		task.spawn(PlayerData.save, player)
		if remote then
			remote:FireClient(player, "achievement", {
				header = ("★ イベント「%s」"):format(e.name),
				name = ("イベント達成！お守りを %d つもらった"):format(e.rewardCharms),
				desc = e.goal.text,
			})
		end
		Achievements.award(player, "event_clear")
	end
	PlayerData.markDirty(player)
	Events.publishPlayer(player)
end

---------------------------------------------------------------- 全体への告知
local lastActiveId: string? = nil
local function publishGlobal()
	if not remote then
		return
	end
	local e = Events.active()
	local nextE = upcoming()
	local info: any = {}
	if e then
		info.active = {
			id = e.id,
			name = e.name,
			desc = e.desc,
			color = e.color,
			startsAt = e.startsAt,
			endsAt = e.endsAt,
			goalText = e.goal.text,
			target = e.goal.target,
			rewardCharms = e.rewardCharms,
			dailyBonus = e.dailyBonus or 0,
		}
	end
	if nextE then
		info.upcoming = { name = nextE.name, startsAt = nextE.startsAt }
	end
	remote:SetAttribute("Event", HttpService:JSONEncode(info))
	-- 始まった／終わったら、みんなの進み具合の表示も切り替える
	local id = if e then e.id else nil
	if id ~= lastActiveId then
		lastActiveId = id
		for _, player in ipairs(Players:GetPlayers()) do
			Events.publishPlayer(player)
		end
	end
end

function Events.init(r: RemoteEvent)
	remote = r
	publishGlobal()
	task.spawn(function()
		while true do
			task.wait(30)
			publishGlobal()
		end
	end)
end

return Events
