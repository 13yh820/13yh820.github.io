-- PlazaUI
-- トレード広場の画面：プレイヤー一覧・申し込み・トレード画面・もどるボタン。
-- 交換の中身はすべてサーバー（Trade.luau）で確かめるので、ここは表示と入力だけ。

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local player = Players.LocalPlayer
local remote = ReplicatedStorage:WaitForChild("IhenDanchiPlaza") :: RemoteEvent

local function decode(text: any, fallback: any): any
	if type(text) ~= "string" or text == "" then
		return fallback
	end
	local ok, value = pcall(HttpService.JSONDecode, HttpService, text)
	return if ok then value else fallback
end

local function waitAttr(inst: Instance, name: string): any
	while inst:GetAttribute(name) == nil do
		inst:GetAttributeChangedSignal(name):Wait()
	end
	return inst:GetAttribute(name)
end

local CATALOG = decode(waitAttr(remote, "TradeCatalog"), {})
local MAX_CHARMS = tonumber(waitAttr(remote, "TradeMaxCharms")) or 20
local NAMES = decode(remote:GetAttribute("TradeNames"), {})

local RARITY_COLORS = {
	N = Color3.fromRGB(190, 190, 190),
	R = Color3.fromRGB(110, 170, 255),
	SR = Color3.fromRGB(220, 130, 255),
	SSR = Color3.fromRGB(255, 205, 80),
}
local BG = Color3.fromRGB(28, 26, 24)
local PANEL = Color3.fromRGB(44, 40, 36)
local TEXT = Color3.fromRGB(240, 232, 215)
local DIM = Color3.fromRGB(150, 142, 128)
local OK_COLOR = Color3.fromRGB(80, 160, 95)
local NG_COLOR = Color3.fromRGB(170, 70, 60)
local BTN = Color3.fromRGB(90, 76, 60)

local function nameOf(id: string): string
	return NAMES[id] or id
end

---------------------------------------------------------------- 部品
local gui = Instance.new("ScreenGui")
gui.Name = "PlazaUI"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.Parent = player:WaitForChild("PlayerGui")

local function corner(inst: Instance, r: number?)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, r or 8)
	c.Parent = inst
end

local function label(parent: Instance, text: string, size: UDim2, pos: UDim2, color: Color3?): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Size = size
	l.Position = pos
	l.Font = Enum.Font.GothamMedium
	l.TextScaled = true
	l.TextColor3 = color or TEXT
	l.Text = text
	l.Parent = parent
	local lim = Instance.new("UITextSizeConstraint")
	lim.MaxTextSize = 26
	lim.Parent = l
	return l
end

local function button(parent: Instance, text: string, size: UDim2, pos: UDim2, color: Color3?): TextButton
	local b = Instance.new("TextButton")
	b.Size = size
	b.Position = pos
	b.BackgroundColor3 = color or BTN
	b.AutoButtonColor = true
	b.Font = Enum.Font.GothamBold
	b.TextScaled = true
	b.TextColor3 = TEXT
	b.Text = text
	b.Parent = parent
	corner(b)
	local pad = Instance.new("UIPadding")
	pad.PaddingTop = UDim.new(0.18, 0)
	pad.PaddingBottom = UDim.new(0.18, 0)
	pad.PaddingLeft = UDim.new(0, 6)
	pad.PaddingRight = UDim.new(0, 6)
	pad.Parent = b
	return b
end

local function frame(parent: Instance, size: UDim2, pos: UDim2, color: Color3?): Frame
	local f = Instance.new("Frame")
	f.Size = size
	f.Position = pos
	f.BackgroundColor3 = color or PANEL
	f.BorderSizePixel = 0
	f.Parent = parent
	corner(f, 12)
	return f
end

local function list(parent: Instance, size: UDim2, pos: UDim2): ScrollingFrame
	local s = Instance.new("ScrollingFrame")
	s.Size = size
	s.Position = pos
	s.BackgroundTransparency = 1
	s.BorderSizePixel = 0
	s.ScrollBarThickness = 6
	s.AutomaticCanvasSize = Enum.AutomaticSize.Y
	s.CanvasSize = UDim2.new()
	s.Parent = parent
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 6)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = s
	return s
end

local function clear(container: Instance)
	for _, c in ipairs(container:GetChildren()) do
		if c:IsA("GuiObject") then
			c:Destroy()
		end
	end
end

---------------------------------------------------------------- 上の帯
local top = frame(gui, UDim2.new(1, -24, 0, 56), UDim2.new(0, 12, 0, 12), BG)
label(top, "団地の集会所　トレード広場", UDim2.new(0.5, 0, 1, -12), UDim2.new(0, 14, 0, 6)).TextXAlignment = Enum.TextXAlignment.Left
local charmLabel = label(top, "", UDim2.new(0.2, 0, 1, -16), UDim2.new(0.56, 0, 0, 8), RARITY_COLORS.SSR)
local backButton = button(top, "異変団地にもどる", UDim2.new(0.22, 0, 1, -14), UDim2.new(0.78, -10, 0, 7), NG_COLOR)

local function refreshCharms()
	charmLabel.Text = ("お守り %d 個"):format(tonumber(player:GetAttribute("Charms")) or 0)
end
player:GetAttributeChangedSignal("Charms"):Connect(refreshCharms)
refreshCharms()

backButton.Activated:Connect(function()
	backButton.Text = "移動しています…"
	remote:FireServer("back")
	task.delay(8, function()
		backButton.Text = "異変団地にもどる"
	end)
end)

---------------------------------------------------------------- お知らせ
local noticeLabel = label(gui, "", UDim2.new(0.6, 0, 0, 40), UDim2.new(0.2, 0, 1, -60))
noticeLabel.BackgroundColor3 = BG
noticeLabel.BackgroundTransparency = 0.15
noticeLabel.Visible = false
corner(noticeLabel)
local noticeId = 0
local function showNotice(text: string)
	noticeId += 1
	local my = noticeId
	noticeLabel.Text = text
	noticeLabel.Visible = true
	task.delay(4, function()
		if noticeId == my then
			noticeLabel.Visible = false
		end
	end)
end

---------------------------------------------------------------- プレイヤー一覧
local people = frame(gui, UDim2.new(0, 280, 0.6, 0), UDim2.new(0, 12, 0, 80), BG)
label(people, "トレードを申し込む", UDim2.new(1, -20, 0, 30), UDim2.new(0, 10, 0, 8))
label(people, "ガチャの景品とお守りを交換できます", UDim2.new(1, -20, 0, 18), UDim2.new(0, 10, 0, 38), DIM)
local peopleList = list(people, UDim2.new(1, -20, 1, -70), UDim2.new(0, 10, 0, 62))

local inTrade = false
local function refreshPeople()
	clear(peopleList)
	local count = 0
	for _, other in ipairs(Players:GetPlayers()) do
		if other ~= player then
			count += 1
			local row = frame(peopleList, UDim2.new(1, -8, 0, 44), UDim2.new(), PANEL)
			row.LayoutOrder = count
			label(row, other.DisplayName, UDim2.new(0.58, 0, 1, -12), UDim2.new(0, 8, 0, 6)).TextXAlignment = Enum.TextXAlignment.Left
			local ask = button(row, "申し込む", UDim2.new(0.38, 0, 1, -10), UDim2.new(0.6, 0, 0, 5))
			ask.Activated:Connect(function()
				if not inTrade then
					remote:FireServer("request", other.UserId)
				end
			end)
		end
	end
	if count == 0 then
		label(peopleList, "ほかの住人を待っています…", UDim2.new(1, -8, 0, 30), UDim2.new(), DIM)
	end
end
Players.PlayerAdded:Connect(refreshPeople)
Players.PlayerRemoving:Connect(function()
	task.defer(refreshPeople)
end)
refreshPeople()

---------------------------------------------------------------- 申し込みが来たとき
local requestBox = frame(gui, UDim2.new(0, 360, 0, 150), UDim2.new(0.5, -180, 0.3, 0), BG)
requestBox.Visible = false
local requestText = label(requestBox, "", UDim2.new(1, -24, 0, 60), UDim2.new(0, 12, 0, 12))
local acceptButton = button(requestBox, "受ける", UDim2.new(0.42, 0, 0, 46), UDim2.new(0.06, 0, 1, -62), OK_COLOR)
local declineButton = button(requestBox, "断る", UDim2.new(0.42, 0, 0, 46), UDim2.new(0.52, 0, 1, -62), NG_COLOR)
local pendingFrom: number? = nil
local requestId = 0

local function answer(accept: boolean)
	if pendingFrom then
		remote:FireServer("respond", { fromId = pendingFrom, accept = accept })
	end
	pendingFrom = nil
	requestBox.Visible = false
end
acceptButton.Activated:Connect(function()
	answer(true)
end)
declineButton.Activated:Connect(function()
	answer(false)
end)

---------------------------------------------------------------- トレード画面
local tradeBox = frame(gui, UDim2.new(0.62, 0, 0.74, 0), UDim2.new(0.19, 60, 0.13, 0), BG)
tradeBox.Visible = false
local tradeTitle = label(tradeBox, "", UDim2.new(1, -24, 0, 34), UDim2.new(0, 12, 0, 10))
label(tradeBox, "※ 成立したトレードは取り消せません。よく確かめてから「決定」してください",
	UDim2.new(1, -24, 0, 18), UDim2.new(0, 12, 0, 44), RARITY_COLORS.SSR)

local mine = frame(tradeBox, UDim2.new(0.5, -18, 1, -150), UDim2.new(0, 12, 0, 70), PANEL)
label(mine, "あなたが出すもの", UDim2.new(1, -16, 0, 26), UDim2.new(0, 8, 0, 6))
local charmMinus = button(mine, "－", UDim2.new(0, 40, 0, 34), UDim2.new(0, 8, 0, 38))
local charmCount = label(mine, "", UDim2.new(1, -112, 0, 30), UDim2.new(0, 52, 0, 40))
local charmPlus = button(mine, "＋", UDim2.new(0, 40, 0, 34), UDim2.new(1, -48, 0, 38))
local mineList = list(mine, UDim2.new(1, -16, 1, -86), UDim2.new(0, 8, 0, 80))

local theirs = frame(tradeBox, UDim2.new(0.5, -18, 1, -150), UDim2.new(0.5, 6, 0, 70), PANEL)
local theirTitle = label(theirs, "相手が出すもの", UDim2.new(1, -16, 0, 26), UDim2.new(0, 8, 0, 6))
local theirList = list(theirs, UDim2.new(1, -16, 1, -40), UDim2.new(0, 8, 0, 36))

local statusLabel = label(tradeBox, "", UDim2.new(1, -24, 0, 22), UDim2.new(0, 12, 1, -76), DIM)
local readyButton = button(tradeBox, "準備OK", UDim2.new(0.3, 0, 0, 44), UDim2.new(0.03, 0, 1, -52))
local confirmButton = button(tradeBox, "決定", UDim2.new(0.3, 0, 0, 44), UDim2.new(0.35, 0, 1, -52), OK_COLOR)
local cancelButton = button(tradeBox, "やめる", UDim2.new(0.3, 0, 0, 44), UDim2.new(0.67, 0, 1, -52), NG_COLOR)

-- いまの状態（サーバーから届いたもの）
local state: any = nil
local confirmAt = 0 -- この時刻（os.clock）を過ぎたら「決定」を押せる
local selection = { charms = 0, items = {}, pets = {} } -- 自分で選んでいるもの

local function sendOffer()
	local offer = { charms = selection.charms, items = {}, pets = {} }
	for id in pairs(selection.items) do
		table.insert(offer.items, id)
	end
	for id in pairs(selection.pets) do
		table.insert(offer.pets, id)
	end
	remote:FireServer("offer", offer)
end

local function owned(): any
	return decode(player:GetAttribute("Gacha"), {})
end

local function offerLines(offer: any): { string }
	local lines = {}
	if not offer then
		return lines
	end
	if (offer.charms or 0) > 0 then
		table.insert(lines, ("お守り ×%d"):format(offer.charms))
	end
	for _, id in ipairs(offer.items or {}) do
		table.insert(lines, "着せ替え：" .. nameOf(id))
	end
	for _, id in ipairs(offer.pets or {}) do
		table.insert(lines, "ペット：" .. nameOf(id))
	end
	return lines
end

local function rarityOf(id: string): string
	for _, p in ipairs(CATALOG) do
		if p.id == id then
			return p.rarity
		end
	end
	return "N"
end

local function renderMine()
	local have = owned()
	local partnerOwns = state and state.partnerOwns or {}
	local myCharms = tonumber(player:GetAttribute("Charms")) or 0
	charmCount.Text = ("お守り %d 個（最大 %d）"):format(selection.charms, math.min(MAX_CHARMS, myCharms))
	clear(mineList)
	local n = 0
	for _, p in ipairs(CATALOG) do
		local field = if p.kind == "item" then "items" else "pets"
		if have[field] and have[field][p.id] then
			n += 1
			local theyHave = partnerOwns[field] and partnerOwns[field][p.id]
			local on = selection[field][p.id] == true
			local b = button(mineList, "", UDim2.new(1, -8, 0, 40), UDim2.new(), if on then OK_COLOR else BTN)
			b.LayoutOrder = n
			local kindText = if p.kind == "pet" then "ペット" else "着せ替え"
			b.Text = ("%s%s【%s】%s%s"):format(if on then "✓ " else "", p.name, p.rarity, kindText,
				if theyHave then "（相手が持っています）" else "")
			b.TextColor3 = if theyHave then DIM else RARITY_COLORS[p.rarity] or TEXT
			b.AutoButtonColor = not theyHave
			b.Activated:Connect(function()
				if theyHave then
					showNotice("相手がもう持っているので、渡せません")
					return
				end
				selection[field][p.id] = if on then nil else true
				renderMine()
				sendOffer()
			end)
		end
	end
	if n == 0 then
		label(mineList, "交換できるガチャの景品を持っていません", UDim2.new(1, -8, 0, 26), UDim2.new(), DIM)
	end
end

local function renderTheirs()
	clear(theirList)
	local lines = offerLines(state and state.them)
	if #lines == 0 then
		label(theirList, "（まだ何も選んでいません）", UDim2.new(1, -8, 0, 26), UDim2.new(), DIM)
	end
	for i, text in ipairs(lines) do
		local l = label(theirList, text, UDim2.new(1, -8, 0, 30), UDim2.new())
		l.LayoutOrder = i
		l.TextXAlignment = Enum.TextXAlignment.Left
		local id = text:match("：(.+)$")
		if id then
			for _, p in ipairs(CATALOG) do
				if p.name == id then
					l.TextColor3 = RARITY_COLORS[rarityOf(p.id)] or TEXT
				end
			end
		end
	end
end

local function renderButtons()
	if not state then
		return
	end
	readyButton.Text = if state.youReady then "準備OK を取り消す" else "準備OK"
	readyButton.BackgroundColor3 = if state.youReady then OK_COLOR else BTN
	local both = state.youReady and state.themReady
	local wait = math.max(0, confirmAt - os.clock())
	if state.youConfirmed then
		confirmButton.Text = "相手を待っています"
		confirmButton.AutoButtonColor = false
	elseif not both then
		confirmButton.Text = "決定"
		confirmButton.AutoButtonColor = false
	elseif wait > 0 then
		confirmButton.Text = ("決定（%d）"):format(math.ceil(wait))
		confirmButton.AutoButtonColor = false
	else
		confirmButton.Text = "決定"
		confirmButton.AutoButtonColor = true
	end
	confirmButton.BackgroundTransparency = if both and wait <= 0 and not state.youConfirmed then 0 else 0.5
	local status
	if state.themConfirmed then
		status = "相手は「決定」しました"
	elseif state.themReady then
		status = "相手は準備OKです"
	else
		status = "相手が選んでいます…"
	end
	statusLabel.Text = status
	theirTitle.Text = if state.themReady then "相手が出すもの（準備OK）" else "相手が出すもの"
end

charmMinus.Activated:Connect(function()
	if selection.charms > 0 then
		selection.charms -= 1
		renderMine()
		sendOffer()
	end
end)
charmPlus.Activated:Connect(function()
	local myCharms = tonumber(player:GetAttribute("Charms")) or 0
	if selection.charms < math.min(MAX_CHARMS, myCharms) then
		selection.charms += 1
		renderMine()
		sendOffer()
	end
end)
readyButton.Activated:Connect(function()
	if state then
		remote:FireServer("ready", not state.youReady)
	end
end)
confirmButton.Activated:Connect(function()
	if state and state.youReady and state.themReady and not state.youConfirmed and os.clock() >= confirmAt then
		remote:FireServer("confirm")
	end
end)
cancelButton.Activated:Connect(function()
	remote:FireServer("cancel")
end)

-- 決定までの残り秒を動かす
RunService.Heartbeat:Connect(function()
	if tradeBox.Visible and state and state.youReady and state.themReady and not state.youConfirmed then
		renderButtons()
	end
end)

local function openTrade(partner: string)
	inTrade = true
	state = nil
	selection = { charms = 0, items = {}, pets = {} }
	tradeTitle.Text = partner .. " さんとトレード"
	tradeBox.Visible = true
	requestBox.Visible = false
	renderMine()
	renderTheirs()
end

local function closeTrade()
	inTrade = false
	state = nil
	tradeBox.Visible = false
end

---------------------------------------------------------------- 結果
local doneBox = frame(gui, UDim2.new(0, 380, 0, 260), UDim2.new(0.5, -190, 0.25, 0), BG)
doneBox.Visible = false
label(doneBox, "トレード成立！", UDim2.new(1, -24, 0, 34), UDim2.new(0, 12, 0, 10), RARITY_COLORS.SSR)
local doneText = label(doneBox, "", UDim2.new(1, -24, 0, 150), UDim2.new(0, 12, 0, 48))
doneText.TextYAlignment = Enum.TextYAlignment.Top
local doneClose = button(doneBox, "とじる", UDim2.new(0.5, 0, 0, 40), UDim2.new(0.25, 0, 1, -52))
doneClose.Activated:Connect(function()
	doneBox.Visible = false
end)

---------------------------------------------------------------- サーバーから
remote.OnClientEvent:Connect(function(kind: string, value: any)
	if kind == "notice" then
		showNotice(tostring(value))
	elseif kind == "leaving" then
		closeTrade()
		showNotice("異変団地へ移動しています…")
	elseif kind == "tradeRequest" then
		if inTrade then
			return
		end
		pendingFrom = value.fromId
		requestText.Text = ("%s さんからトレードの申し込みです"):format(tostring(value.fromName))
		requestBox.Visible = true
		requestId += 1
		local my = requestId
		task.delay(30, function()
			if requestId == my and requestBox.Visible then
				answer(false)
			end
		end)
	elseif kind == "tradeOpen" then
		openTrade(tostring(value.partner))
	elseif kind == "tradeUpdate" then
		state = value
		confirmAt = os.clock() + (tonumber(value.confirmIn) or 0)
		-- サーバーで直された内容（持っていない物など）に合わせる
		local you = value.you or {}
		selection = { charms = tonumber(you.charms) or 0, items = {}, pets = {} }
		for _, id in ipairs(you.items or {}) do
			selection.items[id] = true
		end
		for _, id in ipairs(you.pets or {}) do
			selection.pets[id] = true
		end
		renderMine()
		renderTheirs()
		renderButtons()
	elseif kind == "tradeClosed" then
		closeTrade()
		showNotice(tostring(value))
	elseif kind == "tradeDone" then
		closeTrade()
		local got = offerLines(value.got)
		local gave = offerLines(value.gave)
		doneText.Text = ("もらったもの\n%s\n\nわたしたもの\n%s"):format(
			if #got > 0 then table.concat(got, "\n") else "なし",
			if #gave > 0 then table.concat(gave, "\n") else "なし"
		)
		doneBox.Visible = true
	end
end)

player:GetAttributeChangedSignal("Gacha"):Connect(function()
	if tradeBox.Visible then
		renderMine()
	end
end)
