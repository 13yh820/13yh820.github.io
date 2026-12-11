-- Gacha
-- 「団地のふくびき」。ガチャ券1枚で1回ひける。
--
-- ■ ガチャ券の手に入れ方
--   ・無料：その日はじめてのクリアで1枚／デイリーミッションを3つ達成で1枚
--   ・有料：ショップのデベロッパープロダクト（Shop.luau の ticket1 / ticket10）
--
-- ■ Roblox の決まり（有料ランダムアイテム）
--   ・ひく前に排出率を見せる → ガチャ画面に RATES の確率をそのまま表示している
--   ・国や年齢によっては有料ランダムアイテムを買えない人がいる
--     → PolicyService で調べて、その人には券の購入を出さない（player の属性 "PaidRandomRestricted"）
--   ・公開するときは、Creator Dashboard の「エクスペリエンスの質問票」で
--     有料ランダムアイテムがあると答えること
--
-- ■ 同じものが出たとき
--   「かけら」になる。かけらを集めると、交換所で好きな景品と交換できる（天井のかわり）。
--   いくつかそろえると特別な景品がもらえる、という仕組み（コンプガチャ）は入れていない。

local HttpService = game:GetService("HttpService")
local PolicyService = game:GetService("PolicyService")

local PlayerData = require(script.Parent.PlayerData)
local Pets = require(script.Parent.Pets)

local Gacha = {}

local UTC_OFFSET = 9 * 3600

-- 景品と排出率（％）。合計が100になるようにする
-- kind: "charm"（お守り）/ "item"（着せ替え。Pets.ITEMS の id）/ "pet"（Pets.LIST の id）
-- dup: 持っているものが出たときにもらえるかけらの数 / cost: 交換所で必要なかけらの数
Gacha.PRIZES = {
	{ kind = "charm", id = "charm", rarity = "N", rate = 50, name = "お守り" },
	{ kind = "item", id = "leaf", rarity = "R", rate = 9, dup = 1, cost = 5 },
	{ kind = "item", id = "starclip", rarity = "R", rate = 9, dup = 1, cost = 5 },
	{ kind = "item", id = "choker", rarity = "R", rate = 8.5, dup = 1, cost = 5 },
	{ kind = "item", id = "monocle", rarity = "R", rate = 8.5, dup = 1, cost = 5 },
	{ kind = "item", id = "pumpkin", rarity = "SR", rate = 6, dup = 3, cost = 15 },
	{ kind = "item", id = "boa", rarity = "SR", rate = 6, dup = 3, cost = 15 },
	{ kind = "pet", id = "hitodama", rarity = "SSR", rate = 3, dup = 10, cost = 40 },
}

-- 景品の名前を Pets から引く
for _, p in ipairs(Gacha.PRIZES) do
	if p.kind == "item" then
		for _, it in ipairs(Pets.ITEMS) do
			if it.id == p.id then
				p.name = it.name
			end
		end
	elseif p.kind == "pet" then
		for _, def in ipairs(Pets.LIST) do
			if def.id == p.id then
				p.name = def.name
			end
		end
	end
end
do
	local total = 0
	for _, p in ipairs(Gacha.PRIZES) do
		total += p.rate
	end
	assert(math.abs(total - 100) < 0.001, "[異変団地] ガチャの排出率の合計が100%になっていません: " .. total)
end

local rng = Random.new()
local busy: { [Player]: boolean } = {}
local remote: RemoteEvent? = nil

local function today(): number
	return (os.time() + UTC_OFFSET) // 86400
end

local function draw()
	local r = rng:NextNumber() * 100
	for _, p in ipairs(Gacha.PRIZES) do
		r -= p.rate
		if r < 0 then
			return p
		end
	end
	return Gacha.PRIZES[1]
end

local function owns(data, prize): boolean
	if prize.kind == "item" then
		return data.gacha.items[prize.id] == true
	elseif prize.kind == "pet" then
		return data.gacha.pets[prize.id] == true
	end
	return false
end

local function give(data, prize)
	if prize.kind == "charm" then
		data.charms += 1
	elseif prize.kind == "item" then
		data.gacha.items[prize.id] = true
	elseif prize.kind == "pet" then
		data.gacha.pets[prize.id] = true
	end
end

-- 無料の券を渡す（理由を通知に出す）
function Gacha.addTickets(player: Player, n: number, reason: string)
	local data = PlayerData.get(player)
	if not data or not data.loaded then
		return
	end
	data.gacha.tickets += n
	PlayerData.markDirty(player)
	PlayerData.publish(player)
	if remote then
		remote:FireClient(player, "achievement", { header = "♪ ガチャ券", name = ("ガチャ券を %d 枚もらった"):format(n), desc = reason })
	end
end

-- クリアしたとき（その日はじめてなら1枚）
function Gacha.onClear(player: Player)
	local data = PlayerData.get(player)
	if not data or not data.loaded then
		return
	end
	local day = today()
	if data.gacha.lastClearDay ~= day then
		data.gacha.lastClearDay = day
		Gacha.addTickets(player, 1, "今日はじめてのクリア")
	end
end

-- ひく（count は 1 か 10）
function Gacha.pull(player: Player, count: any)
	if count ~= 1 and count ~= 10 then
		return
	end
	local data = PlayerData.get(player)
	if not data or not data.loaded or busy[player] then
		return
	end
	if data.gacha.tickets < count then
		if remote then
			remote:FireClient(player, "gachaResult", { error = "ガチャ券が足りません" })
		end
		return
	end
	busy[player] = true
	data.gacha.tickets -= count
	data.gacha.pulls += count
	local results = {}
	for _ = 1, count do
		local prize = draw()
		local entry = { kind = prize.kind, id = prize.id, name = prize.name, rarity = prize.rarity }
		if owns(data, prize) then
			data.gacha.fragments += prize.dup or 0
			entry.fragments = prize.dup or 0
		else
			give(data, prize)
			entry.new = prize.kind ~= "charm"
		end
		table.insert(results, entry)
	end
	PlayerData.publish(player)
	task.spawn(PlayerData.save, player)
	if remote then
		remote:FireClient(player, "gachaResult", { results = results })
	end
	busy[player] = nil
end

-- 交換所：かけらで好きな景品と交換する
function Gacha.exchange(player: Player, prizeId: any)
	local data = PlayerData.get(player)
	if not data or not data.loaded or type(prizeId) ~= "string" then
		return
	end
	for _, prize in ipairs(Gacha.PRIZES) do
		if prize.id == prizeId and prize.cost then
			if owns(data, prize) then
				return
			end
			if data.gacha.fragments < prize.cost then
				if remote then
					remote:FireClient(player, "gachaResult", { error = "かけらが足りません" })
				end
				return
			end
			data.gacha.fragments -= prize.cost
			give(data, prize)
			PlayerData.publish(player)
			task.spawn(PlayerData.save, player)
			if remote then
				remote:FireClient(player, "gachaResult", { exchanged = prize.name })
			end
			return
		end
	end
end

-- 有料ランダムアイテムを買えない人か調べる（読み込み後に呼ぶ）
function Gacha.checkPolicy(player: Player)
	local ok, info = pcall(function()
		return PolicyService:GetPolicyInfoForPlayerAsync(player)
	end)
	-- 調べられなかったときは、安全のため「買えない」として扱う
	local restricted = not ok or info == nil or info.ArePaidRandomItemsRestricted == true
	player:SetAttribute("PaidRandomRestricted", restricted)
end

function Gacha.init(r: RemoteEvent)
	remote = r
	local list = {}
	for _, p in ipairs(Gacha.PRIZES) do
		table.insert(list, { kind = p.kind, id = p.id, name = p.name, rarity = p.rarity, rate = p.rate, cost = p.cost, dup = p.dup })
	end
	r:SetAttribute("GachaPrizes", HttpService:JSONEncode(list))
	game:GetService("Players").PlayerRemoving:Connect(function(player)
		busy[player] = nil
	end)
end

return Gacha
