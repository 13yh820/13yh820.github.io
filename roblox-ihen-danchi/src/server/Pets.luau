-- Pets
-- いっしょに廊下を歩いてくれるペット。見た目だけで、異変探しには手を貸さない。
--
-- ペットは実績を解除すると仲間になる（requires = 実績のID、nil なら最初から）。
-- pass = ゲームパスの key（Shop.luau）を付けたペットは、ショップで買うと仲間になる。
-- 連れて行くペットは PlayerData の pet に保存し、player の属性 "Pet" で伝える。
-- ペットの形と動きはクライアント（UI.client.luau）で作る。
-- クライアントへは remote の属性 "PetList"（JSON）で一覧を渡す。

local HttpService = game:GetService("HttpService")
local MarketplaceService = game:GetService("MarketplaceService")

local PlayerData = require(script.Parent.PlayerData)
local Shop = require(script.Parent.Shop)

local Pets = {}

Pets.LIST = {
	{ id = "cat", name = "くろねこ", desc = "団地に住みついている黒猫", requires = nil, requiresText = "最初から" },
	{ id = "shiba", name = "しばいぬ", desc = "散歩が大好き", requires = "clear", requiresText = "実績「外の空気」（1回クリア）" },
	{ id = "owl", name = "ふくろう", desc = "夜の廊下でも目がきく（気がする）", requires = "found_10", requiresText = "実績「異変ハンター」（異変を10種類）" },
	{ id = "goldfish", name = "きんぎょ", desc = "金魚鉢ごとふわふわついてくる", requires = "login_7", requiresText = "実績「皆勤賞」（7日連続ログイン）" },
	{ id = "snowbunny", name = "ゆきうさぎ", desc = "冬の団地で見つけた白いうさぎ", requires = "event_clear", requiresText = "実績「お祭り好き」（イベント達成）" },
	-- ショップで買えるペット
	{ id = "bat", name = "こうもり", desc = "天井の近くをぱたぱた飛ぶ", pass = "pet_bat", requiresText = "ショップで買える" },
	{ id = "maneki", name = "まねきねこ", desc = "片手を上げて、いいことを招く", pass = "pet_maneki", requiresText = "ショップで買える" },
	{ id = "jelly", name = "くらげ", desc = "ほんのり光りながら宙をただよう", pass = "pet_jelly", requiresText = "ショップで買える" },
}

local byId = {}
for _, p in ipairs(Pets.LIST) do
	byId[p.id] = p
end

-- ゲームパスを持っているか（属性がまだ届いていなければ Roblox に直接たずねる）
local function ownsPass(player: Player, key: string): boolean
	if player:GetAttribute("Pass_" .. key) == true then
		return true
	end
	for _, pass in ipairs(Shop.PASSES) do
		if pass.key == key and pass.id ~= 0 then
			local ok, owns = pcall(function()
				return MarketplaceService:UserOwnsGamePassAsync(player.UserId, pass.id)
			end)
			return ok and owns == true
		end
	end
	return false
end

local function isUnlocked(player: Player, data, id: string): boolean
	local def = byId[id]
	if not def then
		return false
	end
	if def.pass then
		return ownsPass(player, def.pass)
	end
	return def.requires == nil or data.achievements[def.requires] ~= nil
end

-- 読み込み後：保存してあるペットを連れて行く（条件を満たさなくなっていたら外す）
function Pets.publish(player: Player)
	local data = PlayerData.get(player)
	if not data then
		return
	end
	local id = data.pet
	if id == nil then
		id = "cat" -- まだ選んだことがなければ、最初の黒猫を連れて行く
	end
	if type(id) ~= "string" or not isUnlocked(player, data, id) then
		id = ""
	end
	player:SetAttribute("Pet", id)
end

-- クライアントの「連れて行く」ボタンから。id が "" なら外す
function Pets.equip(player: Player, id: any)
	local data = PlayerData.get(player)
	if not data or type(id) ~= "string" then
		return
	end
	if id ~= "" and not isUnlocked(player, data, id) then
		return
	end
	data.pet = id
	PlayerData.markDirty(player)
	player:SetAttribute("Pet", id)
end

function Pets.init(remote: RemoteEvent)
	local list = {}
	for _, p in ipairs(Pets.LIST) do
		table.insert(list, { id = p.id, name = p.name, desc = p.desc, requires = p.requires, pass = p.pass, requiresText = p.requiresText })
	end
	remote:SetAttribute("PetList", HttpService:JSONEncode(list))
end

return Pets
