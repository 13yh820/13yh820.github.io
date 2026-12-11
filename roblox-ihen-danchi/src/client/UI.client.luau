-- UI (LocalScript)
-- タイトル画面・暗転・階数表示・メッセージ・クリア画面。

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local HttpService = game:GetService("HttpService")
local SocialService = game:GetService("SocialService")
local MarketplaceService = game:GetService("MarketplaceService")
local SoundService = game:GetService("SoundService")
local UserInputService = game:GetService("UserInputService")

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera
local remote = ReplicatedStorage:WaitForChild("IhenDanchiEvent")
local ORIGIN: Vector3 = remote:GetAttribute("Origin") or Vector3.new(0, 200, 0)

local WHITE = Color3.fromRGB(235, 233, 226)
local DIM = Color3.fromRGB(150, 148, 140)
local RED = Color3.fromRGB(200, 40, 35)

---------------------------------------------------------------- 共通
local function tween(obj: Instance, seconds: number, props: { [string]: any })
	local tw = TweenService:Create(obj, TweenInfo.new(seconds, Enum.EasingStyle.Sine), props)
	tw:Play()
	return tw
end

local function label(parent: Instance, props: { [string]: any }): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Font = Enum.Font.GothamBold
	l.TextColor3 = WHITE
	l.TextScaled = true
	l.TextWrapped = true
	for k, v in pairs(props) do
		(l :: any)[k] = v
	end
	l.Parent = parent
	return l
end

local function formatTime(sec: number): string
	sec = math.floor(sec)
	return ("%d:%02d"):format(sec // 60, sec % 60)
end

---------------------------------------------------------------- 操作のロック
local controls = nil
local inTitle = true

task.spawn(function()
	local ok, playerModule = pcall(function()
		return require(player:WaitForChild("PlayerScripts"):WaitForChild("PlayerModule"))
	end)
	if ok then
		controls = playerModule:GetControls()
		if inTitle then
			controls:Disable()
		end
	end
end)

---------------------------------------------------------------- ゲーム中の画面
local gui = Instance.new("ScreenGui")
gui.Name = "IhenDanchiUI"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 10
gui.Parent = player:WaitForChild("PlayerGui")

local fade = Instance.new("Frame")
fade.Name = "Fade"
fade.Size = UDim2.fromScale(1, 1)
fade.BackgroundColor3 = Color3.new(0, 0, 0)
fade.BackgroundTransparency = 0
fade.BorderSizePixel = 0
fade.ZIndex = 1
fade.Parent = gui

local floorLabel = label(gui, {
	Name = "Floor",
	Position = UDim2.new(0, 24, 0, 24),
	Size = UDim2.fromOffset(140, 56),
	TextStrokeTransparency = 0.6,
	TextXAlignment = Enum.TextXAlignment.Left,
	Text = "",
	Visible = false,
	ZIndex = 2,
})

local message = label(gui, {
	Name = "Message",
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.45),
	Size = UDim2.fromScale(0.8, 0.22),
	TextTransparency = 1,
	TextStrokeTransparency = 1,
	ZIndex = 3,
})

-- チュートリアルの案内（画面下）
local hintBox = Instance.new("Frame")
hintBox.Name = "TutorialHint"
hintBox.AnchorPoint = Vector2.new(0.5, 1)
hintBox.Position = UDim2.new(0.5, 0, 1, -40)
hintBox.Size = UDim2.fromScale(0.62, 0.13)
hintBox.BackgroundColor3 = Color3.fromRGB(10, 10, 14)
hintBox.BackgroundTransparency = 0.25
hintBox.BorderSizePixel = 0
hintBox.Visible = false
hintBox.ZIndex = 4
hintBox.Parent = gui
local hintSize = Instance.new("UISizeConstraint")
hintSize.MinSize = Vector2.new(300, 70)
hintSize.MaxSize = Vector2.new(900, 130)
hintSize.Parent = hintBox
local hintStroke = Instance.new("UIStroke")
hintStroke.Color = Color3.fromRGB(200, 40, 35)
hintStroke.Thickness = 1
hintStroke.Parent = hintBox
local hintText = label(hintBox, {
	Position = UDim2.fromScale(0.04, 0.12),
	Size = UDim2.fromScale(0.92, 0.76),
	Font = Enum.Font.GothamBold,
	TextColor3 = WHITE,
	ZIndex = 5,
})

local function showHint(text: string?)
	if not text then
		hintBox.Visible = false
		return
	end
	hintText.Text = text
	hintBox.Visible = true
	hintText.TextTransparency = 1
	tween(hintText, 0.5, { TextTransparency = 0 })
end

local messageToken = 0
local function showMessage(text: string, color: Color3?, seconds: number?)
	messageToken += 1
	local token = messageToken
	message.Text = text
	message.TextColor3 = color or Color3.new(1, 1, 1)
	message.TextTransparency = 0
	message.TextStrokeTransparency = 0.5
	task.delay(seconds or 3, function()
		if token == messageToken then
			tween(message, 1, { TextTransparency = 1, TextStrokeTransparency = 1 })
		end
	end)
end

---------------------------------------------------------------- タイトル画面
local titleGui = Instance.new("ScreenGui")
titleGui.Name = "IhenDanchiTitle"
titleGui.ResetOnSpawn = false
titleGui.IgnoreGuiInset = true
titleGui.DisplayOrder = 5 -- 暗転(10)より下：暗転がタイトルの上にかぶさる
titleGui.Parent = player.PlayerGui

local titleRoot = Instance.new("Frame")
titleRoot.Name = "Root"
titleRoot.Size = UDim2.fromScale(1, 1)
titleRoot.BackgroundColor3 = Color3.new(0, 0, 0)
titleRoot.BorderSizePixel = 0
titleRoot.Parent = titleGui

-- 左側を暗くして文字を読みやすくする（右へ行くほど廊下が見える）
local shade = Instance.new("UIGradient")
shade.Transparency = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 0.1),
	NumberSequenceKeypoint.new(0.5, 0.55),
	NumberSequenceKeypoint.new(1, 0.95),
})
shade.Parent = titleRoot

local column = Instance.new("Frame")
column.Name = "Column"
column.BackgroundTransparency = 1
column.Position = UDim2.fromScale(0.07, 0.18)
column.Size = UDim2.fromScale(0.42, 0.7)
column.Parent = titleRoot
local columnSize = Instance.new("UISizeConstraint")
columnSize.MinSize = Vector2.new(260, 0)
columnSize.Parent = column

local titleText = label(column, {
	Name = "Title",
	Size = UDim2.fromScale(1, 0.28),
	Font = Enum.Font.GothamBlack,
	Text = "異変団地",
	TextXAlignment = Enum.TextXAlignment.Left,
})

label(column, {
	Name = "Reading",
	Position = UDim2.fromScale(0, 0.29),
	Size = UDim2.fromScale(0.7, 0.05),
	Font = Enum.Font.Gotham,
	Text = "I H E N    D A N C H I",
	TextColor3 = DIM,
	TextXAlignment = Enum.TextXAlignment.Left,
})

local rule = Instance.new("Frame")
rule.Name = "Rule"
rule.Position = UDim2.fromScale(0, 0.38)
rule.Size = UDim2.new(0, 48, 0, 2)
rule.BackgroundColor3 = RED
rule.BorderSizePixel = 0
rule.Parent = column

label(column, {
	Name = "Tagline",
	Position = UDim2.fromScale(0, 0.42),
	Size = UDim2.fromScale(1, 0.06),
	Font = Enum.Font.Gotham,
	Text = "いつもと違ったら、引き返せ。",
	TextXAlignment = Enum.TextXAlignment.Left,
})

local function makeButton(name: string, text: string, y: number): TextButton
	local b = Instance.new("TextButton")
	b.Name = name
	b.AutoButtonColor = false
	b.BackgroundTransparency = 1
	b.Position = UDim2.fromScale(0, y)
	b.Size = UDim2.fromScale(0.75, 0.04)
	b.Font = Enum.Font.GothamBold
	b.Text = "  " .. text
	b.TextColor3 = DIM
	b.TextScaled = true
	b.TextXAlignment = Enum.TextXAlignment.Left
	b.Parent = column

	local bar = Instance.new("Frame")
	bar.Name = "Bar"
	bar.BackgroundColor3 = RED
	bar.BorderSizePixel = 0
	bar.Size = UDim2.new(0, 3, 0.8, 0)
	bar.Position = UDim2.fromScale(0, 0.1)
	bar.BackgroundTransparency = 1
	bar.Parent = b

	local function hover(on: boolean)
		tween(b, 0.15, { TextColor3 = if on then WHITE else DIM })
		tween(bar, 0.15, { BackgroundTransparency = if on then 0 else 1 })
	end
	b.MouseEnter:Connect(function()
		hover(true)
	end)
	b.MouseLeave:Connect(function()
		hover(false)
	end)
	b.SelectionGained:Connect(function()
		hover(true)
	end)
	b.SelectionLost:Connect(function()
		hover(false)
	end)
	return b
end

local startButton = makeButton("Start", "はじめる", 0.495)
local howButton = makeButton("HowTo", "あそびかた", 0.54)
local dailyButton = makeButton("Daily", "デイリーミッション", 0.585)
local rankButton = makeButton("Ranking", "ランキング", 0.63)
local shopButton = makeButton("Shop", "ショップ", 0.675)
local gachaButton = makeButton("Gacha", "ガチャ", 0.72)
local bookButton = makeButton("Encyclopedia", "異変図鑑", 0.765)
local achButton = makeButton("Achievements", "実績", 0.81)
local petButton = makeButton("Pets", "ペット", 0.855)
local settingsButton = makeButton("Settings", "設定", 0.9)
startButton.Modal = true -- 一人称視点でもマウスカーソルを使えるようにする

local recordLabel = label(column, {
	Name = "Record",
	Position = UDim2.fromScale(0, 0.95),
	Size = UDim2.fromScale(0.8, 0.045),
	Font = Enum.Font.Gotham,
	Text = "",
	TextColor3 = DIM,
	TextXAlignment = Enum.TextXAlignment.Left,
})

label(titleRoot, {
	Name = "Headphones",
	AnchorPoint = Vector2.new(1, 1),
	Position = UDim2.new(1, -24, 1, -20),
	Size = UDim2.new(0.3, 0, 0, 18),
	Font = Enum.Font.Gotham,
	Text = "ヘッドホン推奨",
	TextColor3 = DIM,
	TextXAlignment = Enum.TextXAlignment.Right,
})

---------------------------------------------------------------- BGM
-- 曲のIDはサーバーの Sounds.luau から remote の属性で届く。空なら鳴らさない。
local BGM_VOLUME = { title = 0.45, game = 0.3, clear = 0.55 }
local bgm: { [string]: Sound } = {}
for name, volume in pairs(BGM_VOLUME) do
	local id = remote:GetAttribute("bgm_" .. name)
	if typeof(id) == "string" and id ~= "" then
		local s = Instance.new("Sound")
		s.Name = "BGM_" .. name
		s.SoundId = id
		s.Looped = name ~= "clear"
		s.Volume = 0
		s.Parent = SoundService -- クライアントで作った音は自分にだけ聞こえる
		bgm[name] = s
	end
end

-- 設定（音量・視野角など）。中身は下の「設定」の項で読み込み・保存する
local DEFAULT_SETTINGS = { bgm = 70, sfx = 100, ambient = 100, fov = 70, brightness = 0, reduceFlash = false }
local settings = table.clone(DEFAULT_SETTINGS)
local currentBgm: string? = nil

local function playBgm(name: string?)
	currentBgm = name
	for key, s in pairs(bgm) do
		if key ~= name and s.IsPlaying then
			tween(s, 1.5, { Volume = 0 }).Completed:Once(function()
				if currentBgm ~= key then
					s:Stop()
				end
			end)
		end
	end
	local s = name and bgm[name]
	if not s then
		return
	end
	if not s.IsPlaying then
		s.Volume = 0
		s.TimePosition = 0
		s:Play()
	end
	tween(s, 2, { Volume = BGM_VOLUME[name :: string] * settings.bgm / 100 })
end

-- 下の階ほど、ゲーム中の曲の音程をわずかに下げて不穏にする
local function setBgmFloor(floor: number)
	local s = bgm.game
	if s then
		tween(s, 2, { PlaybackSpeed = 1 - math.clamp(10 - floor, 0, 9) * 0.008 })
	end
end

-- あそびかた
local howPanel = Instance.new("Frame")
howPanel.Name = "HowToPanel"
howPanel.AnchorPoint = Vector2.new(0.5, 0.5)
howPanel.Position = UDim2.fromScale(0.5, 0.5)
howPanel.Size = UDim2.fromScale(0.6, 0.62)
howPanel.BackgroundColor3 = Color3.fromRGB(14, 14, 18)
howPanel.BackgroundTransparency = 0.08
howPanel.BorderSizePixel = 0
howPanel.Visible = false
howPanel.ZIndex = 5
howPanel.Parent = titleRoot
local howSize = Instance.new("UISizeConstraint")
howSize.MinSize = Vector2.new(300, 260)
howSize.MaxSize = Vector2.new(760, 520)
howSize.Parent = howPanel
local howStroke = Instance.new("UIStroke")
howStroke.Color = Color3.fromRGB(60, 60, 66)
howStroke.Parent = howPanel

label(howPanel, {
	Position = UDim2.fromScale(0.07, 0.07),
	Size = UDim2.fromScale(0.86, 0.1),
	Text = "あそびかた",
	TextXAlignment = Enum.TextXAlignment.Left,
	ZIndex = 6,
})
label(howPanel, {
	Position = UDim2.fromScale(0.07, 0.22),
	Size = UDim2.fromScale(0.86, 0.52),
	Font = Enum.Font.Gotham,
	Text = "夜の団地の10階から、外を目指す。\n\n"
		.. "廊下を歩いて、いつもと違うところがないか確かめる。\n"
		.. "・異変があれば → 引き返す\n"
		.. "・異変がなければ → 奥の階段へ進む\n\n"
		.. "正しければ1階下へ。間違えると10階からやり直し。\n"
		.. "10階は必ずいつもどおりの廊下。よく覚えておこう。",
	TextXAlignment = Enum.TextXAlignment.Left,
	TextYAlignment = Enum.TextYAlignment.Top,
	ZIndex = 6,
})
local closeButton = Instance.new("TextButton")
closeButton.Name = "Close"
closeButton.AnchorPoint = Vector2.new(0.5, 1)
closeButton.Position = UDim2.fromScale(0.5, 0.93)
closeButton.Size = UDim2.fromScale(0.3, 0.1)
closeButton.BackgroundColor3 = Color3.fromRGB(40, 40, 46)
closeButton.BorderSizePixel = 0
closeButton.Font = Enum.Font.GothamBold
closeButton.Text = "とじる"
closeButton.TextColor3 = WHITE
closeButton.TextScaled = true
closeButton.ZIndex = 6
closeButton.Parent = howPanel
local closePad = Instance.new("UIPadding")
closePad.PaddingTop = UDim.new(0.2, 0)
closePad.PaddingBottom = UDim.new(0.2, 0)
closePad.Parent = closeButton

-- ランキング
local rankPanel = howPanel:Clone()
rankPanel.Name = "RankingPanel"
for _, child in ipairs(rankPanel:GetChildren()) do
	if child:IsA("TextLabel") then
		child:Destroy()
	end
end
rankPanel.Parent = titleRoot
local rankClose = rankPanel:FindFirstChild("Close") :: TextButton

label(rankPanel, {
	Position = UDim2.fromScale(0.07, 0.06),
	Size = UDim2.fromScale(0.86, 0.09),
	Text = "ランキング　ベストタイム TOP10",
	TextXAlignment = Enum.TextXAlignment.Left,
	ZIndex = 6,
})

local rankList = Instance.new("Frame")
rankList.Name = "List"
rankList.BackgroundTransparency = 1
rankList.Position = UDim2.fromScale(0.07, 0.18)
rankList.Size = UDim2.fromScale(0.86, 0.62)
rankList.ZIndex = 6
rankList.Parent = rankPanel

local rankNote = label(rankPanel, {
	Position = UDim2.fromScale(0.07, 0.4),
	Size = UDim2.fromScale(0.86, 0.08),
	Font = Enum.Font.Gotham,
	TextColor3 = DIM,
	Text = "",
	ZIndex = 6,
})

local ROWS = 10
local rowLabels = {}
for i = 1, ROWS do
	local row = Instance.new("Frame")
	row.Name = "Row" .. i
	row.BackgroundColor3 = Color3.new(1, 1, 1)
	row.BackgroundTransparency = if i % 2 == 0 then 0.96 else 1
	row.BorderSizePixel = 0
	row.Position = UDim2.fromScale(0, (i - 1) / ROWS)
	row.Size = UDim2.fromScale(1, 1 / ROWS)
	row.ZIndex = 6
	row.Parent = rankList
	local common = { ZIndex = 7, Size = UDim2.fromScale(0.12, 0.8), Position = UDim2.fromScale(0.02, 0.1) }
	local rankText = label(row, common)
	local nameText = label(row, { ZIndex = 7, Font = Enum.Font.Gotham, TextXAlignment = Enum.TextXAlignment.Left, Size = UDim2.fromScale(0.6, 0.7), Position = UDim2.fromScale(0.16, 0.15) })
	local timeText = label(row, { ZIndex = 7, TextXAlignment = Enum.TextXAlignment.Right, Size = UDim2.fromScale(0.2, 0.7), Position = UDim2.fromScale(0.78, 0.15) })
	rowLabels[i] = { row = row, rank = rankText, name = nameText, time = timeText }
end

local function updateRanking()
	local status = remote:GetAttribute("RankingStatus")
	local ok, list = pcall(function()
		return HttpService:JSONDecode(remote:GetAttribute("Ranking") or "[]")
	end)
	if not ok then
		list = {}
	end
	for i = 1, ROWS do
		local r = rowLabels[i]
		local entry = list[i]
		r.row.Visible = entry ~= nil
		if entry then
			local isMe = entry.userId == player.UserId
			local color = if isMe then Color3.fromRGB(255, 120, 110) elseif i <= 3 then WHITE else DIM
			r.rank.Text = tostring(entry.rank)
			r.name.Text = entry.name .. (if isMe then "（あなた）" else "")
			r.time.Text = formatTime(entry.time)
			r.rank.TextColor3, r.name.TextColor3, r.time.TextColor3 = color, color, color
		end
	end
	if #list > 0 then
		rankNote.Text = ""
	elseif status == "unavailable" or status == "error" then
		rankNote.Text = "ランキングを読み込めませんでした"
	elseif status == "loading" then
		rankNote.Text = "読み込み中…"
	else
		rankNote.Text = "まだ記録がありません。最初の1人になろう"
	end
end
remote:GetAttributeChangedSignal("Ranking"):Connect(updateRanking)
remote:GetAttributeChangedSignal("RankingStatus"):Connect(updateRanking)
updateRanking()

---------------------------------------------------------------- パネル共通（あそびかたパネルを型にする）
local openPanels = { howPanel, rankPanel }
local function closeAllPanels()
	for _, panel in ipairs(openPanels) do
		panel.Visible = false
	end
end
local function openPanel(panel: Frame)
	closeAllPanels()
	panel.Visible = true
end
local function newPanel(name: string, titleText: string): (Frame, TextButton)
	local panel = howPanel:Clone()
	panel.Name = name
	for _, child in ipairs(panel:GetChildren()) do
		if child:IsA("TextLabel") then
			child:Destroy()
		end
	end
	panel.Parent = titleRoot
	label(panel, {
		Position = UDim2.fromScale(0.07, 0.06),
		Size = UDim2.fromScale(0.86, 0.09),
		Text = titleText,
		TextXAlignment = Enum.TextXAlignment.Left,
		ZIndex = 6,
	})
	local close = panel:FindFirstChild("Close") :: TextButton
	close.Activated:Connect(function()
		panel.Visible = false
	end)
	table.insert(openPanels, panel)
	return panel, close
end

local function smallButton(parent: Instance, props: { [string]: any }): TextButton
	local b = Instance.new("TextButton")
	b.AutoButtonColor = true
	b.BackgroundColor3 = Color3.fromRGB(40, 40, 46)
	b.BorderSizePixel = 0
	b.Font = Enum.Font.GothamBold
	b.TextColor3 = WHITE
	b.TextScaled = true
	b.ZIndex = 7
	local pad = Instance.new("UIPadding")
	pad.PaddingTop = UDim.new(0.18, 0)
	pad.PaddingBottom = UDim.new(0.18, 0)
	pad.PaddingLeft = UDim.new(0.06, 0)
	pad.PaddingRight = UDim.new(0.06, 0)
	pad.Parent = b
	for k, v in pairs(props) do
		(b :: any)[k] = v
	end
	b.Parent = parent
	return b
end

local function decodeAttr(inst: Instance, name: string, fallback: any): any
	local ok, value = pcall(function()
		return HttpService:JSONDecode(inst:GetAttribute(name) or "")
	end)
	return if ok and value ~= nil then value else fallback
end

---------------------------------------------------------------- ショップ
local shopConfig = decodeAttr(remote, "ShopConfig", { passes = {}, products = {} })
local shopPanel = newPanel("ShopPanel", "ショップ")
local shopRows = {}
local updateShop: () -> ()

-- 「アイテム」「ペット」「着せ替え」のタブ。中身はそれぞれのページ（パネルと同じ大きさの透明な枠）に入れる
local function shopPage(name: string): Frame
	local f = Instance.new("Frame")
	f.Name = name
	f.BackgroundTransparency = 1
	f.Size = UDim2.fromScale(1, 1)
	f.ZIndex = 6
	f.Parent = shopPanel
	return f
end
local itemPage = shopPage("Items")
local petPage = shopPage("PetsPage")
petPage.Visible = false
local dressPage = shopPage("DressPage")
dressPage.Visible = false
-- 着せ替えは数が多いので、スクロールできる一覧にする
local dressShopScroll = Instance.new("ScrollingFrame")
dressShopScroll.BackgroundTransparency = 1
dressShopScroll.BorderSizePixel = 0
dressShopScroll.Position = UDim2.fromScale(0.07, 0.17)
dressShopScroll.Size = UDim2.fromScale(0.86, 0.55)
dressShopScroll.ScrollBarThickness = 6
dressShopScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
dressShopScroll.CanvasSize = UDim2.new()
dressShopScroll.ZIndex = 6
dressShopScroll.Parent = dressPage
local dressShopLayout = Instance.new("UIListLayout")
dressShopLayout.SortOrder = Enum.SortOrder.LayoutOrder
dressShopLayout.Padding = UDim.new(0, 6)
dressShopLayout.Parent = dressShopScroll
label(dressPage, {
	Position = UDim2.fromScale(0.07, 0.74),
	Size = UDim2.fromScale(0.86, 0.1),
	Font = Enum.Font.Gotham,
	Text = "買ったアイテムは、いま連れているペットにすぐ付けます。\nタイトル画面の「ペット」→「着せ替え」で、ほかのペットにも付けられます。",
	TextColor3 = DIM,
	TextXAlignment = Enum.TextXAlignment.Left,
	ZIndex = 6,
})
local shopTabs = {}
local function selectShopTab(name: string)
	itemPage.Visible = name == "items"
	petPage.Visible = name == "pets"
	dressPage.Visible = name == "dress"
	for key, b in pairs(shopTabs) do
		b.BackgroundColor3 = if key == name then Color3.fromRGB(150, 30, 26) else Color3.fromRGB(40, 40, 46)
	end
end
for i, t in ipairs({ { "items", "アイテム" }, { "pets", "ペット" }, { "dress", "着せ替え" } }) do
	local b = smallButton(shopPanel, {
		Name = "Tab_" .. t[1],
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(0.93 - (3 - i) * 0.165, 0.065),
		Size = UDim2.fromScale(0.155, 0.075),
		Text = t[2],
	})
	b.Activated:Connect(function()
		selectShopTab(t[1])
	end)
	shopTabs[t[1]] = b
end
selectShopTab("items")

local function addShopRow(item, kind: "pass" | "product", index: number)
	local row = Instance.new("Frame")
	row.Name = item.key
	row.BackgroundColor3 = Color3.new(1, 1, 1)
	row.BackgroundTransparency = 0.96
	row.BorderSizePixel = 0
	row.Position = UDim2.fromScale(0.07, 0.17 + (index - 1) * 0.14)
	row.Size = UDim2.fromScale(0.86, 0.125)
	row.ZIndex = 6
	if item.tab == "dress" then
		row.LayoutOrder = index
		row.Size = UDim2.new(1, -10, 0, 58)
		row.Parent = dressShopScroll
	else
		row.Parent = if item.tab == "pets" then petPage else itemPage
	end
	label(row, {
		Position = UDim2.fromScale(0.03, 0.08),
		Size = UDim2.fromScale(0.62, 0.45),
		Text = (if item.pet then "ペット：" elseif item.item then "着せ替え：" else "") .. item.name .. (if kind == "pass" then "　ゲームパス" else ""),
		TextXAlignment = Enum.TextXAlignment.Left,
		ZIndex = 7,
	})
	label(row, {
		Position = UDim2.fromScale(0.03, 0.55),
		Size = UDim2.fromScale(0.62, 0.35),
		Font = Enum.Font.Gotham,
		Text = item.desc,
		TextColor3 = DIM,
		TextXAlignment = Enum.TextXAlignment.Left,
		ZIndex = 7,
	})
	local buy = smallButton(row, {
		Name = "Buy",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.fromScale(0.97, 0.5),
		Size = UDim2.fromScale(0.28, 0.7),
		Text = "…",
	})
	local entry = { item = item, kind = kind, button = buy, price = nil :: number? }
	table.insert(shopRows, entry)

	if item.id ~= 0 then
		task.spawn(function()
			local ok, info = pcall(function()
				return MarketplaceService:GetProductInfo(item.id, if kind == "pass" then Enum.InfoType.GamePass else Enum.InfoType.Product)
			end)
			if ok and info then
				entry.price = info.PriceInRobux
			end
			updateShop()
		end)
	end

	buy.Activated:Connect(function()
		if item.id == 0 then
			return
		end
		if kind == "pass" then
			if player:GetAttribute("Pass_" .. item.key) ~= true then
				MarketplaceService:PromptGamePassPurchase(player, item.id)
			end
		else
			MarketplaceService:PromptProductPurchase(player, item.id)
		end
	end)
end

-- お守りの所持数と、使う／使わないの切り替え
local charmInfo = label(itemPage, {
	Position = UDim2.fromScale(0.07, 0.74),
	Size = UDim2.fromScale(0.5, 0.06),
	Font = Enum.Font.Gotham,
	TextXAlignment = Enum.TextXAlignment.Left,
	ZIndex = 6,
})
local charmToggle = smallButton(itemPage, {
	Name = "CharmToggle",
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.fromScale(0.93, 0.725),
	Size = UDim2.fromScale(0.36, 0.08),
})
label(itemPage, {
	Position = UDim2.fromScale(0.07, 0.81),
	Size = UDim2.fromScale(0.86, 0.04),
	Font = Enum.Font.Gotham,
	Text = "※お守りを使ったプレイは、ベストタイムとランキングに記録されません",
	TextColor3 = DIM,
	TextXAlignment = Enum.TextXAlignment.Left,
	ZIndex = 6,
})
charmToggle.Activated:Connect(function()
	remote:FireServer("setCharm", player:GetAttribute("CharmEnabled") == false)
end)

updateShop = function()
	for _, entry in ipairs(shopRows) do
		local b = entry.button
		if entry.item.id == 0 then
			b.Text = "準備中"
			b.TextColor3 = DIM
		elseif entry.kind == "pass" and player:GetAttribute("Pass_" .. entry.item.key) == true then
			b.Text = "所持済み"
			b.TextColor3 = DIM
		else
			b.Text = if entry.price then ("R$ %d"):format(entry.price) else "購入"
			b.TextColor3 = WHITE
		end
	end
	local charms = player:GetAttribute("Charms") or 0
	charmInfo.Text = ("所持しているお守り：%d 個"):format(charms)
	local enabled = player:GetAttribute("CharmEnabled") ~= false
	charmToggle.Text = if enabled then "お守りを使う：ON" else "お守りを使う：OFF"
	charmToggle.TextColor3 = if enabled then WHITE else DIM
end

do
	local i, j, k = 0, 0, 0
	for _, pass in ipairs(shopConfig.passes) do
		if pass.tab == "pets" then
			j += 1
			addShopRow(pass, "pass", j)
		elseif pass.tab == "dress" then
			k += 1
			addShopRow(pass, "pass", k)
		else
			i += 1
			addShopRow(pass, "pass", i)
		end
	end
	for _, product in ipairs(shopConfig.products) do
		if product.tab ~= "gacha" then -- ガチャ券はガチャ画面で売る
			i += 1
			addShopRow(product, "product", i)
		end
	end
end
label(petPage, {
	Position = UDim2.fromScale(0.07, 0.74),
	Size = UDim2.fromScale(0.86, 0.1),
	Font = Enum.Font.Gotham,
	Text = "買ったペットはすぐに連れて行きます。タイトル画面の「ペット」で入れ替えられます。\nペットは見た目だけで、異変は教えてくれません。",
	TextColor3 = DIM,
	TextXAlignment = Enum.TextXAlignment.Left,
	ZIndex = 6,
})
player.AttributeChanged:Connect(function(name)
	if name:sub(1, 5) == "Pass_" or name == "Charms" or name == "CharmEnabled" then
		updateShop()
	end
end)
updateShop()

---------------------------------------------------------------- 異変図鑑
local bookPanel
do
	local anomalyList = decodeAttr(remote, "AnomalyList", {})
	bookPanel = newPanel("EncyclopediaPanel", "異変図鑑")
	local bookCount = label(bookPanel, {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(0.93, 0.07),
		Size = UDim2.fromScale(0.3, 0.07),
		Font = Enum.Font.Gotham,
		TextColor3 = DIM,
		TextXAlignment = Enum.TextXAlignment.Right,
		ZIndex = 6,
	})

	local bookScroll = Instance.new("ScrollingFrame")
	bookScroll.Name = "List"
	bookScroll.BackgroundTransparency = 1
	bookScroll.BorderSizePixel = 0
	bookScroll.Position = UDim2.fromScale(0.07, 0.17)
	bookScroll.Size = UDim2.fromScale(0.86, 0.62)
	bookScroll.ScrollBarThickness = 6
	bookScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	bookScroll.CanvasSize = UDim2.new()
	bookScroll.ZIndex = 6
	bookScroll.Parent = bookPanel
	local bookLayout = Instance.new("UIListLayout")
	bookLayout.SortOrder = Enum.SortOrder.LayoutOrder
	bookLayout.Padding = UDim.new(0, 4)
	bookLayout.Parent = bookScroll

	local bookEntries = {}
	for i, a in ipairs(anomalyList) do
		local l = label(bookScroll, {
			LayoutOrder = i,
			Size = UDim2.new(1, -10, 0, 26),
			Font = Enum.Font.Gotham,
			TextXAlignment = Enum.TextXAlignment.Left,
			ZIndex = 7,
		})
		bookEntries[a.id] = { label = l, index = i, desc = a.desc, event = a.event }
	end

	-- パスを持っていない人向けの案内
	local bookLocked = Instance.new("Frame")
	bookLocked.Name = "Locked"
	bookLocked.BackgroundTransparency = 1
	bookLocked.Position = UDim2.fromScale(0.07, 0.25)
	bookLocked.Size = UDim2.fromScale(0.86, 0.5)
	bookLocked.ZIndex = 6
	bookLocked.Parent = bookPanel
	label(bookLocked, {
		Size = UDim2.fromScale(1, 0.5),
		Font = Enum.Font.Gotham,
		Text = "引き返して見つけた異変は、自動で記録されています。\n「異変図鑑」ゲームパスで、その内容を見返せます。",
		ZIndex = 7,
	})
	local bookBuy = smallButton(bookLocked, {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.65),
		Size = UDim2.fromScale(0.45, 0.22),
		Text = "ショップを見る",
	})
	bookBuy.Activated:Connect(function()
		bookPanel.Visible = false
		shopPanel.Visible = true
	end)

	local function updateBook()
		local found = {}
		for _, id in ipairs(decodeAttr(player, "Found", {})) do
			found[id] = true
		end
		-- 期間限定の異変は数に入れない（一覧の最後に「限定」として出す）
		local count, total = 0, 0
		for _, a in ipairs(anomalyList) do
			if not a.event then
				total += 1
				if found[a.id] then
					count += 1
				end
			end
		end
		bookCount.Text = ("発見 %d / %d"):format(count, total)
		local unlocked = player:GetAttribute("Pass_encyclopedia") == true
		bookScroll.Visible = unlocked
		bookLocked.Visible = not unlocked
		for id, e in pairs(bookEntries) do
			local isFound = found[id] == true
			local head = if e.event then "限定" else ("No.%02d"):format(e.index)
			e.label.Text = ("%s　%s"):format(head, if isFound then e.desc else "？？？")
			e.label.TextColor3 = if isFound then WHITE else DIM
		end
	end
	player.AttributeChanged:Connect(function(name)
		if name == "Found" or name == "Pass_encyclopedia" then
			updateBook()
		end
	end)
	updateBook()
end

---------------------------------------------------------------- 実績
local achList = decodeAttr(remote, "AchievementList", {})
local achPanel = newPanel("AchievementsPanel", "実績")
local achCount = label(achPanel, {
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.fromScale(0.93, 0.07),
	Size = UDim2.fromScale(0.3, 0.07),
	Font = Enum.Font.Gotham,
	TextColor3 = DIM,
	TextXAlignment = Enum.TextXAlignment.Right,
	ZIndex = 6,
})

local achScroll = Instance.new("ScrollingFrame")
achScroll.Name = "List"
achScroll.BackgroundTransparency = 1
achScroll.BorderSizePixel = 0
achScroll.Position = UDim2.fromScale(0.07, 0.17)
achScroll.Size = UDim2.fromScale(0.86, 0.62)
achScroll.ScrollBarThickness = 6
achScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
achScroll.CanvasSize = UDim2.new()
achScroll.ZIndex = 6
achScroll.Parent = achPanel
local achLayout = Instance.new("UIListLayout")
achLayout.SortOrder = Enum.SortOrder.LayoutOrder
achLayout.Padding = UDim.new(0, 6)
achLayout.Parent = achScroll

local achEntries = {}
for i, a in ipairs(achList) do
	local row = Instance.new("Frame")
	row.LayoutOrder = i
	row.Size = UDim2.new(1, -10, 0, 44)
	row.BackgroundColor3 = Color3.fromRGB(30, 30, 36)
	row.BorderSizePixel = 0
	row.ZIndex = 7
	row.Parent = achScroll
	local mark = label(row, {
		Position = UDim2.new(0, 6, 0, 6),
		Size = UDim2.new(0, 32, 0, 32),
		ZIndex = 8,
	})
	local name = label(row, {
		Position = UDim2.new(0, 46, 0, 3),
		Size = UDim2.new(1, -52, 0, 20),
		TextXAlignment = Enum.TextXAlignment.Left,
		ZIndex = 8,
	})
	local desc = label(row, {
		Position = UDim2.new(0, 46, 0, 24),
		Size = UDim2.new(1, -52, 0, 16),
		Font = Enum.Font.Gotham,
		TextXAlignment = Enum.TextXAlignment.Left,
		ZIndex = 8,
	})
	achEntries[a.id] = { def = a, mark = mark, name = name, desc = desc, row = row }
end

local function updateAchievements()
	local got = decodeAttr(player, "Achievements", {})
	local count = 0
	for _, a in ipairs(achList) do
		local e = achEntries[a.id]
		local unlocked = got[a.id] ~= nil
		if unlocked then
			count += 1
		end
		local secret = a.hidden and not unlocked
		e.mark.Text = if unlocked then "★" else "・"
		e.mark.TextColor3 = if unlocked then Color3.fromRGB(240, 200, 90) else DIM
		e.name.Text = if secret then "？？？" else a.name
		e.name.TextColor3 = if unlocked then WHITE else DIM
		e.desc.Text = if secret then "隠し実績" else a.desc
		e.desc.TextColor3 = DIM
		e.row.BackgroundColor3 = if unlocked then Color3.fromRGB(44, 40, 30) else Color3.fromRGB(30, 30, 36)
	end
	achCount.Text = ("解除 %d / %d"):format(count, #achList)
end
player.AttributeChanged:Connect(function(name)
	if name == "Achievements" then
		updateAchievements()
	end
end)
updateAchievements()

-- 解除したときの通知（画面右上。続けて解除したら順番に出す）
local toastGui = Instance.new("ScreenGui")
toastGui.Name = "IhenDanchiToast"
toastGui.ResetOnSpawn = false
toastGui.DisplayOrder = 40 -- 暗転や設定画面より上
toastGui.Parent = player.PlayerGui

local toast = Instance.new("Frame")
toast.Name = "Toast"
toast.AnchorPoint = Vector2.new(1, 0)
toast.Position = UDim2.new(1, 340, 0, 16)
toast.Size = UDim2.new(0, 300, 0, 64)
toast.BackgroundColor3 = Color3.fromRGB(22, 20, 16)
toast.BackgroundTransparency = 0.1
toast.BorderSizePixel = 0
toast.Parent = toastGui
local toastStroke = Instance.new("UIStroke")
toastStroke.Color = Color3.fromRGB(240, 200, 90)
toastStroke.Thickness = 1.5
toastStroke.Parent = toast
local toastHeader = label(toast, {
	Position = UDim2.new(0, 12, 0, 6),
	Size = UDim2.new(1, -24, 0, 16),
	Font = Enum.Font.Gotham,
	Text = "",
	TextColor3 = Color3.fromRGB(240, 200, 90),
	TextXAlignment = Enum.TextXAlignment.Left,
})
local toastName = label(toast, {
	Position = UDim2.new(0, 12, 0, 24),
	Size = UDim2.new(1, -24, 0, 20),
	TextXAlignment = Enum.TextXAlignment.Left,
})
local toastDesc = label(toast, {
	Position = UDim2.new(0, 12, 0, 45),
	Size = UDim2.new(1, -24, 0, 14),
	Font = Enum.Font.Gotham,
	TextColor3 = DIM,
	TextXAlignment = Enum.TextXAlignment.Left,
})

local toastQueue = {}
local toastRunning = false
local function showToast(info)
	table.insert(toastQueue, info)
	if toastRunning then
		return
	end
	toastRunning = true
	task.spawn(function()
		while #toastQueue > 0 do
			local item = table.remove(toastQueue, 1)
			toastHeader.Text = item.header or "★ 実績解除"
			toastName.Text = item.name or ""
			toastDesc.Text = item.desc or ""
			tween(toast, 0.35, { Position = UDim2.new(1, -16, 0, 16) })
			task.wait(3.5)
			tween(toast, 0.35, { Position = UDim2.new(1, 340, 0, 16) })
			task.wait(0.45)
		end
		toastRunning = false
	end)
end

---------------------------------------------------------------- デイリーミッション
local dailyPanel
local GOLD
do
	dailyPanel = newPanel("DailyPanel", "デイリーミッション")
	local dailyReset = label(dailyPanel, {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(0.93, 0.07),
		Size = UDim2.fromScale(0.4, 0.07),
		Font = Enum.Font.Gotham,
		TextColor3 = DIM,
		TextXAlignment = Enum.TextXAlignment.Right,
		ZIndex = 6,
	})
	label(dailyPanel, {
		Position = UDim2.fromScale(0.07, 0.16),
		Size = UDim2.fromScale(0.86, 0.05),
		Font = Enum.Font.Gotham,
		Text = "毎日0時（日本時間）に入れ替わります。",
		TextColor3 = DIM,
		TextXAlignment = Enum.TextXAlignment.Left,
		ZIndex = 6,
	})

	GOLD = Color3.fromRGB(240, 200, 90)
	local dailyRows = {}
	for i = 1, 3 do
		local row = Instance.new("Frame")
		row.Position = UDim2.fromScale(0.07, 0.24 + (i - 1) * 0.14)
		row.Size = UDim2.fromScale(0.86, 0.12)
		row.BackgroundColor3 = Color3.fromRGB(30, 30, 36)
		row.BorderSizePixel = 0
		row.ZIndex = 6
		row.Parent = dailyPanel
		local text = label(row, {
			Position = UDim2.fromScale(0.04, 0.1),
			Size = UDim2.fromScale(0.72, 0.5),
			TextXAlignment = Enum.TextXAlignment.Left,
			ZIndex = 7,
		})
		local count = label(row, {
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.fromScale(0.96, 0.1),
			Size = UDim2.fromScale(0.2, 0.5),
			Font = Enum.Font.Gotham,
			TextXAlignment = Enum.TextXAlignment.Right,
			ZIndex = 7,
		})
		local barBack = Instance.new("Frame")
		barBack.Position = UDim2.fromScale(0.04, 0.72)
		barBack.Size = UDim2.fromScale(0.92, 0.12)
		barBack.BackgroundColor3 = Color3.fromRGB(55, 55, 62)
		barBack.BorderSizePixel = 0
		barBack.ZIndex = 7
		barBack.Parent = row
		local bar = Instance.new("Frame")
		bar.Size = UDim2.fromScale(0, 1)
		bar.BackgroundColor3 = RED
		bar.BorderSizePixel = 0
		bar.ZIndex = 8
		bar.Parent = barBack
		dailyRows[i] = { row = row, text = text, count = count, bar = bar }
	end
	local dailyReward = label(dailyPanel, {
		Position = UDim2.fromScale(0.07, 0.68),
		Size = UDim2.fromScale(0.86, 0.06),
		Font = Enum.Font.Gotham,
		TextXAlignment = Enum.TextXAlignment.Left,
		ZIndex = 6,
	})

	local dailyResetAt = 0
	local function updateDaily()
		local info = decodeAttr(player, "Daily", nil)
		if not info then
			for i, r in ipairs(dailyRows) do
				r.text.Text = if i == 1 then "読み込み中…" else ""
				r.count.Text = ""
				r.bar.Size = UDim2.fromScale(0, 1)
			end
			dailyReward.Text = ""
			dailyButton.Text = "デイリーミッション"
			return
		end
		dailyResetAt = info.resetAt or 0
		local doneCount = 0
		for i, r in ipairs(dailyRows) do
			local m = info.missions[i]
			if m then
				local done = m.progress >= m.target
				if done then
					doneCount += 1
				end
				r.text.Text = (if done then "✓ " else "") .. m.text
				r.text.TextColor3 = if done then GOLD else WHITE
				r.count.Text = ("%d / %d"):format(m.progress, m.target)
				r.count.TextColor3 = if done then GOLD else DIM
				r.bar.BackgroundColor3 = if done then GOLD else RED
				r.bar.Size = UDim2.fromScale(m.progress / m.target, 1)
			end
		end
		if info.rewarded then
			dailyReward.Text = "今日のごほうびは受け取りました。また明日。"
			dailyReward.TextColor3 = GOLD
		else
			dailyReward.Text = ("3つすべて達成すると、お守り×%d とガチャ券×1 がもらえます。"):format(info.reward or 1)
			dailyReward.TextColor3 = WHITE
		end
		dailyButton.Text = ("デイリーミッション（%d/3）"):format(doneCount)
	end
	player.AttributeChanged:Connect(function(name)
		if name == "Daily" then
			updateDaily()
		end
	end)
	updateDaily()

	-- 入れ替わりまでの残り時間（パネルを開いているときだけ数える）
	task.spawn(function()
		while true do
			if dailyPanel.Visible and dailyResetAt > 0 then
				local left = math.max(0, math.floor(dailyResetAt - workspace:GetServerTimeNow()))
				dailyReset.Text = ("入れ替えまで %d:%02d:%02d"):format(left // 3600, left // 60 % 60, left % 60)
			end
			task.wait(1)
		end
	end)
end

---------------------------------------------------------------- ログインボーナス
local loginResult
local maybeShowLogin
do
	local loginPanel = newPanel("LoginBonusPanel", "ログインボーナス")
	local loginStreak = label(loginPanel, {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(0.93, 0.07),
		Size = UDim2.fromScale(0.4, 0.07),
		Font = Enum.Font.Gotham,
		TextColor3 = DIM,
		TextXAlignment = Enum.TextXAlignment.Right,
		ZIndex = 6,
	})
	label(loginPanel, {
		Position = UDim2.fromScale(0.07, 0.16),
		Size = UDim2.fromScale(0.86, 0.05),
		Font = Enum.Font.Gotham,
		Text = "毎日1回スタンプがもらえます。1日でも空くと1日目に戻ります。",
		TextColor3 = DIM,
		TextXAlignment = Enum.TextXAlignment.Left,
		ZIndex = 6,
	})

	local loginCells = {}
	for i = 1, 7 do
		local cell = Instance.new("Frame")
		cell.Position = UDim2.fromScale(0.07 + (i - 1) * 0.124, 0.27)
		cell.Size = UDim2.fromScale(0.116, 0.3)
		cell.BackgroundColor3 = Color3.fromRGB(30, 30, 36)
		cell.BorderSizePixel = 0
		cell.ZIndex = 6
		cell.Parent = loginPanel
		local stroke = Instance.new("UIStroke")
		stroke.Color = GOLD
		stroke.Thickness = 2
		stroke.Enabled = false
		stroke.Parent = cell
		local dayText = label(cell, {
			Position = UDim2.fromScale(0.05, 0.05),
			Size = UDim2.fromScale(0.9, 0.2),
			Font = Enum.Font.Gotham,
			Text = ("%d日目"):format(i),
			TextColor3 = DIM,
			ZIndex = 7,
		})
		local stamp = label(cell, {
			Position = UDim2.fromScale(0.1, 0.3),
			Size = UDim2.fromScale(0.8, 0.38),
			Text = "",
			TextColor3 = RED,
			ZIndex = 7,
		})
		local reward = label(cell, {
			Position = UDim2.fromScale(0.05, 0.74),
			Size = UDim2.fromScale(0.9, 0.2),
			Font = Enum.Font.Gotham,
			TextColor3 = WHITE,
			ZIndex = 7,
		})
		loginCells[i] = { cell = cell, stroke = stroke, dayText = dayText, stamp = stamp, reward = reward }
	end

	loginResult = label(loginPanel, {
		Position = UDim2.fromScale(0.07, 0.62),
		Size = UDim2.fromScale(0.86, 0.06),
		Font = Enum.Font.Gotham,
		Text = "",
		TextColor3 = GOLD,
		ZIndex = 6,
	})
	local loginClaim = smallButton(loginPanel, {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.71),
		Size = UDim2.fromScale(0.36, 0.1),
		Text = "受け取る",
		BackgroundColor3 = Color3.fromRGB(150, 30, 26),
	})

	local loginInfo = nil
	local function updateLogin()
		loginInfo = decodeAttr(player, "LoginBonus", nil)
		if not loginInfo then
			return
		end
		local today = loginInfo.day
		for i, c in ipairs(loginCells) do
			local charms = loginInfo.rewards[i] or 0
			c.reward.Text = if charms > 0 then ("お守り×%d"):format(charms) else "スタンプ"
			c.reward.TextColor3 = if charms > 0 then GOLD else DIM
			-- 今日より前の日と、受け取った今日には印を押す
			local stamped = i < today or (i == today and loginInfo.claimed)
			c.stamp.Text = if stamped then "済" else ""
			c.stroke.Enabled = i == today
			c.dayText.TextColor3 = if i == today then WHITE else DIM
			c.cell.BackgroundColor3 = if stamped then Color3.fromRGB(44, 40, 30) else Color3.fromRGB(30, 30, 36)
		end
		loginStreak.Text = ("連続 %d日"):format(if loginInfo.claimed then loginInfo.streak else loginInfo.streak - 1)
		loginClaim.Visible = not loginInfo.claimed
		if not loginInfo.claimed then
			loginResult.Text = ""
		elseif loginResult.Text == "" then
			loginResult.Text = "今日のスタンプは押しました。また明日。"
		end
	end

	-- タイトル画面にいて、まだ受け取っていなければ自動で開く（ほかのパネルを見ている間は邪魔しない）
	maybeShowLogin = function()
		if not inTitle or not loginInfo or loginInfo.claimed or loginPanel.Visible then
			return
		end
		for _, panel in ipairs(openPanels) do
			if panel.Visible then
				return
			end
		end
		openPanel(loginPanel)
	end

	player.AttributeChanged:Connect(function(name)
		if name == "LoginBonus" then
			updateLogin()
			maybeShowLogin()
		end
	end)
	updateLogin()

	loginClaim.Activated:Connect(function()
		loginClaim.Visible = false
		remote:FireServer("claimLogin")
	end)
end

---------------------------------------------------------------- フレンド招待
do
	local inviteOpen = smallButton(titleRoot, {
		Name = "InviteButton",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -24, 0, 20),
		Size = UDim2.new(0, 190, 0, 40),
		Text = "フレンドを招待",
		BackgroundColor3 = Color3.fromRGB(40, 40, 46),
		ZIndex = 3,
	})
	local inviteStroke = Instance.new("UIStroke")
	inviteStroke.Color = GOLD
	inviteStroke.Thickness = 1
	inviteStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	inviteStroke.Parent = inviteOpen

	-- トレード広場（別の場所）へ移動するボタン
	local plazaOpen = smallButton(titleRoot, {
		Name = "PlazaButton",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -226, 0, 20),
		Size = UDim2.new(0, 170, 0, 40),
		Text = "トレード広場へ",
		BackgroundColor3 = Color3.fromRGB(40, 40, 46),
		ZIndex = 3,
	})
	local plazaStroke = Instance.new("UIStroke")
	plazaStroke.Color = GOLD
	plazaStroke.Thickness = 1
	plazaStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	plazaStroke.Parent = plazaOpen
	local plazaBusy = false
	plazaOpen.Activated:Connect(function()
		if plazaBusy then
			return
		end
		plazaBusy = true
		plazaOpen.Text = "移動しています…"
		remote:FireServer("goPlaza")
		task.delay(8, function()
			plazaBusy = false
			plazaOpen.Text = "トレード広場へ"
		end)
	end)

	local invitePanel = newPanel("InvitePanel", "フレンド招待ボーナス")
	local inviteInfo = label(invitePanel, {
		Position = UDim2.fromScale(0.07, 0.18),
		Size = UDim2.fromScale(0.86, 0.3),
		Font = Enum.Font.Gotham,
		Text = "",
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		ZIndex = 6,
	})
	local inviteCount = label(invitePanel, {
		Position = UDim2.fromScale(0.07, 0.52),
		Size = UDim2.fromScale(0.86, 0.07),
		Text = "",
		TextColor3 = GOLD,
		ZIndex = 6,
	})
	local inviteStatus = label(invitePanel, {
		Position = UDim2.fromScale(0.07, 0.61),
		Size = UDim2.fromScale(0.86, 0.05),
		Font = Enum.Font.Gotham,
		Text = "",
		TextColor3 = DIM,
		ZIndex = 6,
	})
	local inviteSend = smallButton(invitePanel, {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.7),
		Size = UDim2.fromScale(0.4, 0.1),
		Text = "フレンドを招待する",
		BackgroundColor3 = Color3.fromRGB(150, 30, 26),
	})

	local function updateInvite()
		local info = decodeAttr(player, "Invite", { count = 0, max = 5, reward = 1, welcome = 1 })
		inviteInfo.Text = ("招待したフレンドが、はじめてこのゲームに来てくれると\n"
			.. "・あなたに お守り×%d（%d人まで）\n"
			.. "・来てくれたフレンドに お守り×%d\n"
			.. "招待の通知から入ってもらったときだけ数えます。"):format(info.reward, info.max, info.welcome)
		inviteCount.Text = ("来てくれたフレンド %d / %d 人"):format(math.min(info.count, info.max), info.max)
	end
	player.AttributeChanged:Connect(function(name)
		if name == "Invite" then
			updateInvite()
		end
	end)
	updateInvite()

	inviteOpen.Activated:Connect(function()
		inviteStatus.Text = ""
		openPanel(invitePanel)
	end)

	local inviting = false
	inviteSend.Activated:Connect(function()
		if inviting then
			return
		end
		inviting = true
		local okCheck, canInvite = pcall(function()
			return SocialService:CanSendGameInviteAsync(player)
		end)
		if not okCheck or not canInvite then
			inviteStatus.Text = "いまは招待を送れません（アカウントの設定を確かめてください）"
			inviting = false
			return
		end
		local okPrompt = pcall(function()
			local options = Instance.new("ExperienceInviteOptions")
			options.PromptMessage = "いっしょに異変を探そう"
			-- 招待した人がわかるように、自分の UserId を付けておく
			options.LaunchData = HttpService:JSONEncode({ ref = player.UserId })
			SocialService:PromptGameInvite(player, options)
		end)
		inviteStatus.Text = if okPrompt then "" else "招待画面を開けませんでした"
		inviting = false
	end)
end

---------------------------------------------------------------- 期間限定イベント
do
	local eventBanner = Instance.new("TextButton")
	eventBanner.Name = "EventBanner"
	eventBanner.AnchorPoint = Vector2.new(1, 0)
	eventBanner.Position = UDim2.new(1, -24, 0, 70)
	eventBanner.Size = UDim2.new(0, 260, 0, 58)
	eventBanner.BackgroundColor3 = Color3.fromRGB(24, 28, 36)
	eventBanner.BackgroundTransparency = 0.15
	eventBanner.BorderSizePixel = 0
	eventBanner.AutoButtonColor = true
	eventBanner.Text = ""
	eventBanner.ZIndex = 3
	eventBanner.Visible = false
	eventBanner.Parent = titleRoot
	local bannerStroke = Instance.new("UIStroke")
	bannerStroke.Thickness = 1.5
	bannerStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	bannerStroke.Parent = eventBanner
	local bannerTitle = label(eventBanner, {
		Position = UDim2.new(0, 10, 0, 6),
		Size = UDim2.new(1, -20, 0, 24),
		TextXAlignment = Enum.TextXAlignment.Left,
		ZIndex = 4,
	})
	local bannerSub = label(eventBanner, {
		Position = UDim2.new(0, 10, 0, 33),
		Size = UDim2.new(1, -20, 0, 17),
		Font = Enum.Font.Gotham,
		TextColor3 = DIM,
		TextXAlignment = Enum.TextXAlignment.Left,
		ZIndex = 4,
	})

	local eventPanel = newPanel("EventPanel", "期間限定イベント")
	local eventName = label(eventPanel, {
		Position = UDim2.fromScale(0.07, 0.16),
		Size = UDim2.fromScale(0.86, 0.07),
		TextXAlignment = Enum.TextXAlignment.Left,
		ZIndex = 6,
	})
	local eventPeriod = label(eventPanel, {
		Position = UDim2.fromScale(0.07, 0.24),
		Size = UDim2.fromScale(0.86, 0.045),
		Font = Enum.Font.Gotham,
		TextColor3 = DIM,
		TextXAlignment = Enum.TextXAlignment.Left,
		ZIndex = 6,
	})
	local eventDesc = label(eventPanel, {
		Position = UDim2.fromScale(0.07, 0.31),
		Size = UDim2.fromScale(0.86, 0.1),
		Font = Enum.Font.Gotham,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		ZIndex = 6,
	})
	local eventGoal = label(eventPanel, {
		Position = UDim2.fromScale(0.07, 0.45),
		Size = UDim2.fromScale(0.65, 0.055),
		TextXAlignment = Enum.TextXAlignment.Left,
		ZIndex = 6,
	})
	local eventCount = label(eventPanel, {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(0.93, 0.45),
		Size = UDim2.fromScale(0.2, 0.055),
		Font = Enum.Font.Gotham,
		TextXAlignment = Enum.TextXAlignment.Right,
		ZIndex = 6,
	})
	local eventBarBack = Instance.new("Frame")
	eventBarBack.Position = UDim2.fromScale(0.07, 0.52)
	eventBarBack.Size = UDim2.fromScale(0.86, 0.02)
	eventBarBack.BackgroundColor3 = Color3.fromRGB(55, 55, 62)
	eventBarBack.BorderSizePixel = 0
	eventBarBack.ZIndex = 6
	eventBarBack.Parent = eventPanel
	local eventBar = Instance.new("Frame")
	eventBar.Size = UDim2.fromScale(0, 1)
	eventBar.BorderSizePixel = 0
	eventBar.ZIndex = 7
	eventBar.Parent = eventBarBack
	local eventPerks = label(eventPanel, {
		Position = UDim2.fromScale(0.07, 0.58),
		Size = UDim2.fromScale(0.86, 0.22),
		Font = Enum.Font.Gotham,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		ZIndex = 6,
	})

	local function formatLeft(seconds: number): string
		seconds = math.max(0, math.floor(seconds))
		local days = seconds // 86400
		if days >= 1 then
			return ("%d日"):format(days)
		end
		return ("%d時間%d分"):format(seconds // 3600, seconds // 60 % 60)
	end
	local function formatDate(unix: number): string
		-- 日本時間で表示する
		local t = DateTime.fromUnixTimestamp(unix + 9 * 3600):ToUniversalTime()
		return ("%d/%d"):format(t.Month, t.Day)
	end

	local function updateEvent()
		local info = decodeAttr(remote, "Event", {})
		local now = workspace:GetServerTimeNow()
		local e = info.active
		if e then
			local color = Color3.fromRGB(e.color[1], e.color[2], e.color[3])
			local prog = decodeAttr(player, "EventProgress", nil)
			local progress = if prog and prog.id == e.id then prog.progress else 0
			local rewarded = prog ~= nil and prog.id == e.id and prog.rewarded == true
			eventBanner.Visible = true
			bannerStroke.Color = color
			bannerTitle.Text = "開催中：" .. e.name
			bannerTitle.TextColor3 = color
			bannerSub.Text = ("あと %s　%s"):format(formatLeft(e.endsAt - now), if rewarded then "目標達成！" else ("目標 %d/%d"):format(progress, e.target))
			eventName.Text = e.name
			eventName.TextColor3 = color
			eventPeriod.Text = ("%s 〜 %s（のこり %s）"):format(formatDate(e.startsAt), formatDate(e.endsAt - 1), formatLeft(e.endsAt - now))
			eventDesc.Text = e.desc
			eventGoal.Text = (if rewarded then "✓ " else "") .. e.goalText
			eventGoal.TextColor3 = if rewarded then GOLD else WHITE
			eventCount.Text = ("%d / %d"):format(progress, e.target)
			eventBar.BackgroundColor3 = if rewarded then GOLD else color
			eventBar.Size = UDim2.fromScale(math.clamp(progress / e.target, 0, 1), 1)
			local perks = {
				("・目標を達成すると お守り×%d%s"):format(e.rewardCharms, if rewarded then "（受け取り済み）" else ""),
				"・期間中だけの異変が出ます（図鑑には「限定」として残ります）",
			}
			if e.dailyBonus > 0 then
				table.insert(perks, ("・デイリーミッションのごほうびが お守り+%d"):format(e.dailyBonus))
			end
			eventPerks.Text = table.concat(perks, "\n")
		elseif info.upcoming then
			eventBanner.Visible = true
			bannerStroke.Color = DIM
			bannerTitle.Text = "予告：" .. info.upcoming.name
			bannerTitle.TextColor3 = WHITE
			bannerSub.Text = ("%s からはじまります"):format(formatDate(info.upcoming.startsAt))
			eventName.Text = info.upcoming.name
			eventName.TextColor3 = WHITE
			eventPeriod.Text = ("%s からはじまります"):format(formatDate(info.upcoming.startsAt))
			eventDesc.Text = "お楽しみに。"
			eventGoal.Text = ""
			eventCount.Text = ""
			eventBar.Size = UDim2.fromScale(0, 1)
			eventPerks.Text = ""
		else
			eventBanner.Visible = false
		end
	end
	remote:GetAttributeChangedSignal("Event"):Connect(updateEvent)
	player.AttributeChanged:Connect(function(name)
		if name == "EventProgress" then
			updateEvent()
		end
	end)
	updateEvent()
	task.spawn(function()
		while true do
			task.wait(30) -- 残り時間の表示を更新
			updateEvent()
		end
	end)
	eventBanner.Activated:Connect(function()
		openPanel(eventPanel)
	end)
end

---------------------------------------------------------------- ペット
-- 形はすべて Part の組み合わせ。原点＝足もとの中心、-Z が前。
local PET_SHAPES = {}
local function petPart(model: Model, size: Vector3, offset: CFrame, color: Color3, material: Enum.Material?, ball: boolean?): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Size = size
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	if ball then
		p.Shape = Enum.PartType.Ball
	end
	p:SetAttribute("Offset", offset)
	p.Parent = model
	return p
end
local function v(x, y, z)
	return CFrame.new(x, y, z)
end
local function eyes(model, y, z, dx, size, color, material)
	for _, sx in ipairs({ -1, 1 }) do
		petPart(model, Vector3.new(size, size, size), v(sx * dx, y, z), color, material or Enum.Material.Neon, true)
	end
end

PET_SHAPES.cat = { fly = false, build = function(m)
	local black = Color3.fromRGB(22, 22, 26)
	petPart(m, Vector3.new(0.6, 0.55, 1.1), v(0, 0.6, 0), black)
	petPart(m, Vector3.new(0.62, 0.62, 0.62), v(0, 1.05, -0.62), black, nil, true)
	for _, sx in ipairs({ -1, 1 }) do
		petPart(m, Vector3.new(0.14, 0.26, 0.14), v(sx * 0.18, 1.4, -0.62) * CFrame.Angles(0, 0, sx * -0.3), black)
		for _, z in ipairs({ -0.4, 0.4 }) do
			petPart(m, Vector3.new(0.15, 0.4, 0.15), v(sx * 0.2, 0.2, z), black)
		end
	end
	petPart(m, Vector3.new(0.12, 0.12, 0.8), v(0, 1.0, 0.75) * CFrame.Angles(math.rad(50), 0, 0), black)
	eyes(m, 1.1, -0.9, 0.13, 0.12, Color3.fromRGB(240, 220, 80))
end }

PET_SHAPES.shiba = { fly = false, build = function(m)
	local tan = Color3.fromRGB(205, 130, 60)
	local cream = Color3.fromRGB(245, 235, 215)
	petPart(m, Vector3.new(0.7, 0.65, 1.3), v(0, 0.7, 0), tan)
	petPart(m, Vector3.new(0.72, 0.66, 0.66), v(0, 1.2, -0.75), tan)
	petPart(m, Vector3.new(0.4, 0.3, 0.35), v(0, 1.07, -1.2), cream)
	petPart(m, Vector3.new(0.12, 0.1, 0.08), v(0, 1.18, -1.38), Color3.new(0, 0, 0))
	for _, sx in ipairs({ -1, 1 }) do
		petPart(m, Vector3.new(0.2, 0.28, 0.12), v(sx * 0.22, 1.62, -0.72), tan)
		for _, z in ipairs({ -0.45, 0.45 }) do
			petPart(m, Vector3.new(0.18, 0.45, 0.18), v(sx * 0.22, 0.22, z), tan)
		end
	end
	petPart(m, Vector3.new(0.35, 0.35, 0.35), v(0, 1.2, 0.65), cream, nil, true)
	eyes(m, 1.3, -1.08, 0.16, 0.1, Color3.new(0, 0, 0), Enum.Material.SmoothPlastic)
end }

PET_SHAPES.owl = { fly = true, build = function(m)
	local brown = Color3.fromRGB(120, 90, 60)
	petPart(m, Vector3.new(0.9, 1, 0.8), v(0, 0, 0), brown, nil, true)
	petPart(m, Vector3.new(0.75, 0.75, 0.7), v(0, 0.6, -0.05), brown, nil, true)
	for _, sx in ipairs({ -1, 1 }) do
		petPart(m, Vector3.new(0.12, 0.6, 0.5), v(sx * 0.48, 0, 0.05), Color3.fromRGB(95, 70, 45))
		petPart(m, Vector3.new(0.12, 0.22, 0.12), v(sx * 0.22, 1.0, -0.05), brown)
		petPart(m, Vector3.new(0.3, 0.3, 0.3), v(sx * 0.17, 0.65, -0.33), Color3.fromRGB(245, 240, 225), Enum.Material.SmoothPlastic, true)
		petPart(m, Vector3.new(0.13, 0.13, 0.13), v(sx * 0.17, 0.65, -0.47), Color3.fromRGB(255, 190, 40), Enum.Material.Neon, true)
	end
	petPart(m, Vector3.new(0.1, 0.14, 0.12), v(0, 0.5, -0.42), Color3.fromRGB(230, 170, 50))
end }

PET_SHAPES.goldfish = { fly = true, build = function(m)
	local bowl = petPart(m, Vector3.new(1.3, 1.3, 1.3), v(0, 0, 0), Color3.fromRGB(190, 225, 255), Enum.Material.Glass, true)
	bowl.Transparency = 0.7
	local orange = Color3.fromRGB(255, 110, 40)
	petPart(m, Vector3.new(0.3, 0.35, 0.55), v(0, 0, 0), orange, nil, true)
	petPart(m, Vector3.new(0.06, 0.3, 0.25), v(0, 0, 0.35), orange)
	eyes(m, 0.05, -0.2, 0.1, 0.06, Color3.new(0, 0, 0), Enum.Material.SmoothPlastic)
end }

PET_SHAPES.snowbunny = { fly = false, build = function(m)
	local white = Color3.fromRGB(245, 247, 252)
	petPart(m, Vector3.new(0.8, 0.75, 0.9), v(0, 0.4, 0), white, Enum.Material.Snow, true)
	petPart(m, Vector3.new(0.6, 0.6, 0.6), v(0, 0.95, -0.35), white, Enum.Material.Snow, true)
	for _, sx in ipairs({ -1, 1 }) do
		petPart(m, Vector3.new(0.14, 0.6, 0.1), v(sx * 0.13, 1.5, -0.3) * CFrame.Angles(0, 0, sx * -0.15), white, Enum.Material.Snow)
	end
	petPart(m, Vector3.new(0.25, 0.25, 0.25), v(0, 0.45, 0.45), white, Enum.Material.Snow, true)
	eyes(m, 1.0, -0.62, 0.13, 0.09, Color3.fromRGB(220, 30, 40))
end }

PET_SHAPES.bat = { fly = true, build = function(m)
	local dark = Color3.fromRGB(35, 28, 40)
	petPart(m, Vector3.new(0.55, 0.55, 0.55), v(0, 0, 0), dark, nil, true)
	for _, sx in ipairs({ -1, 1 }) do
		petPart(m, Vector3.new(0.12, 0.3, 0.12), v(sx * 0.15, 0.35, 0), dark)
		-- 翼は「Wing」と名前を付けて、動きの処理で羽ばたかせる
		local wing = petPart(m, Vector3.new(0.8, 0.05, 0.45), v(sx * 0.62, 0.05, 0), Color3.fromRGB(55, 40, 60))
		wing.Name = if sx < 0 then "WingL" else "WingR"
	end
	eyes(m, 0.08, -0.25, 0.1, 0.08, Color3.fromRGB(255, 80, 70))
end }

PET_SHAPES.maneki = { fly = false, build = function(m)
	local white = Color3.fromRGB(250, 248, 240)
	petPart(m, Vector3.new(0.8, 0.8, 0.65), v(0, 0.45, 0), white)
	petPart(m, Vector3.new(0.75, 0.65, 0.6), v(0, 1.15, -0.02), white)
	petPart(m, Vector3.new(0.82, 0.1, 0.67), v(0, 0.85, 0), Color3.fromRGB(200, 30, 30))
	petPart(m, Vector3.new(0.18, 0.18, 0.06), v(0, 0.72, -0.35), Color3.fromRGB(240, 200, 60), Enum.Material.Metal, true)
	for _, sx in ipairs({ -1, 1 }) do
		petPart(m, Vector3.new(0.16, 0.22, 0.12), v(sx * 0.24, 1.55, -0.02), white)
		petPart(m, Vector3.new(0.12, 0.06, 0.02), v(sx * 0.15, 1.2, -0.33), Color3.new(0, 0, 0))
	end
	-- 上げた右手
	petPart(m, Vector3.new(0.2, 0.5, 0.2), v(0.45, 1.25, -0.1), white)
	petPart(m, Vector3.new(0.6, 0.3, 0.05), v(0, 0.3, -0.34), Color3.fromRGB(240, 200, 60), Enum.Material.Metal)
end }

PET_SHAPES.jelly = { fly = true, build = function(m)
	local pink = Color3.fromRGB(255, 160, 210)
	local dome = petPart(m, Vector3.new(1, 1, 1), v(0, 0.25, 0), pink, Enum.Material.Neon, true)
	dome.Transparency = 0.45
	for i = 0, 5 do
		local a = i / 6 * math.pi * 2
		local t = petPart(m, Vector3.new(0.06, 0.9, 0.06), v(math.cos(a) * 0.25, -0.35, math.sin(a) * 0.25), pink, Enum.Material.Neon)
		t.Transparency = 0.35
	end
end }

-- 着せ替えアイテムを付ける場所（ペットごと）。s は大きさの倍率。
-- head = 頭のてっぺん、neck = 首、face = 両目のまんなか。nil の場所には付けられない。
local PET_ANCHORS = {
	cat = { s = 0.7, head = Vector3.new(0, 1.36, -0.62), neck = Vector3.new(0, 0.82, -0.42), face = Vector3.new(0, 1.1, -0.93) },
	shiba = { s = 0.8, head = Vector3.new(0, 1.53, -0.75), neck = Vector3.new(0, 0.92, -0.48), face = Vector3.new(0, 1.3, -1.1) },
	owl = { s = 0.75, head = Vector3.new(0, 0.93, -0.05), neck = Vector3.new(0, 0.3, -0.12), face = Vector3.new(0, 0.65, -0.5) },
	goldfish = { s = 0.9, head = Vector3.new(0, 0.63, 0) },
	snowbunny = { s = 0.65, head = Vector3.new(0, 1.22, -0.35), neck = Vector3.new(0, 0.72, -0.22), face = Vector3.new(0, 1.0, -0.65) },
	bat = { s = 0.55, head = Vector3.new(0, 0.27, 0), face = Vector3.new(0, 0.08, -0.28) },
	maneki = { s = 0.8, head = Vector3.new(0, 1.47, -0.02), neck = Vector3.new(0, 0.86, -0.02), face = Vector3.new(0, 1.2, -0.33) },
	jelly = { s = 0.8, head = Vector3.new(0, 0.74, 0) },
}

-- アイテムの形。add(大きさ, 位置, 色, 素材, 形, 回転) で部品を足す（付ける場所が原点、-Z が前）
local BALL, CYL = Enum.PartType.Ball, Enum.PartType.Cylinder
local UPRIGHT = CFrame.Angles(0, 0, math.rad(90)) -- 円柱を縦向きにする
local FACING = CFrame.Angles(0, math.rad(90), 0) -- 円柱の丸い面を前に向ける
local PET_ITEMS = {
	ribbon = function(add)
		local red = Color3.fromRGB(210, 30, 50)
		add(Vector3.new(0.34, 0.22, 0.12), Vector3.new(-0.19, 0.12, 0), red, nil, nil, CFrame.Angles(0, 0, 0.35))
		add(Vector3.new(0.34, 0.22, 0.12), Vector3.new(0.19, 0.12, 0), red, nil, nil, CFrame.Angles(0, 0, -0.35))
		add(Vector3.new(0.14, 0.14, 0.14), Vector3.new(0, 0.1, 0), Color3.fromRGB(170, 20, 40), nil, BALL)
	end,
	knit = function(add)
		add(Vector3.new(0.34, 0.8, 0.8), Vector3.new(0, 0.1, 0), Color3.fromRGB(60, 110, 200), Enum.Material.Fabric, CYL, UPRIGHT)
		add(Vector3.new(0.12, 0.84, 0.84), Vector3.new(0, -0.04, 0), Color3.fromRGB(240, 240, 240), Enum.Material.Fabric, CYL, UPRIGHT)
		add(Vector3.new(0.24, 0.24, 0.24), Vector3.new(0, 0.34, 0), Color3.fromRGB(240, 240, 240), Enum.Material.Fabric, BALL)
	end,
	crown = function(add)
		local gold = Color3.fromRGB(240, 195, 60)
		add(Vector3.new(0.18, 0.66, 0.66), Vector3.new(0, 0.06, 0), gold, Enum.Material.Metal, CYL, UPRIGHT)
		for i = 0, 4 do
			local a = i / 5 * math.pi * 2
			add(Vector3.new(0.1, 0.2, 0.1), Vector3.new(math.cos(a) * 0.28, 0.22, math.sin(a) * 0.28), gold, Enum.Material.Metal)
		end
		add(Vector3.new(0.12, 0.12, 0.12), Vector3.new(0, 0.07, -0.33), Color3.fromRGB(220, 30, 60), Enum.Material.Neon, BALL)
	end,
	witch = function(add)
		local purple = Color3.fromRGB(70, 40, 100)
		add(Vector3.new(0.05, 1.15, 1.15), Vector3.new(0, 0.02, 0), purple, Enum.Material.Fabric, CYL, UPRIGHT)
		add(Vector3.new(0.28, 0.62, 0.62), Vector3.new(0, 0.18, 0), purple, Enum.Material.Fabric, CYL, UPRIGHT)
		add(Vector3.new(0.28, 0.44, 0.44), Vector3.new(0.03, 0.44, 0), purple, Enum.Material.Fabric, CYL, UPRIGHT)
		add(Vector3.new(0.28, 0.26, 0.26), Vector3.new(0.08, 0.68, 0), purple, Enum.Material.Fabric, CYL, UPRIGHT)
		add(Vector3.new(0.09, 0.64, 0.64), Vector3.new(0, 0.08, 0), Color3.fromRGB(240, 180, 60), Enum.Material.Fabric, CYL, UPRIGHT)
	end,
	flowers = function(add)
		local colors = { Color3.fromRGB(255, 150, 190), Color3.fromRGB(255, 240, 130), Color3.fromRGB(180, 200, 255) }
		for i = 0, 7 do
			local a = i / 8 * math.pi * 2
			add(Vector3.new(0.17, 0.17, 0.17), Vector3.new(math.cos(a) * 0.3, 0.04, math.sin(a) * 0.3), colors[i % 3 + 1], nil, BALL)
		end
		add(Vector3.new(0.06, 0.64, 0.64), Vector3.new(0, 0.02, 0), Color3.fromRGB(90, 160, 80), nil, CYL, UPRIGHT)
	end,
	bell = function(add)
		add(Vector3.new(0.1, 0.62, 0.62), Vector3.new(0, 0, 0), Color3.fromRGB(200, 40, 40), Enum.Material.Fabric, CYL, UPRIGHT)
		add(Vector3.new(0.18, 0.18, 0.18), Vector3.new(0, -0.1, -0.32), Color3.fromRGB(240, 200, 60), Enum.Material.Metal, BALL)
	end,
	scarf = function(add)
		add(Vector3.new(0.2, 0.68, 0.68), Vector3.new(0, 0, 0), Color3.fromRGB(200, 50, 50), Enum.Material.Fabric, CYL, UPRIGHT)
		add(Vector3.new(0.16, 0.42, 0.07), Vector3.new(0.16, -0.22, -0.32), Color3.fromRGB(200, 50, 50), Enum.Material.Fabric)
		add(Vector3.new(0.17, 0.06, 0.08), Vector3.new(0.16, -0.38, -0.32), Color3.fromRGB(245, 245, 245), Enum.Material.Fabric)
	end,
	medal = function(add)
		add(Vector3.new(0.06, 0.64, 0.64), Vector3.new(0, 0, 0), Color3.fromRGB(40, 80, 180), Enum.Material.Fabric, CYL, UPRIGHT)
		add(Vector3.new(0.05, 0.26, 0.26), Vector3.new(0, -0.22, -0.34), Color3.fromRGB(240, 195, 60), Enum.Material.Metal, CYL, FACING)
	end,
	bowtie = function(add)
		local black = Color3.fromRGB(25, 25, 30)
		add(Vector3.new(0.2, 0.16, 0.06), Vector3.new(-0.11, 0, -0.33), black, nil, nil, CFrame.Angles(0, 0, 0.2))
		add(Vector3.new(0.2, 0.16, 0.06), Vector3.new(0.11, 0, -0.33), black, nil, nil, CFrame.Angles(0, 0, -0.2))
		add(Vector3.new(0.08, 0.08, 0.08), Vector3.new(0, 0, -0.35), Color3.fromRGB(200, 40, 40), nil, BALL)
	end,
	halo = function(add)
		local glow = Color3.fromRGB(255, 235, 140)
		for i = 0, 11 do
			local a = i / 12 * math.pi * 2
			add(Vector3.new(0.12, 0.06, 0.12), Vector3.new(math.cos(a) * 0.3, 0.32, math.sin(a) * 0.3), glow, Enum.Material.Neon, nil, CFrame.Angles(0, -a, 0))
		end
	end,
	headphones = function(add)
		local band = Color3.fromRGB(40, 40, 48)
		add(Vector3.new(0.08, 0.1, 0.72), Vector3.new(0, 0.06, 0), band, nil, nil, CFrame.Angles(0, math.rad(90), 0))
		for _, sx in ipairs({ -1, 1 }) do
			add(Vector3.new(0.08, 0.3, 0.1), Vector3.new(sx * 0.33, -0.05, 0), band)
			add(Vector3.new(0.12, 0.28, 0.28), Vector3.new(sx * 0.38, -0.22, 0), Color3.fromRGB(220, 60, 80), nil, CYL)
		end
	end,
	bandana = function(add)
		local blue = Color3.fromRGB(40, 90, 190)
		add(Vector3.new(0.14, 0.66, 0.66), Vector3.new(0, 0, 0), blue, Enum.Material.Fabric, CYL, UPRIGHT)
		add(Vector3.new(0.34, 0.26, 0.05), Vector3.new(0, -0.14, -0.33), blue, Enum.Material.Fabric, nil, CFrame.Angles(0, 0, math.rad(45)))
		for _, d in ipairs({ { -0.06, -0.1 }, { 0.07, -0.18 }, { -0.02, -0.26 } }) do
			add(Vector3.new(0.05, 0.05, 0.05), Vector3.new(d[1], d[2], -0.36), Color3.fromRGB(250, 250, 250), nil, BALL)
		end
	end,
	heartglasses = function(add)
		local pink = Color3.fromRGB(255, 90, 160)
		for _, sx in ipairs({ -1, 1 }) do
			-- ハート＝丸2つと、45度回した四角
			add(Vector3.new(0.11, 0.11, 0.04), Vector3.new(sx * 0.14 - 0.04, 0.03, -0.05), pink, Enum.Material.Neon, BALL)
			add(Vector3.new(0.11, 0.11, 0.04), Vector3.new(sx * 0.14 + 0.04, 0.03, -0.05), pink, Enum.Material.Neon, BALL)
			add(Vector3.new(0.11, 0.11, 0.03), Vector3.new(sx * 0.14, -0.02, -0.05), pink, Enum.Material.Neon, nil, CFrame.Angles(0, 0, math.rad(45)))
		end
		add(Vector3.new(0.08, 0.03, 0.03), Vector3.new(0, 0.03, -0.04), pink)
	end,
	sunglasses = function(add)
		local dark = Color3.fromRGB(15, 15, 20)
		add(Vector3.new(0.22, 0.13, 0.04), Vector3.new(-0.14, 0, -0.04), dark, Enum.Material.Glass)
		add(Vector3.new(0.22, 0.13, 0.04), Vector3.new(0.14, 0, -0.04), dark, Enum.Material.Glass)
		add(Vector3.new(0.08, 0.03, 0.03), Vector3.new(0, 0.03, -0.04), dark)
	end,
	glasses = function(add)
		local frame = Color3.fromRGB(120, 80, 40)
		for _, sx in ipairs({ -1, 1 }) do
			add(Vector3.new(0.03, 0.22, 0.22), Vector3.new(sx * 0.14, 0, -0.04), frame, nil, CYL, FACING)
			local lens = add(Vector3.new(0.02, 0.18, 0.18), Vector3.new(sx * 0.14, 0, -0.06), Color3.fromRGB(210, 235, 255), Enum.Material.Glass, CYL, FACING)
			lens.Transparency = 0.6
		end
		add(Vector3.new(0.08, 0.03, 0.03), Vector3.new(0, 0.02, -0.04), frame)
	end,
}

local function petOutfits(): { [string]: { [string]: string } }
	return decodeAttr(player, "PetOutfits", {})
end

-- ペットのモデルに着せ替えアイテムを足す
local function dressPet(m: Model, petId: string)
	local anchors = PET_ANCHORS[petId]
	local outfit = petOutfits()[petId]
	if not anchors or type(outfit) ~= "table" then
		return
	end
	for slot, itemId in pairs(outfit) do
		local anchor = anchors[slot]
		local build = PET_ITEMS[itemId]
		if anchor and build then
			local sc = anchors.s
			build(function(size: Vector3, pos: Vector3, color: Color3, material: Enum.Material?, shape: Enum.PartType?, rot: CFrame?)
				local p = Instance.new("Part")
				p.Anchored = true
				p.CanCollide = false
				p.CanQuery = false
				p.CanTouch = false
				if shape then
					p.Shape = shape
				end
				p.Size = size * sc
				p.Color = color
				p.Material = material or Enum.Material.SmoothPlastic
				p:SetAttribute("Offset", CFrame.new(anchor + pos * sc) * (rot or CFrame.identity))
				p.Parent = m
				return p
			end)
		end
	end
end

PET_SHAPES.hitodama = { fly = true, build = function(m)
	local blue = Color3.fromRGB(120, 200, 255)
	local core = petPart(m, Vector3.new(0.7, 0.7, 0.7), v(0, 0, 0), blue, Enum.Material.Neon, true)
	core.Transparency = 0.15
	-- しっぽのように細くなる炎
	for i, d in ipairs({ { 0.5, 0.28, 0.25 }, { 0.36, 0.45, 0.45 }, { 0.22, 0.6, 0.62 } }) do
		local f = petPart(m, Vector3.new(d[1], d[1], d[1]), v(0, d[2], d[3]), blue, Enum.Material.Neon, true)
		f.Transparency = 0.25 + i * 0.15
	end
	eyes(m, 0.05, -0.33, 0.12, 0.1, Color3.fromRGB(20, 40, 80), Enum.Material.SmoothPlastic)
end }
PET_ANCHORS.hitodama = { s = 0.6, head = Vector3.new(0, 0.36, 0), face = Vector3.new(0, 0.05, -0.36) }

PET_ITEMS.leaf = function(add)
	add(Vector3.new(0.34, 0.04, 0.18), Vector3.new(0.05, 0.08, 0), Color3.fromRGB(90, 170, 70), Enum.Material.Grass, nil, CFrame.Angles(0, 0.4, 0.3))
	add(Vector3.new(0.03, 0.14, 0.03), Vector3.new(-0.1, 0.06, 0), Color3.fromRGB(110, 80, 40))
end
PET_ITEMS.starclip = function(add)
	local gold = Color3.fromRGB(255, 220, 80)
	for i = 0, 4 do
		local a = i / 5 * math.pi * 2
		add(Vector3.new(0.06, 0.16, 0.04), Vector3.new(0.18 + math.sin(a) * 0.07, 0.12 + math.cos(a) * 0.07, -0.1), gold, Enum.Material.Neon, nil, CFrame.Angles(0, 0, -a))
	end
	add(Vector3.new(0.1, 0.1, 0.05), Vector3.new(0.18, 0.12, -0.1), gold, Enum.Material.Neon, BALL)
end
PET_ITEMS.choker = function(add)
	add(Vector3.new(0.08, 0.6, 0.6), Vector3.new(0, 0.02, 0), Color3.fromRGB(20, 20, 24), Enum.Material.Fabric, CYL, UPRIGHT)
	add(Vector3.new(0.1, 0.1, 0.1), Vector3.new(0, -0.04, -0.31), Color3.fromRGB(150, 60, 200), Enum.Material.Neon, BALL)
end
PET_ITEMS.monocle = function(add)
	local gold = Color3.fromRGB(230, 190, 80)
	add(Vector3.new(0.03, 0.24, 0.24), Vector3.new(0.14, 0, -0.05), gold, Enum.Material.Metal, CYL, FACING)
	local lens = add(Vector3.new(0.02, 0.2, 0.2), Vector3.new(0.14, 0, -0.06), Color3.fromRGB(220, 240, 255), Enum.Material.Glass, CYL, FACING)
	lens.Transparency = 0.6
	add(Vector3.new(0.02, 0.3, 0.02), Vector3.new(0.24, -0.18, -0.04), gold, Enum.Material.Metal)
end
PET_ITEMS.pumpkin = function(add)
	local orange = Color3.fromRGB(240, 130, 30)
	add(Vector3.new(0.42, 0.62, 0.62), Vector3.new(0, 0.18, 0), orange, nil, CYL, UPRIGHT)
	add(Vector3.new(0.38, 0.7, 0.5), Vector3.new(0, 0.18, 0), orange, nil, CYL, UPRIGHT)
	add(Vector3.new(0.08, 0.14, 0.08), Vector3.new(0, 0.45, 0), Color3.fromRGB(80, 120, 50))
end
PET_ITEMS.boa = function(add)
	local pink = Color3.fromRGB(255, 170, 210)
	for i = 0, 9 do
		local a = i / 10 * math.pi * 2
		add(Vector3.new(0.17, 0.17, 0.17), Vector3.new(math.cos(a) * 0.3, 0, math.sin(a) * 0.3), pink, Enum.Material.Fabric, BALL)
	end
end

local petModel: Model? = nil
local petParts: { Part } = {}
local petFly = false
local petPos: Vector3? = nil
local petLook = Vector3.new(0, 0, -1)
local petHopUntil = 0
local petClock = 0

local petNameTag: TextLabel? = nil
local function petNames(): { [string]: string }
	return decodeAttr(player, "PetNames", {})
end
local function updatePetNameTag()
	if not petNameTag then
		return
	end
	local name = petNames()[player:GetAttribute("Pet") or ""]
	petNameTag.Text = name or ""
	petNameTag.Visible = name ~= nil
end
player:GetAttributeChangedSignal("PetNames"):Connect(updatePetNameTag)

local currentPetId = ""
local function setPet(id: string)
	if petModel then
		petModel:Destroy()
		petModel = nil
	end
	table.clear(petParts)
	if id ~= currentPetId then
		petPos = nil -- 着せ替えで作り直すときは、その場所のまま
	end
	currentPetId = id
	petNameTag = nil
	local shape = PET_SHAPES[id]
	if not shape then
		return
	end
	local m = Instance.new("Model")
	m.Name = "IhenDanchiPet"
	shape.build(m)
	dressPet(m, id)
	for _, p in ipairs(m:GetChildren()) do
		if p:IsA("BasePart") then
			p.CastShadow = false
			table.insert(petParts, p)
		end
	end
	petFly = shape.fly
	-- 名前の札（名前を付けたときだけ出す）
	local tag = Instance.new("BillboardGui")
	tag.Name = "NameTag"
	tag.Adornee = petParts[1]
	tag.Size = UDim2.new(0, 160, 0, 26)
	local hasHat = (petOutfits()[id] or {}).head ~= nil
	tag.StudsOffset = Vector3.new(0, (if petFly then 1.2 else 1.9) + (if hasHat then 0.5 else 0), 0)
	tag.MaxDistance = 40
	tag.LightInfluence = 0
	tag.Parent = m
	local tagText = label(tag, {
		Name = "Text",
		Size = UDim2.fromScale(1, 1),
		Font = Enum.Font.GothamBold,
		TextColor3 = WHITE,
		TextStrokeTransparency = 0.4,
		Text = "",
	})
	petNameTag = tagText
	m.Parent = workspace
	petModel = m
	updatePetNameTag()
end

-- うれしいとき（正しい道を選んだ・クリア）にぴょんと跳ねる
local function petHop(seconds: number)
	petHopUntil = os.clock() + seconds
end

RunService.RenderStepped:Connect(function(dt)
	if not petModel then
		return
	end
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not root or not hum then
		return
	end
	petClock += dt
	local groundY = root.Position.Y - (hum.HipHeight + root.Size.Y / 2)
	-- 右ななめ前に並んで歩く
	local side = (root.CFrame * CFrame.new(2.4, 0, -0.6)).Position
	local target = Vector3.new(side.X, groundY, side.Z)
	if petFly then
		target += Vector3.new(0, 2.6 + math.sin(petClock * 2) * 0.2, 0)
	end
	if not petPos or (petPos - target).Magnitude > 20 then
		petPos = target -- 階を移ったときなどはすぐ横に
	end
	local old = petPos :: Vector3
	local new = old:Lerp(target, 1 - math.exp(-dt * 6))
	petPos = new
	local move = Vector3.new(new.X - old.X, 0, new.Z - old.Z)
	local speed = move.Magnitude / math.max(dt, 1e-3)
	if speed > 0.5 then
		petLook = move.Unit
	else
		local lv = root.CFrame.LookVector
		petLook = Vector3.new(lv.X, 0, lv.Z).Unit
	end
	local y = 0
	if not petFly and speed > 2 then
		y = math.abs(math.sin(petClock * 12)) * 0.18 -- 歩くときの小さな上下
	end
	if os.clock() < petHopUntil then
		y += math.abs(math.sin(petClock * 9)) * 0.9
	end
	local base = CFrame.lookAt(new, new + petLook) + Vector3.new(0, y, 0)
	local flap = math.sin(petClock * 14) * 0.6
	for _, p in ipairs(petParts) do
		local cf = base * (p:GetAttribute("Offset") :: CFrame)
		if p.Name == "WingL" then
			cf = base * CFrame.new(-0.25, 0.05, 0) * CFrame.Angles(0, 0, -flap) * CFrame.new(-0.37, 0, 0)
		elseif p.Name == "WingR" then
			cf = base * CFrame.new(0.25, 0.05, 0) * CFrame.Angles(0, 0, flap) * CFrame.new(0.37, 0, 0)
		end
		p.CFrame = cf
	end
end)

player:GetAttributeChangedSignal("Pet"):Connect(function()
	setPet(player:GetAttribute("Pet") or "")
end)
player:GetAttributeChangedSignal("PetOutfits"):Connect(function()
	setPet(player:GetAttribute("Pet") or "")
end)
setPet(player:GetAttribute("Pet") or "")

-- ペット一覧のパネル
local petList = decodeAttr(remote, "PetList", {})
local petPanel = newPanel("PetPanel", "ペット")
label(petPanel, {
	Position = UDim2.fromScale(0.07, 0.15),
	Size = UDim2.fromScale(0.86, 0.045),
	Font = Enum.Font.Gotham,
	Text = "いっしょに廊下を歩いてくれます。見た目だけで、異変は教えてくれません。",
	TextColor3 = DIM,
	TextXAlignment = Enum.TextXAlignment.Left,
	ZIndex = 6,
})
local petScroll = Instance.new("ScrollingFrame")
petScroll.BackgroundTransparency = 1
petScroll.BorderSizePixel = 0
petScroll.Position = UDim2.fromScale(0.07, 0.22)
petScroll.Size = UDim2.fromScale(0.86, 0.6)
petScroll.ScrollBarThickness = 6
petScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
petScroll.CanvasSize = UDim2.new()
petScroll.ZIndex = 6
petScroll.Parent = petPanel
local petLayout = Instance.new("UIListLayout")
petLayout.SortOrder = Enum.SortOrder.LayoutOrder
petLayout.Padding = UDim.new(0, 6)
petLayout.Parent = petScroll

local petRows = {}
local openNameDialog: (string) -> ()
local openGacha: () -> ()
local openDressDialog: (string) -> ()
local function addPetRow(order: number, id: string, name: string, desc: string)
	local row = Instance.new("Frame")
	row.LayoutOrder = order
	row.Size = UDim2.new(1, -10, 0, 50)
	row.BackgroundColor3 = Color3.fromRGB(30, 30, 36)
	row.BorderSizePixel = 0
	row.ZIndex = 7
	row.Parent = petScroll
	local nameLabel = label(row, {
		Position = UDim2.new(0, 10, 0, 5),
		Size = UDim2.new(1, -290, 0, 22),
		Text = name,
		TextXAlignment = Enum.TextXAlignment.Left,
		ZIndex = 8,
	})
	local descLabel = label(row, {
		Position = UDim2.new(0, 10, 0, 29),
		Size = UDim2.new(1, -290, 0, 16),
		Font = Enum.Font.Gotham,
		Text = desc,
		TextColor3 = DIM,
		TextXAlignment = Enum.TextXAlignment.Left,
		ZIndex = 8,
	})
	local button = smallButton(row, {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -8, 0.5, 0),
		Size = UDim2.new(0, 128, 0, 36),
		Text = "",
		ZIndex = 8,
	})
	local nameButton = smallButton(row, {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -142, 0.5, 0),
		Size = UDim2.new(0, 64, 0, 36),
		Text = "名前",
		ZIndex = 8,
		Visible = false,
	})
	nameButton.Activated:Connect(function()
		openNameDialog(id)
	end)
	local dressButton = smallButton(row, {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -212, 0.5, 0),
		Size = UDim2.new(0, 64, 0, 36),
		Text = "着せ替え",
		ZIndex = 8,
		Visible = false,
	})
	dressButton.Activated:Connect(function()
		openDressDialog(id)
	end)
	button.Activated:Connect(function()
		local r = petRows[id]
		if r.unlocked and player:GetAttribute("Pet") ~= id then
			remote:FireServer("equipPet", id)
		elseif not r.unlocked and r.pass then
			-- 買えるペット：ショップのペットのページを開く
			openPanel(shopPanel)
			selectShopTab("pets")
		elseif not r.unlocked and r.gacha then
			openGacha()
		end
	end)
	petRows[id] = { row = row, name = nameLabel, desc = descLabel, button = button, nameButton = nameButton, dressButton = dressButton, unlocked = false }
end
addPetRow(0, "", "連れて行かない", "ひとりで見回る")
for i, def in ipairs(petList) do
	addPetRow(i, def.id, def.name, def.desc)
end

local knownPets: { [string]: boolean }? = nil -- 新しく仲間になったペットの通知用
local function updatePets()
	local got = decodeAttr(player, "Achievements", {})
	local gachaOwned = decodeAttr(player, "Gacha", { items = {}, pets = {} })
	local names = petNames()
	local current = player:GetAttribute("Pet") or ""
	local unlockedNow = {}
	for _, def in ipairs(petList) do
		local r = petRows[def.id]
		if def.pass then
			r.unlocked = player:GetAttribute("Pass_" .. def.pass) == true
		elseif def.gacha then
			r.unlocked = gachaOwned.pets[def.id] == true
		else
			r.unlocked = def.requires == nil or got[def.requires] ~= nil
		end
		r.pass = def.pass
		r.gacha = def.gacha
		unlockedNow[def.id] = r.unlocked
		local custom = names[def.id]
		r.name.Text = if custom and r.unlocked then ("%s（%s）"):format(custom, def.name) elseif r.unlocked or def.pass or def.gacha then def.name else "？？？"
		r.nameButton.Visible = r.unlocked
		r.dressButton.Visible = r.unlocked
		r.desc.Text = if r.unlocked then def.desc else ("条件：%s"):format(def.requiresText)
		r.name.TextColor3 = if r.unlocked then WHITE else DIM
	end
	petRows[""].unlocked = true
	for id, r in pairs(petRows) do
		local equipped = id == current
		r.button.Text = if equipped then "連れている" elseif r.unlocked then (if id == "" then "外す" else "連れて行く") elseif r.pass then "ショップへ" elseif r.gacha then "ガチャへ" else "まだ"
		r.button.BackgroundColor3 = if equipped then Color3.fromRGB(110, 90, 40) elseif r.unlocked then Color3.fromRGB(150, 30, 26) else Color3.fromRGB(40, 40, 46)
		r.button.AutoButtonColor = (r.unlocked or r.pass ~= nil or r.gacha == true) and not equipped
		if (r.pass or r.gacha) and not r.unlocked then
			r.button.BackgroundColor3 = Color3.fromRGB(60, 50, 30)
		end
		r.row.BackgroundColor3 = if equipped then Color3.fromRGB(44, 40, 30) else Color3.fromRGB(30, 30, 36)
	end
	-- 読み込み後に新しく仲間になったペットを知らせる（最初の読み込みでは出さない）
	if player:GetAttribute("Achievements") ~= nil then
		if knownPets then
			for _, def in ipairs(petList) do
				if unlockedNow[def.id] and not knownPets[def.id] and not def.pass then -- 買ったペットは連れて行くので通知しない
					showToast({ header = "♪ 新しいペット", name = def.name .. "が仲間になった", desc = "タイトル画面の「ペット」から連れて行けます" })
				end
			end
		end
		knownPets = unlockedNow
	end
end
player.AttributeChanged:Connect(function(name)
	if name == "Achievements" or name == "Pet" or name == "PetNames" or name == "Gacha" or name:sub(1, 9) == "Pass_pet_" then
		updatePets()
	end
end)
updatePets()

-- 名前を付ける小窓
local nameDialog = Instance.new("Frame")
nameDialog.Name = "NameDialog"
nameDialog.AnchorPoint = Vector2.new(0.5, 0.5)
nameDialog.Position = UDim2.fromScale(0.5, 0.5)
nameDialog.Size = UDim2.fromScale(0.7, 0.5)
nameDialog.BackgroundColor3 = Color3.fromRGB(20, 20, 24)
nameDialog.BorderSizePixel = 0
nameDialog.ZIndex = 20
nameDialog.Visible = false
nameDialog.Parent = petPanel
local nameDialogStroke = Instance.new("UIStroke")
nameDialogStroke.Color = GOLD
nameDialogStroke.Parent = nameDialog
local nameDialogTitle = label(nameDialog, {
	Position = UDim2.fromScale(0.06, 0.06),
	Size = UDim2.fromScale(0.88, 0.16),
	TextXAlignment = Enum.TextXAlignment.Left,
	ZIndex = 21,
})
local nameBox = Instance.new("TextBox")
nameBox.Position = UDim2.fromScale(0.06, 0.28)
nameBox.Size = UDim2.fromScale(0.88, 0.2)
nameBox.BackgroundColor3 = Color3.fromRGB(40, 40, 46)
nameBox.BorderSizePixel = 0
nameBox.Font = Enum.Font.Gotham
nameBox.TextScaled = true
nameBox.TextColor3 = WHITE
nameBox.PlaceholderText = "名前（12文字まで）"
nameBox.PlaceholderColor3 = DIM
nameBox.ClearTextOnFocus = false
nameBox.Text = ""
nameBox.ZIndex = 21
nameBox.Parent = nameDialog
local namePad = Instance.new("UIPadding")
namePad.PaddingLeft = UDim.new(0.03, 0)
namePad.PaddingTop = UDim.new(0.15, 0)
namePad.PaddingBottom = UDim.new(0.15, 0)
namePad.Parent = nameBox
local nameStatus = label(nameDialog, {
	Position = UDim2.fromScale(0.06, 0.52),
	Size = UDim2.fromScale(0.88, 0.1),
	Font = Enum.Font.Gotham,
	Text = "",
	TextColor3 = DIM,
	ZIndex = 21,
})
local function dialogButton(text: string, x: number, color: Color3): TextButton
	return smallButton(nameDialog, {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(x, 0.7),
		Size = UDim2.fromScale(0.27, 0.18),
		Text = text,
		BackgroundColor3 = color,
		ZIndex = 21,
	})
end
local nameOk = dialogButton("決定", 0.2, Color3.fromRGB(150, 30, 26))
local nameClear = dialogButton("名前を消す", 0.5, Color3.fromRGB(40, 40, 46))
local nameCancel = dialogButton("やめる", 0.8, Color3.fromRGB(40, 40, 46))

local namingId = ""
openNameDialog = function(id: string)
	namingId = id
	local def = nil
	for _, d in ipairs(petList) do
		if d.id == id then
			def = d
		end
	end
	nameDialogTitle.Text = ("%sに名前を付ける"):format(if def then def.name else "ペット")
	nameBox.Text = petNames()[id] or ""
	nameStatus.Text = "ほかの人に見せても大丈夫な名前にしてください"
	nameStatus.TextColor3 = DIM
	nameDialog.Visible = true
end
local function sendName(name: string)
	if utf8.len(name) and (utf8.len(name) :: number) > 12 then
		nameStatus.Text = "名前は12文字までです"
		nameStatus.TextColor3 = RED
		return
	end
	nameStatus.Text = "確認しています…"
	nameStatus.TextColor3 = DIM
	remote:FireServer("renamePet", { id = namingId, name = name })
end
nameOk.Activated:Connect(function()
	sendName(nameBox.Text)
end)
nameBox.FocusLost:Connect(function(enter)
	if enter and nameDialog.Visible then
		sendName(nameBox.Text)
	end
end)
nameClear.Activated:Connect(function()
	sendName("")
end)
nameCancel.Activated:Connect(function()
	nameDialog.Visible = false
end)
-- 着せ替えの小窓
local petItems = decodeAttr(remote, "PetItems", {})
local SLOT_NAMES = { head = "頭", neck = "首", face = "顔" }
local dressDialog = nameDialog:Clone()
dressDialog.Name = "DressDialog"
for _, c in ipairs(dressDialog:GetChildren()) do
	if not c:IsA("UIStroke") then
		c:Destroy()
	end
end
dressDialog.Size = UDim2.fromScale(0.9, 0.86)
dressDialog.Parent = petPanel
local dressTitle = label(dressDialog, {
	Position = UDim2.fromScale(0.05, 0.03),
	Size = UDim2.fromScale(0.6, 0.08),
	TextXAlignment = Enum.TextXAlignment.Left,
	ZIndex = 21,
})
local dressClose = smallButton(dressDialog, {
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.fromScale(0.96, 0.025),
	Size = UDim2.fromScale(0.2, 0.08),
	Text = "閉じる",
	ZIndex = 21,
})
dressClose.Activated:Connect(function()
	dressDialog.Visible = false
end)
local dressScroll = Instance.new("ScrollingFrame")
dressScroll.BackgroundTransparency = 1
dressScroll.BorderSizePixel = 0
dressScroll.Position = UDim2.fromScale(0.05, 0.14)
dressScroll.Size = UDim2.fromScale(0.9, 0.82)
dressScroll.ScrollBarThickness = 6
dressScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
dressScroll.CanvasSize = UDim2.new()
dressScroll.ZIndex = 21
dressScroll.Parent = dressDialog
local dressLayout = Instance.new("UIListLayout")
dressLayout.SortOrder = Enum.SortOrder.LayoutOrder
dressLayout.Padding = UDim.new(0, 5)
dressLayout.Parent = dressScroll

local dressingId = ""
local dressRows = {}
for i, it in ipairs(petItems) do
	local row = Instance.new("Frame")
	row.LayoutOrder = i
	row.Size = UDim2.new(1, -10, 0, 40)
	row.BackgroundColor3 = Color3.fromRGB(30, 30, 36)
	row.BorderSizePixel = 0
	row.ZIndex = 22
	row.Parent = dressScroll
	local nameLabel = label(row, {
		Position = UDim2.new(0, 10, 0, 3),
		Size = UDim2.new(1, -150, 0, 19),
		TextXAlignment = Enum.TextXAlignment.Left,
		ZIndex = 23,
	})
	local note = label(row, {
		Position = UDim2.new(0, 10, 0, 23),
		Size = UDim2.new(1, -150, 0, 14),
		Font = Enum.Font.Gotham,
		TextColor3 = DIM,
		TextXAlignment = Enum.TextXAlignment.Left,
		ZIndex = 23,
	})
	local b = smallButton(row, {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -6, 0.5, 0),
		Size = UDim2.new(0, 124, 0, 30),
		Text = "",
		ZIndex = 23,
	})
	local entry = { def = it, name = nameLabel, note = note, button = b, row = row, state = "" }
	b.Activated:Connect(function()
		if entry.state == "wear" then
			remote:FireServer("petOutfit", { pet = dressingId, slot = it.slot, item = it.id })
		elseif entry.state == "worn" then
			remote:FireServer("petOutfit", { pet = dressingId, slot = it.slot, item = "" })
		elseif entry.state == "shop" then
			dressDialog.Visible = false
			openPanel(shopPanel)
			selectShopTab("dress")
		elseif entry.state == "gacha" then
			dressDialog.Visible = false
			openGacha()
		end
	end)
	dressRows[i] = entry
end

local function updateDress()
	if not dressDialog.Visible then
		return
	end
	local got = decodeAttr(player, "Achievements", {})
	local outfit = petOutfits()[dressingId] or {}
	local anchors = PET_ANCHORS[dressingId] or {}
	for _, e in ipairs(dressRows) do
		local it = e.def
		local owned = false
		if it.gacha then
			owned = decodeAttr(player, "Gacha", { items = {} }).items[it.id] == true
		elseif it.passes then
			for _, key in ipairs(it.passes) do
				if player:GetAttribute("Pass_" .. key) == true then
					owned = true
				end
			end
		else
			owned = it.requires == nil or got[it.requires] ~= nil
		end
		local fits = anchors[it.slot] ~= nil
		local worn = outfit[it.slot] == it.id
		e.name.Text = ("［%s］%s"):format(SLOT_NAMES[it.slot] or it.slot, it.name)
		e.name.TextColor3 = if owned then WHITE else DIM
		if not owned then
			e.state = if it.passes then "shop" elseif it.gacha then "gacha" else ""
			e.note.Text = "条件：" .. it.requiresText
			e.button.Text = if it.passes then "ショップへ" elseif it.gacha then "ガチャへ" else "まだ"
		elseif not fits then
			e.state = ""
			e.note.Text = "このペットには付けられません"
			e.button.Text = "—"
		elseif worn then
			e.state = "worn"
			e.note.Text = "付けています（押すと外す）"
			e.button.Text = "外す"
		else
			e.state = "wear"
			e.note.Text = if it.passes then "ショップで購入" elseif it.gacha then "ガチャで入手" else "持っています"
			e.button.Text = "付ける"
		end
		e.button.BackgroundColor3 = if e.state == "wear" then Color3.fromRGB(150, 30, 26)
			elseif e.state == "worn" then Color3.fromRGB(110, 90, 40)
			elseif e.state == "shop" or e.state == "gacha" then Color3.fromRGB(60, 50, 30)
			else Color3.fromRGB(40, 40, 46)
		e.row.BackgroundColor3 = if worn then Color3.fromRGB(44, 40, 30) else Color3.fromRGB(30, 30, 36)
	end
end

openDressDialog = function(id: string)
	dressingId = id
	nameDialog.Visible = false
	local petName = id
	for _, d in ipairs(petList) do
		if d.id == id then
			petName = d.name
		end
	end
	dressTitle.Text = ("%sの着せ替え"):format(petNames()[id] or petName)
	dressDialog.Visible = true
	updateDress()
	-- 着せ替えた姿が見えるよう、選んだペットを連れて行く
	if player:GetAttribute("Pet") ~= id then
		remote:FireServer("equipPet", id)
	end
end
player.AttributeChanged:Connect(function(name)
	if name == "PetOutfits" or name == "Achievements" or name == "Gacha" or name:sub(1, 5) == "Pass_" then
		updateDress()
	end
end)

petPanel:GetPropertyChangedSignal("Visible"):Connect(function()
	if not petPanel.Visible then
		nameDialog.Visible = false
		dressDialog.Visible = false
	end
end)

---------------------------------------------------------------- ガチャ
-- 変数が多くなりすぎないよう、まとめて do ... end に入れる（外から使うものだけ先に宣言）
local showGachaResult: (any) -> ()
do
	local gachaPrizes = decodeAttr(remote, "GachaPrizes", {})
	local RARITY_COLOR = {
		N = Color3.fromRGB(180, 180, 180),
		R = Color3.fromRGB(110, 180, 255),
		SR = Color3.fromRGB(200, 120, 255),
		SSR = Color3.fromRGB(255, 205, 70),
	}
	local gachaPanel = newPanel("GachaPanel", "団地のふくびき")
	local gachaWallet = label(gachaPanel, {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(0.93, 0.07),
		Size = UDim2.fromScale(0.45, 0.065),
		Font = Enum.Font.Gotham,
		TextXAlignment = Enum.TextXAlignment.Right,
		ZIndex = 6,
	})

	-- 排出率（ひく前に必ず見えるように、画面の左側に常に出しておく）
	label(gachaPanel, {
		Position = UDim2.fromScale(0.07, 0.16),
		Size = UDim2.fromScale(0.4, 0.05),
		Text = "排出率",
		TextXAlignment = Enum.TextXAlignment.Left,
		ZIndex = 6,
	})
	for i, p in ipairs(gachaPrizes) do
		local y = 0.22 + (i - 1) * 0.042
		label(gachaPanel, {
			Position = UDim2.fromScale(0.07, y),
			Size = UDim2.fromScale(0.08, 0.036),
			Text = p.rarity,
			TextColor3 = RARITY_COLOR[p.rarity] or WHITE,
			TextXAlignment = Enum.TextXAlignment.Left,
			ZIndex = 6,
		})
		label(gachaPanel, {
			Position = UDim2.fromScale(0.15, y),
			Size = UDim2.fromScale(0.22, 0.036),
			Font = Enum.Font.Gotham,
			Text = p.name .. (if p.kind == "pet" then "（ペット）" elseif p.kind == "item" then "（着せ替え）" else ""),
			TextXAlignment = Enum.TextXAlignment.Left,
			ZIndex = 6,
		})
		label(gachaPanel, {
			Position = UDim2.fromScale(0.37, y),
			Size = UDim2.fromScale(0.09, 0.036),
			Font = Enum.Font.Gotham,
			Text = ("%g%%"):format(p.rate),
			TextXAlignment = Enum.TextXAlignment.Right,
			ZIndex = 6,
		})
	end

	-- 結果
	local gachaResultTitle = label(gachaPanel, {
		Position = UDim2.fromScale(0.52, 0.16),
		Size = UDim2.fromScale(0.41, 0.05),
		Text = "結果",
		TextXAlignment = Enum.TextXAlignment.Left,
		ZIndex = 6,
	})
	local gachaResultLines = {}
	for i = 1, 10 do
		gachaResultLines[i] = label(gachaPanel, {
			Position = UDim2.fromScale(0.52, 0.22 + (i - 1) * 0.034),
			Size = UDim2.fromScale(0.41, 0.03),
			Font = Enum.Font.Gotham,
			Text = "",
			TextXAlignment = Enum.TextXAlignment.Left,
			ZIndex = 6,
		})
	end
	local gachaFlash = Instance.new("Frame")
	gachaFlash.BackgroundTransparency = 1
	gachaFlash.BorderSizePixel = 0
	gachaFlash.Position = UDim2.fromScale(0.5, 0.15)
	gachaFlash.Size = UDim2.fromScale(0.45, 0.42)
	gachaFlash.ZIndex = 5
	gachaFlash.Parent = gachaPanel

	local function gachaBtn(text: string, x: number, y: number, w: number, color: Color3?): TextButton
		return smallButton(gachaPanel, {
			Position = UDim2.fromScale(x, y),
			Size = UDim2.fromScale(w, 0.075),
			Text = text,
			BackgroundColor3 = color or Color3.fromRGB(40, 40, 46),
		})
	end
	local pull1 = gachaBtn("1回ひく（券1枚）", 0.07, 0.6, 0.27, Color3.fromRGB(150, 30, 26))
	local pull10 = gachaBtn("10回ひく（券10枚）", 0.365, 0.6, 0.27, Color3.fromRGB(150, 30, 26))
	local exchangeOpen = gachaBtn("交換所", 0.66, 0.6, 0.27)

	-- 券の購入（有料ランダムアイテムを買えない人には出さない）
	local ticketProducts = {}
	for _, product in ipairs(shopConfig.products) do
		if product.tab == "gacha" then
			table.insert(ticketProducts, product)
		end
	end
	local ticketButtons = {}
	for i, product in ipairs(ticketProducts) do
		local b = gachaBtn(product.name, 0.07 + (i - 1) * 0.295, 0.7, 0.27)
		local entry = { product = product, button = b, price = nil :: number? }
		table.insert(ticketButtons, entry)
		b.Activated:Connect(function()
			if product.id ~= 0 and player:GetAttribute("PaidRandomRestricted") == false then
				MarketplaceService:PromptProductPurchase(player, product.id)
			end
		end)
		if product.id ~= 0 then
			task.spawn(function()
				local ok, info = pcall(function()
					return MarketplaceService:GetProductInfo(product.id, Enum.InfoType.Product)
				end)
				if ok and info then
					entry.price = info.PriceInRobux
				end
			end)
		end
	end
	local ticketNote = label(gachaPanel, {
		Position = UDim2.fromScale(0.66, 0.7),
		Size = UDim2.fromScale(0.27, 0.075),
		Font = Enum.Font.Gotham,
		Text = "",
		TextColor3 = DIM,
		ZIndex = 6,
	})
	label(gachaPanel, {
		Position = UDim2.fromScale(0.07, 0.79),
		Size = UDim2.fromScale(0.86, 0.06),
		Font = Enum.Font.Gotham,
		Text = "無料の券：その日はじめてのクリアで1枚／デイリーミッション3つ達成で1枚\n持っているものが出たら「かけら」になり、交換所で好きな景品と交換できます",
		TextColor3 = DIM,
		TextXAlignment = Enum.TextXAlignment.Left,
		ZIndex = 6,
	})

	local gachaWaiting = false
	local function updateGacha()
		local g = decodeAttr(player, "Gacha", { tickets = 0, fragments = 0, items = {}, pets = {} })
		gachaWallet.Text = ("ガチャ券 %d 枚　かけら %d"):format(g.tickets, g.fragments)
		pull1.AutoButtonColor = g.tickets >= 1 and not gachaWaiting
		pull10.AutoButtonColor = g.tickets >= 10 and not gachaWaiting
		pull1.TextColor3 = if g.tickets >= 1 then WHITE else DIM
		pull10.TextColor3 = if g.tickets >= 10 then WHITE else DIM
		local restricted = player:GetAttribute("PaidRandomRestricted") ~= false
		for _, e in ipairs(ticketButtons) do
			e.button.Visible = not restricted
			e.button.Text = e.product.name .. (if e.product.id == 0 then "（準備中）" elseif e.price then ("  R$ %d"):format(e.price) else "")
		end
		ticketNote.Text = if restricted then "お住まいの地域などの決まりにより、券は購入できません（無料の券は使えます）" else ""
		ticketNote.Position = if restricted then UDim2.fromScale(0.07, 0.7) else UDim2.fromScale(0.66, 0.7)
		ticketNote.Size = if restricted then UDim2.fromScale(0.86, 0.075) else UDim2.fromScale(0.27, 0.075)
	end
	player.AttributeChanged:Connect(function(name)
		if name == "Gacha" or name == "PaidRandomRestricted" then
			updateGacha()
		end
	end)
	updateGacha()

	local function pull(count: number)
		local g = decodeAttr(player, "Gacha", { tickets = 0 })
		if gachaWaiting or g.tickets < count then
			return
		end
		gachaWaiting = true
		gachaResultTitle.Text = "ひいています…"
		for _, l in ipairs(gachaResultLines) do
			l.Text = ""
		end
		remote:FireServer("gachaPull", count)
		task.delay(5, function()
			gachaWaiting = false -- 返事が来なかったとき
		end)
	end
	pull1.Activated:Connect(function()
		pull(1)
	end)
	pull10.Activated:Connect(function()
		pull(10)
	end)

	local RARITY_ORDER = { N = 1, R = 2, SR = 3, SSR = 4 }
	showGachaResult = function(data)
		gachaWaiting = false
		if data.error then
			gachaResultTitle.Text = data.error
			return
		end
		if data.exchanged then
			gachaResultTitle.Text = ("「%s」と交換しました"):format(data.exchanged)
			return
		end
		local best = "N"
		for _, r in ipairs(data.results) do
			if RARITY_ORDER[r.rarity] > RARITY_ORDER[best] then
				best = r.rarity
			end
		end
		-- いちばん良いレア度の色でぱっと光らせてから、1行ずつ出す
		gachaFlash.BackgroundColor3 = RARITY_COLOR[best]
		gachaFlash.BackgroundTransparency = 0.2
		tween(gachaFlash, 0.8, { BackgroundTransparency = 1 })
		gachaResultTitle.Text = ("結果（%d回）"):format(#data.results)
		for i, l in ipairs(gachaResultLines) do
			local r = data.results[i]
			l.Text = ""
			if r then
				task.delay(0.15 * i, function()
					local extra = if r.new then "　NEW!" elseif r.fragments and r.fragments > 0 then ("　かけら+%d"):format(r.fragments) else ""
					l.Text = ("[%s] %s%s"):format(r.rarity, r.name, extra)
					l.TextColor3 = RARITY_COLOR[r.rarity] or WHITE
				end)
			end
		end
		for _, r in ipairs(data.results) do
			if r.new and r.kind == "pet" then
				showToast({ header = "♪ 新しいペット", name = r.name .. "が仲間になった", desc = "タイトル画面の「ペット」から連れて行けます" })
			end
		end
	end

	-- 交換所
	local exchangeDialog = Instance.new("Frame")
	exchangeDialog.AnchorPoint = Vector2.new(0.5, 0.5)
	exchangeDialog.Position = UDim2.fromScale(0.5, 0.5)
	exchangeDialog.Size = UDim2.fromScale(0.8, 0.8)
	exchangeDialog.BackgroundColor3 = Color3.fromRGB(20, 20, 24)
	exchangeDialog.BorderSizePixel = 0
	exchangeDialog.ZIndex = 20
	exchangeDialog.Visible = false
	exchangeDialog.Parent = gachaPanel
	local exStroke = Instance.new("UIStroke")
	exStroke.Color = GOLD
	exStroke.Parent = exchangeDialog
	local exTitle = label(exchangeDialog, {
		Position = UDim2.fromScale(0.05, 0.04),
		Size = UDim2.fromScale(0.6, 0.08),
		Text = "交換所",
		TextXAlignment = Enum.TextXAlignment.Left,
		ZIndex = 21,
	})
	local exClose = smallButton(exchangeDialog, {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(0.96, 0.03),
		Size = UDim2.fromScale(0.2, 0.08),
		Text = "閉じる",
		ZIndex = 21,
	})
	exClose.Activated:Connect(function()
		exchangeDialog.Visible = false
	end)
	local exRows = {}
	local exIndex = 0
	for _, p in ipairs(gachaPrizes) do
		if p.cost then
			exIndex += 1
			local row = Instance.new("Frame")
			row.Position = UDim2.fromScale(0.05, 0.15 + (exIndex - 1) * 0.11)
			row.Size = UDim2.fromScale(0.9, 0.095)
			row.BackgroundColor3 = Color3.fromRGB(30, 30, 36)
			row.BorderSizePixel = 0
			row.ZIndex = 21
			row.Parent = exchangeDialog
			label(row, {
				Position = UDim2.fromScale(0.03, 0.15),
				Size = UDim2.fromScale(0.6, 0.7),
				Text = ("[%s] %s"):format(p.rarity, p.name),
				TextColor3 = RARITY_COLOR[p.rarity] or WHITE,
				TextXAlignment = Enum.TextXAlignment.Left,
				ZIndex = 22,
			})
			local b = smallButton(row, {
				AnchorPoint = Vector2.new(1, 0.5),
				Position = UDim2.fromScale(0.98, 0.5),
				Size = UDim2.fromScale(0.34, 0.8),
				Text = "",
				ZIndex = 22,
			})
			local entry = { prize = p, button = b, canBuy = false }
			b.Activated:Connect(function()
				if entry.canBuy then
					remote:FireServer("gachaExchange", p.id)
				end
			end)
			table.insert(exRows, entry)
		end
	end
	local function updateExchange()
		local g = decodeAttr(player, "Gacha", { fragments = 0, items = {}, pets = {} })
		exTitle.Text = ("交換所（かけら %d）"):format(g.fragments)
		for _, e in ipairs(exRows) do
			local p = e.prize
			local owned = if p.kind == "pet" then g.pets[p.id] == true else g.items[p.id] == true
			e.canBuy = not owned and g.fragments >= p.cost
			e.button.Text = if owned then "持っています" else ("交換（かけら%d）"):format(p.cost)
			e.button.BackgroundColor3 = if e.canBuy then Color3.fromRGB(150, 30, 26) else Color3.fromRGB(40, 40, 46)
			e.button.TextColor3 = if e.canBuy then WHITE else DIM
		end
	end
	player.AttributeChanged:Connect(function(name)
		if name == "Gacha" then
			updateExchange()
		end
	end)
	exchangeOpen.Activated:Connect(function()
		updateExchange()
		exchangeDialog.Visible = true
	end)
	gachaPanel:GetPropertyChangedSignal("Visible"):Connect(function()
		if not gachaPanel.Visible then
			exchangeDialog.Visible = false
		end
	end)

	openGacha = function()
		updateGacha()
		openPanel(gachaPanel)
	end
end

---------------------------------------------------------------- 懐中電灯（ゲームパス）
local flashPart: Part? = nil
local function setFlashlight(on: boolean)
	if on and not flashPart then
		local p = Instance.new("Part")
		p.Name = "IhenDanchiFlashlight"
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.Transparency = 1
		p.Size = Vector3.new(0.2, 0.2, 0.2)
		local light = Instance.new("SpotLight")
		light.Face = Enum.NormalId.Front
		light.Range = 36
		light.Angle = 50
		light.Brightness = 2.2
		light.Color = Color3.fromRGB(255, 244, 220)
		light.Shadows = true
		light.Parent = p
		p.Parent = workspace
		flashPart = p
		RunService:BindToRenderStep("IhenDanchiFlashlight", Enum.RenderPriority.Camera.Value + 2, function()
			p.CFrame = camera.CFrame * CFrame.new(0.4, -0.4, 0)
		end)
	elseif not on and flashPart then
		RunService:UnbindFromRenderStep("IhenDanchiFlashlight")
		flashPart:Destroy()
		flashPart = nil
	end
end

local function toggleFlashlight()
	if inTitle or player:GetAttribute("Pass_flashlight") ~= true then
		return
	end
	setFlashlight(flashPart == nil)
end

-- ゲーム中の画面：ライトのボタン（スマホ向け）とお守りの数
local flashButton = smallButton(gui, {
	Name = "FlashlightButton",
	AnchorPoint = Vector2.new(1, 1),
	Position = UDim2.new(1, -24, 1, -140),
	Size = UDim2.fromOffset(110, 44),
	BackgroundTransparency = 0.3,
	Text = "ライト [F]",
	Visible = false,
	ZIndex = 4,
})
flashButton.Activated:Connect(toggleFlashlight)

local charmHud = label(gui, {
	Name = "Charms",
	Position = UDim2.new(0, 24, 0, 82),
	Size = UDim2.fromOffset(180, 26),
	Font = Enum.Font.Gotham,
	TextColor3 = Color3.fromRGB(240, 200, 90),
	TextStrokeTransparency = 0.6,
	TextXAlignment = Enum.TextXAlignment.Left,
	Visible = false,
	ZIndex = 2,
})

local function updateHud()
	local playing = not inTitle
	flashButton.Visible = playing and player:GetAttribute("Pass_flashlight") == true
	local charms = player:GetAttribute("Charms") or 0
	charmHud.Text = ("お守り ×%d"):format(charms)
	charmHud.Visible = playing and charms > 0 and player:GetAttribute("CharmEnabled") ~= false
end
player.AttributeChanged:Connect(function(name)
	if name == "Pass_flashlight" or name == "Charms" or name == "CharmEnabled" then
		updateHud()
	end
end)

UserInputService.InputBegan:Connect(function(input, processed)
	if not processed and input.KeyCode == Enum.KeyCode.F then
		toggleFlashlight()
	end
end)

---------------------------------------------------------------- タイトルの演出
-- タイトル文字がときどき蛍光灯のように瞬く
task.spawn(function()
	while true do
		task.wait(math.random() * 4 + 1.5)
		if titleGui.Enabled and not settings.reduceFlash then
			for _ = 1, math.random(1, 3) do
				titleText.TextTransparency = 0.75
				task.wait(0.04 + math.random() * 0.06)
				titleText.TextTransparency = 0
				task.wait(0.05 + math.random() * 0.1)
			end
		end
	end
end)

-- 背景：廊下の奥をゆっくり見つめるカメラ
local camTime = 0
local function titleCamera(dt: number)
	camTime += dt
	local pos = ORIGIN + Vector3.new(math.sin(camTime * 0.11) * 0.8, 5.3 + math.sin(camTime * 0.9) * 0.04, 12 + math.sin(camTime * 0.07) * 6)
	local target = ORIGIN + Vector3.new(math.sin(camTime * 0.05) * 1.5, 4.3, 88)
	camera.CameraType = Enum.CameraType.Scriptable
	camera.CFrame = CFrame.lookAt(pos, target)
end

---------------------------------------------------------------- 記録
-- ベストタイムはサーバーが DataStore から読み込み、属性 "BestTime" に入れてくれる
local function updateRecord()
	local best = player:GetAttribute("BestTime")
	recordLabel.Text = if typeof(best) == "number" then "ベストタイム  " .. formatTime(best) else ""
end
player:GetAttributeChangedSignal("BestTime"):Connect(updateRecord)

---------------------------------------------------------------- 設定
-- 値はサーバー経由で DataStore に保存され、次に遊んだときも残る。
local Lighting = game:GetService("Lighting")
local colorFx = Instance.new("ColorCorrectionEffect")
colorFx.Name = "IhenDanchiBrightness"
colorFx.Parent = Lighting -- クライアントで作ったので自分の画面にだけ効く

local function refreshBgmVolume()
	local s = currentBgm and bgm[currentBgm]
	if s and s.IsPlaying then
		tween(s, 0.4, { Volume = BGM_VOLUME[currentBgm :: string] * settings.bgm / 100 })
	end
end

local function applySettings()
	local sfx = SoundService:FindFirstChild("IhenDanchi_SFX")
	if sfx then
		(sfx :: SoundGroup).Volume = settings.sfx / 100
	end
	local ambient = SoundService:FindFirstChild("IhenDanchi_Ambient")
	if ambient then
		(ambient :: SoundGroup).Volume = settings.ambient / 100
	end
	camera.FieldOfView = settings.fov
	colorFx.Brightness = settings.brightness * 0.04
	refreshBgmVolume()
end
SoundService.ChildAdded:Connect(function(child)
	if child:IsA("SoundGroup") then
		applySettings()
	end
end)

local saveToken = 0
local savePending = false
local function queueSave()
	saveToken += 1
	local token = saveToken
	savePending = true
	task.delay(1.5, function()
		if token == saveToken then
			savePending = false
			remote:FireServer("saveSettings", settings)
		end
	end)
end

-- 画面
local settingsGui = Instance.new("ScreenGui")
settingsGui.Name = "IhenDanchiSettings"
settingsGui.ResetOnSpawn = false
settingsGui.IgnoreGuiInset = true
settingsGui.DisplayOrder = 30 -- 暗転やタイトルより上
settingsGui.Parent = player.PlayerGui

local settingsPanel = Instance.new("Frame")
settingsPanel.Name = "Panel"
settingsPanel.AnchorPoint = Vector2.new(0.5, 0.5)
settingsPanel.Position = UDim2.fromScale(0.5, 0.5)
settingsPanel.Size = UDim2.fromScale(0.56, 0.76)
settingsPanel.BackgroundColor3 = Color3.fromRGB(14, 14, 18)
settingsPanel.BackgroundTransparency = 0.05
settingsPanel.BorderSizePixel = 0
settingsPanel.Visible = false
settingsPanel.Parent = settingsGui
local settingsSize = Instance.new("UISizeConstraint")
settingsSize.MinSize = Vector2.new(330, 420)
settingsSize.MaxSize = Vector2.new(720, 620)
settingsSize.Parent = settingsPanel
local settingsStroke = Instance.new("UIStroke")
settingsStroke.Color = Color3.fromRGB(60, 60, 66)
settingsStroke.Parent = settingsPanel

label(settingsPanel, {
	Position = UDim2.fromScale(0.06, 0.04),
	Size = UDim2.fromScale(0.6, 0.07),
	Text = "設定",
	TextXAlignment = Enum.TextXAlignment.Left,
})

local ROW_H = 0.085
local settingsRows: { () -> () } = {} -- 表示を更新する関数の一覧

local function rowLabel(i: number, text: string)
	label(settingsPanel, {
		Position = UDim2.fromScale(0.06, 0.14 + (i - 1) * ROW_H + 0.015),
		Size = UDim2.fromScale(0.46, ROW_H - 0.035),
		Font = Enum.Font.Gotham,
		Text = text,
		TextXAlignment = Enum.TextXAlignment.Left,
	})
end

-- ＜ 値 ＞ で増減する行
local function stepperRow(i: number, text: string, key: string, minV: number, maxV: number, step: number, fmt: (number) -> string)
	rowLabel(i, text)
	local y = 0.14 + (i - 1) * ROW_H + 0.01
	local minus = smallButton(settingsPanel, { Position = UDim2.fromScale(0.55, y), Size = UDim2.fromScale(0.09, ROW_H - 0.025), Text = "＜" })
	local value = label(settingsPanel, { Position = UDim2.fromScale(0.65, y + 0.008), Size = UDim2.fromScale(0.18, ROW_H - 0.04), ZIndex = 7 })
	local plus = smallButton(settingsPanel, { Position = UDim2.fromScale(0.84, y), Size = UDim2.fromScale(0.09, ROW_H - 0.025), Text = "＞" })
	local function refresh()
		value.Text = fmt(settings[key])
	end
	local function change(delta: number)
		settings[key] = math.clamp(settings[key] + delta, minV, maxV)
		refresh()
		applySettings()
		queueSave()
	end
	minus.Activated:Connect(function()
		change(-step)
	end)
	plus.Activated:Connect(function()
		change(step)
	end)
	table.insert(settingsRows, refresh)
end

-- ON / OFF を切り替える行
local function toggleRow(i: number, text: string, get: () -> boolean, set: (boolean) -> ())
	rowLabel(i, text)
	local y = 0.14 + (i - 1) * ROW_H + 0.01
	local b = smallButton(settingsPanel, { Position = UDim2.fromScale(0.55, y), Size = UDim2.fromScale(0.38, ROW_H - 0.025) })
	local function refresh()
		local on = get()
		b.Text = if on then "ON" else "OFF"
		b.TextColor3 = if on then WHITE else DIM
		b.BackgroundColor3 = if on then Color3.fromRGB(150, 30, 26) else Color3.fromRGB(40, 40, 46)
	end
	b.Activated:Connect(function()
		set(not get())
		refresh()
	end)
	table.insert(settingsRows, refresh)
	return refresh
end

local percent = function(v: number)
	return v .. "%"
end
stepperRow(1, "BGM の音量", "bgm", 0, 100, 10, percent)
stepperRow(2, "効果音の音量", "sfx", 0, 100, 10, percent)
stepperRow(3, "環境音の音量（風・蛍光灯）", "ambient", 0, 100, 10, percent)
stepperRow(4, "視野角", "fov", 60, 90, 5, function(v)
	return v .. "°"
end)
stepperRow(5, "明るさ", "brightness", -2, 3, 1, function(v)
	return if v > 0 then "+" .. v elseif v == 0 then "標準" else tostring(v)
end)
toggleRow(6, "点滅を減らす", function()
	return settings.reduceFlash
end, function(on)
	settings.reduceFlash = on
	queueSave()
end)
local refreshCharmRow = toggleRow(7, "お守りを使う", function()
	return player:GetAttribute("CharmEnabled") ~= false
end, function(on)
	remote:FireServer("setCharm", on)
end)
player:GetAttributeChangedSignal("CharmEnabled"):Connect(refreshCharmRow)

label(settingsPanel, {
	Position = UDim2.fromScale(0.06, 0.14 + 7 * ROW_H),
	Size = UDim2.fromScale(0.88, 0.04),
	Font = Enum.Font.Gotham,
	Text = "「点滅を減らす」をONにすると、蛍光灯がちらつく異変とタイトル文字の瞬きがなくなります",
	TextColor3 = DIM,
	TextXAlignment = Enum.TextXAlignment.Left,
})

local function refreshSettingsUI()
	for _, refresh in ipairs(settingsRows) do
		refresh()
	end
end

local resetButton = smallButton(settingsPanel, {
	Position = UDim2.fromScale(0.06, 0.86),
	Size = UDim2.fromScale(0.4, 0.09),
	Text = "初期設定に戻す",
})
resetButton.Activated:Connect(function()
	settings = table.clone(DEFAULT_SETTINGS)
	refreshSettingsUI()
	applySettings()
	queueSave()
end)

local settingsClose = smallButton(settingsPanel, {
	Position = UDim2.fromScale(0.54, 0.86),
	Size = UDim2.fromScale(0.4, 0.09),
	Text = "とじる",
})
settingsClose.Modal = true -- ゲーム中（一人称）でもマウスを使えるようにする

local function closeSettings()
	settingsPanel.Visible = false
	if not inTitle and controls then
		controls:Enable()
	end
end
local function openSettings()
	refreshSettingsUI()
	settingsPanel.Visible = true
	if not inTitle and controls then
		controls:Disable() -- 設定中は歩かない
	end
	UserInputService.MouseIconEnabled = true
end
settingsClose.Activated:Connect(closeSettings)

-- サーバーから保存済みの設定が届いたら反映
local function loadSettings()
	if savePending then
		return -- 自分の変更を送る前なら、そちらを優先
	end
	local saved = decodeAttr(player, "Settings", nil)
	if type(saved) == "table" then
		for k, v in pairs(DEFAULT_SETTINGS) do
			if typeof(saved[k]) == typeof(v) then
				settings[k] = saved[k]
			end
		end
	end
	refreshSettingsUI()
	applySettings()
end
player:GetAttributeChangedSignal("Settings"):Connect(loadSettings)
loadSettings()

-- 開き方：タイトルの「設定」／ゲーム中は P キー／スマホは右上のボタン
settingsButton.Activated:Connect(function()
	closeAllPanels()
	openSettings()
end)
local settingsHudButton = smallButton(gui, {
	Name = "SettingsButton",
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.new(1, -24, 0, 24),
	Size = UDim2.fromOffset(110, 40),
	BackgroundTransparency = 0.3,
	Text = "設定 [P]",
	Visible = false,
	ZIndex = 4,
})
settingsHudButton.Activated:Connect(openSettings)
UserInputService.InputBegan:Connect(function(input, processed)
	if processed or input.KeyCode ~= Enum.KeyCode.P then
		return
	end
	if settingsPanel.Visible then
		closeSettings()
	else
		openSettings()
	end
end)

---------------------------------------------------------------- 画面の切り替え
local busy = false
local awaitingStart = false

local function showTitle()
	inTitle = true
	busy = false
	updateRecord()
	updateHud()
	closeAllPanels()
	setFlashlight(false)
	floorLabel.Visible = false
	showHint(nil)
	settingsHudButton.Visible = false
	closeSettings()
	titleGui.Enabled = true
	task.delay(1.6, maybeShowLogin)
	if controls then
		controls:Disable()
	end
	UserInputService.MouseIconEnabled = true
	RunService:BindToRenderStep("IhenDanchiTitleCam", Enum.RenderPriority.Camera.Value + 1, titleCamera)
	tween(fade, 1.5, { BackgroundTransparency = 1 })
	-- クリアの曲が流れている間は最後まで聴かせて、終わってからタイトルの曲へ
	local clearSong = bgm.clear
	if currentBgm == "clear" and clearSong and clearSong.IsPlaying then
		clearSong.Ended:Once(function()
			if currentBgm == "clear" then
				playBgm("title")
			end
		end)
	else
		playBgm("title")
	end
end

local function startGame(action: string?)
	local serverAction = action or "start"
	if busy or not inTitle then
		return
	end
	busy = true
	fade.BackgroundColor3 = Color3.new(0, 0, 0)
	tween(fade, 0.8, { BackgroundTransparency = 0 }).Completed:Wait()

	RunService:UnbindFromRenderStep("IhenDanchiTitleCam")
	titleGui.Enabled = false
	camera.CameraType = Enum.CameraType.Custom
	local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		camera.CameraSubject = humanoid
	end
	if controls then
		controls:Enable()
	end
	inTitle = false
	floorLabel.Visible = true
	settingsHudButton.Visible = true
	closeSettings()
	showHint(nil)
	updateHud()
	-- サーバーが準備中で受け付けなかったときのために、返事が来るまで送り直す
	awaitingStart = true
	task.spawn(function()
		while awaitingStart do
			remote:FireServer(serverAction)
			task.wait(2)
		end
	end)
end

---------------------------------------------------------------- チュートリアルの入口
-- 初めての人が「はじめる」を押したら、チュートリアルをすすめる
local firstPanel = newPanel("FirstTimePanel", "はじめて遊びますか？")
firstPanel.Size = UDim2.fromScale(0.5, 0.42)
label(firstPanel, {
	Position = UDim2.fromScale(0.07, 0.2),
	Size = UDim2.fromScale(0.86, 0.26),
	Font = Enum.Font.Gotham,
	Text = "まずは3つの練習で、遊び方を覚えるのがおすすめです。\n（練習では10階に戻されません）",
	ZIndex = 6,
})
local tutorialChoice = smallButton(firstPanel, {
	Position = UDim2.fromScale(0.07, 0.52),
	Size = UDim2.fromScale(0.42, 0.18),
	Text = "チュートリアル",
	BackgroundColor3 = Color3.fromRGB(150, 30, 26),
})
local skipChoice = smallButton(firstPanel, {
	Position = UDim2.fromScale(0.51, 0.52),
	Size = UDim2.fromScale(0.42, 0.18),
	Text = "すぐに始める",
})
-- とじるボタンは使わない（選んでもらう）
local firstClose = firstPanel:FindFirstChild("Close")
if firstClose then
	firstClose:Destroy()
end

local function startTutorial()
	closeAllPanels()
	startGame("tutorial")
end
tutorialChoice.Activated:Connect(startTutorial)
skipChoice.Activated:Connect(function()
	closeAllPanels()
	startGame("start")
end)

-- 「はじめる」：チュートリアル未経験なら、先に確認を出す
local function requestStart()
	if busy or not inTitle then
		return
	end
	if player:GetAttribute("TutorialDone") ~= true then
		openPanel(firstPanel)
	else
		startGame("start")
	end
end
startButton.Activated:Connect(requestStart)

-- あそびかたパネルから、いつでもチュートリアルを遊べる
for _, child in ipairs(howPanel:GetChildren()) do
	-- 説明文を少し短くして、ボタンの場所をあける
	if child:IsA("TextLabel") and child.TextYAlignment == Enum.TextYAlignment.Top then
		child.Size = UDim2.fromScale(0.86, 0.46)
	end
end
local howTutorial = smallButton(howPanel, {
	Name = "PlayTutorial",
	AnchorPoint = Vector2.new(0.5, 0),
	Position = UDim2.fromScale(0.5, 0.7),
	Size = UDim2.fromScale(0.45, 0.1),
	Text = "チュートリアルを遊ぶ",
	BackgroundColor3 = Color3.fromRGB(150, 30, 26),
})
howTutorial.Activated:Connect(startTutorial)
howButton.Activated:Connect(function()
	openPanel(howPanel)
end)
shopButton.Activated:Connect(function()
	openPanel(shopPanel)
end)
bookButton.Activated:Connect(function()
	openPanel(bookPanel)
end)
dailyButton.Activated:Connect(function()
	openPanel(dailyPanel)
end)
gachaButton.Activated:Connect(function()
	openGacha()
end)
petButton.Activated:Connect(function()
	openPanel(petPanel)
end)
achButton.Activated:Connect(function()
	openPanel(achPanel)
end)
closeButton.Activated:Connect(function()
	howPanel.Visible = false
end)
rankButton.Activated:Connect(function()
	openPanel(rankPanel)
end)
rankClose.Activated:Connect(function()
	rankPanel.Visible = false
end)
UserInputService.InputBegan:Connect(function(input, processed)
	if processed or not inTitle then
		return
	end
	if input.KeyCode == Enum.KeyCode.Return or input.KeyCode == Enum.KeyCode.ButtonA then
		local anyOpen = false
		for _, panel in ipairs(openPanels) do
			anyOpen = anyOpen or panel.Visible
		end
		if anyOpen then
			closeAllPanels()
		else
			requestStart()
		end
	end
end)

---------------------------------------------------------------- サーバーからの合図
remote.OnClientEvent:Connect(function(action: string, data: any)
	if action == "fadeOut" then
		fade.BackgroundColor3 = Color3.new(0, 0, 0)
		tween(fade, 0.6, { BackgroundTransparency = 0 })
	elseif action == "fadeIn" then
		awaitingStart = false
		floorLabel.Text = data.floorText or (data.floor .. "F")
		if currentBgm ~= "game" then
			playBgm("game")
		end
		setBgmFloor(data.floor)
		if data.msg then
			showMessage(data.msg, data.color, 3.5)
		end
		task.delay(0.6, function()
			tween(fade, 1.2, { BackgroundTransparency = 1 })
		end)
		if data.correct then
			task.delay(1.2, petHop, 1)
		end
	elseif action == "achievement" then
		showToast(data)
	elseif action == "plazaNotice" then
		showToast({ header = "トレード広場", name = data.name, desc = data.desc })
		if data.restore then
			tween(fade, 0.6, { BackgroundTransparency = 1 })
		end
	elseif action == "gachaResult" then
		showGachaResult(data)
	elseif action == "petNameResult" then
		nameStatus.Text = data.msg
		nameStatus.TextColor3 = if data.ok then GOLD else RED
		if data.ok then
			task.delay(1.2, function()
				nameDialog.Visible = false
			end)
		end
	elseif action == "loginClaimed" then
		loginResult.Text = if data.charms > 0
			then ("%d日目のごほうび：お守りを %d つもらった"):format(data.day, data.charms)
			else ("%d日目のスタンプを押した"):format(data.day)
		if data.day == 7 then
			loginResult.Text ..= "　1周しました！"
		end
	elseif action == "tutorial" then
		showHint(data)
	elseif action == "tutorialDone" then
		showHint(nil)
		fade.BackgroundColor3 = Color3.new(0, 0, 0)
		tween(fade, 1, { BackgroundTransparency = 0 })
		floorLabel.Visible = false
		task.delay(0.6, function()
			showMessage("チュートリアル完了\n本番では、間違えると10階に戻されます。", Color3.new(1, 1, 1), 3.5)
		end)
		task.delay(4.5, showTitle)
	elseif action == "clear" then
		petHop(4)
		playBgm("clear")
		fade.BackgroundColor3 = Color3.new(1, 1, 1)
		tween(fade, 1.5, { BackgroundTransparency = 0 })
		floorLabel.Visible = false
		task.delay(1.2, function()
			local text = ("外に出られた。\nクリアタイム %s　やり直し %d回%s"):format(formatTime(data.time), data.misses, if data.assisted then "\nお守りを使ったので記録には残りません" elseif data.isBest then "\nベスト更新" else "")
			showMessage(text, Color3.fromRGB(20, 20, 20), 4.5)
		end)
		task.delay(6.5, showTitle)
	end
end)

showTitle()
