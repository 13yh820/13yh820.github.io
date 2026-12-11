-- PlazaServer
-- トレード広場（団地の集会所）のサーバー。
-- この場所は、異変団地と同じエクスペリエンスの中の「別の場所」として公開する（Places.luau）。
-- 何人かで集まって、Trade.luau でガチャの景品やお守りを交換する。

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TeleportService = game:GetService("TeleportService")

local PlayerData = require(script.Parent.PlayerData)
local Places = require(script.Parent.Places)
local Trade = require(script.Parent.Trade)

local remote = Instance.new("RemoteEvent")
remote.Name = "IhenDanchiPlaza"
remote.Parent = ReplicatedStorage

---------------------------------------------------------------- 部屋
local COLORS = {
	floor = Color3.fromRGB(150, 120, 90),
	wall = Color3.fromRGB(215, 208, 190),
	ceiling = Color3.fromRGB(230, 228, 220),
	bench = Color3.fromRGB(110, 80, 55),
	lamp = Color3.fromRGB(255, 244, 220),
	plant = Color3.fromRGB(70, 120, 60),
	pot = Color3.fromRGB(150, 90, 60),
}

local room = Instance.new("Model")
room.Name = "Plaza"
local function part(name: string, size: Vector3, pos: Vector3, color: Color3, material: Enum.Material?)
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.Size = size
	p.Position = pos
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = room
	return p
end

local W, D, H = 60, 60, 14
part("Floor", Vector3.new(W, 1, D), Vector3.new(0, -0.5, 0), COLORS.floor, Enum.Material.WoodPlanks)
part("Ceiling", Vector3.new(W, 1, D), Vector3.new(0, H + 0.5, 0), COLORS.ceiling, Enum.Material.Concrete)
part("WallN", Vector3.new(W, H, 1), Vector3.new(0, H / 2, -D / 2), COLORS.wall, Enum.Material.Concrete)
part("WallS", Vector3.new(W, H, 1), Vector3.new(0, H / 2, D / 2), COLORS.wall, Enum.Material.Concrete)
part("WallE", Vector3.new(1, H, D), Vector3.new(W / 2, H / 2, 0), COLORS.wall, Enum.Material.Concrete)
part("WallW", Vector3.new(1, H, D), Vector3.new(-W / 2, H / 2, 0), COLORS.wall, Enum.Material.Concrete)

-- 天井の明かり
for x = -20, 20, 20 do
	for z = -20, 20, 20 do
		local lamp = part("Lamp", Vector3.new(4, 0.3, 4), Vector3.new(x, H - 0.15, z), COLORS.lamp, Enum.Material.Neon)
		local light = Instance.new("PointLight")
		light.Range = 26
		light.Brightness = 1.2
		light.Color = COLORS.lamp
		light.Parent = lamp
	end
end

-- 長いす（向かい合わせで、トレード相手と座れるように）
for _, z in ipairs({ -12, 12 }) do
	for _, x in ipairs({ -16, 0, 16 }) do
		part("BenchSeat", Vector3.new(8, 0.6, 2.4), Vector3.new(x, 1.6, z), COLORS.bench, Enum.Material.Wood)
		part("BenchLegL", Vector3.new(0.6, 1.3, 2), Vector3.new(x - 3.4, 0.65, z), COLORS.bench, Enum.Material.Wood)
		part("BenchLegR", Vector3.new(0.6, 1.3, 2), Vector3.new(x + 3.4, 0.65, z), COLORS.bench, Enum.Material.Wood)
	end
end

-- すみの鉢植え
for _, c in ipairs({ Vector3.new(-26, 0, -26), Vector3.new(26, 0, -26), Vector3.new(-26, 0, 26), Vector3.new(26, 0, 26) }) do
	part("Pot", Vector3.new(2.4, 2, 2.4), c + Vector3.new(0, 1, 0), COLORS.pot, Enum.Material.Slate)
	local leaves = part("Leaves", Vector3.new(4, 4, 4), c + Vector3.new(0, 4, 0), COLORS.plant, Enum.Material.Grass)
	leaves.Shape = Enum.PartType.Ball
end

-- 看板
local sign = part("Sign", Vector3.new(24, 4, 0.4), Vector3.new(0, 9, -D / 2 + 0.8), Color3.fromRGB(60, 45, 35), Enum.Material.Wood)
local gui = Instance.new("SurfaceGui")
gui.Face = Enum.NormalId.Back
gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
gui.PixelsPerStud = 40
gui.Parent = sign
local text = Instance.new("TextLabel")
text.Size = UDim2.fromScale(1, 1)
text.BackgroundTransparency = 1
text.Font = Enum.Font.GothamBold
text.TextScaled = true
text.TextColor3 = Color3.fromRGB(245, 235, 210)
text.Text = "団地の集会所　トレード広場"
text.Parent = gui

local spawn = Instance.new("SpawnLocation")
spawn.Anchored = true
spawn.Size = Vector3.new(8, 0.2, 8)
spawn.Position = Vector3.new(0, 0.1, 0)
spawn.Transparency = 1
spawn.CanCollide = false
spawn.Neutral = true
spawn.Duration = 0
spawn.Parent = room

room.Parent = workspace

---------------------------------------------------------------- プレイヤー
Players.PlayerAdded:Connect(function(player)
	task.spawn(PlayerData.load, player)
end)
for _, player in ipairs(Players:GetPlayers()) do
	task.spawn(PlayerData.load, player)
end

Trade.init(remote)

-- 異変団地にもどる
local leaving: { [Player]: boolean } = {}
local function goBack(player: Player)
	if leaving[player] then
		return
	end
	if Places.MAIN == 0 then
		remote:FireClient(player, "notice", "もどり先のプレイスIDが未設定です（Places.luau の MAIN）")
		return
	end
	leaving[player] = true
	Trade.cancel(player)
	-- 先に保存して「使用中」の印を外してから移動する（移動先で古いデータを読まないように）
	if not PlayerData.release(player) then
		leaving[player] = nil
		remote:FireClient(player, "notice", "保存に失敗しました。少し待ってからもう一度ためしてください")
		return
	end
	remote:FireClient(player, "leaving")
	local ok, err = pcall(function()
		TeleportService:TeleportAsync(Places.MAIN, { player })
	end)
	if not ok then
		warn("[異変団地] テレポートに失敗: " .. tostring(err))
		PlayerData.reacquire(player)
		leaving[player] = nil
		remote:FireClient(player, "notice", "移動できませんでした。もう一度ためしてください")
	end
end

TeleportService.TeleportInitFailed:Connect(function(player)
	if leaving[player] then
		PlayerData.reacquire(player)
		leaving[player] = nil
		remote:FireClient(player, "notice", "移動できませんでした。もう一度ためしてください")
	end
end)

remote.OnServerEvent:Connect(function(player, action, value)
	if type(action) ~= "string" then
		return
	end
	if action == "back" then
		goBack(player)
		return
	end
	Trade.handle(player, action, value)
end)

Players.PlayerRemoving:Connect(function(player)
	leaving[player] = nil
end)
