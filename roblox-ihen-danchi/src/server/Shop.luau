-- Shop
-- ゲームパスとデベロッパープロダクト（お守り）。
--
-- Creator Hub でゲームパス・プロダクトを作り、出てきたIDを下の id に貼り付ける。
-- id が 0 のものはショップに「準備中」と表示され、買えない。
--
-- 所持状況はクライアントへ player の属性 "Pass_<key>"（true/false）で伝える。

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")

local PlayerData = require(script.Parent.PlayerData)

local Shop = {}

Shop.PASSES = {
	{
		key = "flashlight",
		id = 0, -- ← ゲームパスID
		name = "懐中電灯",
		desc = "Fキー（スマホは画面のボタン）で前を照らせる",
	},
	{
		key = "encyclopedia",
		id = 0, -- ← ゲームパスID
		name = "異変図鑑",
		desc = "見つけた異変の内容を、タイトル画面の図鑑で見返せる",
	},

	-- ペット（pet = Pets.luau のペットID）。買うとすぐに連れて行く
	{
		key = "pet_bat",
		id = 0, -- ← ゲームパスID
		pet = "bat",
		name = "こうもり",
		desc = "天井の近くをぱたぱた飛んでついてくる",
	},
	{
		key = "pet_maneki",
		id = 0, -- ← ゲームパスID
		pet = "maneki",
		name = "まねきねこ",
		desc = "片手を上げて、いいことを招いてくれる（かもしれない）",
	},
	{
		key = "pet_jelly",
		id = 0, -- ← ゲームパスID
		pet = "jelly",
		name = "くらげ",
		desc = "ほんのり光りながら、宙をただよう",
	},

	-- ペットの着せ替え（item = Pets.luau のアイテムID）。ショップの「着せ替え」のページに並ぶ。
	-- 買うと、いま連れているペットにすぐ付ける
	{
		key = "pet_wardrobe",
		id = 0, -- ← ゲームパスID
		dress = true,
		name = "おしゃれセット",
		desc = "4点セット（魔女の帽子・花かんむり・蝶ネクタイ・まるめがね）",
	},
	{ key = "item_witch", id = 0, item = "witch", name = "魔女の帽子", desc = "頭：とんがった紫の帽子" },
	{ key = "item_flowers", id = 0, item = "flowers", name = "花かんむり", desc = "頭：色とりどりの小さな花" },
	{ key = "item_bowtie", id = 0, item = "bowtie", name = "蝶ネクタイ", desc = "首：黒い蝶ネクタイ" },
	{ key = "item_glasses", id = 0, item = "glasses", name = "まるめがね", desc = "顔：べっこう色の丸いめがね" },
	{ key = "item_halo", id = 0, item = "halo", name = "天使の輪", desc = "頭：ふわっと光る輪（ショップ限定）" },
	{ key = "item_headphones", id = 0, item = "headphones", name = "ヘッドホン", desc = "頭：大きなヘッドホン（ショップ限定）" },
	{ key = "item_bandana", id = 0, item = "bandana", name = "バンダナ", desc = "首：水玉のバンダナ（ショップ限定）" },
	{ key = "item_heartglasses", id = 0, item = "heartglasses", name = "ハートめがね", desc = "顔：ピンクのハート形めがね（ショップ限定）" },
}

Shop.PRODUCTS = {
	{
		key = "charm1",
		id = 0, -- ← デベロッパープロダクトID
		charms = 1,
		name = "お守り",
		desc = "間違えても1回だけ、最上階に戻されずにすむ",
	},
	{
		key = "charm3",
		id = 0, -- ← デベロッパープロダクトID
		charms = 3,
		name = "お守り ×3",
		desc = "お守り3個のおトクなセット",
	},
	-- ガチャ券（ランダムなものに使えるので、Roblox の決まりで「有料ランダムアイテム」になる。
	-- 国や年齢によって買えない人がいるため、その人にはショップに出さない。Gacha.luau 参照）
	{
		key = "ticket1",
		id = 0, -- ← デベロッパープロダクトID
		tickets = 1,
		random = true,
		name = "ガチャ券",
		desc = "ガチャを1回ひける（排出率はガチャ画面に表示）",
	},
	{
		key = "ticket10",
		id = 0, -- ← デベロッパープロダクトID
		tickets = 11,
		random = true,
		name = "ガチャ券 ×10（+1）",
		desc = "10枚買うと1枚おまけ",
	},
}

-- ゲームパスを買い終えたときに呼ばれる（GameServer で設定する）
Shop.onPassPurchased = nil :: ((Player, any) -> ())?

function Shop.hasPass(player: Player, key: string): boolean
	return player:GetAttribute("Pass_" .. key) == true
end

local function checkPasses(player: Player)
	for _, pass in ipairs(Shop.PASSES) do
		player:SetAttribute("Pass_" .. pass.key, false)
		if pass.id ~= 0 then
			local ok, owns = pcall(function()
				return MarketplaceService:UserOwnsGamePassAsync(player.UserId, pass.id)
			end)
			if ok and owns and player.Parent then
				player:SetAttribute("Pass_" .. pass.key, true)
			elseif not ok then
				warn("[異変団地] ゲームパスの確認に失敗: " .. tostring(owns))
			end
		end
	end
end

local function findProduct(productId: number)
	for _, product in ipairs(Shop.PRODUCTS) do
		if product.id == productId then
			return product
		end
	end
	return nil
end

-- お守りの購入処理。
-- 付与して保存に成功したときだけ PurchaseGranted を返す。
-- それ以外は NotProcessedYet を返し、Roblox が後で（次に入室したときなど）やり直してくれる。
local function processReceipt(info)
	local product = findProduct(info.ProductId)
	if not product then
		warn("[異変団地] 知らないプロダクトID: " .. tostring(info.ProductId))
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local player = Players:GetPlayerByUserId(info.PlayerId)
	local data = player and PlayerData.get(player)
	if not player or not data or not data.loaded then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	if PlayerData.hasReceipt(data, info.PurchaseId) then
		return Enum.ProductPurchaseDecision.PurchaseGranted -- 付与済み
	end

	local charms = product.charms or 0
	local tickets = product.tickets or 0
	data.charms += charms
	data.gacha.tickets += tickets
	PlayerData.addReceipt(data, info.PurchaseId)
	if not PlayerData.save(player) then
		data.charms -= charms
		data.gacha.tickets -= tickets
		PlayerData.removeReceipt(data, info.PurchaseId)
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	PlayerData.publish(player)
	return Enum.ProductPurchaseDecision.PurchaseGranted
end

function Shop.init(remote: RemoteEvent)
	-- 画面に出す商品一覧（IDと名前と説明だけ）
	local function strip(list)
		local out = {}
		for _, item in ipairs(list) do
			table.insert(out, { key = item.key, id = item.id, name = item.name, desc = item.desc, pet = item.pet, item = item.item, random = item.random,
				tab = if item.random then "gacha" elseif item.pet then "pets" elseif item.item or item.dress then "dress" else "items" })
		end
		return out
	end
	remote:SetAttribute("ShopConfig", HttpService:JSONEncode({ passes = strip(Shop.PASSES), products = strip(Shop.PRODUCTS) }))

	Players.PlayerAdded:Connect(checkPasses)
	for _, player in ipairs(Players:GetPlayers()) do
		task.spawn(checkPasses, player)
	end

	MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player, passId, purchased)
		if not purchased then
			return
		end
		for _, pass in ipairs(Shop.PASSES) do
			if pass.id == passId then
				player:SetAttribute("Pass_" .. pass.key, true)
				if Shop.onPassPurchased then
					Shop.onPassPurchased(player, pass)
				end
			end
		end
	end)

	MarketplaceService.ProcessReceipt = processReceipt
end

return Shop
