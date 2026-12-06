# 公開手順(Roblox Studio から)

ゲーム名(仮): **ガレージレーサー**(英語名: Garage Racer)。変えたい場合は手順3で好きな名前にしてください。

## 1. Studio で開いて動作確認
1. `racing.rbxl`(または Rojo で `rojo serve` → 接続)を Roblox Studio で開く
2. Play(F5)で次を確認する
   - 車に乗った状態で始まり、1.5秒後にカウントダウン → AI 3台と初戦
   - ゴール後の結果画面 →「ガレージへ」→ チュートリアル(エンジン強化 → 名前 → 試走)
   - 上部の「レース」→ ソロ/マルチ、「ガレージ」の各タブ
3. マルチの確認: Test タブ → Clients and Servers → プレイヤー2人で Start
   - 2人とも「レース」→「マルチ」→ 12秒後に同じレースが始まる
4. 出力(Output)に赤いエラーが出ていないかを見る

## 2. 初回の公開(非公開のまま)
1. File → Publish to Roblox → 「新しい体験を作成」
2. 名前: `ガレージレーサー`、説明: 下の「説明文」をコピー
3. ジャンル: Racing(レース)
4. 公開したら、Game Settings → Security で
   - **Enable Studio Access to API Services をオン**(保存・ランキングを Studio でも試せる)
   - Allow HTTP Requests はオフのままでよい
5. Game Settings → Places → 最大人数: 12 を推奨(1レース最大4人 × 複数レース)

## 3. Creator Hub での設定
https://create.roblox.com → 作った体験を選ぶ

- **アイコン**: `publish/icon.png`(512×512)
- **サムネイル**: `publish/thumb1.png`、`publish/thumb2.png`(1920×1080)
- **対応デバイス**: コンピュータ・スマートフォン・タブレット・コンソール(スマホとゲームパッドの操作に対応済み)
- **コンテンツの成熟度(Maturity Questionnaire)**: 実際の内容に合わせて正直に答える。参考までに、このゲームの事実:
  - 暴力・流血・恐怖表現・恋愛・ギャンブルの要素はない
  - Robux で買える商品はあるが、**有料のランダムアイテム(ガチャ)はない**
  - プレイヤーが付けた「愛車の名前」が他の人に見える(Roblox のテキストフィルタを通している)
- **公開範囲**: 課金の商品IDを入れるまでは **Private(非公開)** のまま。フレンドとのテストは「Friends」限定でもよい

## 4. 課金の商品を作る(公開前に必須)
Creator Hub → 体験 → Monetization

### Passes(Game Pass)2つ
| 名前 | 価格 | 説明文 |
|---|---|---|
| 2倍報酬パス | 599 R$ | レースのコイン2倍・設計図2倍(ずっと有効) |
| VIP | 499 R$ | コイン+20%・毎日設計図+2枚・名前が金色に(ずっと有効) |

### Developer Products 10個
| 名前 | 価格 | 説明文 |
|---|---|---|
| スターターパック | 199 R$ | ストリートセダン(C級)+設計図(D)30枚+ジェム200+24時間コイン2倍 |
| ★応援パック | 149 R$ | 次の★に必要な設計図の半分 |
| おかえりパック | 99 R$ | 設計図20枚+コイン2日分+ジェム100 |
| シーズンパス | 499 R$ | 今シーズンのプレミアム報酬を解放 |
| シーズンパス+ | 1,199 R$ | シーズンパス+10段スキップ |
| ジェム100 | 80 R$ | ジェム100 |
| ジェム550 | 400 R$ | ジェム500+ボーナス50 |
| ジェム1,150 | 800 R$ | ジェム1,000+ボーナス150 |
| ジェム2,600 | 1,700 R$ | ジェム2,125+ボーナス475 |
| ジェム7,500 | 4,500 R$ | ジェム5,625+ボーナス1,875 |

### IDを入れる(コードの書き換えは不要)
1. Studio で place を開き、Explorer で **ReplicatedStorage > ProductIds** を選ぶ
2. Properties の Attributes に12個の欄がある。作った商品のIDを入れる
   - `Pass_DoubleRewards` / `Pass_VIP` … Game Pass のID
   - `Product_Starter` / `Product_StarCheer` / `Product_Comeback` / `Product_SeasonPass` / `Product_SeasonPassPlus` /
     `Product_Gems100` / `Product_Gems550` / `Product_Gems1150` / `Product_Gems2600` / `Product_Gems7500` … Developer Product のID
3. File → Publish to Roblox で更新(公開中のサーバーは、次に立つサーバーから新しい版になる)

0 のままの商品は「準備中」と表示され、オファーも出ません。
Studio での購入はテスト購入なので、請求されずに付与まで確認できます。

## 5. 一般公開
1. 非公開のままフレンド数人で遊んでもらい、エラーや詰まる所がないか確認
2. Creator Hub → 体験 → 設定 → 公開範囲を **Public** に
3. 公開後は Creator Hub の Analytics で次を見る
   - オンボーディング(Funnel): 車の生成 → 初戦 → 初勝利 → ガレージ → 初強化 → 名前 → 初めての車購入
   - 経済(Economy): ジェムの入手と使い道
   - 継続率(D1 / D7)

---

## 説明文(コピー用)

### 日本語
```
愛車を育てて、ライバルを抜け!

【ガレージレーサー】は、自分の車を強化して速くしていくレースゲーム。
レースでコインと設計図を集めて、エンジン・ミッション・足回り・ニトロを強化。
限界突破で上限を超えて、上のクラスの車へステップアップしよう!

■ 遊び方
・ドリフトでニトロを貯めて、ここぞで一気に加速
・スタート直前にアクセルでロケットスタート
・前の車の真後ろでスリップストリーム
・ソロ(AIと)でもマルチ(最大4人)でもレースできる

■ やり込み
・12台+プレミアムカー、4つのコース
・デイリーミッション、シーズンパス
・毎週のベストラップランキング
・塗装・ラッピング・ホイールで自分だけの一台に

PC・スマホ・ゲームパッド対応
```

### English
```
Build your dream car and leave your rivals behind!

Garage Racer is a racing game about upgrading your own car.
Earn coins and blueprints in races, upgrade your engine, transmission, suspension and nitro,
break through limits and move up to faster car classes!

- Drift to charge your nitro, then boost past the pack
- Nail the perfect start right before GO
- Draft behind rivals with slipstream
- Race solo against AI or with up to 4 players

12 cars + premium cars, 4 tracks, daily missions, season pass,
weekly best-lap leaderboards, and paint / wraps / rims to make your car your own.

Supports PC, mobile and gamepad.
```
