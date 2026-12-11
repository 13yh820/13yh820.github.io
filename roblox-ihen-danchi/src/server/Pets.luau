-- Pets
-- いっしょに廊下を歩いてくれるペット。見た目だけで、異変探しには手を貸さない。
--
-- ペットは実績を解除すると仲間になる（requires = 実績のID、nil なら最初から）。
-- pass = ゲームパスの key（Shop.luau）を付けたペットは、ショップで買うと仲間になる。
-- 連れて行くペットは PlayerData の pet に保存し、player の属性 "Pet" で伝える。
-- ペットの形と動きはクライアント（UI.client.luau）で作る。
-- クライアントへは remote の属性 "PetList"（JSON）で一覧を渡す。
--
-- ペットには着せ替えアイテムを付けられる（頭・首・顔の3か所）。
-- アイテムは実績で手に入るものと、ゲームパス「おしゃれセット」で手に入るものがある。
-- 付けているアイテムはペットごとに PlayerData の petOutfits に保存し、
-- player の属性 "PetOutfits"（{ ペットID = { head = アイテムID, ... } } のJSON）で伝える。
-- アイテムの形はクライアント（UI.client.luau の PET_ITEMS）で作る。
--
-- ペットには名前を付けられる。名前は Roblox の文字フィルター（TextService）を通してから保存し、
-- player の属性 "PetNames"（{ ペットID = 名前 } のJSON）で伝える。

local HttpService = game:GetService("HttpService")
local MarketplaceService = game:GetService("MarketplaceService")
local TextService = game:GetService("TextService")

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
	-- ガチャで出るペット
	{ id = "hitodama", name = "ひとだま", desc = "青白く燃えながら、ふわりとついてくる", gacha = true, requiresText = "ガチャ（SSR）" },
	{ id = "jelly", name = "くらげ", desc = "ほんのり光りながら宙をただよう", pass = "pet_jelly", requiresText = "ショップで買える" },
}

local byId = {}
for _, p in ipairs(Pets.LIST) do
	byId[p.id] = p
end

-- 着せ替えアイテム。slot は "head"（頭）/ "neck"（首）/ "face"（顔）
local WARDROBE = "pet_wardrobe" -- おしゃれセットのゲームパスの key（Shop.luau）
Pets.ITEMS = {
	{ id = "ribbon", slot = "head", name = "赤いリボン", requires = nil, requiresText = "最初から" },
	{ id = "bell", slot = "neck", name = "鈴の首輪", requires = nil, requiresText = "最初から" },
	{ id = "scarf", slot = "neck", name = "マフラー", requires = "clear_3", requiresText = "実績「常連」（3回クリア）" },
	{ id = "knit", slot = "head", name = "ニット帽", requires = "daily_7", requiresText = "実績「見回り当番」（デイリー7日分）" },
	{ id = "sunglasses", slot = "face", name = "サングラス", requires = "clear_nomiss", requiresText = "実績「完璧な観察眼」" },
	{ id = "medal", slot = "neck", name = "金メダル", requires = "clear_fast", requiresText = "実績「急ぎ足」（5分以内にクリア）" },
	{ id = "crown", slot = "head", name = "王冠", requires = "clear_10", requiresText = "実績「住人」（10回クリア）" },
	-- ショップで買えるアイテム（passes のどれか1つを持っていれば使える）
	{ id = "witch", slot = "head", name = "魔女の帽子", passes = { WARDROBE, "item_witch" }, requiresText = "ショップ（単品／おしゃれセット）" },
	{ id = "flowers", slot = "head", name = "花かんむり", passes = { WARDROBE, "item_flowers" }, requiresText = "ショップ（単品／おしゃれセット）" },
	{ id = "bowtie", slot = "neck", name = "蝶ネクタイ", passes = { WARDROBE, "item_bowtie" }, requiresText = "ショップ（単品／おしゃれセット）" },
	{ id = "glasses", slot = "face", name = "まるめがね", passes = { WARDROBE, "item_glasses" }, requiresText = "ショップ（単品／おしゃれセット）" },
	{ id = "halo", slot = "head", name = "天使の輪", passes = { "item_halo" }, requiresText = "ショップ限定" },
	{ id = "headphones", slot = "head", name = "ヘッドホン", passes = { "item_headphones" }, requiresText = "ショップ限定" },
	{ id = "bandana", slot = "neck", name = "バンダナ", passes = { "item_bandana" }, requiresText = "ショップ限定" },
	-- ガチャで出るアイテム
	{ id = "leaf", slot = "head", name = "葉っぱ", gacha = true, requiresText = "ガチャ" },
	{ id = "starclip", slot = "head", name = "星の髪かざり", gacha = true, requiresText = "ガチャ" },
	{ id = "choker", slot = "neck", name = "チョーカー", gacha = true, requiresText = "ガチャ" },
	{ id = "monocle", slot = "face", name = "片めがね", gacha = true, requiresText = "ガチャ" },
	{ id = "pumpkin", slot = "head", name = "かぼちゃ帽子", gacha = true, requiresText = "ガチャ" },
	{ id = "boa", slot = "neck", name = "羽のえりまき", gacha = true, requiresText = "ガチャ" },
	{ id = "heartglasses", slot = "face", name = "ハートめがね", passes = { "item_heartglasses" }, requiresText = "ショップ限定" },
}
local itemById = {}
for _, it in ipairs(Pets.ITEMS) do
	itemById[it.id] = it
end
local SLOTS = { head = true, neck = true, face = true }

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
	if def.gacha then
		return data.gacha.pets[id] == true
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
	player:SetAttribute("PetNames", HttpService:JSONEncode(data.petNames))
	player:SetAttribute("PetOutfits", HttpService:JSONEncode(data.petOutfits))
end

---------------------------------------------------------------- 着せ替え
local function itemUnlocked(player: Player, data, item): boolean
	if item.gacha then
		return data.gacha.items[item.id] == true
	end
	if item.passes then
		for _, key in ipairs(item.passes) do
			if ownsPass(player, key) then
				return true
			end
		end
		return false
	end
	return item.requires == nil or data.achievements[item.requires] ~= nil
end

-- クライアントの着せ替え画面から。value = { pet = ペットID, slot = 場所, item = アイテムID（"" で外す） }
function Pets.setOutfit(player: Player, value: any)
	local data = PlayerData.get(player)
	if not data or type(value) ~= "table" then
		return
	end
	local petId, slot, itemId = value.pet, value.slot, value.item
	if type(petId) ~= "string" or type(slot) ~= "string" or type(itemId) ~= "string" then
		return
	end
	if not SLOTS[slot] or not isUnlocked(player, data, petId) then
		return
	end
	if itemId ~= "" then
		local item = itemById[itemId]
		if not item or item.slot ~= slot or not itemUnlocked(player, data, item) then
			return
		end
	end
	local outfit = data.petOutfits[petId]
	if type(outfit) ~= "table" then
		outfit = {}
		data.petOutfits[petId] = outfit
	end
	outfit[slot] = if itemId == "" then nil else itemId
	if next(outfit) == nil then
		data.petOutfits[petId] = nil
	end
	PlayerData.markDirty(player)
	player:SetAttribute("PetOutfits", HttpService:JSONEncode(data.petOutfits))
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

-- 買ったばかりのアイテムを、いま連れているペットに付ける（付けられない場所なら何もしない）
function Pets.wearNow(player: Player, itemId: string)
	local item = itemById[itemId]
	local petId = player:GetAttribute("Pet")
	if not item or type(petId) ~= "string" or petId == "" then
		return
	end
	Pets.setOutfit(player, { pet = petId, slot = item.slot, item = itemId })
end

---------------------------------------------------------------- 名前
local NAME_MAX = 12 -- 文字数の上限
local NAME_COOLDOWN = 3 -- 続けて名前を変えられるまでの秒数
local lastNamed: { [Player]: number } = {}
local remoteRef: RemoteEvent? = nil

local function reply(player: Player, ok: boolean, msg: string)
	if remoteRef then
		remoteRef:FireClient(player, "petNameResult", { ok = ok, msg = msg })
	end
end

-- クライアントの「名前を付ける」から。name が "" なら名前を消す
function Pets.rename(player: Player, value: any)
	local data = PlayerData.get(player)
	if not data or type(value) ~= "table" or type(value.id) ~= "string" or type(value.name) ~= "string" then
		return
	end
	local id = value.id
	if not isUnlocked(player, data, id) then
		return
	end
	if os.clock() - (lastNamed[player] or 0) < NAME_COOLDOWN then
		reply(player, false, "少し待ってから、もう一度ためしてください")
		return
	end
	lastNamed[player] = os.clock()

	-- 前後の空白と改行を取り除く
	local name = value.name:gsub("[%c]", ""):match("^%s*(.-)%s*$") or ""
	local len = utf8.len(name)
	if not len then
		reply(player, false, "使えない文字が入っています")
		return
	end
	if len > NAME_MAX then
		reply(player, false, ("名前は%d文字までです"):format(NAME_MAX))
		return
	end

	if name ~= "" then
		local ok, filtered = pcall(function()
			local result = TextService:FilterStringAsync(name, player.UserId, Enum.TextFilterContext.PublicChat)
			return result:GetNonChatStringForBroadcastAsync()
		end)
		if not ok then
			reply(player, false, "いまは名前を付けられません。あとでためしてください")
			return
		end
		if filtered ~= name then
			reply(player, false, "その名前は使えません")
			return
		end
	end

	data.petNames[id] = if name == "" then nil else name
	PlayerData.markDirty(player)
	player:SetAttribute("PetNames", HttpService:JSONEncode(data.petNames))
	reply(player, true, if name == "" then "名前を消しました" else ("「%s」と名付けました"):format(name))
end

function Pets.init(remote: RemoteEvent)
	remoteRef = remote
	game:GetService("Players").PlayerRemoving:Connect(function(player)
		lastNamed[player] = nil
	end)
	local list = {}
	for _, p in ipairs(Pets.LIST) do
		table.insert(list, { id = p.id, name = p.name, desc = p.desc, requires = p.requires, pass = p.pass, gacha = p.gacha, requiresText = p.requiresText })
	end
	remote:SetAttribute("PetList", HttpService:JSONEncode(list))
	local items = {}
	for _, it in ipairs(Pets.ITEMS) do
		table.insert(items, { id = it.id, slot = it.slot, name = it.name, requires = it.requires, passes = it.passes, gacha = it.gacha, requiresText = it.requiresText })
	end
	remote:SetAttribute("PetItems", HttpService:JSONEncode(items))
end

return Pets
