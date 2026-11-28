--!strict
-- キーボード・ゲームパッド・タッチの入力を1つの Input にまとめる。
-- タッチ端末では自動アクセル(既定オン)と大きめのボタンを表示する。
--
-- PC:        W/↑ アクセル、S/↓ ブレーキ・後退、A/D/←/→ ハンドル、Shift ドリフト、Space ニトロ、R リセット
-- ゲームパッド: R2 アクセル、L2 ブレーキ、左スティック ハンドル、R1 ドリフト、A ニトロ、Y リセット

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

local InputController = {}
InputController.__index = InputController

export type InputController = typeof(setmetatable(
	{} :: {
		keys: { [Enum.KeyCode]: boolean },
		touch: { left: boolean, right: boolean, brake: boolean, drift: boolean, nitro: boolean },
		gamepadThrottle: number,
		gamepadBrake: number,
		gamepadSteer: number,
		autoThrottle: boolean,
		resetRequested: boolean,
		connections: { RBXScriptConnection },
		gui: ScreenGui?,
	},
	InputController
))

local DEADZONE = 0.12

function InputController.new(): InputController
	local self = setmetatable({
		keys = {},
		touch = { left = false, right = false, brake = false, drift = false, nitro = false },
		gamepadThrottle = 0,
		gamepadBrake = 0,
		gamepadSteer = 0,
		autoThrottle = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled,
		resetRequested = false,
		connections = {},
		gui = nil,
	}, InputController)

	table.insert(
		self.connections,
		UserInputService.InputBegan:Connect(function(input, processed)
			if processed and input.UserInputType == Enum.UserInputType.Keyboard then
				return -- チャット入力中など
			end
			self:_onInput(input, true)
		end)
	)
	table.insert(
		self.connections,
		UserInputService.InputEnded:Connect(function(input)
			self:_onInput(input, false)
		end)
	)
	table.insert(
		self.connections,
		UserInputService.InputChanged:Connect(function(input)
			if input.UserInputType ~= Enum.UserInputType.Gamepad1 then
				return
			end
			if input.KeyCode == Enum.KeyCode.Thumbstick1 then
				local x = input.Position.X
				self.gamepadSteer = if math.abs(x) < DEADZONE then 0 else x
			elseif input.KeyCode == Enum.KeyCode.ButtonR2 then
				self.gamepadThrottle = input.Position.Z
			elseif input.KeyCode == Enum.KeyCode.ButtonL2 then
				self.gamepadBrake = input.Position.Z
			end
		end)
	)

	if UserInputService.TouchEnabled then
		self:_buildTouchGui()
	end
	return self
end

function InputController._onInput(self: InputController, input: InputObject, down: boolean)
	local key = input.KeyCode
	if input.UserInputType == Enum.UserInputType.Keyboard or input.UserInputType == Enum.UserInputType.Gamepad1 then
		self.keys[key] = down
		if down and (key == Enum.KeyCode.R or key == Enum.KeyCode.ButtonY) then
			self.resetRequested = true
		end
		if not down and key == Enum.KeyCode.ButtonR2 then
			self.gamepadThrottle = 0
		elseif not down and key == Enum.KeyCode.ButtonL2 then
			self.gamepadBrake = 0
		end
	end
end

local function makeButton(parent: Instance, name: string, text: string, position: UDim2, size: UDim2, color: Color3): TextButton
	local button = Instance.new("TextButton")
	button.Name = name
	button.Text = text
	button.Font = Enum.Font.GothamBold
	button.TextScaled = true
	button.TextColor3 = Color3.new(1, 1, 1)
	button.BackgroundColor3 = color
	button.BackgroundTransparency = 0.35
	button.AutoButtonColor = false
	button.Position = position
	button.Size = size
	button.AnchorPoint = Vector2.new(0.5, 0.5)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(1, 0)
	corner.Parent = button
	local ratio = Instance.new("UIAspectRatioConstraint")
	ratio.Parent = button
	local padding = Instance.new("UIPadding")
	padding.PaddingTop = UDim.new(0.22, 0)
	padding.PaddingBottom = UDim.new(0.22, 0)
	padding.Parent = button
	button.Parent = parent
	return button
end

function InputController._buildTouchGui(self: InputController)
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	local gui = Instance.new("ScreenGui")
	gui.Name = "TouchDriveControls"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets

	local dark = Color3.fromRGB(30, 30, 40)
	local buttons = {
		left = makeButton(gui, "Left", "◀", UDim2.fromScale(0.09, 0.78), UDim2.fromScale(0.13, 0.13), dark),
		right = makeButton(gui, "Right", "▶", UDim2.fromScale(0.23, 0.78), UDim2.fromScale(0.13, 0.13), dark),
		brake = makeButton(gui, "Brake", "BRAKE", UDim2.fromScale(0.66, 0.84), UDim2.fromScale(0.09, 0.09), dark),
		drift = makeButton(gui, "Drift", "DRIFT", UDim2.fromScale(0.78, 0.74), UDim2.fromScale(0.12, 0.12), Color3.fromRGB(40, 120, 230)),
		nitro = makeButton(gui, "Nitro", "NITRO", UDim2.fromScale(0.91, 0.62), UDim2.fromScale(0.12, 0.12), Color3.fromRGB(240, 120, 30)),
	}

	for field, button in buttons do
		local active: { [InputObject]: boolean } = {}
		local function refresh()
			local any = next(active) ~= nil
			;(self.touch :: any)[field] = any
			button.BackgroundTransparency = if any then 0.05 else 0.35
		end
		button.InputBegan:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
				active[input] = true
				refresh()
			end
		end)
		button.InputEnded:Connect(function(input)
			active[input] = nil
			refresh()
		end)
	end

	local reset = makeButton(gui, "Reset", "↺", UDim2.fromScale(0.95, 0.12), UDim2.fromScale(0.06, 0.06), dark)
	reset.Activated:Connect(function()
		self.resetRequested = true
	end)

	gui.Parent = playerGui
	self.gui = gui
end

local function axis(positive: boolean, negative: boolean): number
	return (if positive then 1 else 0) - (if negative then 1 else 0)
end

function InputController.Read(self: InputController)
	local k = self.keys
	local up = k[Enum.KeyCode.W] or k[Enum.KeyCode.Up]
	local down = k[Enum.KeyCode.S] or k[Enum.KeyCode.Down]
	local right = k[Enum.KeyCode.D] or k[Enum.KeyCode.Right] or self.touch.right
	local left = k[Enum.KeyCode.A] or k[Enum.KeyCode.Left] or self.touch.left

	local throttle = math.max(if up then 1 else 0, self.gamepadThrottle)
	local brake = math.max(if down or self.touch.brake then 1 else 0, self.gamepadBrake)
	if self.autoThrottle and brake == 0 then
		throttle = 1
	end

	local steer = axis(right == true, left == true)
	if steer == 0 then
		steer = self.gamepadSteer
	end

	return {
		throttle = throttle,
		brake = brake,
		steer = steer,
		drift = (k[Enum.KeyCode.LeftShift] or k[Enum.KeyCode.RightShift] or k[Enum.KeyCode.ButtonR1] or self.touch.drift) == true,
		nitro = (k[Enum.KeyCode.Space] or k[Enum.KeyCode.ButtonA] or self.touch.nitro) == true,
	}
end

function InputController.ConsumeReset(self: InputController): boolean
	local requested = self.resetRequested
	self.resetRequested = false
	return requested
end

function InputController.Destroy(self: InputController)
	for _, c in self.connections do
		c:Disconnect()
	end
	if self.gui then
		self.gui:Destroy()
	end
end

return InputController
