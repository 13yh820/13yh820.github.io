-- FriendInvite
-- フレンド招待ボーナス。
--
-- 1. 招待する人がゲーム内の「フレンドを招待」から Roblox の招待画面を開く。
--    招待には LaunchData として招待した人の UserId が付く（クライアント側）。
-- 2. 招待されたフレンドがその招待から入ると、GetJoinData() の LaunchData でそれがわかる。
--    ・はじめて遊ぶ人で、招待した人と本当にフレンドなら成立
--    ・招待された人：歓迎のお守り WELCOME_CHARMS 個（1回だけ）
--    ・招待した人  ：お守り REFERRER_CHARMS 個（フレンド1人につき1回、MAX_REWARDED 人まで）
-- 3. 招待した人が別のサーバーやオフラインでも受け取れるよう、成立した記録は
--    DataStore "IhenDanchi_Invite_v1"（キー "ref_<招待した人のUserId>"）に入れておき、
--    次に入ったとき／MessagingService で知らせを受けたときに受け取る。

local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local MessagingService = game:GetService("MessagingService")
local Players = game:GetService("Players")

local PlayerData = require(script.Parent.PlayerData)
local Achievements = require(script.Parent.Achievements)

local FriendInvite = {}

local WELCOME_CHARMS = 1 -- 招待されて来た人へ
local REFERRER_CHARMS = 1 -- 招待した人へ（フレンド1人あたり）
local MAX_REWARDED = 5 -- 招待した人がボーナスをもらえる人数の上限
local STORE_NAME = "IhenDanchi_Invite_v1"
local TOPIC = "IhenDanchiInvite"

local store: DataStore? = nil
pcall(function()
	store = DataStoreService:GetDataStore(STORE_NAME)
end)

local remote: RemoteEvent? = nil
local collecting: { [Player]: boolean } = {}

function FriendInvite.publish(player: Player)
	local data = PlayerData.get(player)
	if not data or not data.loaded then
		return
	end
	player:SetAttribute(
		"Invite",
		HttpService:JSONEncode({
			count = #data.invite.rewarded,
			max = MAX_REWARDED,
			reward = REFERRER_CHARMS,
			welcome = WELCOME_CHARMS,
		})
	)
end

-- 招待から来たフレンドの記録を読み、まだもらっていない分のボーナスを渡す
function FriendInvite.collect(player: Player)
	local data = PlayerData.get(player)
	if not store or not data or not data.loaded or collecting[player] then
		return
	end
	if #data.invite.rewarded >= MAX_REWARDED then
		return
	end
	collecting[player] = true
	local ok, list = pcall(function()
		return (store :: DataStore):GetAsync("ref_" .. player.UserId)
	end)
	collecting[player] = nil
	if not ok or type(list) ~= "table" or not player.Parent then
		return
	end
	local gained = 0
	for _, id in ipairs(list) do
		local sid = tostring(id)
		if #data.invite.rewarded >= MAX_REWARDED then
			break
		end
		if not table.find(data.invite.rewarded, sid) then
			table.insert(data.invite.rewarded, sid)
			gained += 1
		end
	end
	if gained == 0 then
		return
	end
	data.charms += gained * REFERRER_CHARMS
	PlayerData.publish(player)
	FriendInvite.publish(player)
	task.spawn(PlayerData.save, player)
	if remote then
		remote:FireClient(player, "achievement", {
			header = "♪ フレンド招待ボーナス",
			name = ("お守りを %d つもらった"):format(gained * REFERRER_CHARMS),
			desc = ("招待したフレンド %d 人が遊びに来ました"):format(gained),
		})
	end
	Achievements.award(player, "invite_1")
end

-- 入ってきた人が招待から来たか調べる（PlayerData.load のあとに呼ぶ）
local function checkInvited(player: Player)
	local data = PlayerData.get(player)
	if not data or not data.loaded or data.invite.welcomed then
		return
	end
	local launch = player:GetJoinData().LaunchData
	if type(launch) ~= "string" or launch == "" then
		return
	end
	local okDecode, info = pcall(function()
		return HttpService:JSONDecode(launch)
	end)
	local refId = okDecode and type(info) == "table" and tonumber(info.ref)
	if not refId or refId == player.UserId then
		return
	end
	-- はじめて遊ぶ人だけ（前から遊んでいる人を招待し直してもボーナスは出ない）
	if not data.isNew then
		return
	end
	local okFriend, isFriend = pcall(function()
		return player:IsFriendsWith(refId)
	end)
	if not okFriend or not isFriend then
		return
	end

	-- 招待された人へ歓迎のお守り
	data.invite.welcomed = true
	data.charms += WELCOME_CHARMS
	PlayerData.publish(player)
	task.spawn(PlayerData.save, player)
	if remote then
		remote:FireClient(player, "achievement", {
			header = "♪ ようこそ",
			name = ("フレンドの招待で、お守りを %d つもらった"):format(WELCOME_CHARMS),
			desc = "間違えたとき、1回だけ身代わりになってくれます",
		})
	end

	-- 招待した人の記録に追加して、その人のいるサーバーに知らせる
	if not store then
		return
	end
	local okWrite = pcall(function()
		(store :: DataStore):UpdateAsync("ref_" .. refId, function(old)
			local list = if type(old) == "table" then old else {}
			if table.find(list, player.UserId) or #list >= 50 then
				return nil -- 変更なし
			end
			table.insert(list, player.UserId)
			return list
		end)
	end)
	if not okWrite then
		return
	end
	local referrer = Players:GetPlayerByUserId(refId)
	if referrer then
		task.spawn(FriendInvite.collect, referrer)
	else
		pcall(function()
			MessagingService:PublishAsync(TOPIC, refId)
		end)
	end
end

-- PlayerData.load のあとに呼ぶ
function FriendInvite.onLoaded(player: Player)
	FriendInvite.publish(player)
	checkInvited(player)
	FriendInvite.collect(player)
end

function FriendInvite.init(r: RemoteEvent)
	remote = r
	-- 別のサーバーで招待が成立したら、ここにいる招待した人に渡す
	task.spawn(function()
		pcall(function()
			MessagingService:SubscribeAsync(TOPIC, function(message)
				local refId = tonumber(message.Data)
				local referrer = refId and Players:GetPlayerByUserId(refId)
				if referrer then
					FriendInvite.collect(referrer)
				end
			end)
		end)
	end)
	Players.PlayerRemoving:Connect(function(player)
		collecting[player] = nil
	end)
end

return FriendInvite
