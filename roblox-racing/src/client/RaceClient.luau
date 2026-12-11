--!strict
-- レース中の画面と演出: カウントダウン、パーフェクトスタート判定、順位・周回、操作のヒント、結果画面。

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local RaceClient = {}
RaceClient.__index = RaceClient

local PERFECT_WINDOW = 0.6 -- GO の何秒前までに踏み始めればパーフェクトか

export type RaceClient = typeof(setmetatable(
	{} :: {
		remote: RemoteEvent,
		gui: ScreenGui,
		countdownLabel: TextLabel,
		positionLabel: TextLabel,
		lapLabel: TextLabel,
		timeLabel: TextLabel,
		hintLabel: TextLabel,
		result: Frame,
		resultPending: boolean,
		goTime: number?,
		scripted: boolean,
		throttlePressedAt: number?,
		lastCountdownText: string,
		driftLearned: boolean,
		nitroLearned: boolean,
		driftHeld: number,
		onPerfectStart: (() -> ())?,
		onOpenGarage: (() -> ())?,
		connection: RBXScriptConnection?,
		-- デイリーミッション用の走りの記録(レースごとにリセット)
		driftSeconds: number,
		nitroUses: number,
		nitroWasOn: boolean,
		perfectStart: boolean,
		-- レースの種類の選択とマッチング
		menu: Frame,
		queuePanel: Frame,
		queueLabel: TextLabel,
		lastMode: string,
	},
	RaceClient
))

local function now(): number
	return workspace:GetServerTimeNow()
end

local function label(parent: Instance, props: { [string]: any }): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Font = Enum.Font.GothamBlack
	l.TextColor3 = Color3.new(1, 1, 1)
	l.TextStrokeTransparency = 0.5
	l.TextScaled = true
	for key, value in props do
		(l :: any)[key] = value
	end
	l.Parent = parent
	return l
end

local function ordinal(n: number): string
	local suffix = ({ "st", "nd", "rd" })[n] or "th"
	return tostring(n) .. suffix
end

local function formatTime(seconds: number): string
	local m = math.floor(seconds / 60)
	local s = seconds - m * 60
	return ("%d:%05.2f"):format(m, s)
end

-- 操作の名前を端末に合わせて表示する
local function controlName(action: "drift" | "nitro"): string
	local gamepad = #UserInputService:GetConnectedGamepads() > 0
	if UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled then
		return if action == "drift" then "DRIFT ボタン" else "NITRO ボタン"
	elseif gamepad then
		return if action == "drift" then "R1" else "A ボタン"
	end
	return if action == "drift" then "Shift" else "Space"
end

function RaceClient.new(): RaceClient
	local remotes = ReplicatedStorage:WaitForChild("Remotes")
	local remote = remotes:WaitForChild("Race") :: RemoteEvent

	local gui = Instance.new("ScreenGui")
	gui.Name = "RaceUi"
	gui.ResetOnSpawn = false
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	gui.DisplayOrder = 5

	local countdownLabel = label(gui, {
		Name = "Countdown",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.4),
		Size = UDim2.fromScale(0.3, 0.2),
		Text = "",
	})
	local positionLabel = label(gui, {
		Name = "Position",
		AnchorPoint = Vector2.new(0, 0),
		Position = UDim2.fromScale(0.03, 0.04),
		Size = UDim2.fromScale(0.16, 0.1),
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "",
	})
	local lapLabel = label(gui, {
		Name = "Lap",
		Position = UDim2.fromScale(0.03, 0.14),
		Size = UDim2.fromScale(0.14, 0.05),
		TextXAlignment = Enum.TextXAlignment.Left,
		Font = Enum.Font.GothamBold,
		Text = "",
	})
	local timeLabel = label(gui, {
		Name = "Time",
		Position = UDim2.fromScale(0.03, 0.19),
		Size = UDim2.fromScale(0.12, 0.04),
		TextXAlignment = Enum.TextXAlignment.Left,
		Font = Enum.Font.GothamMedium,
		Text = "",
	})
	local hintLabel = label(gui, {
		Name = "Hint",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.2),
		Size = UDim2.fromScale(0.5, 0.055),
		Font = Enum.Font.GothamBold,
		TextColor3 = Color3.fromRGB(255, 235, 120),
		Text = "",
		Visible = false,
	})

	local result = Instance.new("Frame")
	result.Name = "Result"
	result.AnchorPoint = Vector2.new(0.5, 0.5)
	result.Position = UDim2.fromScale(0.5, 0.5)
	result.Size = UDim2.fromScale(0.42, 0.5)
	result.BackgroundColor3 = Color3.fromRGB(18, 20, 30)
	result.BackgroundTransparency = 0.1
	result.Visible = false
	result.Parent = gui
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.06, 0)
	corner.Parent = result
	local ratio = Instance.new("UIAspectRatioConstraint")
	ratio.AspectRatio = 1.3
	ratio.Parent = result

	-- レースの種類を選ぶメニュー(ソロ / マルチ)
	local menu = Instance.new("Frame")
	menu.Name = "RaceMenu"
	menu.AnchorPoint = Vector2.new(0.5, 0.5)
	menu.Position = UDim2.fromScale(0.5, 0.5)
	menu.Size = UDim2.fromScale(0.42, 0.36)
	menu.BackgroundColor3 = Color3.fromRGB(18, 20, 30)
	menu.Visible = false
	menu.Parent = gui
	local menuCorner = Instance.new("UICorner")
	menuCorner.CornerRadius = UDim.new(0.06, 0)
	menuCorner.Parent = menu
	local menuRatio = Instance.new("UIAspectRatioConstraint")
	menuRatio.AspectRatio = 1.6
	menuRatio.Parent = menu
	label(menu, {
		Position = UDim2.fromScale(0.05, 0.06),
		Size = UDim2.fromScale(0.9, 0.16),
		Text = "レースに出る",
	})

	-- マッチング中の表示(画面上部)
	local queuePanel = Instance.new("Frame")
	queuePanel.Name = "Queue"
	queuePanel.AnchorPoint = Vector2.new(0.5, 0)
	queuePanel.Position = UDim2.fromScale(0.5, 0.1)
	queuePanel.Size = UDim2.fromScale(0.5, 0.07)
	queuePanel.BackgroundColor3 = Color3.fromRGB(18, 20, 30)
	queuePanel.BackgroundTransparency = 0.15
	queuePanel.Visible = false
	queuePanel.Parent = gui
	local queueCorner = Instance.new("UICorner")
	queueCorner.CornerRadius = UDim.new(0.3, 0)
	queueCorner.Parent = queuePanel
	local queueLabel = label(queuePanel, {
		Position = UDim2.fromScale(0.04, 0.15),
		Size = UDim2.fromScale(0.68, 0.7),
		Font = Enum.Font.GothamBold,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "",
	})

	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")

	local self = setmetatable({
		remote = remote,
		gui = gui,
		countdownLabel = countdownLabel,
		positionLabel = positionLabel,
		lapLabel = lapLabel,
		timeLabel = timeLabel,
		hintLabel = hintLabel,
		result = result,
		resultPending = false,
		goTime = nil,
		scripted = false,
		throttlePressedAt = nil,
		lastCountdownText = "",
		driftLearned = false,
		nitroLearned = false,
		driftHeld = 0,
		onPerfectStart = nil,
		onOpenGarage = nil,
		connection = nil,
		driftSeconds = 0,
		nitroUses = 0,
		nitroWasOn = false,
		perfectStart = false,
		menu = menu,
		queuePanel = queuePanel,
		queueLabel = queueLabel,
		lastMode = "solo",
	}, RaceClient)

	self:_buildMenuButtons()
	self.connection = remote.OnClientEvent:Connect(function(message)
		if typeof(message) ~= "table" then
			return
		end
		if message.kind == "Countdown" then
			self:_onCountdown(message)
		elseif message.kind == "Status" then
			self:_onStatus(message)
		elseif message.kind == "Finish" then
			self:_onFinish(message)
		elseif message.kind == "Cancelled" then
			self:_clearRace()
		elseif message.kind == "Queue" then
			self.menu.Visible = false
			self.queuePanel.Visible = true
			self.queueLabel.Text = if message.alone and message.global
				then ("%s ・ 全サーバーから対戦相手を探しています(あと%d秒でAIと出発)"):format(message.courseName, message.startsIn)
				elseif message.alone
				then ("%s ・ ほかのプレイヤーを待っています(あと%d秒でAIと出発)"):format(message.courseName, message.startsIn)
				else ("%s ・ マッチング中 %d/%d人 ・ あと%d秒"):format(message.courseName, message.count, message.max, message.startsIn)
		elseif message.kind == "Teleporting" then
			self.queuePanel.Visible = true
			self.queueLabel.Text = "対戦相手が見つかりました!レース用のサーバーへ移動します…"
		elseif message.kind == "QueueLeft" then
			self.queuePanel.Visible = false
		elseif message.kind == "Missions" and type(message.completed) == "table" then
			for i, text in message.completed do
				task.delay(2.5 + (i - 1) * 2.2, function()
					self:_showHint("ミッション達成!" .. tostring(text), 2)
				end)
			end
		end
	end)
	return self
end

function RaceClient._onCountdown(self: RaceClient, message: any)
	self.goTime = message.goTime
	self.resultPending = false
	self.menu.Visible = false
	self.queuePanel.Visible = false
	if message.mode == "multi" or message.mode == "solo" then
		self.lastMode = message.mode
	end
	self.scripted = message.scripted == true
	self.driftSeconds = 0
	self.nitroUses = 0
	self.nitroWasOn = false
	self.perfectStart = false
	self.throttlePressedAt = nil
	self.lastCountdownText = ""
	self.result.Visible = false
	self.positionLabel.Text = ""
	self.lapLabel.Text = ("LAP 1/%d"):format(message.laps)
	self.timeLabel.Text = formatTime(0)
	if not self.scripted and type(message.courseName) == "string" then
		local players = if message.mode == "multi" and (message.humans or 1) > 1
			then ("  プレイヤー%d人"):format(message.humans)
			else ""
		self:_showHint(("%s  %d周%s"):format(message.courseName, message.laps, players), 3)
	end
	if self.scripted then
		-- スマホは自動アクセルなので「BRAKE を離す」でスタートを切る
		local touchOnly = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
		self:_showHint(
			if touchOnly
				then "BRAKE を押したまま、GO! の直前に離すとロケットスタート"
				else "GO! の直前にアクセルを踏むとロケットスタート",
			3.5
		)
	end
end

function RaceClient._onStatus(self: RaceClient, message: any)
	self.positionLabel.Text = ("%s/%d"):format(ordinal(message.position), message.total)
	self.lapLabel.Text = ("LAP %d/%d"):format(message.lap, message.laps)
	self.timeLabel.Text = formatTime(message.elapsed)
end

function RaceClient._showHint(self: RaceClient, text: string, seconds: number?)
	self.hintLabel.Text = text
	self.hintLabel.Visible = true
	if seconds then
		task.delay(seconds, function()
			if self.hintLabel.Text == text then
				self.hintLabel.Visible = false
			end
		end)
	end
end

function RaceClient._hideHint(self: RaceClient)
	self.hintLabel.Visible = false
end

local function resultButton(parent: Instance, text: string, position: UDim2, color: Color3): TextButton
	local button = Instance.new("TextButton")
	button.Text = text
	button.Font = Enum.Font.GothamBold
	button.TextScaled = true
	button.TextColor3 = Color3.new(1, 1, 1)
	button.BackgroundColor3 = color
	button.AnchorPoint = Vector2.new(0.5, 0.5)
	button.Position = position
	button.Size = UDim2.fromScale(0.42, 0.13)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.3, 0)
	corner.Parent = button
	local padding = Instance.new("UIPadding")
	padding.PaddingTop = UDim.new(0.2, 0)
	padding.PaddingBottom = UDim.new(0.2, 0)
	padding.Parent = button
	button.Parent = parent
	return button
end

function RaceClient._clearRace(self: RaceClient)
	self.goTime = nil
	self.countdownLabel.Text = ""
	self.positionLabel.Text = ""
	self.lapLabel.Text = ""
	self.timeLabel.Text = ""
	self:_hideHint()
end

function RaceClient._onFinish(self: RaceClient, message: any)
	self:_clearRace()
	self.resultPending = true
	-- 走りの記録をサーバーに報告(デイリーミッションの進行に使う)
	self.remote:FireServer({
		kind = "RaceStats",
		drift = self.driftSeconds,
		nitro = self.nitroUses,
		perfect = self.perfectStart,
	})
	self.countdownLabel.Text = if message.position == 1 then "WIN!" else "FINISH"
	self.countdownLabel.TextColor3 = if message.position == 1 then Color3.fromRGB(255, 210, 60) else Color3.new(1, 1, 1)
	task.delay(1.6, function()
		self.countdownLabel.Text = ""
		self.countdownLabel.TextColor3 = Color3.new(1, 1, 1)
	end)

	local result = self.result
	for _, child in result:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end

	label(result, {
		Position = UDim2.fromScale(0.05, 0.06),
		Size = UDim2.fromScale(0.9, 0.2),
		Text = ("%s / %d"):format(ordinal(message.position), message.total),
		TextColor3 = if message.position == 1 then Color3.fromRGB(255, 210, 60) else Color3.new(1, 1, 1),
	})
	label(result, {
		Position = UDim2.fromScale(0.05, 0.27),
		Size = UDim2.fromScale(0.9, 0.08),
		Font = Enum.Font.GothamMedium,
		Text = "タイム " .. formatTime(message.time),
	})
	local coinLabel = label(result, {
		Position = UDim2.fromScale(0.05, 0.38),
		Size = UDim2.fromScale(0.9, 0.14),
		TextColor3 = Color3.fromRGB(255, 220, 90),
		Text = "+0 コイン",
	})
	local extras = {}
	if (message.blueprints or 0) > 0 then
		table.insert(extras, ("設計図 +%d"):format(message.blueprints))
	end
	if message.firstWin then
		table.insert(extras, "初勝利ボーナス込み!")
	end
	if message.bonusText then
		table.insert(extras, message.bonusText)
	end
	if type(message.seasonXp) == "number" then
		table.insert(extras, ("シーズン +%dXP%s"):format(message.seasonXp, if (message.tierUps or 0) > 0 then " 段アップ!" else ""))
	end
	if #extras > 0 then
		label(result, {
			Position = UDim2.fromScale(0.05, 0.53),
			Size = UDim2.fromScale(0.9, 0.07),
			Font = Enum.Font.GothamBold,
			TextColor3 = Color3.fromRGB(120, 230, 160),
			Text = table.concat(extras, "  "),
		})
	end

	-- ベストラップとミッション達成
	if type(message.bestLap) == "number" then
		label(result, {
			Position = UDim2.fromScale(0.05, 0.615),
			Size = UDim2.fromScale(0.9, 0.06),
			Font = Enum.Font.GothamBold,
			TextColor3 = if message.newRecord then Color3.fromRGB(255, 210, 60) else Color3.fromRGB(170, 200, 255),
			Text = ("ベストラップ %s%s"):format(formatTime(message.bestLap), if message.newRecord then "  自己ベスト更新!" else ""),
		})
	end
	if type(message.missionsDone) == "table" and #message.missionsDone > 0 then
		label(result, {
			Position = UDim2.fromScale(0.05, 0.68),
			Size = UDim2.fromScale(0.9, 0.05),
			Font = Enum.Font.GothamMedium,
			TextColor3 = Color3.fromRGB(120, 230, 160),
			Text = "ミッション達成:" .. table.concat(message.missionsDone, " / "),
		})
	end

	local rematchMode = if message.mode == "multi" then "multi" else "solo"
	local rematch = resultButton(
		result,
		if rematchMode == "multi" then "もう一度(マルチ)" else "もう一度走る",
		UDim2.fromScale(0.27, 0.8),
		Color3.fromRGB(40, 120, 230)
	)
	local garage = resultButton(result, "ガレージへ", UDim2.fromScale(0.73, 0.8), Color3.fromRGB(240, 120, 30))
	rematch.Activated:Connect(function()
		result.Visible = false
		self.remote:FireServer({ kind = "Queue", mode = rematchMode })
	end)
	-- 初戦の後はガレージへ進むのが次の一歩なので目立たせる
	if message.firstRace then
		local stroke = Instance.new("UIStroke")
		stroke.Color = Color3.fromRGB(255, 235, 120)
		stroke.Thickness = 3
		stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		stroke.Parent = garage
		TweenService:Create(
			stroke,
			TweenInfo.new(0.6, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
			{ Transparency = 0.8 }
		):Play()
	end
	garage.Activated:Connect(function()
		result.Visible = false
		if self.onOpenGarage then
			self.onOpenGarage()
		end
	end)

	-- コインはカウントアップで見せる
	task.delay(0.8, function()
		if not self.resultPending then
			return
		end
		self.resultPending = false
		result.Visible = true
		result.Size = UDim2.fromScale(0.36, 0.43)
		TweenService:Create(result, TweenInfo.new(0.3, Enum.EasingStyle.Back), { Size = UDim2.fromScale(0.42, 0.5) }):Play()
		local counter = Instance.new("NumberValue")
		counter.Changed:Connect(function(value)
			coinLabel.Text = ("+%d コイン"):format(math.floor(value + 0.5))
		end)
		local tween = TweenService:Create(counter, TweenInfo.new(1.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Value = message.coins,
		})
		tween.Completed:Connect(function()
			counter:Destroy()
		end)
		tween:Play()
	end)
end

-- 通常のレース(AI 3台)に出る
-- 「レース」ボタン: ソロかマルチかを選ぶメニューを出す
function RaceClient.RequestRace(self: RaceClient)
	if self.goTime ~= nil then
		return
	end
	self.result.Visible = false
	self.menu.Visible = not self.menu.Visible
end

function RaceClient._buildMenuButtons(self: RaceClient)
	local options = {
		{ mode = "solo", text = "ソロ(AIと)", color = Color3.fromRGB(40, 120, 230), y = 0.3 },
		{ mode = "multi", text = "マルチ(みんなと)", color = Color3.fromRGB(240, 120, 30), y = 0.53 },
	}
	for _, option in options do
		local b = Instance.new("TextButton")
		b.Text = option.text
		b.Font = Enum.Font.GothamBold
		b.TextScaled = true
		b.TextColor3 = Color3.new(1, 1, 1)
		b.BackgroundColor3 = option.color
		b.Position = UDim2.fromScale(0.1, option.y)
		b.Size = UDim2.fromScale(0.8, 0.18)
		local c = Instance.new("UICorner")
		c.CornerRadius = UDim.new(0.25, 0)
		c.Parent = b
		local padding = Instance.new("UIPadding")
		padding.PaddingTop = UDim.new(0.2, 0)
		padding.PaddingBottom = UDim.new(0.2, 0)
		padding.Parent = b
		b.Parent = self.menu
		b.Activated:Connect(function()
			self.menu.Visible = false
			self.remote:FireServer({ kind = "Queue", mode = option.mode })
		end)
	end
	local close = Instance.new("TextButton")
	close.Text = "閉じる"
	close.Font = Enum.Font.GothamMedium
	close.TextScaled = true
	close.TextColor3 = Color3.fromRGB(180, 185, 200)
	close.BackgroundTransparency = 1
	close.Position = UDim2.fromScale(0.3, 0.8)
	close.Size = UDim2.fromScale(0.4, 0.12)
	close.Parent = self.menu
	close.Activated:Connect(function()
		self.menu.Visible = false
	end)

	-- マッチングをやめるボタン
	local cancel = Instance.new("TextButton")
	cancel.Text = "やめる"
	cancel.Font = Enum.Font.GothamBold
	cancel.TextScaled = true
	cancel.TextColor3 = Color3.new(1, 1, 1)
	cancel.BackgroundColor3 = Color3.fromRGB(80, 84, 100)
	cancel.AnchorPoint = Vector2.new(1, 0.5)
	cancel.Position = UDim2.fromScale(0.97, 0.5)
	cancel.Size = UDim2.fromScale(0.2, 0.7)
	local cc = Instance.new("UICorner")
	cc.CornerRadius = UDim.new(0.3, 0)
	cc.Parent = cancel
	cancel.Parent = self.queuePanel
	cancel.Activated:Connect(function()
		self.queuePanel.Visible = false
		self.remote:FireServer({ kind = "LeaveQueue" })
	end)
end

-- カウントダウンからゴールまで
function RaceClient.IsRacing(self: RaceClient): boolean
	return self.goTime ~= nil
end

function RaceClient.CanOpenGarage(self: RaceClient): boolean
	return not self:IsRacing() and not self.resultPending and not self.result.Visible
end

-- カウントダウン中は操作を止める
function RaceClient.IsLocked(self: RaceClient): boolean
	return self.goTime ~= nil and now() < (self.goTime :: number)
end

-- 毎フレーム呼ぶ。カウントダウン表示、パーフェクトスタート判定、ヒント
function RaceClient.Update(self: RaceClient, dt: number, input: any, telemetry: any)
	local goTime = self.goTime
	if goTime then
		local remaining = goTime - now()
		if remaining > 0 then
			-- アクセルを踏み始めた時刻を記録(離したら取り消し)
			if input.throttle > 0.5 then
				self.throttlePressedAt = self.throttlePressedAt or now()
			else
				self.throttlePressedAt = nil
			end
			local text = if remaining <= 3 then tostring(math.ceil(remaining)) else ""
			if text ~= self.lastCountdownText then
				self.lastCountdownText = text
				self.countdownLabel.Text = text
				self.countdownLabel.Size = UDim2.fromScale(0.4, 0.27)
				TweenService:Create(self.countdownLabel, TweenInfo.new(0.25), { Size = UDim2.fromScale(0.3, 0.2) }):Play()
			end
		elseif self.lastCountdownText ~= "GO!" then
			self.lastCountdownText = "GO!"
			self.countdownLabel.Text = "GO!"
			local pressedAt = self.throttlePressedAt
			if input.throttle > 0.5 and pressedAt and goTime - pressedAt <= PERFECT_WINDOW then
				self.perfectStart = true
				if self.onPerfectStart then
					self.onPerfectStart()
				end
			end
			task.delay(0.8, function()
				if self.countdownLabel.Text == "GO!" then
					self.countdownLabel.Text = ""
				end
			end)
		elseif self.scripted then
			self:_updateHints(dt, remaining, input, telemetry)
		end
		-- 走りの記録(GO の後だけ)
		if remaining <= 0 then
			if telemetry.drifting then
				self.driftSeconds += dt
			end
			local nitroOn = input.nitro and telemetry.boosting
			if nitroOn and not self.nitroWasOn then
				self.nitroUses += 1
			end
			self.nitroWasOn = nitroOn
		end
	end
end

-- 初戦だけ、場面に合わせて操作を1つずつ教える
local PRAISE_DRIFT = "ナイスドリフト!ニトロが貯まっていく"

function RaceClient._updateHints(self: RaceClient, dt: number, remaining: number, input: any, telemetry: any)
	local sinceGo = -remaining
	if not self.driftLearned then
		if telemetry.drifting then
			self.driftHeld += dt
			if self.driftHeld > 0.8 then
				self.driftLearned = true
				self:_showHint(PRAISE_DRIFT, 2)
			end
		elseif sinceGo > 2.5 then
			self:_showHint(("曲がりながら %s を押してドリフト"):format(controlName("drift")))
		end
	elseif not self.nitroLearned then
		local praising = self.hintLabel.Visible and self.hintLabel.Text == PRAISE_DRIFT
		if input.nitro and telemetry.boosting then
			self.nitroLearned = true
			self:_showHint("その調子!前の車を抜こう", 2)
		elseif telemetry.nitro >= 0.5 and not praising then
			self:_showHint(("%s でニトロ!"):format(controlName("nitro")))
		end
	end
end

function RaceClient.Destroy(self: RaceClient)
	if self.connection then
		self.connection:Disconnect()
	end
	self.gui:Destroy()
end

return RaceClient
