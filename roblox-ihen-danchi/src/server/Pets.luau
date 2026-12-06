-- Pets
-- いっしょに廊下を歩いてくれるペット。見た目だけで、異変探しには手を貸さない。
--
-- ペットは実績を解除すると仲間になる（requires = 実績のID、nil なら最初から）。
-- pass = ゲームパスの key（Shop.luau）を付けたペットは、ショップで買うと仲間になる。
-- 連れて行くペットは PlayerData の pet に保存し、player の属性 "Pet" で伝える。
-- ペットの形と動きはクライアント（UI.client.luau）で作る。
-- クライアントへは remote の属性 "PetList"（JSON）で一覧を渡す。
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
	player:SetAttribute("PetNames", HttpService:JSONEncode(data.petNames))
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
		table.insert(list, { id = p.id, name = p.name, desc = p.desc, requires = p.requires, pass = p.pass, requiresText = p.requiresText })
	end
	remote:SetAttribute("PetList", HttpService:JSONEncode(list))
end

return Pets
