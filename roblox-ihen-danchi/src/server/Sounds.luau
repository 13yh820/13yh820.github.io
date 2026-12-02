-- Sounds
-- 効果音の設定と再生ヘルパー。
--
-- sounds/ フォルダの .ogg を Roblox にアップロードし、
-- 出てきたアセットID（数字）を下の IDS に貼り付けると鳴るようになる。
-- 空欄の音は鳴らないだけで、ゲームはそのまま動く。


local SoundService = game:GetService("SoundService")

local Sounds = {}

-- 音量を設定画面から別々に変えられるよう、効果音と環境音をグループに分ける。
-- （グループの音量はクライアント側で変えるので、その人にだけ効く）
local function makeGroup(name: string): SoundGroup
	local g = SoundService:FindFirstChild(name)
	if not g then
		g = Instance.new("SoundGroup")
		g.Name = name
		g.Volume = 1
		g.Parent = SoundService
	end
	return g :: SoundGroup
end
local GROUP_SFX = makeGroup("IhenDanchi_SFX")
local GROUP_AMBIENT = makeGroup("IhenDanchi_Ambient")
local AMBIENT_SOUNDS = { ambience = true, hum = true }

Sounds.IDS = {
	hum = "", -- hum.ogg       蛍光灯のジー音（ループ）
	ambience = "", -- ambience.ogg  夜の外気（ループ）
	scrape = "", -- scrape.ogg    ドアが床を擦る音（ループ）
	drone = "", -- drone.ogg     人影の不穏な低音（ループ）
	stairs = "", -- stairs.ogg    階段を下りる足音（暗転中）
	correct = "", -- correct.ogg   正解のチャイム
	wrong = "", -- wrong.ogg     不正解
	clear = "", -- clear.ogg     クリア
	tick = "", -- tick.ogg      時計の秒針
	creak = "", -- creak.ogg     ドアのきしみ
	flicker = "", -- flicker.ogg   蛍光灯が瞬く音
	knock = "", -- knock.ogg     ドアを叩く音

	-- BGM（画面ごとにクライアント側で流す）
	bgm_title = "", -- bgm_title.ogg  タイトル画面（64秒ループ）
	bgm_game = "", -- bgm_game.ogg   ゲーム中（60秒ループ）
	bgm_clear = "", -- bgm_clear.ogg  クリア（約24秒）
}

-- 音ごとの基本設定（音量・ループ・聞こえる距離）
local DEFAULTS = {
	hum = { Volume = 0.12, Looped = true, RollOffMaxDistance = 22 },
	ambience = { Volume = 0.35, Looped = true },
	scrape = { Volume = 0.6, Looped = true, RollOffMaxDistance = 40 },
	drone = { Volume = 0.5, Looped = true, RollOffMaxDistance = 60 },
	stairs = { Volume = 0.7 },
	correct = { Volume = 0.4 },
	wrong = { Volume = 0.8 },
	clear = { Volume = 0.7 },
	tick = { Volume = 0.35, RollOffMaxDistance = 18 },
	creak = { Volume = 0.8, RollOffMaxDistance = 40 },
	flicker = { Volume = 0.5, RollOffMaxDistance = 30 },
	knock = { Volume = 0.9, RollOffMaxDistance = 35 },
}

local warned = false

local function toContentId(id: string | number): string?
	local s = tostring(id)
	if s == "" then
		return nil
	end
	if s:match("^%d+$") then
		return "rbxassetid://" .. s
	end
	return s -- rbxassetid:// などをそのまま書いた場合
end

-- IDS の値を "rbxassetid://..." の形にして返す（空なら nil）
function Sounds.contentId(name: string): string?
	return toContentId(Sounds.IDS[name] or "")
end

-- Sound を作る。parent が BasePart なら3D（距離で減衰）、nil なら2D（どこでも同じ音量）。
-- IDが空なら nil を返す。
function Sounds.make(name: string, parent: Instance?, props: { [string]: any }?): Sound?
	local id = toContentId(Sounds.IDS[name] or "")
	if not id then
		if not warned then
			warned = true
			warn("[異変団地] 効果音のIDが未設定です。Sounds.luau の IDS に貼り付けてください。")
		end
		return nil
	end
	local s = Instance.new("Sound")
	s.Name = "SFX_" .. name
	s.SoundId = id
	s.RollOffMode = Enum.RollOffMode.InverseTapered
	s.RollOffMinDistance = 4
	for k, v in pairs(DEFAULTS[name] or {}) do
		(s :: any)[k] = v
	end
	if props then
		for k, v in pairs(props) do
			(s :: any)[k] = v
		end
	end
	s.SoundGroup = if AMBIENT_SOUNDS[name] then GROUP_AMBIENT else GROUP_SFX
	s.Parent = parent or workspace -- 部品以外に入れると距離に関係なく聞こえる
	return s
end

-- 1回だけ鳴らして、鳴り終わったら消す
function Sounds.play(name: string, parent: Instance?, props: { [string]: any }?): Sound?
	local s = Sounds.make(name, parent, props)
	if s then
		s:Play()
		if not s.Looped then
			s.Ended:Once(function()
				s:Destroy()
			end)
		end
	end
	return s
end

-- ループ音を鳴らし始める（parent が消えれば一緒に消える）
function Sounds.loop(name: string, parent: Instance?, props: { [string]: any }?): Sound?
	local s = Sounds.make(name, parent, props)
	if s then
		s.Looped = true
		s:Play()
	end
	return s
end

return Sounds
