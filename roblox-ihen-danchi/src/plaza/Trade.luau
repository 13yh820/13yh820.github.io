-- Trade
-- トレード広場でのプレイヤー同士の交換。すべてサーバーで確かめてから行う。
--
-- 交換できるもの
--   ・ガチャで手に入れた着せ替え・ペット（Gacha.PRIZES の item / pet）
--   ・お守り（1回の交換で MAX_CHARMS 個まで）
-- 交換できないもの
--   ・ゲームパスで手に入れたもの（Roblox のアカウントに付くので動かせない）
--   ・実績で手に入れたもの、ガチャ券、かけら
--
-- 流れ
--   1. 申し込む → 相手が受ける（30秒で期限切れ）
--   2. おたがいに出すものを選ぶ（内容が変わるたびに「準備OK」は外れる）
--   3. 2人とも「準備OK」→ CONFIRM_DELAY 秒たつと「決定」を押せる
--   4. 2人とも「決定」→ もう一度持ち物を確かめてから入れ替え、すぐ保存する

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")

local PlayerData = require(script.Parent.PlayerData)
local Gacha = require(script.Parent.Gacha)
local Pets = require(script.Parent.Pets)

local Trade = {}

local MAX_CHARMS = 20
local CONFIRM_DELAY = 3 -- 2人とも準備OKになってから「決定」を押せるまでの秒数
local REQUEST_TIMEOUT = 30
local REQUEST_COOLDOWN = 3

-- 交換できるもの（kind = "item" / "pet"）
local TRADABLE: { [string]: { [string]: any } } = { item = {}, pet = {} }
local catalog = {}
for _, p in ipairs(Gacha.PRIZES) do
	if p.kind == "item" or p.kind == "pet" then
		TRADABLE[p.kind][p.id] = p
		table.insert(catalog, { kind = p.kind, id = p.id, name = p.name, rarity = p.rarity })
	end
end

local remote: RemoteEvent
local current: { [Player]: any } = {} -- 今している交換
local requests: { [Player]: { [Player]: number } } = {} -- requests[相手][申し込んだ人] = 時刻
local lastRequest: { [Player]: number } = {}

local function usable(player: Player)
	local data = PlayerData.get(player)
	if data and data.loaded and not data.released then
		return data
	end
	return nil
end

local function emptyOffer()
	return { charms = 0, items = {}, pets = {} }
end

local function partnerOf(t, player: Player): Player
	return if t.a == player then t.b else t.a
end

local function ownsIn(data, kind: string, id: string): boolean
	if kind == "item" then
		return data.gacha.items[id] == true
	end
	return data.gacha.pets[id] == true
end

local function notice(player: Player, text: string)
	remote:FireClient(player, "notice", text)
end

-- 2人それぞれに、自分から見た交換の様子を送る
local function sendState(t)
	local now = os.clock()
	for _, me in ipairs({ t.a, t.b }) do
		local other = partnerOf(t, me)
		local otherData = PlayerData.get(other)
		local bothReady = t.ready[t.a] and t.ready[t.b]
		remote:FireClient(me, "tradeUpdate", {
			partner = other.DisplayName,
			you = t.offers[me],
			them = t.offers[other],
			youReady = t.ready[me] == true,
			themReady = t.ready[other] == true,
			youConfirmed = t.confirmed[me] == true,
			themConfirmed = t.confirmed[other] == true,
			-- あと何秒で「決定」を押せるか（2人とも準備OKのときだけ）
			confirmIn = if bothReady then math.max(0, CONFIRM_DELAY - (now - t.readyAt)) else nil,
			-- 相手がもう持っているもの（渡しても意味がないので選べない）
			partnerOwns = if otherData then { items = otherData.gacha.items, pets = otherData.gacha.pets } else nil,
		})
	end
end

local function close(t, reason: string)
	for _, p in ipairs({ t.a, t.b }) do
		if current[p] == t then
			current[p] = nil
			if p.Parent then
				remote:FireClient(p, "tradeClosed", reason)
			end
		end
	end
end

local function resetReady(t)
	t.ready = {}
	t.confirmed = {}
	t.readyAt = nil
end

---------------------------------------------------------------- 申し込み
local function request(player: Player, targetId: any)
	if type(targetId) ~= "number" then
		return
	end
	local target = Players:GetPlayerByUserId(targetId)
	if not target or target == player then
		return
	end
	if os.clock() - (lastRequest[player] or 0) < REQUEST_COOLDOWN then
		notice(player, "少し待ってから申し込んでください")
		return
	end
	lastRequest[player] = os.clock()
	if current[player] or current[target] then
		notice(player, "いまはトレードできません（どちらかが取引中です）")
		return
	end
	if not usable(player) or not usable(target) then
		notice(player, "データを読み込み中です。少し待ってください")
		return
	end
	requests[target] = requests[target] or {}
	requests[target][player] = os.clock()
	remote:FireClient(target, "tradeRequest", { fromId = player.UserId, fromName = player.DisplayName })
	notice(player, ("%s さんに申し込みました"):format(target.DisplayName))
end

local function respond(player: Player, value: any)
	if type(value) ~= "table" or type(value.fromId) ~= "number" then
		return
	end
	local from = Players:GetPlayerByUserId(value.fromId)
	local list = requests[player]
	local at = from and list and list[from]
	if list and from then
		list[from] = nil
	end
	if not from or not at then
		return
	end
	if value.accept ~= true then
		notice(from, ("%s さんに断られました"):format(player.DisplayName))
		return
	end
	if os.clock() - at > REQUEST_TIMEOUT then
		notice(player, "申し込みの期限が切れていました")
		return
	end
	if current[player] or current[from] or not usable(player) or not usable(from) then
		notice(player, "いまはトレードできません")
		return
	end
	local t = { a = from, b = player, offers = { [from] = emptyOffer(), [player] = emptyOffer() }, ready = {}, confirmed = {} }
	current[from] = t
	current[player] = t
	remote:FireClient(from, "tradeOpen", { partner = player.DisplayName })
	remote:FireClient(player, "tradeOpen", { partner = from.DisplayName })
	sendState(t)
end

---------------------------------------------------------------- 内容の変更
-- 出すものを決める。持っていない・交換できない・相手が持っているものは外す
local function setOffer(player: Player, value: any)
	local t = current[player]
	local data = usable(player)
	if not t or not data or type(value) ~= "table" then
		return
	end
	local otherData = usable(partnerOf(t, player))
	if not otherData then
		return
	end
	local offer = emptyOffer()
	local charms = math.floor(tonumber(value.charms) or 0)
	offer.charms = math.clamp(charms, 0, math.min(MAX_CHARMS, data.charms))
	for _, pair in ipairs({ { "item", "items" }, { "pet", "pets" } }) do
		local kind, field = pair[1], pair[2]
		local seen = {}
		if type(value[field]) == "table" then
			for _, id in ipairs(value[field]) do
				if type(id) == "string" and not seen[id] and TRADABLE[kind][id] and ownsIn(data, kind, id) and not ownsIn(otherData, kind, id) then
					seen[id] = true
					table.insert(offer[field], id)
				end
			end
		end
	end
	t.offers[player] = offer
	resetReady(t)
	sendState(t)
end

local function setReady(player: Player, value: any)
	local t = current[player]
	if not t then
		return
	end
	t.ready[player] = value == true
	t.confirmed = {}
	if t.ready[t.a] and t.ready[t.b] then
		t.readyAt = os.clock()
		-- 押せるようになったら知らせる
		task.delay(CONFIRM_DELAY + 0.05, function()
			if current[t.a] == t then
				sendState(t)
			end
		end)
	else
		t.readyAt = nil
	end
	sendState(t)
end

---------------------------------------------------------------- 入れ替え
local function stillOwns(data, offer): boolean
	if data.charms < offer.charms then
		return false
	end
	for _, id in ipairs(offer.items) do
		if data.gacha.items[id] ~= true then
			return false
		end
	end
	for _, id in ipairs(offer.pets) do
		if data.gacha.pets[id] ~= true then
			return false
		end
	end
	return true
end

-- 渡したアイテム・ペットが、着せ替えや連れているペットに残らないようにする
local function cleanUp(player: Player, data, offer)
	local gone = {}
	for _, id in ipairs(offer.items) do
		gone[id] = true
	end
	for petId, outfit in pairs(data.petOutfits) do
		if type(outfit) == "table" then
			for slot, itemId in pairs(outfit) do
				if gone[itemId] then
					outfit[slot] = nil
				end
			end
			if next(outfit) == nil then
				data.petOutfits[petId] = nil
			end
		end
	end
	for _, id in ipairs(offer.pets) do
		if data.pet == id then
			data.pet = ""
		end
		data.petOutfits[id] = nil
	end
	player:SetAttribute("PetOutfits", HttpService:JSONEncode(data.petOutfits))
	player:SetAttribute("Pet", data.pet or "")
end

local function move(fromData, toData, offer)
	fromData.charms -= offer.charms
	toData.charms += offer.charms
	for _, id in ipairs(offer.items) do
		fromData.gacha.items[id] = nil
		toData.gacha.items[id] = true
	end
	for _, id in ipairs(offer.pets) do
		fromData.gacha.pets[id] = nil
		toData.gacha.pets[id] = true
	end
end

local function confirm(player: Player)
	local t = current[player]
	if not t or not (t.ready[t.a] and t.ready[t.b]) or not t.readyAt then
		return
	end
	if os.clock() - t.readyAt < CONFIRM_DELAY then
		return
	end
	t.confirmed[player] = true
	if not (t.confirmed[t.a] and t.confirmed[t.b]) then
		sendState(t)
		return
	end

	-- ここから入れ替え（途中で待つ処理を入れないので、ほかの操作と混ざらない）
	local a, b = t.a, t.b
	local dataA, dataB = usable(a), usable(b)
	local offerA, offerB = t.offers[a], t.offers[b]
	if not dataA or not dataB or not stillOwns(dataA, offerA) or not stillOwns(dataB, offerB) then
		close(t, "持ち物が変わったため、トレードを取りやめました")
		return
	end
	for _, pair in ipairs({ { dataB, offerA }, { dataA, offerB } }) do
		local receiver, offer = pair[1], pair[2]
		for _, id in ipairs(offer.items) do
			if receiver.gacha.items[id] then
				close(t, "相手がすでに持っているものが入っていたため、取りやめました")
				return
			end
		end
		for _, id in ipairs(offer.pets) do
			if receiver.gacha.pets[id] then
				close(t, "相手がすでに持っているものが入っていたため、取りやめました")
				return
			end
		end
	end
	move(dataA, dataB, offerA)
	move(dataB, dataA, offerB)
	cleanUp(a, dataA, offerA)
	cleanUp(b, dataB, offerB)
	for _, p in ipairs({ a, b }) do
		PlayerData.markDirty(p)
		PlayerData.publish(p)
		task.spawn(PlayerData.save, p)
	end
	print(("[異変団地] トレード成立: %s(%d) %s ⇔ %s(%d) %s"):format(
		a.Name, a.UserId, HttpService:JSONEncode(offerA), b.Name, b.UserId, HttpService:JSONEncode(offerB)
	))
	current[a] = nil
	current[b] = nil
	remote:FireClient(a, "tradeDone", { got = offerB, gave = offerA })
	remote:FireClient(b, "tradeDone", { got = offerA, gave = offerB })
end

local function cancel(player: Player)
	local t = current[player]
	if t then
		close(t, ("%s さんがトレードをやめました"):format(player.DisplayName))
	end
end

---------------------------------------------------------------- 初期化
function Trade.handle(player: Player, action: string, value: any): boolean
	if action == "request" then
		request(player, value)
	elseif action == "respond" then
		respond(player, value)
	elseif action == "offer" then
		setOffer(player, value)
	elseif action == "ready" then
		setReady(player, value)
	elseif action == "confirm" then
		confirm(player)
	elseif action == "cancel" then
		cancel(player)
	else
		return false
	end
	return true
end

-- テレポートで出ていく前などに、している交換をやめる
Trade.cancel = cancel

function Trade.init(r: RemoteEvent)
	remote = r
	r:SetAttribute("TradeCatalog", HttpService:JSONEncode(catalog))
	r:SetAttribute("TradeMaxCharms", MAX_CHARMS)
	-- 名前を引けるように、ペット・アイテムの一覧も渡す
	local names = {}
	for _, it in ipairs(Pets.ITEMS) do
		names[it.id] = it.name
	end
	for _, p in ipairs(Pets.LIST) do
		names[p.id] = p.name
	end
	r:SetAttribute("TradeNames", HttpService:JSONEncode(names))
	Players.PlayerRemoving:Connect(function(player)
		cancel(player)
		requests[player] = nil
		lastRequest[player] = nil
		for _, list in pairs(requests) do
			list[player] = nil
		end
	end)
end

return Trade
