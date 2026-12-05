-- Achievements
-- 実績の定義と付与。
--
-- 解除した実績は PlayerData の achievements（{ [id] = 解除した時刻 }）に保存する。
-- badgeId に Roblox のバッジIDを貼ると、解除と同時にそのバッジも渡す（0 ならゲーム内の実績だけ）。
-- hidden = true の実績は、解除するまで名前と条件を隠す。
--
-- クライアントへは player の属性 "Achievements"（JSON）と、解除した瞬間の "achievement" 通知で伝える。

local BadgeService = game:GetService("BadgeService")
local HttpService = game:GetService("HttpService")

local PlayerData = require(script.Parent.PlayerData)

local Achievements = {}

Achievements.LIST = {
	{ id = "first_step", badgeId = 0, name = "はじめの一歩", desc = "チュートリアルを終える" },
	{ id = "first_find", badgeId = 0, name = "見つけた", desc = "異変に気づいて引き返す" },
	{ id = "floor5", badgeId = 0, name = "折り返し地点", desc = "5階までたどり着く" },
	{ id = "clear", badgeId = 0, name = "外の空気", desc = "1階の出口から外に出る" },
	{ id = "clear_nomiss", badgeId = 0, name = "完璧な観察眼", desc = "一度も間違えずにクリアする" },
	{ id = "clear_fast", badgeId = 0, name = "急ぎ足", desc = "5分以内にクリアする（お守りなし）" },
	{ id = "clear_3", badgeId = 0, name = "常連", desc = "3回クリアする" },
	{ id = "clear_10", badgeId = 0, name = "住人", desc = "10回クリアする" },
	{ id = "found_10", badgeId = 0, name = "異変ハンター", desc = "異変を10種類見つける" },
	{ id = "found_all", badgeId = 0, name = "異変博士", desc = "すべての異変を見つける" },
	{ id = "wrong_10", badgeId = 0, name = "迷い人", desc = "通算10回、最上階に戻される" },
	{ id = "charm_used", badgeId = 0, name = "身代わり", desc = "お守りに助けられる" },
	{ id = "invite_1", badgeId = 0, name = "ご近所さん", desc = "招待したフレンドが遊びに来る" },
	{ id = "event_clear", badgeId = 0, name = "お祭り好き", desc = "期間限定イベントの目標を達成する" },
	{ id = "login_7", badgeId = 0, name = "皆勤賞", desc = "7日連続でログインする" },
	{ id = "daily_7", badgeId = 0, name = "見回り当番", desc = "デイリーミッションを7日分達成する" },
	{ id = "shadow_found", badgeId = 0, name = "目が合った", desc = "黒い人影に気づいて引き返す", hidden = true },
	{ id = "overthink", badgeId = 0, name = "考えすぎ", desc = "異変がないのに引き返す", hidden = true },
	{ id = "fell", badgeId = 0, name = "足元注意", desc = "手すりの隙間から落ちる", hidden = true },
}

local byId = {}
for _, a in ipairs(Achievements.LIST) do
	byId[a.id] = a
end

local remote: RemoteEvent? = nil

local function awardBadge(player: Player, badgeId: number)
	if badgeId == 0 then
		return
	end
	task.spawn(function()
		local ok, err = pcall(function()
			BadgeService:AwardBadge(player.UserId, badgeId)
		end)
		if not ok then
			warn("[異変団地] バッジを渡せませんでした: " .. tostring(err))
		end
	end)
end

-- 実績を解除する。初めてなら true
function Achievements.award(player: Player, id: string): boolean
	local def = byId[id]
	local data = PlayerData.get(player)
	if not def or not data then
		return false
	end
	if data.achievements[id] then
		return false
	end
	data.achievements[id] = os.time()
	PlayerData.markDirty(player)
	PlayerData.publish(player)
	awardBadge(player, def.badgeId)
	if remote then
		remote:FireClient(player, "achievement", { id = id, name = def.name, desc = def.desc })
	end
	return true
end

-- 通算の記録を1つ増やして、新しい値を返す
function Achievements.addStat(player: Player, stat: string, amount: number?): number
	local data = PlayerData.get(player)
	if not data then
		return 0
	end
	data.stats[stat] = (data.stats[stat] or 0) + (amount or 1)
	PlayerData.markDirty(player)
	return data.stats[stat]
end

-- 見つけた異変の数で解除される実績をまとめて確かめる
-- countable: 数に入れる異変のID（期間限定の異変などを除いたもの）
function Achievements.checkFound(player: Player, countable: { [string]: boolean })
	local data = PlayerData.get(player)
	if not data then
		return
	end
	local count, total = 0, 0
	for id in pairs(countable) do
		total += 1
		if data.found[id] then
			count += 1
		end
	end
	if count >= 1 then
		Achievements.award(player, "first_find")
	end
	if count >= 10 then
		Achievements.award(player, "found_10")
	end
	if total > 0 and count >= total then
		Achievements.award(player, "found_all")
	end
end

-- 読み込み直後：あとからバッジIDを設定した場合に備え、解除済みの実績のバッジを渡し直す
function Achievements.syncBadges(player: Player)
	local data = PlayerData.get(player)
	if not data then
		return
	end
	for id in pairs(data.achievements) do
		local def = byId[id]
		if def and def.badgeId ~= 0 then
			local ok, has = pcall(function()
				return BadgeService:UserHasBadgeAsync(player.UserId, def.badgeId)
			end)
			if ok and not has then
				awardBadge(player, def.badgeId)
			end
		end
	end
end

function Achievements.init(r: RemoteEvent)
	remote = r
	-- 画面に出す一覧（隠し実績も含めて渡し、表示側で伏せる）
	local list = {}
	for _, a in ipairs(Achievements.LIST) do
		table.insert(list, { id = a.id, name = a.name, desc = a.desc, hidden = a.hidden == true })
	end
	r:SetAttribute("AchievementList", HttpService:JSONEncode(list))
end

return Achievements
