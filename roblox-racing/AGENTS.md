# 引き継ぎ(Codex 向け): ガレージレーサー(Roblox)

このフォルダは Roblox のレースゲーム「ガレージレーサー」(英語名 Garage Racer)のソースです。
Claude Code で作成し、公開作業を Codex に引き継ぎます。**まずこのファイル、次に `README.md` と `publish/PUBLISHING.md` を読んでください。**

- リポジトリ: `13yh820/13yh820.github.io`(GitHub Pages のサイト。ゲームは `roblox-racing/` フォルダだけ。サイト側のファイルには触れない)
- 作業ブランチ: `claude/determined-ptolemy-jzze3d`(main には未マージ)
- 言語: ゲーム内の文字とコメントは日本語。オーナーとのやりとりも日本語

## 現在の状態

| 項目 | 状態 |
|---|---|
| ゲームの機能 | 実装済み(下の一覧) |
| 構文チェック | 全ファイル `luau-compile` を通過 |
| Roblox API の名前チェック | `tools/check_api.py` で問題なし |
| **Studio での実行確認** | **まだ。実際に動かしての確認は一度もしていない**(ロジックの不具合が残っている可能性あり) |
| Roblox への公開 | オーナーが Studio から初回公開済みと聞いている(体験のURL・Universe ID・Place ID は未共有) |
| 最新版の反映 | 未確認。最新ビルド(商品IDの属性つき)は再公開が必要 |
| 課金 | **無効**。商品(Game Pass 2・Developer Product 10)が未作成で、IDが全部 0 |

## Codex にお願いしたい公開作業

1. オーナーから **Universe ID・Place ID** と、**Open Cloud API キー**(権限 `universe-places` の write)を受け取る。キーはチャットやコミットに書かない(環境変数などで扱う)
2. オーナーが Creator Hub で作った**商品のID**を受け取り、`default.project.json` の `ReplicatedStorage.ProductIds.$attributes` に入れる(下の「注意」参照)
3. ビルドして公開する
   ```
   rojo build roblox-racing -o racing.rbxl
   curl -sS -X POST \
     "https://apis.roblox.com/universes/v1/$UNIVERSE_ID/places/$PLACE_ID/versions?versionType=Published" \
     -H "x-api-key: $ROBLOX_API_KEY" \
     -H "Content-Type: application/octet-stream" \
     --data-binary @racing.rbxl
   ```
   成功すると `{"versionNumber": N}` が返る
4. Creator Hub での設定(アイコン・サムネイル・説明文・成熟度アンケート・公開範囲)はオーナーの作業。素材と文面は `publish/` にある
5. 公開後、Creator Hub → Analytics → Error Report にエラーが出ていないか確認する

### 注意: 商品IDの入れ場所
- `rojo build` は place を丸ごと作り直すので、**Studio のプロパティで入れた ProductIds の値は、次のビルドで 0 に戻る**
- Open Cloud で公開するなら、IDは `default.project.json` の `$attributes`(`Pass_DoubleRewards` など12個)に書くこと
- 0 の商品は画面で「準備中」になり、オファーも出ない(動作は安全)
- 読み込みの仕組みは `src/shared/Products.luau` の `applyConfiguredIds`(属性 > 表の `id` の順で優先)

## ビルドとチェック

- ビルド: Rojo 7.4(`default.project.json`)。`rojo serve` で Studio と同期、`rojo build` で `.rbxl`
- 構文: `luau-compile --text <file>`(luau-lang/luau のリリースにある)
- API名チェック: Roblox の型定義を取ってきて `python3 tools/check_api.py globalTypes.d.luau src`
  (取得元: `https://raw.githubusercontent.com/JohnnyMorganz/luau-lsp/main/scripts/globalTypes.d.luau`)
- `publish/racing.rbxl` は最後にビルドしたもの(コミット済み)。コードを変えたら作り直す

## 構成(詳しくは README.md の「構成」)

- `src/shared`: 物理(VehicleController)、バランス(Balance・CarConfig)、コース(Courses)、見た目(CarStyles・Cosmetics)、商品(Products)、ミッション、シーズン
- `src/server`: 起動は `Bootstrap.server.luau`。データ保存(DataService)、車(CarService・CarBuilder)、レース(RaceService・AiDriver)、ガレージ(GarageService)、課金(MonetizationService)、ミッション、シーズン、ランキング、サーバー間マッチング(GlobalMatchmaking)、テスト用ワールド(TestTrack)
- `src/client`: 入口は `Main.client.luau`。入力・カメラ・エフェクト・HUD・レース画面・ガレージ画面

## 実装済みの機能

- レイキャスト式サスペンションの車、ドリフト→ニトロ、ミニブースト、パーフェクトスタート、スリップストリーム
- スマホ(自動アクセル)・PC・ゲームパッド対応。追従カメラ、スピード感の演出
- 初戦のオンボーディング(AI 3台、最後に抜いて勝てる速度調整、操作のヒント)とファネル計測(AnalyticsService)
- ガレージ: 4パーツ強化、限界突破(★)、名前、塗装、ダイノ演出、初回チュートリアル
- 車15台(無課金12+プレミアム3)、車種ごとの見た目、ラッピング5種、ホイール色4種
- コース4つ(クラス別)。中心線から壁・路面・グリッド・AIの走行ラインを自動生成
- ソロ / マルチ(同じサーバーで最大4人、空きはAI)/ サーバー間マッチング(MemoryStore + 専用サーバー)
- レースごとの衝突グループ(別のレースの車とはすり抜け)
- DataStore 保存(セッションロック、自動保存、購入IDで二重付与防止)
- デイリーミッション、シーズンパス(28日・30段)、週間/歴代ベストラップの看板
- 課金: ProcessReceipt、Game Pass、ジェム、期間限定オファー(スターター・★応援・おかえり)

## バランスの要点(元はオーナーの Sheet「車育成バランス表」。数値はコードに反映済み)

- クラス D〜SS。強化コスト = 10 × クラス係数 × 1.2^(Lv-1)(10単位)、クラス係数 D1/C3/B8/A20/S50/SS120
- ★0 で Lv10 上限、★ごとに +2、★5 で Lv20。限界突破は設計図とコイン
- レース報酬 D80/C130/B210/A340/S550/SS880 × 順位倍率(1.0/0.7/0.55/0.4)
- 車両価格 C3,100/B6,800/A13,700/S26,500/SS50,100。クラス解放は手持ちの最高PI(C300/B460/A610/S760/SS890)
- 無課金で SS を最大まで約275日の想定。`shared/Balance.luau` がSheetの式と同じであることは計算で確認済み

## 守ってほしい方針(オーナーと合意済み)

- **有料のランダムアイテム(ガチャ)は入れない**(Roblox の規約と年齢層への配慮)
- 課金で性能の上限を超えない。プレミアムカーの性能上限は同クラスの無課金車と同じ、解放条件も同じ
- レースで負けたときに課金のポップアップを出さない。オファーは回数・期限を守る
- 通貨・購入・報酬はすべてサーバーで計算する(クライアントの報告は上限つきで受け付けるだけ)

## 未実装・今後の候補

- エンジン音・タイヤ音(`client/VehicleEffects.luau` の `ENGINE_SOUND_ID` / `SKID_SOUND_ID` にアセットIDを入れるだけ)
- VIP の「ガレージ+5枠」(保有台数の上限そのものが未実装)
- コースの高低差、他プレイヤーの車のスモーク・炎の表示
- Studio での動作確認と、その結果の不具合修正(最優先)
