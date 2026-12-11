-- DailyMissions
-- 毎日入れ替わる3つのミッション。日本時間の0時に切り替わる。
--
-- その日のミッションは日付から決まるので、全員・全サーバーで同じになる。
-- 3つすべて達成すると、お守りを REWARD_CHARMS 個もらえる（1日1回）。
--
-- 進み具合は PlayerData の daily に保存する:
--   { day = 日付番号, progress = { find3 = 2, ... }, done = { find3 = true }, rewarded = true }
-- クライアントへは player の属性 "Daily"（JSON）で伝える。

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")

local PlayerData = require(script.Parent.PlayerData)
local Achievements = require(script.Parent.Achievements)
local Events = require(script.Parent.Events)
local Gacha = require(script.Parent.Gacha)

local DailyMissions = {}

local REWARD_CHARMS = 1 -- 3つ全部達成したときのごほうび
local UTC_OFFSET = 9 * 3600 -- 日本時間の0時で切り替える

-- event: GameServer から record() で送られる出来事の名前
-- mode "max" は「1回のプレイ中の最高記録」で判定する（連続正解など）
local POOL = {
	easy = {
		{ id = "find3", event = "find", target = 3, text = "異変を3回見つける" },
		{ id = "floor5", event = "floor", target = 5, text = "正しい道を5回選ぶ" },
		{ id = "normal3", event = "normal", target = 3, text = "異変のない廊下を3回進む" },
	},
	medium = {
		{ id = "find8", event = "find", target = 8, text = "異変を8回見つける" },
		{ id = "floor15", event = "floor", target = 15, text = "正しい道を15回選ぶ" },
		{ id = "normal8", event = "normal", target = 8, text = "異変のない廊下を8回進む" },
		{ id = "streak5", event = "streak", target = 5, mode = "max", text = "5回連続で正しい道を選ぶ" },
	},
	hard = {
		{ id = "clear1", event = "clear", target = 1, text = "1回クリアする" },
		{ id = "clear_nocharm", event = "clearNoCharm", target = 1, text = "お守りを使わずにクリアする" },
		{ id = "streak9", event = "streak", target = 9, mode = "max", text = "9回連続で正しい道を選ぶ" },
	},
}

local remote: RemoteEvent? = nil

-- 日本時間での日付番号（1970年1月1日が0）
function DailyMissions.today(): number
	return (os.time() + UTC_OFFSET) // 86400
end

-- 次に切り替わる時刻（Unix時間）
local function resetAt(day: number): number
	return (day + 1) * 86400 - UTC_OFFSET
end

-- その日のミッション（やさしい・ふつう・むずかしい から1つずつ）
local cache: { day: number, list: { any } }? = nil
function DailyMissions.missionsFor(day: number): { any }
	if cache and cache.day == day then
		return cache.list
	end
	local rng = Random.new(day * 7919 + 13)
	local list = {}
	for _, tier in ipairs({ "easy", "medium", "hard" }) do
		local pool = POOL[tier]
		table.insert(list, pool[rng:NextInteger(1, #pool)])
	end
	cache = { day = day, list = list }
	return list
end

-- 日付が変わっていたら進み具合をリセットする。データがなければ nil
local function current(player: Player)
	local data = PlayerData.get(player)
	if not data then
		return nil
	end
	local day = DailyMissions.today()
	local d = data.daily
	if type(d) ~= "table" or d.day ~= day then
		data.daily = { day = day, progress = {}, done = {}, rewarded = false }
		PlayerData.markDirty(player)
	end
	return data
end

function DailyMissions.publish(player: Player)
	local data = current(player)
	if not data then
		return
	end
	local d = data.daily
	local missions = {}
	for _, m in ipairs(DailyMissions.missionsFor(d.day)) do
		table.insert(missions, {
			id = m.id,
			text = m.text,
			target = m.target,
			progress = math.min(d.progress[m.id] or 0, m.target),
		})
	end
	player:SetAttribute(
		"Daily",
		HttpService:JSONEncode({
			day = d.day,
			missions = missions,
			rewarded = d.rewarded == true,
			reward = REWARD_CHARMS + Events.dailyBonus(),
			resetAt = resetAt(d.day),
		})
	)
end

-- 出来事を記録する。value は "max" のミッションでは今の記録、それ以外では増える量
function DailyMissions.record(player: Player, event: string, value: number?)
	local data = current(player)
	if not data then
		return
	end
	local d = data.daily
	local changed = false
	for _, m in ipairs(DailyMissions.missionsFor(d.day)) do
		if m.event == event and not d.done[m.id] then
			local old = d.progress[m.id] or 0
			local new = if m.mode == "max" then math.max(old, value or 0) else old + (value or 1)
			if new ~= old then
				d.progress[m.id] = new
				changed = true
				if new >= m.target then
					d.done[m.id] = true
					if remote then
						remote:FireClient(player, "achievement", { header = "◆ デイリーミッション達成", name = m.text, desc = "" })
					end
				end
			end
		end
	end
	if not changed then
		return
	end

	-- 3つそろったらごほうび
	if not d.rewarded then
		local all = true
		for _, m in ipairs(DailyMissions.missionsFor(d.day)) do
			if not d.done[m.id] then
				all = false
			end
		end
		if all then
			d.rewarded = true
			local reward = REWARD_CHARMS + Events.dailyBonus()
			data.charms += reward
			PlayerData.publish(player)
			if remote then
				remote:FireClient(player, "achievement", {
					header = "◆ 今日のミッションをすべて達成",
					name = ("お守りを %d つもらった"):format(reward),
					desc = "また明日も見回りにきてください",
				})
			end
			task.delay(4, Gacha.addTickets, player, 1, "デイリーミッションを3つ達成")
			if Achievements.addStat(player, "dailyDays") >= 7 then
				Achievements.award(player, "daily_7")
			end
		end
	end
	PlayerData.markDirty(player)
	DailyMissions.publish(player)
end

function DailyMissions.init(r: RemoteEvent)
	remote = r
	-- 日付が変わったら、遊んでいる人の画面も新しいミッションに切り替える
	task.spawn(function()
		local lastDay = DailyMissions.today()
		while true do
			task.wait(20)
			local day = DailyMissions.today()
			if day ~= lastDay then
				lastDay = day
				for _, player in ipairs(Players:GetPlayers()) do
					DailyMissions.publish(player)
				end
			end
		end
	end)
end

return DailyMissions
