-- UI (LocalScript)
-- 暗転・階数表示・メッセージを表示する。

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local player = Players.LocalPlayer
local remote = ReplicatedStorage:WaitForChild("IhenDanchiEvent")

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

local floorLabel = Instance.new("TextLabel")
floorLabel.Name = "Floor"
floorLabel.AnchorPoint = Vector2.new(0, 0)
floorLabel.Position = UDim2.new(0, 24, 0, 24)
floorLabel.Size = UDim2.fromOffset(140, 56)
floorLabel.BackgroundTransparency = 1
floorLabel.Font = Enum.Font.GothamBold
floorLabel.TextColor3 = Color3.fromRGB(230, 230, 230)
floorLabel.TextStrokeTransparency = 0.6
floorLabel.TextScaled = true
floorLabel.TextXAlignment = Enum.TextXAlignment.Left
floorLabel.Text = ""
floorLabel.ZIndex = 2
floorLabel.Parent = gui

local message = Instance.new("TextLabel")
message.Name = "Message"
message.AnchorPoint = Vector2.new(0.5, 0.5)
message.Position = UDim2.fromScale(0.5, 0.45)
message.Size = UDim2.fromScale(0.8, 0.22)
message.BackgroundTransparency = 1
message.Font = Enum.Font.GothamBold
message.TextColor3 = Color3.new(1, 1, 1)
message.TextStrokeTransparency = 0.5
message.TextScaled = true
message.TextWrapped = true
message.TextTransparency = 1
message.TextStrokeTransparency = 1
message.ZIndex = 3
message.Parent = gui

local function tween(obj: Instance, seconds: number, props: { [string]: any })
	local tw = TweenService:Create(obj, TweenInfo.new(seconds, Enum.EasingStyle.Sine), props)
	tw:Play()
	return tw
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

remote.OnClientEvent:Connect(function(action: string, data: any)
	if action == "fadeOut" then
		fade.BackgroundColor3 = Color3.new(0, 0, 0)
		tween(fade, 0.6, { BackgroundTransparency = 0 })
	elseif action == "fadeIn" then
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
		floorLabel.Text = ""
		task.delay(1.2, function()
			showMessage("外に出られた。\nCLEAR", Color3.fromRGB(20, 20, 20), 5)
		end)
	end
end)

remote:FireServer("ready")
