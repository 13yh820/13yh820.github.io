-- Anomalies
-- 異変の一覧。1つの要素 = 1種類の異変。
--   id    : ログ用の識別子
--   desc  : 見逃したときにプレイヤーへ表示する説明
--   apply : (refs, ctx) を受け取り、正常な廊下を書き換える
--
-- ctx の中身:
--   ctx.floor            今の階
--   ctx.rng              Random
--   ctx.model            廊下の Model
--   ctx.onHeartbeat(fn)  毎フレーム呼ぶ処理を登録（階が変わると自動で解除）
--   ctx.getRootPosition() プレイヤーの位置（廊下ローカル座標, いなければ nil）
--
-- 新しい異変はこの表に1行足すだけで追加できる。
-- event = "イベントID" を付けた異変は、そのイベントの開催中だけ出る（Events.luau）。

local Builder = require(script.Parent.HallwayBuilder)
local Sounds = require(script.Parent.Sounds)
local Events = require(script.Parent.Events)
local at = Builder.at
local part = Builder.part

local Anomalies = {}

local function moveModel(m: Model, delta: Vector3)
	m:PivotTo(m:GetPivot() + delta)
end

Anomalies.list = {
	---------------------------------------------------------------- ドア
	{
		id = "red_door",
		desc = "ドアが1枚だけ赤かった",
		apply = function(refs, ctx)
			local d = refs.doors[ctx.rng:NextInteger(2, #refs.doors)]
			d.slab.Color = Color3.fromRGB(140, 18, 18)
		end,
	},
	{
		id = "dup_number",
		desc = "部屋番号が重複していた",
		apply = function(refs)
			refs.doors[4].label.Text = refs.doors[3].label.Text
		end,
	},
	{
		id = "open_door",
		desc = "ドアが少し開いていて、中から何かが見ていた",
		apply = function(refs, ctx)
			local d = refs.doors[5]
			local z = d.z
			part(ctx.model, "Void", Vector3.new(0.04, 7, 3.6), at(-4.8, 3.5, z), Color3.new(0, 0, 0), Enum.Material.Neon)
			local hinge = at(-4.8, 3.5, z - 1.8)
			local rot = CFrame.Angles(0, math.rad(35), 0)
			d.slab.CFrame = hinge * rot * CFrame.new(0, 0, 1.8)
			d.knob.CFrame = hinge * rot * CFrame.new(0.25, -0.2, 3.2)
			for _, dz in ipairs({ -0.25, 0.25 }) do
				part(ctx.model, "Eye", Vector3.new(0.14, 0.14, 0.14), at(-4.74, 5.4, z - 0.9 + dz), Color3.fromRGB(255, 40, 30), Enum.Material.Neon, { Shape = Enum.PartType.Ball })
			end
			-- 近づくと、ドアがきしむ
			local creaked = false
			ctx.onHeartbeat(function()
				local pos = ctx.getRootPosition()
				if not creaked and pos and math.abs(pos.Z - z) < 20 then
					creaked = true
					Sounds.play("creak", d.slab)
				end
			end)
		end,
	},
	{
		id = "extra_door",
		desc = "ドアが1枚多かった",
		apply = function(refs, ctx)
			refs.meter:Destroy()
			Builder.makeDoor(ctx.model, 32, "")
		end,
	},
	{
		id = "door_approach",
		desc = "ドアがこちらに近づいてきていた",
		apply = function(refs, ctx)
			local d = refs.doors[5]
			local z = d.z
			local scrape = Sounds.make("scrape", d.slab)
			local moving = false
			ctx.onHeartbeat(function(dt)
				local pos = ctx.getRootPosition()
				local shouldMove = pos ~= nil and pos.Z < z and z - pos.Z < 30 and z > pos.Z + 4 and z > 40
				if shouldMove then
					local step = 1.2 * dt
					z -= step
					moveModel(d.model, Vector3.new(0, 0, -step))
				end
				-- 動いている間だけ擦れる音
				if scrape and shouldMove ~= moving then
					scrape.Playing = shouldMove
				end
				moving = shouldMove
			end)
		end,
	},
	{
		id = "knock",
		desc = "ドアの内側からノックされた",
		-- 音だけの異変なので、knock のIDが設定されているときだけ出る
		enabled = function()
			return Sounds.IDS.knock ~= ""
		end,
		apply = function(refs, ctx)
			local d = refs.doors[3]
			local knocked = 0
			local cooldown = 0
			ctx.onHeartbeat(function(dt)
				cooldown -= dt
				local pos = ctx.getRootPosition()
				if knocked < 2 and cooldown <= 0 and pos and math.abs(pos.Z - d.z) < 7 then
					knocked += 1
					cooldown = 4
					Sounds.play("knock", d.slab)
				end
			end)
		end,
	},
	{
		id = "mats_missing",
		desc = "玄関マットがすべて消えていた",
		apply = function(refs)
			for _, d in ipairs(refs.doors) do
				d.mat:Destroy()
			end
		end,
	},

	---------------------------------------------------------------- 照明
	{
		id = "flicker",
		flashing = true, -- 「点滅を減らす」設定の人には出さない
		desc = "蛍光灯がちらついていた",
		apply = function(refs, ctx)
			local targets = { refs.lights[4], refs.lights[6], refs.lights[7] }
			local timer = 0
			ctx.onHeartbeat(function(dt)
				timer -= dt
				if timer > 0 then
					return
				end
				timer = ctx.rng:NextNumber(0.05, 0.35)
				local l = targets[ctx.rng:NextInteger(1, #targets)]
				local on = not l.light.Enabled
				l.light.Enabled = on
				l.part.Material = if on then Enum.Material.Neon else Enum.Material.SmoothPlastic
				if l.hum then
					l.hum.Playing = on
				end
				Sounds.play("flicker", l.part, { PlaybackSpeed = ctx.rng:NextNumber(0.85, 1.2) })
			end)
		end,
	},
	{
		id = "lights_red",
		desc = "照明の色が赤かった",
		apply = function(refs)
			for _, l in ipairs(refs.lights) do
				l.part.Color = Color3.fromRGB(255, 90, 70)
				l.light.Color = Color3.fromRGB(255, 70, 50)
			end
		end,
	},

	---------------------------------------------------------------- 小物
	{
		id = "no_extinguisher",
		desc = "消火器がなかった",
		apply = function(refs)
			refs.extinguisher:Destroy()
		end,
	},
	{
		id = "extinguisher_ceiling",
		desc = "消火器が天井に貼りついていた",
		apply = function(refs)
			refs.extinguisher.CFrame = at(-4.3, Builder.HEIGHT - 1, 20) * CFrame.Angles(0, 0, math.rad(-90))
		end,
	},
	{
		id = "plant_giant",
		desc = "鉢植えが巨大だった",
		apply = function(refs)
			local plant: Model = refs.plant
			plant:ScaleTo(2.2)
			local cf, size = plant:GetBoundingBox()
			local bottom = cf.Position.Y - size.Y / 2
			moveModel(plant, Vector3.new(1.5, Builder.ORIGIN.Y - bottom, 0))
		end,
	},
	{
		id = "clock_backward",
		desc = "時計が逆回りしていた",
		apply = function(refs)
			refs.clockSpeed = -1
		end,
	},
	{
		id = "poster_text",
		desc = "掲示板のお知らせの内容が違った",
		apply = function(refs)
			refs.posterLabel.Text = "【お知らせ】\nふりかえらないでください。\n管理組合"
		end,
	},
	{
		id = "floor_sign_wrong",
		desc = "突き当たりの階数表示が違った",
		apply = function(refs, ctx)
			refs.endFloorLabel.Text = (ctx.floor + 1) .. "F"
		end,
	},

	---------------------------------------------------------------- 空間
	{
		id = "ceiling_low",
		desc = "奥の天井が低くなっていた",
		apply = function(refs, ctx)
			local drop = 4
			part(ctx.model, "LowCeiling", Vector3.new(Builder.WIDTH + 2, drop, 25), at(1, Builder.HEIGHT - drop / 2, Builder.LENGTH - 7.5), Builder.COLORS.ceiling, Enum.Material.Concrete)
			for _, l in ipairs(refs.lights) do
				if l.z > Builder.LENGTH - 20 then
					l.part.CFrame -= Vector3.new(0, drop, 0)
				end
			end
		end,
	},
	{
		id = "railing_gap",
		desc = "手すりの一部がなくなっていた",
		apply = function(refs)
			refs.parapets[3]:Destroy()
		end,
	},
	{
		id = "outside_red",
		desc = "向かいの棟の窓が赤かった",
		apply = function(refs)
			for _, w in ipairs(refs.windows) do
				w.Color = Color3.fromRGB(220, 30, 30)
			end
		end,
	},
	{
		id = "outside_dark",
		desc = "向かいの棟の明かりがすべて消えていた",
		apply = function(refs)
			for _, w in ipairs(refs.windows) do
				w:Destroy()
			end
		end,
	},

	---------------------------------------------------------------- 追加分（21〜30）
	{
		id = "knob_side",
		desc = "ドアノブが全部反対側についていた",
		apply = function(refs)
			for _, d in ipairs(refs.doors) do
				d.knob.CFrame -= Vector3.new(0, 0, 2.8)
			end
		end,
	},
	{
		id = "door_numbers_reversed",
		desc = "部屋番号の並びが逆だった",
		apply = function(refs, ctx)
			local n = #refs.doors
			for i, d in ipairs(refs.doors) do
				d.label.Text = tostring(ctx.floor * 100 + (n + 1 - i))
			end
		end,
	},
	{
		id = "lamp_missing",
		desc = "蛍光灯が1本なかった",
		apply = function(refs)
			refs.lights[5].part:Destroy()
		end,
	},
	{
		id = "lamp_swing",
		desc = "蛍光灯が1本垂れ下がって揺れていた",
		apply = function(refs, ctx)
			local l = refs.lights[6]
			local pivot = at(0, Builder.HEIGHT, l.z)
			local cable = part(ctx.model, "Cable", Vector3.new(0.08, 3, 0.08), pivot, Builder.COLORS.dark)
			local t = 0
			local function update(dt)
				t += dt
				local swing = pivot * CFrame.Angles(math.sin(t * 1.6) * 0.35, 0, 0)
				cable.CFrame = swing * CFrame.new(0, -1.5, 0)
				l.part.CFrame = swing * CFrame.new(0, -3.1, 0)
			end
			update(0)
			ctx.onHeartbeat(update)
		end,
	},
	{
		id = "clock_stopped",
		desc = "時計が止まっていた",
		apply = function(refs)
			refs.clockSpeed = 0
		end,
	},
	{
		id = "plant_dead",
		desc = "鉢植えが枯れていた",
		apply = function(refs)
			local leaves = refs.plant:FindFirstChild("Leaves") :: BasePart?
			if leaves then
				leaves.Color = Color3.fromRGB(112, 86, 56)
				leaves.Material = Enum.Material.Ground
				leaves.Size = Vector3.new(1.6, 1.6, 1.6)
				leaves.CFrame -= Vector3.new(0, 0.4, 0)
			end
		end,
	},
	{
		id = "rules_text",
		desc = "案内板の内容が違った",
		apply = function(refs)
			refs.rulesLabel.Text = "【ご案内】\n・いつもと違うことに気づいても、そのまま先へ進んでください。\n・引き返してはいけません。\n・1階まで下りれば、外に出られます。"
		end,
	},
	{
		id = "window_figure",
		desc = "向かいの棟の窓に人影が立っていた",
		apply = function(refs, ctx)
			-- 廊下の高さに近い、点いている窓を1つ選ぶ
			local best, bestScore = nil, math.huge
			for _, w in ipairs(refs.windows) do
				local p = Builder.toLocal(w.Position)
				local score = math.abs(p.Y - 2) * 2 + math.abs(p.Z - 45)
				if score < bestScore then
					best, bestScore = w, score
				end
			end
			if not best then
				best = part(ctx.model, "Window", Vector3.new(0.2, 2.5, 4), at(44.9, 2, 45), Builder.COLORS.window, Enum.Material.Neon)
			end
			local p = Builder.toLocal(best.Position)
			local black = Color3.fromRGB(5, 5, 8)
			part(ctx.model, "WindowFigureBody", Vector3.new(0.1, 1.5, 0.8), at(p.X - 0.2, p.Y - 0.5, p.Z + 0.6), black)
			part(ctx.model, "WindowFigureHead", Vector3.new(0.1, 0.55, 0.5), at(p.X - 0.2, p.Y + 0.6, p.Z + 0.6), black)
		end,
	},
	{
		id = "footprints",
		desc = "濡れた足跡が手すりからドアまで続いていた",
		apply = function(refs, ctx)
			local door = refs.doors[2]
			local from = Vector3.new(4.3, 0.02, door.z + 5)
			local to = Vector3.new(-3, 0.02, door.z)
			local dir = (to - from).Unit
			local side = Vector3.new(-dir.Z, 0, dir.X)
			local steps = 9
			for i = 0, steps - 1 do
				local pos = from:Lerp(to, i / (steps - 1)) + side * (if i % 2 == 0 then 0.35 else -0.35)
				local world = Builder.toWorld(pos)
				part(ctx.model, "Footprint", Vector3.new(0.45, 0.02, 0.95), CFrame.lookAt(world, world + dir), Color3.fromRGB(45, 50, 56), Enum.Material.Glass, {
					CanCollide = false,
					Transparency = 0.25,
					Reflectance = 0.15,
				})
			end
		end,
	},
	{
		id = "railing_hands",
		desc = "手すりの外側から誰かの手がかかっていた",
		apply = function(_refs, ctx)
			local skin = Color3.fromRGB(196, 186, 176)
			for _, z in ipairs({ 47, 49.3 }) do
				-- 手の甲（外側に垂れている部分）と、手すりの上に乗った指
				part(ctx.model, "HandBack", Vector3.new(0.15, 0.7, 0.55), at(5.95, 3.45, z), skin, Enum.Material.SmoothPlastic, { CanCollide = false })
				part(ctx.model, "HandFingers", Vector3.new(0.55, 0.12, 0.55), at(5.7, 3.81, z), skin, Enum.Material.SmoothPlastic, { CanCollide = false })
			end
		end,
	},

	---------------------------------------------------------------- 人影
	{
		id = "shadow_figure",
		desc = "廊下の奥に黒い人影が立っていた",
		apply = function(_refs, ctx)
			local fig = Instance.new("Model")
			fig.Name = "Shadow"
			local black = Color3.fromRGB(8, 8, 10)
			local base = Vector3.new(1.5, 0, Builder.LENGTH - 6)
			local function p(name, size, offset)
				return part(fig, name, size, CFrame.new(Builder.toWorld(base + offset)), black, Enum.Material.SmoothPlastic, { CanCollide = false })
			end
			p("LegL", Vector3.new(0.9, 3, 0.9), Vector3.new(-0.5, 1.5, 0))
			p("LegR", Vector3.new(0.9, 3, 0.9), Vector3.new(0.5, 1.5, 0))
			p("Torso", Vector3.new(2, 2.6, 1), Vector3.new(0, 4.3, 0))
			p("ArmL", Vector3.new(0.7, 2.8, 0.7), Vector3.new(-1.35, 4.1, 0))
			p("ArmR", Vector3.new(0.7, 2.8, 0.7), Vector3.new(1.35, 4.1, 0))
			local head = p("Head", Vector3.new(1.3, 1.3, 1.3), Vector3.new(0, 6.3, 0))
			head.Shape = Enum.PartType.Ball
			fig.PrimaryPart = head
			fig.Parent = ctx.model
			Sounds.loop("drone", head) -- 人影が消えると音も一緒に消える

			local worldBase = Builder.toWorld(base)
			ctx.onHeartbeat(function()
				if not fig.Parent then
					return
				end
				local pos = ctx.getRootPosition()
				if not pos then
					return
				end
				local target = Builder.toWorld(Vector3.new(pos.X, base.Y, pos.Z))
				-- こちらを向き続ける。近づきすぎると消える
				local look = CFrame.lookAt(worldBase, Vector3.new(target.X, worldBase.Y, target.Z))
				fig:PivotTo(look + Vector3.new(0, head.Position.Y - worldBase.Y, 0))
				if (Vector3.new(pos.X, 0, pos.Z) - Vector3.new(base.X, 0, base.Z)).Magnitude < 8 then
					fig:Destroy()
				end
			end)
		end,
	},

	---------------------------------------------------------------- イベント限定（冬の団地）
	{
		id = "snow_inside",
		event = "winter",
		desc = "【冬の団地】廊下の中にまで雪が降っていた",
		enabled = function()
			return Events.isActive("winter")
		end,
		apply = function(_refs, ctx)
			Events.addSnow(ctx.model, true)
		end,
	},
	{
		id = "snowman",
		event = "winter",
		desc = "【冬の団地】廊下に雪だるまが立っていた",
		enabled = function()
			return Events.isActive("winter")
		end,
		apply = function(_refs, ctx)
			local z = ctx.rng:NextInteger(30, 60)
			local white = Color3.fromRGB(240, 242, 248)
			local noCollide = { CanCollide = false, Shape = Enum.PartType.Ball }
			part(ctx.model, "SnowBody", Vector3.new(3, 3, 3), at(3, 1.5, z), white, Enum.Material.Snow, noCollide)
			part(ctx.model, "SnowHead", Vector3.new(2, 2, 2), at(3, 3.8, z), white, Enum.Material.Snow, noCollide)
			-- 顔はドア側（廊下を歩く人の横）ではなく、スタート側を向く
			for _, dx in ipairs({ -0.35, 0.35 }) do
				part(ctx.model, "Eye", Vector3.new(0.2, 0.2, 0.2), at(3 + dx, 4.05, z - 0.92), Color3.new(0, 0, 0), Enum.Material.SmoothPlastic, noCollide)
			end
			part(ctx.model, "Nose", Vector3.new(0.18, 0.18, 0.6), at(3, 3.8, z - 1.1), Color3.fromRGB(230, 120, 30), Enum.Material.SmoothPlastic, { CanCollide = false })
		end,
	},
}

return Anomalies
