-- UI (LocalScript)
-- タイトル画面・暗転・階数表示・メッセージ・クリア画面。

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local HttpService = game:GetService("HttpService")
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
	b.Size = UDim2.fromScale(0.75, 0.085)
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

local startButton = makeButton("Start", "はじめる", 0.58)
local howButton = makeButton("HowTo", "あそびかた", 0.69)
local rankButton = makeButton("Ranking", "ランキング", 0.80)
startButton.Modal = true -- 一人称視点でもマウスカーソルを使えるようにする

local recordLabel = label(column, {
	Name = "Record",
	Position = UDim2.fromScale(0, 0.93),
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

---------------------------------------------------------------- タイトルの演出
-- タイトル文字がときどき蛍光灯のように瞬く
task.spawn(function()
	while true do
		task.wait(math.random() * 4 + 1.5)
		if titleGui.Enabled then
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

---------------------------------------------------------------- 画面の切り替え
local busy = false
local awaitingStart = false

local function showTitle()
	inTitle = true
	busy = false
	updateRecord()
	howPanel.Visible = false
	rankPanel.Visible = false
	floorLabel.Visible = false
	titleGui.Enabled = true
	if controls then
		controls:Disable()
	end
	UserInputService.MouseIconEnabled = true
	RunService:BindToRenderStep("IhenDanchiTitleCam", Enum.RenderPriority.Camera.Value + 1, titleCamera)
	tween(fade, 1.5, { BackgroundTransparency = 1 })
end

local function startGame()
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
	-- サーバーが準備中で受け付けなかったときのために、返事が来るまで送り直す
	awaitingStart = true
	task.spawn(function()
		while awaitingStart do
			remote:FireServer("start")
			task.wait(2)
		end
	end)
end

startButton.Activated:Connect(startGame)
howButton.Activated:Connect(function()
	rankPanel.Visible = false
	howPanel.Visible = true
end)
closeButton.Activated:Connect(function()
	howPanel.Visible = false
end)
rankButton.Activated:Connect(function()
	howPanel.Visible = false
	rankPanel.Visible = true
end)
rankClose.Activated:Connect(function()
	rankPanel.Visible = false
end)
UserInputService.InputBegan:Connect(function(input, processed)
	if processed or not inTitle then
		return
	end
	if input.KeyCode == Enum.KeyCode.Return or input.KeyCode == Enum.KeyCode.ButtonA then
		if howPanel.Visible or rankPanel.Visible then
			howPanel.Visible = false
			rankPanel.Visible = false
		else
			startGame()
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
		floorLabel.Text = data.floor .. "F"
		if data.msg then
			showMessage(data.msg, data.color, 3.5)
		end
		task.delay(0.6, function()
			tween(fade, 1.2, { BackgroundTransparency = 1 })
		end)
	elseif action == "clear" then
		fade.BackgroundColor3 = Color3.new(1, 1, 1)
		tween(fade, 1.5, { BackgroundTransparency = 0 })
		floorLabel.Visible = false
		task.delay(1.2, function()
			local text = ("外に出られた。\nクリアタイム %s　やり直し %d回%s"):format(formatTime(data.time), data.misses, if data.isBest then "\nベスト更新" else "")
			showMessage(text, Color3.fromRGB(20, 20, 20), 4.5)
		end)
		task.delay(6.5, showTitle)
	end
end)

showTitle()
