--!strict
-- 課金商品の定義(Sheet「課金商品」と同じ内容)。
--
-- ★ id は Creator Hub で作った商品のIDに置き換える ★
--   Game Pass:          Creator Hub → 対象の体験 → Monetization → Passes
--   Developer Product:  Creator Hub → 対象の体験 → Monetization → Developer Products
-- id が 0 の商品は画面に「準備中」と表示され、購入できない。
-- price は表示用の目安。実際の価格は Creator Hub で設定し、画面では Roblox から取得した価格を優先して表示する。

local Products = {}

export type Pass = { id: number, name: string, price: number, description: string }
export type DevProduct = { id: number, name: string, price: number, description: string, gems: number? }
export type GemItem = { name: string, gems: number, description: string, blueprints: number?, coinDays: number? }

Products.GamePasses = {
	DoubleRewards = {
		id = 0,
		name = "2倍報酬パス",
		price = 599,
		description = "レースのコイン2倍・設計図2倍(ずっと有効)",
	},
	VIP = {
		id = 0,
		name = "VIP",
		price = 499,
		description = "コイン+20%・毎日設計図+2枚・名前が金色に(ずっと有効)",
	},
} :: { [string]: Pass }

Products.DevProducts = {
	Starter = {
		id = 0,
		name = "スターターパック",
		price = 199,
		description = "ストリートセダンはPI300で自動納車\n(所有済みなら3,100コイン)\nD級設計図30枚・200ジェム\nレースコイン24時間2倍(2倍報酬パスと重複なし)",
	},
	StarCheer = {
		id = 0,
		name = "★応援パック",
		price = 149,
		description = "次の★に必要な設計図の半分",
	},
	Comeback = {
		id = 0,
		name = "おかえりパック",
		price = 99,
		description = "設計図20枚 + コイン2日分 + ジェム100",
	},
	SeasonPass = {
		id = 0,
		name = "シーズンパス",
		price = 499,
		description = "今シーズンのプレミアム報酬(ジェム300・設計図150枚・限定塗装3色)を解放",
	},
	SeasonPassPlus = {
		id = 0,
		name = "シーズンパス+",
		price = 1199,
		description = "今シーズンのプレミアム報酬を解放し、10,000XPを獲得(最大10段、上限30段)",
	},
	Gems100 = { id = 0, name = "ジェム100", price = 80, gems = 100, description = "ジェム100" },
	Gems550 = { id = 0, name = "ジェム550", price = 400, gems = 550, description = "ジェム500 + ボーナス50" },
	Gems1150 = { id = 0, name = "ジェム1,150", price = 800, gems = 1150, description = "ジェム1,000 + ボーナス150" },
	Gems2600 = { id = 0, name = "ジェム2,600", price = 1700, gems = 2600, description = "ジェム2,125 + ボーナス475" },
	Gems7500 = { id = 0, name = "ジェム7,500", price = 4500, gems = 7500, description = "ジェム5,625 + ボーナス1,875" },
} :: { [string]: DevProduct }

-- ショップでの並び順
Products.GemPackOrder = { "Gems100", "Gems550", "Gems1150", "Gems2600", "Gems7500" }

-- ジェムで買えるもの(設計図は「いま乗っている車のクラス」、コインは「そのクラスの1日分」)
-- 価格はSheetの「1日短縮あたり50ジェム」「設計図1枚6ジェム」から
Products.GemItems = {
	Blueprints10 = { name = "設計図×10", gems = 60, blueprints = 10, description = "いまの車のクラスの設計図10枚" },
	Blueprints50 = { name = "設計図×50", gems = 270, blueprints = 50, description = "設計図50枚(10%お得)" },
	Blueprints150 = { name = "設計図×150", gems = 750, blueprints = 150, description = "設計図150枚(17%お得)" },
	Coins1 = { name = "コイン(1日分)", gems = 50, coinDays = 1, description = "いまのクラスの1日分のコイン" },
	Coins5 = { name = "コイン(5日分)", gems = 220, coinDays = 5, description = "5日分のコイン(10%お得)" },
} :: { [string]: GemItem }
Products.GemItemOrder = { "Blueprints10", "Blueprints50", "Blueprints150", "Coins1", "Coins5" }

-- 期間限定オファーの条件
Products.StarterWindowHours = 72 -- 初参加から72時間
Products.StarterMaxPopups = 3 -- 閉じても再表示するのは3回まで
Products.StarCheerWindowHours = 24 -- ★到達から24時間
Products.ComebackAbsentDays = 7 -- 7日以上来なかったら
Products.ComebackWindowHours = 72
Products.ComebackCooldownDays = 30

-- 報酬の倍率
Products.DoubleRewardsCoin = 2
Products.DoubleRewardsBlueprint = 2
Products.VipCoin = 1.2
Products.VipDailyBlueprints = 2
Products.StarterBoostHours = 24

-- id(数値)から商品キーを引く
-- Studio のプロパティから商品IDを読む(コードを書き換えなくてよい)。
-- ReplicatedStorage > ProductIds(Configuration)の属性に、Creator Hub で作った商品のIDを入れる:
--   Pass_DoubleRewards, Pass_VIP, Product_Starter, Product_StarCheer, ... (0 のままなら未設定)
-- 上の表の id より、こちらの値を優先する
local function applyConfiguredIds()
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local config = ReplicatedStorage:FindFirstChild("ProductIds")
	if not config then
		return
	end
	for key, pass in Products.GamePasses do
		local value = config:GetAttribute("Pass_" .. key)
		if type(value) == "number" and value > 0 then
			pass.id = value
		end
	end
	for key, product in Products.DevProducts do
		local value = config:GetAttribute("Product_" .. key)
		if type(value) == "number" and value > 0 then
			product.id = value
		end
	end
end
applyConfiguredIds()

function Products.FindDevProduct(id: number): string?
	if id == 0 then
		return nil
	end
	for key, product in Products.DevProducts do
		if product.id == id then
			return key
		end
	end
	return nil
end

function Products.FindPass(id: number): string?
	if id == 0 then
		return nil
	end
	for key, pass in Products.GamePasses do
		if pass.id == id then
			return key
		end
	end
	return nil
end

return Products
