-- LoginBonus
-- 1日1回、入った日にスタンプを押してもらえる。7日で1周。
--
-- 日付の切り替わりはデイリーミッションと同じ（日本時間の0時）。
-- 前の日に来ていれば連続日数が増え、1日でも空くと1日目に戻る。
-- 受け取りはクライアントの「受け取る」ボタンから "claimLogin" で行う
-- （タイトル画面が出てからポップアップを出せるように、入室時には自動で渡さない）。
--
-- 保存（PlayerData の login）: { lastDay = 日付番号, streak = 連続日数, total = 合計日数 }
-- クライアントへは player の属性 "LoginBonus"（JSON）で伝える。

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")

local PlayerData = require(script.Parent.PlayerData)
local Achievements = require(script.Parent.Achievements)
local DailyMissions = require(script.Parent.DailyMissions)

local LoginBonus = {}

-- 1〜7日目のごほうび（お守りの数。0 はスタンプだけ）
LoginBonus.REWARDS = { 0, 0, 1, 0, 1, 0, 2 }

local remote: RemoteEvent? = nil

local function loginData(data)
	if type(data.login) ~= "table" then
		data.login = { lastDay = -1, streak = 0, total = 0 }
	end
	return data.login
end

-- 連続日数から、7日の周期の何日目かを出す（1〜7）
local function cycleDay(streak: number): number
	return (streak - 1) % 7 + 1
end

function LoginBonus.publish(player: Player)
	local data = PlayerData.get(player)
	if not data or not data.loaded then
		return -- 保存できないときはボーナスも出さない（入り直すたびにもらえてしまうため）
	end
	local login = loginData(data)
	local today = DailyMissions.today()
	local claimed = login.lastDay == today
	-- 受け取っていなければ「今日受け取ると何日目になるか」を見せる
	local streak = if claimed then login.streak elseif login.lastDay == today - 1 then login.streak + 1 else 1
	player:SetAttribute(
		"LoginBonus",
		HttpService:JSONEncode({
			day = cycleDay(streak),
			streak = streak,
			claimed = claimed,
			rewards = LoginBonus.REWARDS,
		})
	)
end

function LoginBonus.claim(player: Player)
	local data = PlayerData.get(player)
	if not data or not data.loaded then
		return -- 保存できないときはボーナスも出さない（入り直すたびにもらえてしまうため）
	end
	local login = loginData(data)
	local today = DailyMissions.today()
	if login.lastDay == today then
		return -- 今日はもう受け取った
	end
	login.streak = if login.lastDay == today - 1 then login.streak + 1 else 1
	login.lastDay = today
	login.total = (login.total or 0) + 1
	local day = cycleDay(login.streak)
	local charms = LoginBonus.REWARDS[day] or 0
	data.charms += charms
	PlayerData.markDirty(player)
	PlayerData.publish(player)
	LoginBonus.publish(player)
	if remote then
		remote:FireClient(player, "loginClaimed", { day = day, streak = login.streak, charms = charms })
	end
	if login.streak >= 7 then
		Achievements.award(player, "login_7")
	end
	-- すぐに保存しておく（受け取り直後にサーバーが落ちても二重にもらえないように）
	task.spawn(PlayerData.save, player)
end

function LoginBonus.init(r: RemoteEvent)
	remote = r
	-- 遊んでいる途中で日付が変わったら、新しい日のボーナスを受け取れるようにする
	task.spawn(function()
		local lastDay = DailyMissions.today()
		while true do
			task.wait(20)
			local day = DailyMissions.today()
			if day ~= lastDay then
				lastDay = day
				for _, player in ipairs(Players:GetPlayers()) do
					LoginBonus.publish(player)
				end
			end
		end
	end)
end

return LoginBonus
