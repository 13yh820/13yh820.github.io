--!strict
-- 見た目のカスタム(ジェムで買う)。性能には一切影響しない。
--   ラッピング: 車体に貼る模様(ストライプ、ツートン、ゼッケンなど)。1つ買えばどの車にも付けられる
--   ホイール: リムの色
-- 価格はSheet「課金商品」のジェム商品(ラッピング150〜400、ホイール120)と同じ。

local Cosmetics = {}

export type Wrap = { id: string, name: string, gems: number, color: Color3, color2: Color3? }
export type Rim = { id: string, name: string, gems: number, color: Color3, material: Enum.Material }

Cosmetics.Wraps = {
	{ id = "Stripes", name = "レーシングストライプ", gems = 150, color = Color3.fromRGB(245, 245, 245) },
	{ id = "TwoTone", name = "ツートン", gems = 200, color = Color3.fromRGB(25, 25, 30) },
	{ id = "Number", name = "ゼッケン", gems = 200, color = Color3.fromRGB(245, 245, 245), color2 = Color3.fromRGB(20, 20, 20) },
	{ id = "Checker", name = "チェッカー", gems = 300, color = Color3.fromRGB(245, 245, 245), color2 = Color3.fromRGB(20, 20, 20) },
	{ id = "Flame", name = "ファイアー", gems = 400, color = Color3.fromRGB(255, 140, 30), color2 = Color3.fromRGB(255, 220, 60) },
} :: { Wrap }

Cosmetics.Rims = {
	{ id = "Chrome", name = "クローム", gems = 120, color = Color3.fromRGB(210, 215, 225), material = Enum.Material.Metal },
	{ id = "Gold", name = "ゴールド", gems = 120, color = Color3.fromRGB(230, 180, 60), material = Enum.Material.Foil },
	{ id = "White", name = "ホワイト", gems = 120, color = Color3.fromRGB(240, 240, 240), material = Enum.Material.SmoothPlastic },
	{ id = "Neon", name = "ネオン", gems = 120, color = Color3.fromRGB(60, 220, 255), material = Enum.Material.Neon },
} :: { Rim }

function Cosmetics.FindWrap(id: string?): Wrap?
	if not id or id == "" then
		return nil
	end
	for _, wrap in Cosmetics.Wraps do
		if wrap.id == id then
			return wrap
		end
	end
	return nil
end

function Cosmetics.FindRim(id: string?): Rim?
	if not id or id == "" then
		return nil
	end
	for _, rim in Cosmetics.Rims do
		if rim.id == id then
			return rim
		end
	end
	return nil
end

export type WrapPiece = { size: Vector3, cframe: CFrame, second: boolean }

-- ラッピングの模様を、車体(幅5.6×高さ1.6×長さ11、上面 y=0.8)に貼る薄いパーツとして作る
function Cosmetics.WrapPieces(id: string?): { WrapPiece }
	local list: { WrapPiece } = {}
	local function add(size: Vector3, position: Vector3, second: boolean?)
		table.insert(list, { size = size, cframe = CFrame.new(position), second = second == true })
	end
	if id == "Stripes" then
		-- ボンネットからトランクまで2本線 + 側面の線
		for _, x in { -0.7, 0.7 } do
			add(Vector3.new(0.5, 0.04, 11), Vector3.new(x, 0.83, 0))
		end
		for _, side in { -1, 1 } do
			add(Vector3.new(0.04, 0.25, 9), Vector3.new(side * 2.82, 0.1, 0))
		end
	elseif id == "TwoTone" then
		-- 下半分を別の色に
		for _, side in { -1, 1 } do
			add(Vector3.new(0.04, 0.75, 11), Vector3.new(side * 2.82, -0.42, 0))
		end
		add(Vector3.new(5.6, 0.75, 0.04), Vector3.new(0, -0.42, -5.52))
		add(Vector3.new(5.6, 0.75, 0.04), Vector3.new(0, -0.42, 5.52))
	elseif id == "Number" then
		-- ドアの丸いゼッケン(白い円の代わりに四角+数字の帯)
		for _, side in { -1, 1 } do
			add(Vector3.new(0.04, 1.1, 1.6), Vector3.new(side * 2.82, 0.05, 0.2))
			add(Vector3.new(0.05, 0.5, 0.35), Vector3.new(side * 2.84, 0.05, 0.0), true)
			add(Vector3.new(0.05, 0.5, 0.35), Vector3.new(side * 2.84, 0.05, 0.45), true)
		end
		add(Vector3.new(1.6, 0.04, 1.6), Vector3.new(0, 0.83, -3.4))
	elseif id == "Checker" then
		-- ボンネットに市松模様
		for row = 0, 3 do
			for col = 0, 5 do
				add(Vector3.new(0.8, 0.04, 0.8), Vector3.new(-2.0 + col * 0.8, 0.83, -5.0 + row * 0.8), (row + col) % 2 == 1)
			end
		end
	elseif id == "Flame" then
		-- 前から後ろへ細くなる炎の帯(側面)
		for _, side in { -1, 1 } do
			for i = 0, 4 do
				local length = 4.5 - i * 0.8
				add(Vector3.new(0.04, 0.22, length), Vector3.new(side * 2.82, 0.45 - i * 0.24, -5.5 + length / 2), i % 2 == 1)
			end
		end
	end
	return list
end

return Cosmetics
