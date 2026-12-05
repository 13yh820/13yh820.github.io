--!strict
-- 走行中のHUD: 速度、ニトロゲージ、ドリフトの表示(ドリフト時間と角度、ミニブースト)。

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")

local Hud = {}
Hud.__index = Hud

export type Hud = typeof(setmetatable(
	{} :: {
		gui: ScreenGui,
		speedLabel: TextLabel,
		nitroFill: Frame,
		driftLabel: TextLabel,
		popupLabel: TextLabel,
	},
	Hud
))

local function label(parent: Instance, props: { [string]: any }): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Font = Enum.Font.GothamBlack
	l.TextColor3 = Color3.new(1, 1, 1)
	l.TextStrokeTransparency = 0.6
	l.TextScaled = true
	for key, value in props do
		(l :: any)[key] = value
	end
	l.Parent = parent
	return l
end

function Hud.new(): Hud
	local gui = Instance.new("ScreenGui")
	gui.Name = "RacingHud"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets

	local speedLabel = label(gui, {
		Name = "Speed",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.5, 0.97),
		Size = UDim2.fromScale(0.22, 0.09),
		Text = "0 km/h",
	})

	local nitroBack = Instance.new("Frame")
	nitroBack.Name = "Nitro"
	nitroBack.AnchorPoint = Vector2.new(0.5, 1)
	nitroBack.Position = UDim2.fromScale(0.5, 0.87)
	nitroBack.Size = UDim2.fromScale(0.26, 0.018)
	nitroBack.BackgroundColor3 = Color3.fromRGB(20, 20, 30)
	nitroBack.BackgroundTransparency = 0.3
	nitroBack.BorderSizePixel = 0
	nitroBack.Parent = gui
	local backCorner = Instance.new("UICorner")
	backCorner.CornerRadius = UDim.new(1, 0)
	backCorner.Parent = nitroBack

	local nitroFill = Instance.new("Frame")
	nitroFill.Name = "Fill"
	nitroFill.Size = UDim2.fromScale(0.3, 1)
	nitroFill.BackgroundColor3 = Color3.fromRGB(70, 170, 255)
	nitroFill.BorderSizePixel = 0
	nitroFill.Parent = nitroBack
	local fillCorner = Instance.new("UICorner")
	fillCorner.CornerRadius = UDim.new(1, 0)
	fillCorner.Parent = nitroFill

	local driftLabel = label(gui, {
		Name = "Drift",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.3),
		Size = UDim2.fromScale(0.3, 0.06),
		TextColor3 = Color3.fromRGB(120, 200, 255),
		Text = "",
		Visible = false,
	})

	local popupLabel = label(gui, {
		Name = "Popup",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.38),
		Size = UDim2.fromScale(0.34, 0.07),
		TextColor3 = Color3.fromRGB(255, 200, 60),
		Text = "",
		TextTransparency = 1,
		TextStrokeTransparency = 1,
	})

	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")

	return setmetatable({
		gui = gui,
		speedLabel = speedLabel,
		nitroFill = nitroFill,
		driftLabel = driftLabel,
		popupLabel = popupLabel,
	}, Hud)
end

function Hud.Update(self: Hud, telemetry: any)
	self.speedLabel.Text = ("%d km/h"):format(math.floor(math.abs(telemetry.speed) + 0.5))
	self.nitroFill.Size = UDim2.fromScale(telemetry.nitro, 1)
	self.nitroFill.BackgroundColor3 = if telemetry.boosting
		then Color3.fromRGB(255, 150, 40)
		elseif telemetry.nitro >= 0.999 then Color3.fromRGB(120, 255, 200)
		else Color3.fromRGB(70, 170, 255)

	if telemetry.slipstream and not telemetry.drifting then
		self.driftLabel.Visible = true
		self.driftLabel.Text = "SLIPSTREAM"
	elseif telemetry.drifting then
		self.driftLabel.Visible = true
		self.driftLabel.Text = ("DRIFT %.1fs  %d°"):format(telemetry.driftTime, math.floor(math.abs(telemetry.driftAngle)))
	else
		self.driftLabel.Visible = false
	end
end

-- 一瞬だけ大きく出して消える文字(ミニブースト、パーフェクトスタートなど)
function Hud.Popup(self: Hud, text: string)
	local l = self.popupLabel
	l.Text = text
	l.TextTransparency = 0
	l.TextStrokeTransparency = 0.4
	l.Size = UDim2.fromScale(0.42, 0.09)
	TweenService:Create(l, TweenInfo.new(0.25, Enum.EasingStyle.Back), { Size = UDim2.fromScale(0.34, 0.07) }):Play()
	task.delay(0.8, function()
		if l.Text == text then
			TweenService:Create(l, TweenInfo.new(0.35), { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
		end
	end)
end

function Hud.Destroy(self: Hud)
	self.gui:Destroy()
end

return Hud
