--!strict
-- ガレージ画面と、画面上部の所持コイン表示。
--
-- - 右側のパネルで4パーツの強化、限界突破、名前、塗装
-- - 強化するとダイノ(出力計)演出でステータスとPIの伸びを見せる
-- - 初回はチュートリアル: エンジン強化 → 名前をつける → 試走
-- - 開いている間は車をゆっくり回り込むショーケースのカメラにする
-- - コストの計算と支払いはサーバー側。ここは結果の表示だけ

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterGui = game:GetService("StarterGui")
local TweenService = game:GetService("TweenService")

local CarConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("CarConfig"))
local Products = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Products"))

local GarageClient = {}
GarageClient.__index = GarageClient

local COLORS = {
	panel = Color3.fromRGB(16, 18, 26),
	row = Color3.fromRGB(28, 31, 44),
	text = Color3.fromRGB(240, 242, 248),
	muted = Color3.fromRGB(150, 156, 175),
	coin = Color3.fromRGB(255, 210, 70),
	gem = Color3.fromRGB(240, 110, 230),
	robux = Color3.fromRGB(0, 176, 111),
	blueprint = Color3.fromRGB(110, 190, 255),
	buy = Color3.fromRGB(240, 120, 30),
	disabled = Color3.fromRGB(70, 74, 90),
	barBack = Color3.fromRGB(45, 48, 64),
	barFill = Color3.fromRGB(90, 200, 255),
	star = Color3.fromRGB(255, 200, 60),
	good = Color3.fromRGB(110, 225, 150),
}

export type GarageClient = typeof(setmetatable(
	{} :: {
		remote: RemoteFunction,
		gui: ScreenGui,
		topBar: Frame,
		coinLabel: TextLabel,
		gemLabel: TextLabel,
		blueprintLabel: TextLabel,
		offerFrame: Frame,
		prices: { [string]: number },
		garageButton: TextButton,
		panel: Frame,
		content: Frame,
		toast: TextLabel,
		dyno: Frame,
		state: { [string]: any }?,
		open: boolean,
		restorePlayerList: boolean,
		busy: boolean,
		tutorialStep: string?, -- "upgrade" | "name" | "drive"
		tab: string, -- "tune" | "cars"
		tabButtons: { [string]: TextButton },
		pendingBuy: string?,
		pendingBuyAt: number,
		camera: any,
		chassis: BasePart?,
		orbitAngle: number,
		canOpen: () -> boolean,
		onRace: (() -> ())?,
	},
	GarageClient
))

local function formatNumber(n: number): string
	local s = tostring(math.floor(n))
	local formatted = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (formatted:gsub("^,", ""))
end

local function corner(parent: Instance, scale: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(scale, 0)
	c.Parent = parent
end

local function text(parent: Instance, props: { [string]: any }): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Font = Enum.Font.GothamBold
	l.TextColor3 = COLORS.text
	l.TextScaled = true
	l.TextXAlignment = Enum.TextXAlignment.Left
	for key, value in props do
		(l :: any)[key] = value
	end
	l.Parent = parent
	return l
end

local function button(parent: Instance, props: { [string]: any }): TextButton
	local b = Instance.new("TextButton")
	b.Font = Enum.Font.GothamBold
	b.TextScaled = true
	b.TextColor3 = Color3.new(1, 1, 1)
	b.AutoButtonColor = true
	b.BackgroundColor3 = COLORS.buy
	for key, value in props do
		(b :: any)[key] = value
	end
	corner(b, 0.25)
	local padding = Instance.new("UIPadding")
	padding.PaddingTop = UDim.new(0.18, 0)
	padding.PaddingBottom = UDim.new(0.18, 0)
	padding.PaddingLeft = UDim.new(0.04, 0)
	padding.PaddingRight = UDim.new(0.04, 0)
	padding.Parent = b
	b.Parent = parent
	return b
end

local function bar(parent: Instance, position: UDim2, size: UDim2): (Frame, Frame)
	local back = Instance.new("Frame")
	back.BackgroundColor3 = COLORS.barBack
	back.BorderSizePixel = 0
	back.Position = position
	back.Size = size
	corner(back, 1)
	back.Parent = parent
	local fill = Instance.new("Frame")
	fill.BackgroundColor3 = COLORS.barFill
	fill.BorderSizePixel = 0
	fill.Size = UDim2.fromScale(0, 1)
	corner(fill, 1)
	fill.Parent = back
	return back, fill
end

local function pulse(guiObject: GuiObject)
	local stroke = Instance.new("UIStroke")
	stroke.Name = "Pulse"
	stroke.Color = Color3.fromRGB(255, 235, 120)
	stroke.Thickness = 3
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = guiObject
	local tween = TweenService:Create(
		stroke,
		TweenInfo.new(0.6, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
		{ Transparency = 0.8 }
	)
	tween:Play()
end

function GarageClient.new(canOpen: () -> boolean): GarageClient
	local remotes = ReplicatedStorage:WaitForChild("Remotes")
	local remote = remotes:WaitForChild("Garage") :: RemoteFunction
	local stateEvent = remotes:WaitForChild("PlayerState") :: RemoteEvent

	local gui = Instance.new("ScreenGui")
	gui.Name = "GarageUi"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
	gui.DisplayOrder = 10

	-- 画面上部: 所持コイン・設計図・ガレージボタン
	local topBar = Instance.new("Frame")
	topBar.Name = "TopBar"
	topBar.BackgroundTransparency = 1
	topBar.AnchorPoint = Vector2.new(1, 0)
	topBar.Position = UDim2.fromScale(0.92, 0.02)
	topBar.Size = UDim2.fromScale(0.62, 0.06)
	topBar.Parent = gui
	local coinLabel = text(topBar, {
		Name = "Coins",
		Size = UDim2.fromScale(0.2, 1),
		TextColor3 = COLORS.coin,
		TextXAlignment = Enum.TextXAlignment.Right,
		TextStrokeTransparency = 0.5,
		Text = "",
	})
	local gemLabel = text(topBar, {
		Name = "Gems",
		Position = UDim2.fromScale(0.21, 0),
		Size = UDim2.fromScale(0.14, 1),
		TextColor3 = COLORS.gem,
		TextXAlignment = Enum.TextXAlignment.Right,
		TextStrokeTransparency = 0.5,
		Text = "",
	})
	local blueprintLabel = text(topBar, {
		Name = "Blueprints",
		Position = UDim2.fromScale(0.36, 0),
		Size = UDim2.fromScale(0.19, 1),
		TextColor3 = COLORS.blueprint,
		TextXAlignment = Enum.TextXAlignment.Right,
		TextStrokeTransparency = 0.5,
		Text = "",
	})
	local raceButton = button(topBar, {
		Name = "RaceButton",
		Position = UDim2.fromScale(0.57, 0),
		Size = UDim2.fromScale(0.2, 1),
		BackgroundColor3 = Color3.fromRGB(40, 120, 230),
		Text = "レース",
	})
	local garageButton = button(topBar, {
		Name = "GarageButton",
		Position = UDim2.fromScale(0.79, 0),
		Size = UDim2.fromScale(0.21, 1),
		Text = "ガレージ",
	})

	-- 右側のパネル
	local panel = Instance.new("Frame")
	panel.Name = "Panel"
	panel.AnchorPoint = Vector2.new(1, 0.5)
	panel.Position = UDim2.fromScale(0.98, 0.54)
	panel.Size = UDim2.fromScale(0.4, 0.84)
	panel.BackgroundColor3 = COLORS.panel
	panel.BackgroundTransparency = 0.08
	panel.Visible = false
	corner(panel, 0.03)
	panel.Parent = gui
	local content = Instance.new("Frame")
	content.Name = "Content"
	content.BackgroundTransparency = 1
	content.Position = UDim2.fromScale(0.05, 0.1)
	content.Size = UDim2.fromScale(0.9, 0.87)
	content.Parent = panel

	-- タブ: チューン(今の車の強化)/ 車(所有車の乗り換えとショップ)
	local tabButtons: { [string]: TextButton } = {}
	for i, tab in {
		{ id = "tune", label = "チューン" },
		{ id = "cars", label = "車" },
		{ id = "look", label = "見た目" },
		{ id = "missions", label = "ミッション" },
		{ id = "season", label = "シーズン" },
		{ id = "shop", label = "ショップ" },
	} do
		tabButtons[tab.id] = button(panel, {
			Name = "Tab_" .. tab.id,
			Position = UDim2.fromScale(0.05 + (i - 1) * 0.152, 0.025),
			Size = UDim2.fromScale(0.145, 0.055),
			BackgroundColor3 = COLORS.row,
			Text = tab.label,
		})
	end

	local toast = text(gui, {
		Name = "Toast",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.3, 0.9),
		Size = UDim2.fromScale(0.5, 0.05),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextStrokeTransparency = 0.4,
		Text = "",
		Visible = false,
	})

	-- ダイノ演出(強化したパーツのステータスが伸びる様子)
	local dyno = Instance.new("Frame")
	dyno.Name = "Dyno"
	dyno.AnchorPoint = Vector2.new(0.5, 0.5)
	dyno.Position = UDim2.fromScale(0.3, 0.3)
	dyno.Size = UDim2.fromScale(0.34, 0.16)
	dyno.BackgroundColor3 = COLORS.panel
	dyno.BackgroundTransparency = 0.15
	dyno.Visible = false
	corner(dyno, 0.12)
	dyno.Parent = gui

	-- 期間限定オファーのポップアップ
	local offerFrame = Instance.new("Frame")
	offerFrame.Name = "Offer"
	offerFrame.AnchorPoint = Vector2.new(0.5, 0.5)
	offerFrame.Position = UDim2.fromScale(0.5, 0.5)
	offerFrame.Size = UDim2.fromScale(0.4, 0.42)
	offerFrame.BackgroundColor3 = COLORS.panel
	offerFrame.Visible = false
	offerFrame.ZIndex = 20
	corner(offerFrame, 0.06)
	local offerRatio = Instance.new("UIAspectRatioConstraint")
	offerRatio.AspectRatio = 1.5
	offerRatio.Parent = offerFrame
	local offerStroke = Instance.new("UIStroke")
	offerStroke.Color = COLORS.star
	offerStroke.Thickness = 2
	offerStroke.Parent = offerFrame
	offerFrame.Parent = gui

	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")

	local self = setmetatable({
		remote = remote,
		gui = gui,
		topBar = topBar,
		coinLabel = coinLabel,
		gemLabel = gemLabel,
		blueprintLabel = blueprintLabel,
		offerFrame = offerFrame,
		prices = {},
		garageButton = garageButton,
		panel = panel,
		content = content,
		toast = toast,
		dyno = dyno,
		state = nil,
		open = false,
		restorePlayerList = false,
		busy = false,
		tutorialStep = nil,
		tab = "tune",
		tabButtons = tabButtons,
		pendingBuy = nil,
		pendingBuyAt = 0,
		camera = nil,
		chassis = nil,
		orbitAngle = 0,
		canOpen = canOpen,
		onRace = nil,
	}, GarageClient)

	garageButton.Activated:Connect(function()
		if self.open then
			self:Close()
		else
			self:Open()
		end
	end)
	for id, tabButton in tabButtons do
		tabButton.Activated:Connect(function()
			if self.tutorialStep ~= nil then
				return -- チュートリアル中はチューンのまま
			end
			self.tab = id
			self.pendingBuy = nil
			self:_render()
		end)
	end
	raceButton.Activated:Connect(function()
		self:Close()
		if self.onRace then
			self.onRace()
		end
	end)
	stateEvent.OnClientEvent:Connect(function(state)
		self:_setState(state)
	end)
	local offerEvent = remotes:WaitForChild("Offer") :: RemoteEvent
	offerEvent.OnClientEvent:Connect(function(message)
		if typeof(message) == "table" and type(message.key) == "string" then
			self:_showOffer(message.key, message.secondsLeft or 0)
		end
	end)
	task.spawn(function()
		local result = remote:InvokeServer({ action = "GetState" })
		if result and result.ok then
			self:_setState(result.state)
		end
	end)
	return self
end

-- 走っている車とカメラを渡す(車が作り直されるたびに呼ぶ)
function GarageClient.Attach(self: GarageClient, chassis: BasePart, camera: any)
	self.chassis = chassis
	self.camera = camera
	if self.open then
		camera.override = function(dt)
			return self:_orbit(dt)
		end
	end
end

function GarageClient.IsOpen(self: GarageClient): boolean
	return self.open
end

function GarageClient.SetTopBarVisible(self: GarageClient, visible: boolean)
	self.topBar.Visible = visible
	if not visible then
		self.offerFrame.Visible = false
	end
end

function GarageClient._orbit(self: GarageClient, dt: number): CFrame?
	local chassis = self.chassis
	if not chassis or not chassis.Parent then
		return nil
	end
	self.orbitAngle += dt * 0.25
	local center = chassis.Position
	local offset = Vector3.new(math.cos(self.orbitAngle) * 17, 6, math.sin(self.orbitAngle) * 17)
	-- パネルが右にあるので、車が画面の左寄りに映るよう注視点をずらす
	local eye = center + offset
	local toCar = (center - eye).Unit
	local right = toCar:Cross(Vector3.yAxis).Unit
	return CFrame.lookAt(eye, center + right * 5 + Vector3.new(0, 1, 0))
end

function GarageClient.Open(self: GarageClient)
	if self.open or not self.canOpen() then
		return
	end
	self.open = true
	-- 右上の標準プレイヤーリストがガレージのタブを覆うのを防ぐ。
	self.restorePlayerList = StarterGui:GetCoreGuiEnabled(Enum.CoreGuiType.PlayerList)
	if self.restorePlayerList then
		StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.PlayerList, false)
	end
	self.panel.Visible = true
	self.garageButton.Text = "閉じる"
	self.panel.Position = UDim2.fromScale(1.4, 0.54)
	TweenService:Create(self.panel, TweenInfo.new(0.3, Enum.EasingStyle.Quint), { Position = UDim2.fromScale(0.98, 0.54) }):Play()
	if self.camera then
		self.camera.override = function(dt)
			return self:_orbit(dt)
		end
	end
	task.spawn(function()
		local result = self.remote:InvokeServer({ action = "GetState", opened = true })
		if result and result.ok then
			self:_setState(result.state)
			if not result.state.tutorialDone and self.tutorialStep == nil then
				self.tutorialStep = "upgrade"
				self:_render()
				self:_showToast("エンジンを強化して加速を上げよう", COLORS.text, 4)
			end
		end
	end)
end

function GarageClient.Close(self: GarageClient)
	if not self.open then
		return
	end
	self.open = false
	if self.restorePlayerList then
		StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.PlayerList, true)
	end
	self.garageButton.Text = if self.state and (self.state.missionsClaimable or 0) > 0 then "ガレージ ●" else "ガレージ"
	self.panel.Visible = false
	self.dyno.Visible = false
	if self.camera then
		self.camera.override = nil
	end
	if self.tutorialStep == "drive" then
		self.tutorialStep = nil
		self:_showToast("強くなった愛車で走ってみよう!", COLORS.good, 3)
	end
end

function GarageClient._showToast(self: GarageClient, message: string, color: Color3, seconds: number)
	self.toast.Text = message
	self.toast.TextColor3 = color
	self.toast.Visible = true
	task.delay(seconds, function()
		if self.toast.Text == message then
			self.toast.Visible = false
		end
	end)
end

function GarageClient._setState(self: GarageClient, state: { [string]: any })
	self.state = state
	self.coinLabel.Text = formatNumber(state.coins) .. " コイン"
	self.gemLabel.Text = formatNumber(state.gems) .. " ジェム"
	-- 受け取れるミッションがあればガレージのボタンに印をつける
	if not self.open then
		self.garageButton.Text = if (state.missionsClaimable or 0) > 0 then "ガレージ ●" else "ガレージ"
	end
	self.tabButtons.missions.Text = if (state.missionsClaimable or 0) > 0
		then ("ミッション %d"):format(state.missionsClaimable)
		else "ミッション"
	local seasonClaimable = if state.season then state.season.claimable else 0
	self.tabButtons.season.Text = if seasonClaimable > 0 then ("シーズン %d"):format(seasonClaimable) else "シーズン"
	if not self.open and seasonClaimable > 0 then
		self.garageButton.Text = "ガレージ ●"
	end
	self.blueprintLabel.Text = ("設計図(%s) %d"):format(state.car.class, state.blueprints)
	-- ログインボーナスなどで車が届いていたら知らせる
	if state.gifts and #state.gifts > 0 then
		local names = {}
		for _, carId in state.gifts do
			local def = CarConfig.Cars[carId]
			table.insert(names, if def then def.name else carId)
		end
		self:_showToast(("プレゼント!%s が届きました(車・ショップから乗れます)"):format(table.concat(names, "、")), COLORS.good, 5)
		task.spawn(function()
			self.remote:InvokeServer({ action = "AckGifts" })
		end)
	end
	if self.open then
		self:_render()
	end
end

function GarageClient._call(self: GarageClient, request: { [string]: any }): { [string]: any }?
	if self.busy then
		return nil
	end
	self.busy = true
	local ok, result = pcall(function()
		return self.remote:InvokeServer(request)
	end)
	self.busy = false
	if not ok or not result then
		self:_showToast("通信に失敗しました。もう一度試してください", Color3.fromRGB(255, 120, 120), 3)
		return nil
	end
	if not result.ok then
		self:_showToast(result.error or "できませんでした", Color3.fromRGB(255, 160, 120), 3)
		return nil
	end
	self:_setState(result.state)
	return result.state
end

-- 強化したときの演出: 「加速 158 → 168」をカウントアップし、PIの伸びも見せる
function GarageClient._playDyno(self: GarageClient, statName: string, from: number, to: number, piFrom: number, piTo: number)
	local dyno = self.dyno
	for _, child in dyno:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
	text(dyno, {
		Position = UDim2.fromScale(0.06, 0.08),
		Size = UDim2.fromScale(0.88, 0.22),
		TextColor3 = COLORS.muted,
		Font = Enum.Font.GothamMedium,
		Text = "DYNO  " .. statName,
	})
	local value = text(dyno, {
		Position = UDim2.fromScale(0.06, 0.32),
		Size = UDim2.fromScale(0.6, 0.38),
		Font = Enum.Font.GothamBlack,
		Text = tostring(from),
	})
	text(dyno, {
		Position = UDim2.fromScale(0.62, 0.36),
		Size = UDim2.fromScale(0.32, 0.3),
		TextColor3 = COLORS.good,
		TextXAlignment = Enum.TextXAlignment.Right,
		Font = Enum.Font.GothamBlack,
		Text = ("+%d"):format(to - from),
	})
	local piLabel = text(dyno, {
		Position = UDim2.fromScale(0.06, 0.74),
		Size = UDim2.fromScale(0.88, 0.18),
		TextColor3 = COLORS.barFill,
		Text = ("PI %d"):format(piFrom),
	})

	dyno.Visible = true
	dyno.Size = UDim2.fromScale(0.3, 0.14)
	TweenService:Create(dyno, TweenInfo.new(0.25, Enum.EasingStyle.Back), { Size = UDim2.fromScale(0.34, 0.16) }):Play()

	local counter = Instance.new("NumberValue")
	counter.Value = 0
	counter.Changed:Connect(function(t)
		value.Text = tostring(math.floor(from + (to - from) * t + 0.5))
		piLabel.Text = ("PI %d"):format(math.floor(piFrom + (piTo - piFrom) * t + 0.5))
	end)
	local tween = TweenService:Create(counter, TweenInfo.new(0.9, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), { Value = 1 })
	tween.Completed:Connect(function()
		counter:Destroy()
		task.delay(1.2, function()
			if dyno.Visible and value.Text == tostring(to) then
				dyno.Visible = false
			end
		end)
	end)
	tween:Play()
end

function GarageClient._upgrade(self: GarageClient, part: { [string]: any })
	local before = self.state
	if not before then
		return
	end
	local piBefore = before.car.pi
	local after = self:_call({ action = "Upgrade", part = part.id })
	if not after then
		return
	end
	for _, p in after.car.parts do
		if p.id == part.id then
			self:_playDyno(p.statName, part.stat, p.stat, piBefore, after.car.pi)
		end
	end
	if self.tutorialStep == "upgrade" then
		self.tutorialStep = if after.named then "drive" else "name"
		if after.named then
			task.spawn(function()
				self:_call({ action = "FinishTutorial" })
			end)
		end
		self:_render()
		self:_showToast(
			if after.named then "試走して速さを確かめよう" else "愛車に名前をつけよう",
			COLORS.text,
			4
		)
	end
end

function GarageClient._finishNaming(self: GarageClient)
	if self.tutorialStep == "name" then
		self.tutorialStep = "drive"
		self:_call({ action = "FinishTutorial" })
		self:_showToast("準備OK!試走して速さを確かめよう", COLORS.text, 4)
	end
end

local CLASS_COLORS = {
	D = Color3.fromRGB(150, 160, 175),
	C = Color3.fromRGB(110, 200, 140),
	B = Color3.fromRGB(90, 170, 255),
	A = Color3.fromRGB(180, 120, 255),
	S = Color3.fromRGB(255, 170, 60),
	SS = Color3.fromRGB(255, 90, 90),
}

-- 購入は2回押して確定(誤タップ防止)
function GarageClient._buy(self: GarageClient, entry: { [string]: any })
	if self.pendingBuy ~= entry.id or os.clock() - self.pendingBuyAt > 3 then
		self.pendingBuy = entry.id
		self.pendingBuyAt = os.clock()
		self:_render()
		return
	end
	self.pendingBuy = nil
	local after = self:_call({ action = "BuyCar", carId = entry.id })
	if after then
		self.tab = "tune"
		self:_render()
		self:_showToast(("%s を手に入れた!さっそく強化しよう"):format(entry.name), COLORS.good, 4)
	end
end

function GarageClient._renderCars(self: GarageClient, state: { [string]: any })
	local content = self.content
	text(content, {
		Size = UDim2.fromScale(1, 0.04),
		TextColor3 = COLORS.muted,
		Font = Enum.Font.GothamMedium,
		Text = "車を育ててPIを上げると、上のクラスの車が買えるようになる",
	})

	local list = Instance.new("ScrollingFrame")
	list.Name = "CarList"
	list.BackgroundTransparency = 1
	list.BorderSizePixel = 0
	list.Position = UDim2.fromScale(0, 0.06)
	list.Size = UDim2.fromScale(1, 0.94)
	list.ScrollBarThickness = 6
	list.AutomaticCanvasSize = Enum.AutomaticSize.Y
	list.CanvasSize = UDim2.new()
	list.Parent = content
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 6)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = list

	for index, entry in state.shop do
		local row = Instance.new("Frame")
		row.LayoutOrder = index
		row.BackgroundColor3 = COLORS.row
		row.Size = UDim2.new(1, -10, 0, 64)
		corner(row, 0.15)
		row.Parent = list
		if entry.selected then
			local stroke = Instance.new("UIStroke")
			stroke.Color = COLORS.good
			stroke.Thickness = 2
			stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
			stroke.Parent = row
		end

		local badge = text(row, {
			Position = UDim2.fromScale(0.03, 0.15),
			Size = UDim2.fromScale(0.1, 0.4),
			TextXAlignment = Enum.TextXAlignment.Center,
			TextColor3 = CLASS_COLORS[entry.class] or COLORS.text,
			Font = Enum.Font.GothamBlack,
			Text = entry.class,
		})
		badge.TextStrokeTransparency = 0.7
		text(row, {
			Position = UDim2.fromScale(0.15, 0.1),
			Size = UDim2.fromScale(0.5, 0.4),
			Text = entry.name,
		})
		local detail: string
		if entry.owned then
			detail = ("PI %d / %d  %s"):format(entry.pi, entry.maxPi, string.rep("★", entry.stars))
		elseif entry.lockText then
			detail = entry.lockText
		else
			detail = ("PI %d → MAX %d  %s"):format(entry.pi, entry.maxPi, entry.kind)
		end
		text(row, {
			Position = UDim2.fromScale(0.15, 0.55),
			Size = UDim2.fromScale(0.52, 0.32),
			TextColor3 = if entry.status == "locked" or entry.status == "login" then Color3.fromRGB(255, 170, 120) else COLORS.muted,
			Font = Enum.Font.GothamMedium,
			Text = detail,
		})

		local label, color, action = "", COLORS.disabled, nil :: (() -> ())?
		if entry.status == "selected" then
			label, color = "乗車中", COLORS.good
		elseif entry.status == "owned" then
			label, color = "乗る", COLORS.barFill
			action = function()
				local after = self:_call({ action = "SelectCar", carId = entry.id })
				if after then
					self:_showToast(("%s に乗り換えました"):format(entry.name), COLORS.good, 2)
				end
			end
		elseif entry.status == "buy" then
			if self.pendingBuy == entry.id and os.clock() - self.pendingBuyAt <= 3 then
				label, color = "もう一度押して購入", COLORS.star
			elseif state.coins >= entry.price then
				label, color = ("購入 %s"):format(formatNumber(entry.price)), COLORS.buy
			else
				label = ("%s(あと %s)"):format(formatNumber(entry.price), formatNumber(entry.price - state.coins))
			end
			local affordable = state.coins >= entry.price
			action = function()
				if affordable then
					self:_buy(entry)
				else
					self:_showToast("レースでコインを貯めよう", COLORS.coin, 2)
				end
			end
		elseif entry.status == "gems" then
			-- プレミアムカー(ジェムで購入)
			local affordable = state.gems >= entry.gemPrice
			if self.pendingBuy == entry.id and os.clock() - self.pendingBuyAt <= 3 then
				label, color = "もう一度押して購入", COLORS.star
			else
				label, color = ("%s ジェム"):format(formatNumber(entry.gemPrice)), if affordable then COLORS.gem else COLORS.disabled
			end
			action = function()
				if affordable then
					self:_buy(entry)
				else
					self:_showToast(("ジェムがあと %d 足りません(ショップで買えます)"):format(entry.gemPrice - state.gems), COLORS.gem, 2)
				end
			end
		elseif entry.status == "locked" then
			label = "ロック中"
		else
			label = "非売品"
		end
		local b = button(row, {
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.fromScale(0.97, 0.5),
			Size = UDim2.fromScale(0.3, 0.62),
			BackgroundColor3 = color,
			TextColor3 = if color == COLORS.star or color == COLORS.good then Color3.fromRGB(20, 25, 20) else Color3.new(1, 1, 1),
			Text = label,
			AutoButtonColor = action ~= nil,
		})
		if action then
			b.Activated:Connect(action)
		end
	end
end

-- ===== デイリーミッションと自己ベスト =====

local function formatLap(ms: number): string
	local seconds = ms / 1000
	local m = math.floor(seconds / 60)
	return ("%d:%05.2f"):format(m, seconds - m * 60)
end

function GarageClient._renderMissions(self: GarageClient, state: { [string]: any })
	local content = self.content
	text(content, {
		Size = UDim2.fromScale(1, 0.05),
		TextColor3 = COLORS.star,
		Text = "今日のミッション",
	})
	text(content, {
		Position = UDim2.fromScale(0, 0.055),
		Size = UDim2.fromScale(1, 0.035),
		TextColor3 = COLORS.muted,
		Font = Enum.Font.GothamMedium,
		Text = "毎日0時(日本時間)に新しいミッションに変わります",
	})
	local y = 0.11
	for _, mission in state.missions or {} do
		local row = Instance.new("Frame")
		row.BackgroundColor3 = COLORS.row
		row.Position = UDim2.fromScale(0, y)
		row.Size = UDim2.fromScale(1, 0.12)
		corner(row, 0.15)
		row.Parent = content
		text(row, {
			Position = UDim2.fromScale(0.04, 0.1),
			Size = UDim2.fromScale(0.62, 0.38),
			Text = mission.text,
		})
		text(row, {
			Position = UDim2.fromScale(0.04, 0.55),
			Size = UDim2.fromScale(0.62, 0.3),
			TextColor3 = COLORS.muted,
			Font = Enum.Font.GothamMedium,
			Text = ("%d/%d ・ 報酬 %s コイン + 設計図 %d"):format(mission.progress, mission.target, formatNumber(mission.coins), mission.blueprints),
		})
		local _, fill = bar(row, UDim2.fromScale(0.04, 0.9), UDim2.fromScale(0.62, 0.06))
		fill.Size = UDim2.fromScale(math.clamp(mission.progress / mission.target, 0, 1), 1)

		local label, color, enabled = "進行中", COLORS.disabled, false
		if mission.claimed then
			label, color = "受け取り済み", COLORS.disabled
		elseif mission.done then
			label, color, enabled = "受け取る", COLORS.good, true
		end
		local b = button(row, {
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.fromScale(0.97, 0.5),
			Size = UDim2.fromScale(0.28, 0.6),
			BackgroundColor3 = color,
			TextColor3 = if enabled then Color3.fromRGB(20, 30, 25) else Color3.new(1, 1, 1),
			Text = label,
			AutoButtonColor = enabled,
		})
		if enabled then
			pulse(b)
			b.Activated:Connect(function()
				local after = self:_call({ action = "ClaimMission", index = mission.index })
				if after then
					self:_showToast(("+%s コイン・設計図 +%d"):format(formatNumber(mission.coins), mission.blueprints), COLORS.coin, 2)
				end
			end)
		end
		y += 0.135
	end

	-- 自己ベスト(コースごと)
	y += 0.02
	text(content, {
		Position = UDim2.fromScale(0, y),
		Size = UDim2.fromScale(1, 0.05),
		TextColor3 = COLORS.star,
		Text = "自己ベストラップ",
	})
	y += 0.06
	local courseNames = { Oval = "ドリフトオーバル", Stadium = "スタジアムループ", Technical = "テクニカルパーク", Grand = "グランドサーキット" }
	for _, id in { "Oval", "Stadium", "Technical", "Grand" } do
		local ms = state.bestLaps and state.bestLaps[id]
		text(content, {
			Position = UDim2.fromScale(0, y),
			Size = UDim2.fromScale(1, 0.042),
			Font = Enum.Font.GothamMedium,
			TextColor3 = if ms then COLORS.text else COLORS.muted,
			Text = ("%s  %s"):format(courseNames[id], if ms then formatLap(ms) else "記録なし"),
		})
		y += 0.05
	end
	text(content, {
		Position = UDim2.fromScale(0, y + 0.01),
		Size = UDim2.fromScale(1, 0.035),
		TextColor3 = COLORS.muted,
		Font = Enum.Font.GothamMedium,
		Text = "今週のランキングはスタート地点の看板で見られます(毎週月曜にリセット)",
	})
end

-- ===== 見た目(ラッピング・ホイール) =====

function GarageClient._renderLook(self: GarageClient, state: { [string]: any })
	local cosmetics = state.cosmetics
	if not cosmetics then
		return
	end
	local content = self.content
	local list = Instance.new("ScrollingFrame")
	list.BackgroundTransparency = 1
	list.BorderSizePixel = 0
	list.Size = UDim2.fromScale(1, 1)
	list.ScrollBarThickness = 6
	list.AutomaticCanvasSize = Enum.AutomaticSize.Y
	list.CanvasSize = UDim2.new()
	list.Parent = content
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 6)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = list

	local order = 0
	local function nextOrder(): number
		order += 1
		return order
	end
	local function section(title: string)
		local l = text(list, { Size = UDim2.new(1, -10, 0, 26), TextColor3 = COLORS.star, Text = title })
		l.LayoutOrder = nextOrder()
	end
	local function itemRow(kind: string, item: { [string]: any }, description: string)
		local label, color, request
		if item.equipped then
			label, color, request = "外す", COLORS.disabled, { action = "EquipCosmetic", type = kind, id = "" }
		elseif item.owned then
			label, color, request = "付ける", COLORS.barFill, { action = "EquipCosmetic", type = kind, id = item.id }
		else
			local affordable = state.gems >= item.gems
			label = ("%s ジェム"):format(formatNumber(item.gems))
			color = if affordable then COLORS.gem else COLORS.disabled
			request = if affordable then { action = "BuyCosmetic", type = kind, id = item.id } else nil
		end
		self:_shopRow(list, nextOrder(), item.name .. (if item.equipped then "(装着中)" else ""), description, label, color, function()
			if not request then
				self:_showToast(("ジェムがあと %d 足りません(ショップで買えます)"):format(item.gems - state.gems), COLORS.gem, 2)
				return
			end
			local after = self:_call(request)
			if after then
				self:_showToast(if request.action == "BuyCosmetic" then item.name .. " を手に入れて付けました" else "付け替えました", COLORS.good, 2)
			end
		end, item.equipped)
	end

	local note = text(list, {
		Size = UDim2.new(1, -10, 0, 22),
		TextColor3 = COLORS.muted,
		Font = Enum.Font.GothamMedium,
		Text = "見た目だけの変更です(性能は変わりません)。一度買えばどの車にも付けられます",
	})
	note.LayoutOrder = nextOrder()
	section("ラッピング")
	for _, wrap in cosmetics.wraps do
		itemRow("wrap", wrap, "車体の模様")
	end
	section("ホイール")
	for _, rim in cosmetics.rims do
		itemRow("rim", rim, "ホイールの色")
	end
end

-- ===== シーズンパス =====

function GarageClient._renderSeason(self: GarageClient, state: { [string]: any })
	local season = state.season
	if not season then
		return
	end
	local content = self.content
	local days = math.max(0, math.floor(season.secondsLeft / 86400))
	text(content, {
		Size = UDim2.fromScale(0.6, 0.05),
		TextColor3 = COLORS.star,
		Text = ("シーズン %d"):format(season.id),
	})
	text(content, {
		Position = UDim2.fromScale(0.6, 0),
		Size = UDim2.fromScale(0.4, 0.05),
		TextXAlignment = Enum.TextXAlignment.Right,
		TextColor3 = COLORS.muted,
		Font = Enum.Font.GothamMedium,
		Text = ("終了まであと%d日"):format(days),
	})
	-- いまの段と次の段までのXP
	local inTier = season.xp - season.tier * season.xpPerTier
	text(content, {
		Position = UDim2.fromScale(0, 0.06),
		Size = UDim2.fromScale(1, 0.04),
		Font = Enum.Font.GothamMedium,
		Text = if season.tier >= season.maxTier
			then ("%d段(最大)・XP %s"):format(season.tier, formatNumber(season.xp))
			else ("%d段 ・ 次の段まで %d/%d XP(レース100+順位ボーナス、ミッション150)"):format(season.tier, inTier, season.xpPerTier),
	})
	local _, fill = bar(content, UDim2.fromScale(0, 0.105), UDim2.fromScale(1, 0.015))
	fill.Size = UDim2.fromScale(if season.tier >= season.maxTier then 1 else math.clamp(inTier / season.xpPerTier, 0, 1), 1)

	-- プレミアムの購入
	local premiumTop = 0.13
	if season.premium then
		text(content, {
			Position = UDim2.fromScale(0, premiumTop),
			Size = UDim2.fromScale(1, 0.045),
			TextColor3 = COLORS.good,
			Text = "シーズンパス解放済み:プレミアム報酬を受け取れます",
		})
	else
		local canSkip = season.plusTierSkip > 0
		local options = if canSkip then { "SeasonPass", "SeasonPassPlus" } else { "SeasonPass" }
		for i, key in options do
			local def = Products.DevProducts[key]
			local title = if key == "SeasonPassPlus" then ("%s (%d段進む)"):format(def.name, season.plusTierSkip) else def.name
			local b = button(content, {
				Position = UDim2.fromScale((i - 1) * 0.51, premiumTop),
				Size = UDim2.fromScale(if canSkip then 0.49 else 1, 0.06),
				BackgroundColor3 = if def.id == 0 then COLORS.disabled else COLORS.robux,
				Text = if def.id == 0 then title .. "(準備中)" else ("%s R$ %d"):format(title, self:_robuxPrice("product", key)),
			})
			b.Activated:Connect(function()
				self:_promptRobux("product", key)
			end)
		end
	end

	-- 段ごとの報酬(左が無料、右がプレミアム)
	local list = Instance.new("ScrollingFrame")
	list.BackgroundTransparency = 1
	list.BorderSizePixel = 0
	list.Position = UDim2.fromScale(0, 0.21)
	list.Size = UDim2.fromScale(1, 0.79)
	list.ScrollBarThickness = 6
	list.AutomaticCanvasSize = Enum.AutomaticSize.Y
	list.CanvasSize = UDim2.new()
	list.Parent = content
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 5)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = list

	local firstOpen: GuiObject? = nil
	for _, entry in season.tiers do
		local row = Instance.new("Frame")
		row.LayoutOrder = entry.tier
		row.BackgroundColor3 = COLORS.row
		row.BackgroundTransparency = if entry.reached then 0 else 0.5
		row.Size = UDim2.new(1, -10, 0, 50)
		corner(row, 0.2)
		row.Parent = list
		text(row, {
			Position = UDim2.fromScale(0.02, 0.2),
			Size = UDim2.fromScale(0.1, 0.6),
			TextXAlignment = Enum.TextXAlignment.Center,
			TextColor3 = if entry.reached then COLORS.star else COLORS.muted,
			Font = Enum.Font.GothamBlack,
			Text = tostring(entry.tier),
		})
		local function cell(x: number, track: string, reward: string, claimed: boolean, locked: boolean)
			local canClaim = entry.reached and not claimed and not locked
			local b = button(row, {
				Position = UDim2.fromScale(x, 0.12),
				Size = UDim2.fromScale(0.42, 0.76),
				BackgroundColor3 = if canClaim then (if track == "premium" then COLORS.star else COLORS.good)
					elseif claimed then COLORS.row
					else COLORS.barBack,
				TextColor3 = if canClaim then Color3.fromRGB(20, 25, 20) else (if claimed then COLORS.muted else COLORS.text),
				Text = if claimed then "✓ " .. reward elseif locked then reward .. "(パス)" else reward,
				AutoButtonColor = canClaim,
			})
			if canClaim then
				firstOpen = firstOpen or row
				b.Activated:Connect(function()
					local after = self:_call({ action = "ClaimSeason", track = track, tier = entry.tier })
					if after then
						self:_showToast(reward .. " を受け取りました", COLORS.good, 2)
					end
				end)
			end
		end
		cell(0.13, "free", entry.free, entry.freeClaimed, false)
		cell(0.565, "premium", entry.premium, entry.premiumClaimed, not season.premium)
	end
	-- 受け取れる段があれば、そこまでスクロールしておく
	if firstOpen then
		task.defer(function()
			list.CanvasPosition = Vector2.new(0, math.max(0, ((firstOpen :: GuiObject).LayoutOrder - 1) * 55))
		end)
	end
end

-- ===== ショップ(Robux・ジェム) =====

local function formatLeft(seconds: number): string
	if seconds >= 86400 then
		return ("あと%d日"):format(math.floor(seconds / 86400))
	elseif seconds >= 3600 then
		return ("あと%d時間"):format(math.floor(seconds / 3600))
	end
	return ("あと%d分"):format(math.max(1, math.floor(seconds / 60)))
end

local function productDef(kind: string, key: string): any
	return if kind == "pass" then Products.GamePasses[key] else Products.DevProducts[key]
end

-- 実際の価格は Roblox から取得する(取得できるまでは設定ファイルの目安を表示)
function GarageClient._robuxPrice(self: GarageClient, kind: string, key: string): number
	local def = productDef(kind, key)
	local cacheKey = kind .. ":" .. key
	local cached = self.prices[cacheKey]
	if cached then
		return cached
	end
	self.prices[cacheKey] = def.price
	if def.id ~= 0 then
		task.spawn(function()
			local ok, info = pcall(function()
				return MarketplaceService:GetProductInfo(def.id, if kind == "pass" then Enum.InfoType.GamePass else Enum.InfoType.Product)
			end)
			if ok and info and info.PriceInRobux then
				self.prices[cacheKey] = info.PriceInRobux
				if self.open and (self.tab == "shop" or self.tab == "season") then
					self:_render()
				end
			end
		end)
	end
	return def.price
end

function GarageClient._promptRobux(self: GarageClient, kind: string, key: string)
	local def = productDef(kind, key)
	if def.id == 0 then
		self:_showToast("この商品は準備中です", COLORS.muted, 2)
		return
	end
	local state = self:_call({ action = "CheckPurchase", kind = kind, key = key })
	if not state or not self.canOpen() then
		return
	end
	local player = Players.LocalPlayer
	if kind == "pass" then
		MarketplaceService:PromptGamePassPurchase(player, def.id)
	else
		MarketplaceService:PromptProductPurchase(player, def.id)
	end
end

-- 1行分の商品カード(タイトル・説明・右のボタン)
function GarageClient._shopRow(
	self: GarageClient,
	parent: Instance,
	order: number,
	title: string,
	description: string,
	buttonText: string,
	buttonColor: Color3,
	onClick: (() -> ())?,
	highlight: boolean?
)
	local row = Instance.new("Frame")
	row.LayoutOrder = order
	row.BackgroundColor3 = COLORS.row
	local multiline = description:find("\n", 1, true) ~= nil
	row.Size = UDim2.new(1, -10, 0, if multiline then 112 else 62)
	corner(row, 0.15)
	row.Parent = parent
	if highlight then
		local stroke = Instance.new("UIStroke")
		stroke.Color = COLORS.star
		stroke.Thickness = 2
		stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		stroke.Parent = row
	end
	text(row, { Position = UDim2.new(0.04, 0, 0, 6), Size = UDim2.new(0.6, 0, 0, 25), Text = title })
	text(row, {
		Position = UDim2.new(0.04, 0, 0, 34),
		Size = UDim2.new(0.62, 0, 1, -42),
		TextWrapped = true,
		TextColor3 = COLORS.muted,
		Font = Enum.Font.GothamMedium,
		Text = description,
	})
	local b = button(row, {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.fromScale(0.97, 0.5),
		Size = UDim2.fromScale(0.28, 0.62),
		BackgroundColor3 = buttonColor,
		Text = buttonText,
		AutoButtonColor = onClick ~= nil,
	})
	if onClick then
		b.Activated:Connect(onClick)
	end
end

local function sectionTitle(parent: Instance, order: number, title: string)
	local l = text(parent, {
		Size = UDim2.new(1, -10, 0, 26),
		TextColor3 = COLORS.star,
		Text = title,
	})
	l.LayoutOrder = order
end

function GarageClient._renderShop(self: GarageClient, state: { [string]: any })
	local store = state.store
	local content = self.content
	local list = Instance.new("ScrollingFrame")
	list.Name = "ShopList"
	list.BackgroundTransparency = 1
	list.BorderSizePixel = 0
	list.Size = UDim2.fromScale(1, 1)
	list.ScrollBarThickness = 6
	list.AutomaticCanvasSize = Enum.AutomaticSize.Y
	list.CanvasSize = UDim2.new()
	list.Parent = content
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 6)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = list

	local order = 0
	local function nextOrder(): number
		order += 1
		return order
	end

	local function robuxButton(kind: string, key: string): (string, Color3, () -> ())
		local def = productDef(kind, key)
		if def.id == 0 then
			return "準備中", COLORS.disabled, function()
				self:_promptRobux(kind, key)
			end
		end
		return ("R$ %d"):format(self:_robuxPrice(kind, key)), COLORS.robux, function()
			self:_promptRobux(kind, key)
		end
	end

	-- 期間限定
	local offers = store.offers
	if next(offers) then
		sectionTitle(list, nextOrder(), "期間限定")
		for _, key in { "Starter", "StarCheer", "Comeback" } do
			local left = offers[key]
			if left then
				local def = Products.DevProducts[key]
				local label, color, onClick = robuxButton("product", key)
				self:_shopRow(list, nextOrder(), ("%s(%s)"):format(def.name, formatLeft(left)), def.description, label, color, onClick, true)
			end
		end
	end

	-- パス
	sectionTitle(list, nextOrder(), "パス(ずっと有効)")
	for _, key in { "DoubleRewards", "VIP" } do
		local def = Products.GamePasses[key]
		if store.passes[key] then
			self:_shopRow(list, nextOrder(), def.name, def.description, "購入済み", COLORS.good, nil)
		else
			local label, color, onClick = robuxButton("pass", key)
			self:_shopRow(list, nextOrder(), def.name, def.description, label, color, onClick)
		end
	end
	if store.boostUntil > os.time() and not store.passes.DoubleRewards then
		sectionTitle(list, nextOrder(), ("コイン2倍ブースト中(%s)"):format(formatLeft(store.boostUntil - os.time())))
	end

	-- ジェム
	sectionTitle(list, nextOrder(), "ジェム(各パック初回は2倍)")
	for _, key in Products.GemPackOrder do
		local def = Products.DevProducts[key]
		local first = not store.firstGemPack[key]
		local label, color, onClick = robuxButton("product", key)
		local title = if first then ("%s → 初回 %s"):format(def.name, formatNumber((def.gems :: number) * 2)) else def.name
		self:_shopRow(list, nextOrder(), title, def.description, label, color, onClick, first and key == "Gems2600")
	end

	-- ジェムで買う
	sectionTitle(list, nextOrder(), ("ジェムで買う(%s級の車用)"):format(store.classForItems))
	for _, key in Products.GemItemOrder do
		local item = Products.GemItems[key]
		local description = item.description
		if item.coinDays then
			description = ("%s コイン"):format(formatNumber(store.dailyCoins * item.coinDays))
		end
		local affordable = state.gems >= item.gems
		self:_shopRow(
			list,
			nextOrder(),
			item.name,
			description,
			("%s ジェム"):format(formatNumber(item.gems)),
			if affordable then COLORS.gem else COLORS.disabled,
			function()
				if not affordable then
					self:_showToast(("ジェムがあと %d 足りません"):format(item.gems - state.gems), COLORS.gem, 2)
					return
				end
				local after = self:_call({ action = "BuyGems", item = key })
				if after then
					self:_showToast(("%s を受け取りました"):format(item.name), COLORS.good, 2)
				end
			end
		)
	end
end

-- 期間限定オファーのポップアップ(閉じればそれで終わり。何度もしつこく出さない)
function GarageClient._showOffer(self: GarageClient, key: string, secondsLeft: number)
	local def = Products.DevProducts[key]
	if not def or def.id == 0 or secondsLeft <= 0 or not self.canOpen() then
		return
	end
	local frame = self.offerFrame
	for _, child in frame:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
	text(frame, {
		Position = UDim2.fromScale(0.06, 0.06),
		Size = UDim2.fromScale(0.88, 0.14),
		TextColor3 = COLORS.star,
		Font = Enum.Font.GothamBlack,
		TextXAlignment = Enum.TextXAlignment.Center,
		Text = def.name,
	})
	text(frame, {
		Position = UDim2.fromScale(0.06, 0.22),
		Size = UDim2.fromScale(0.88, 0.08),
		TextColor3 = COLORS.muted,
		Font = Enum.Font.GothamMedium,
		TextXAlignment = Enum.TextXAlignment.Center,
		Text = "期間限定 " .. formatLeft(secondsLeft),
	})
	local body = text(frame, {
		Position = UDim2.fromScale(0.08, 0.34),
		Size = UDim2.fromScale(0.84, 0.3),
		Font = Enum.Font.GothamMedium,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextWrapped = true,
		Text = def.description,
	})
	body.TextScaled = true
	local buy = button(frame, {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.68, 0.92),
		Size = UDim2.fromScale(0.5, 0.18),
		BackgroundColor3 = COLORS.robux,
		Text = ("R$ %d で買う"):format(self:_robuxPrice("product", key)),
	})
	local close = button(frame, {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.22, 0.92),
		Size = UDim2.fromScale(0.32, 0.18),
		BackgroundColor3 = COLORS.disabled,
		Text = "閉じる",
	})
	buy.Activated:Connect(function()
		frame.Visible = false
		self:_promptRobux("product", key)
	end)
	close.Activated:Connect(function()
		frame.Visible = false
	end)
	frame.Visible = true
	task.delay(secondsLeft, function()
		if buy.Parent == frame then
			frame.Visible = false
		end
	end)
end

-- パネルの中身を状態から作り直す
function GarageClient._render(self: GarageClient)
	local state = self.state
	if not state then
		return
	end
	local car = state.car
	local content = self.content
	for _, child in content:GetChildren() do
		child:Destroy()
	end
	local tutorial = self.tutorialStep
	if tutorial ~= nil then
		self.tab = "tune"
	end
	for id, tabButton in self.tabButtons do
		tabButton.BackgroundColor3 = if id == self.tab then COLORS.barFill else COLORS.row
		tabButton.TextColor3 = if id == self.tab then Color3.fromRGB(15, 20, 30) else COLORS.text
	end
	if self.tab == "cars" then
		self:_renderCars(state)
		return
	elseif self.tab == "shop" then
		self:_renderShop(state)
		return
	elseif self.tab == "missions" then
		self:_renderMissions(state)
		return
	elseif self.tab == "season" then
		self:_renderSeason(state)
		return
	elseif self.tab == "look" then
		self:_renderLook(state)
		return
	end

	-- 見出し: 名前、クラス、★、PI
	local title = if car.nickname ~= "" then car.nickname else car.name
	text(content, { Position = UDim2.fromScale(0, 0), Size = UDim2.fromScale(0.78, 0.065), Font = Enum.Font.GothamBlack, Text = title })
	text(content, {
		Position = UDim2.fromScale(0.8, 0),
		Size = UDim2.fromScale(0.2, 0.065),
		TextXAlignment = Enum.TextXAlignment.Right,
		TextColor3 = COLORS.star,
		Font = Enum.Font.GothamBlack,
		Text = car.class .. "級",
	})
	local stars = string.rep("★", car.stars) .. string.rep("☆", 5 - car.stars)
	text(content, {
		Position = UDim2.fromScale(0, 0.07),
		Size = UDim2.fromScale(1, 0.035),
		TextColor3 = COLORS.muted,
		Font = Enum.Font.GothamMedium,
		Text = ("%s  %s  %s"):format(car.name, car.kind, stars),
	})
	text(content, {
		Position = UDim2.fromScale(0, 0.115),
		Size = UDim2.fromScale(0.4, 0.045),
		TextColor3 = COLORS.barFill,
		Text = ("PI %d / %d"):format(car.pi, car.maxPi),
	})
	local _, piFill = bar(content, UDim2.fromScale(0.42, 0.13), UDim2.fromScale(0.58, 0.018))
	piFill.Size = UDim2.fromScale(math.clamp(car.pi / car.maxPi, 0, 1), 1)

	-- パーツ
	local y = 0.17
	for _, part in car.parts do
		local row = Instance.new("Frame")
		row.BackgroundColor3 = COLORS.row
		row.Position = UDim2.fromScale(0, y)
		row.Size = UDim2.fromScale(1, 0.09)
		corner(row, 0.15)
		row.Parent = content

		text(row, { Position = UDim2.fromScale(0.04, 0.1), Size = UDim2.fromScale(0.3, 0.38), Text = part.name })
		text(row, {
			Position = UDim2.fromScale(0.04, 0.52),
			Size = UDim2.fromScale(0.3, 0.32),
			TextColor3 = COLORS.muted,
			Font = Enum.Font.GothamMedium,
			Text = ("Lv %d/%d"):format(part.level, part.cap),
		})
		text(row, {
			Position = UDim2.fromScale(0.34, 0.1),
			Size = UDim2.fromScale(0.3, 0.34),
			TextColor3 = COLORS.muted,
			Font = Enum.Font.GothamMedium,
			Text = ("%s %d"):format(part.statName, part.stat),
		})
		local _, fill = bar(row, UDim2.fromScale(0.34, 0.58), UDim2.fromScale(0.3, 0.16))
		fill.Size = UDim2.fromScale(math.clamp((part.stat - part.statBase) / math.max(1, part.statMax - part.statBase), 0.02, 1), 1)

		local label: string
		local color = COLORS.buy
		local enabled = true
		if part.cost == nil then
			label = if part.level >= 20 then "MAX" else "★で解放"
			color = COLORS.disabled
			enabled = false
		elseif state.coins < part.cost then
			-- 「あと少し」を見せる
			label = ("あと %s"):format(formatNumber(part.cost - state.coins))
			color = COLORS.disabled
		else
			label = ("強化 %s"):format(formatNumber(part.cost))
		end
		if tutorial == "upgrade" and part.id ~= "engine" then
			enabled = false
			color = COLORS.disabled
		end
		local b = button(row, {
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.fromScale(0.97, 0.5),
			Size = UDim2.fromScale(0.3, 0.7),
			BackgroundColor3 = color,
			Text = label,
			AutoButtonColor = enabled,
		})
		if tutorial == "upgrade" and part.id == "engine" then
			pulse(b)
		end
		b.Activated:Connect(function()
			if enabled then
				self:_upgrade(part)
			end
		end)
		y += 0.098
	end

	-- 限界突破
	local lb = car.limitBreak
	local lbRow = Instance.new("Frame")
	lbRow.BackgroundColor3 = COLORS.row
	lbRow.Position = UDim2.fromScale(0, y)
	lbRow.Size = UDim2.fromScale(1, 0.09)
	corner(lbRow, 0.15)
	lbRow.Parent = content
	if lb then
		text(lbRow, {
			Position = UDim2.fromScale(0.04, 0.1),
			Size = UDim2.fromScale(0.6, 0.38),
			TextColor3 = COLORS.star,
			Text = ("限界突破 ★%d → ★%d"):format(car.stars, car.stars + 1),
		})
		text(lbRow, {
			Position = UDim2.fromScale(0.04, 0.52),
			Size = UDim2.fromScale(0.6, 0.32),
			TextColor3 = COLORS.muted,
			Font = Enum.Font.GothamMedium,
			Text = ("設計図 %d/%d ・ %s コイン ・ 上限Lv%d"):format(
				state.blueprints,
				lb.blueprints,
				formatNumber(lb.coins),
				car.cap + 2
			),
		})
		local ready = state.blueprints >= lb.blueprints and state.coins >= lb.coins
		local lbButton = button(lbRow, {
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.fromScale(0.97, 0.5),
			Size = UDim2.fromScale(0.3, 0.7),
			BackgroundColor3 = if ready then COLORS.star else COLORS.disabled,
			TextColor3 = if ready then Color3.fromRGB(30, 30, 30) else Color3.new(1, 1, 1),
			Text = if ready then "突破する" else "素材不足",
		})
		if ready and car.atCap then
			pulse(lbButton)
		end
		lbButton.Activated:Connect(function()
			local after = self:_call({ action = "LimitBreak" })
			if after then
				self:_showToast(("★%d に到達!パーツの上限が Lv%d になりました"):format(after.car.stars, after.car.cap), COLORS.star, 3)
			end
		end)
	else
		text(lbRow, {
			Position = UDim2.fromScale(0.04, 0.25),
			Size = UDim2.fromScale(0.9, 0.5),
			TextColor3 = COLORS.star,
			Text = "限界突破 MAX ★5",
		})
	end
	y += 0.1

	-- 名前
	text(content, {
		Position = UDim2.fromScale(0, y),
		Size = UDim2.fromScale(1, 0.035),
		TextColor3 = COLORS.muted,
		Font = Enum.Font.GothamMedium,
		Text = "愛車の名前(16文字まで)",
	})
	y += 0.04
	local box = Instance.new("TextBox")
	box.Name = "NameBox"
	box.Position = UDim2.fromScale(0, y)
	box.Size = UDim2.fromScale(0.66, 0.06)
	box.BackgroundColor3 = COLORS.row
	box.TextColor3 = COLORS.text
	box.PlaceholderText = car.name
	box.PlaceholderColor3 = COLORS.muted
	box.Text = car.nickname
	box.Font = Enum.Font.GothamBold
	box.TextScaled = true
	box.ClearTextOnFocus = false
	corner(box, 0.2)
	box.Parent = content
	local nameButton = button(content, {
		Position = UDim2.fromScale(0.7, y),
		Size = UDim2.fromScale(0.3, 0.06),
		BackgroundColor3 = COLORS.barFill,
		Text = "決定",
	})
	if tutorial == "name" then
		pulse(box)
	end
	nameButton.Activated:Connect(function()
		local after = self:_call({ action = "Rename", name = box.Text })
		if after then
			self:_showToast(("「%s」に決定!"):format(after.car.nickname), COLORS.good, 2)
			self:_finishNaming()
		end
	end)
	y += 0.075

	-- 塗装
	text(content, {
		Position = UDim2.fromScale(0, y),
		Size = UDim2.fromScale(1, 0.035),
		TextColor3 = COLORS.muted,
		Font = Enum.Font.GothamMedium,
		Text = "塗装",
	})
	y += 0.04
	for i, paint in CarConfig.Paints do
		local owned = not paint.exclusive or (state.ownedPaints and state.ownedPaints[tostring(i)] == true)
		local swatch = Instance.new("TextButton")
		swatch.Text = if owned then "" else "限定"
		swatch.TextScaled = true
		swatch.Font = Enum.Font.GothamBold
		swatch.TextColor3 = Color3.new(1, 1, 1)
		swatch.BackgroundColor3 = paint.color
		swatch.BackgroundTransparency = if owned then 0 else 0.6
		swatch.Position = UDim2.fromScale((i - 1) * 0.09, y)
		swatch.Size = UDim2.fromScale(0.078, 0.05)
		corner(swatch, 0.3)
		if car.paint == i then
			local stroke = Instance.new("UIStroke")
			stroke.Color = Color3.new(1, 1, 1)
			stroke.Thickness = 3
			stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
			stroke.Parent = swatch
		end
		swatch.Parent = content
		swatch.Activated:Connect(function()
			if not owned then
				self:_showToast(("「%s」はシーズンパスの報酬です"):format(paint.name), COLORS.star, 2)
				return
			end
			self:_call({ action = "Paint", paint = i })
		end)
	end

	-- 下部: 試走する(名前のチュートリアル中は「あとで」も出す)
	local drive = button(content, {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(if tutorial == "name" then 0.7 else 0.5, 1),
		Size = UDim2.fromScale(if tutorial == "name" then 0.58 else 1, 0.075),
		BackgroundColor3 = COLORS.good,
		TextColor3 = Color3.fromRGB(20, 30, 25),
		Text = "試走する",
	})
	if tutorial == "drive" then
		pulse(drive)
	end
	drive.Activated:Connect(function()
		if self.tutorialStep == "name" then
			self:_finishNaming()
		end
		self:Close()
	end)
	if tutorial == "name" then
		local later = button(content, {
			AnchorPoint = Vector2.new(0.5, 1),
			Position = UDim2.fromScale(0.19, 1),
			Size = UDim2.fromScale(0.36, 0.075),
			BackgroundColor3 = COLORS.disabled,
			Text = "名前はあとで",
		})
		later.Activated:Connect(function()
			self:_finishNaming()
		end)
	end

	if state.sessionOnly then
		text(content, {
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.fromScale(0, 0.915),
			Size = UDim2.fromScale(1, 0.03),
			TextColor3 = Color3.fromRGB(255, 150, 120),
			Font = Enum.Font.GothamMedium,
			Text = "※ このサーバーではデータが保存されません",
		})
	end
end

return GarageClient
