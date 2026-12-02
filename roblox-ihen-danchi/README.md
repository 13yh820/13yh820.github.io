# 異変団地（Roblox）

夜の団地の外廊下がループする、異変探しホラーゲーム。

- 10階からスタートする
- 廊下に**異変があれば引き返す**、**なければ奥の階段へ進む**
- 正しく選ぶと1階下へ。間違えると10階に戻される
- 1階の突き当たりにある「出口」から外に出ればクリア

ループする空間で異変を探すという**ジャンルの仕組み**を使った作品です。舞台・名前・異変はすべてオリジナルで、既存作品の名前やキャラクター、見た目は使っていません。Robloxで公開するときも、他作品の名前やロゴをタイトルやサムネイルに入れないでください。

## ファイル構成

```
roblox-ihen-danchi/
├─ default.project.json          … Rojo 用の設定
└─ src/
   ├─ server/                    → ServerScriptService/IhenDanchi（フォルダ）
   │  ├─ GameServer.server.luau  … Script：ゲームの進行と判定
   │  ├─ HallwayBuilder.luau     … ModuleScript：廊下を Part で組み立てる
   │  ├─ Anomalies.luau          … ModuleScript：異変の一覧（30種類）
   │  └─ Sounds.luau             … ModuleScript：効果音のID設定と再生
   └─ client/
      └─ UI.client.luau          → StarterPlayer/StarterPlayerScripts の LocalScript：タイトル画面・暗転・階数表示・クリア画面
sounds/                          … 効果音（.ogg、12個）。Roblox にアップロードして使う
tools/generate_sounds.py         … 効果音を合成したスクリプト（作り直すとき用）
```

廊下などのマップはすべてスクリプトで生成します。Studio でパーツを置く必要はありません。

## Roblox Studio への入れ方（コピペする方法）

1. Roblox Studio で **Baseplate** テンプレートから新しいプレイスを作る
2. エクスプローラーの **ServerScriptService** に **Folder** を作り、名前を `IhenDanchi` にする
3. そのフォルダの中に次の4つを作り、それぞれ同じ名前のファイルの中身を貼り付ける
   - **Script** … 名前 `GameServer`（`GameServer.server.luau`）
   - **ModuleScript** … 名前 `HallwayBuilder`（`HallwayBuilder.luau`）
   - **ModuleScript** … 名前 `Anomalies`（`Anomalies.luau`）
   - **ModuleScript** … 名前 `Sounds`（`Sounds.luau`）
4. **StarterPlayer → StarterPlayerScripts** に **LocalScript** を作り、`UI.client.luau` の中身を貼り付ける
5. ▶ **プレイ** を押す

ModuleScript の名前は `HallwayBuilder`、`Anomalies`、`Sounds` と完全に同じにしてください（`require` で名前から読み込むため）。

## 効果音を鳴らす

`sounds/` の効果音はすべてこのリポジトリ内でゼロから合成したオリジナル音源なので、自由に使えます。Roblox で鳴らすには、アップロードしてアセットIDを設定します。IDが空欄の音は鳴らないだけで、ゲームはそのまま動きます。

1. Roblox Studio で **ウィンドウ → アセットマネージャー** を開き、**一括インポート** で `sounds/` の `.ogg` を12個まとめて選ぶ
   （Creator Hub の「開発アイテム → オーディオ」からアップロードしても同じです）
2. 審査が終わったら、各音を右クリック → **アセットIDをコピー**
3. `Sounds.luau` の `IDS` に、ファイル名と同じ欄へ数字を貼り付ける

```lua
Sounds.IDS = {
	hum = "1234567890",  -- hum.ogg
	...
}
```

- ゲームを持っているのと**同じアカウント（グループのゲームならそのグループ）**でアップロードしてください。別のアカウントの音は鳴りません
- オーディオのアップロードには月ごとの上限があります

| ファイル | 鳴る場面 |
|---|---|
| `ambience` | 夜の外気。ずっと流れる |
| `hum` | 蛍光灯のジー音（照明の近くで聞こえる） |
| `tick` | 壁掛け時計の秒針 |
| `stairs` | 暗転中、階段を下りる足音 |
| `correct` / `wrong` | 正解・不正解 |
| `clear` | 1階の出口に着いたとき |
| `flicker` | 異変「蛍光灯のちらつき」 |
| `creak` | 異変「開いたドア」に近づいたとき |
| `scrape` | 異変「近づいてくるドア」が動いている間 |
| `drone` | 異変「黒い人影」の不穏な低音 |
| `knock` | 異変「ドアの内側からノック」（音だけの異変） |

音だけの異変「ノック」は、`knock` のIDを設定したときだけ出題されます。音量は `Sounds.luau` の `DEFAULTS` で調整できます。

## Rojo を使う方法

```bash
cd roblox-ihen-danchi
rojo serve
```

Studio の Rojo プラグインから Connect すると、ファイルがそのまま同期されます。

## 公開前に設定すること

- **ゲーム設定 → 場所 → 最大プレイヤー数を 1** にする（1サーバー1人プレイ前提の作り）
- Baseplate は残しておいても大丈夫です（廊下は上空 Y=200 に作られます）。気になる場合は削除してください
- ライティングはスクリプトが夜に変えます。`Lighting` にある `Atmosphere` は霧を効かせるために自動で削除されます

## ベストタイムの保存（DataStore）

クリアタイムはサーバーで計り、プレイヤーごとの最速記録を DataStore（`IhenDanchi_BestTime_v1`、キー `best_<UserId>`）に保存します。次に遊んだときもタイトル画面にベストタイムが出ます。

DataStore を使うには、次の2つが必要です。

1. ゲームを Roblox に**公開**する（ファイル → Roblox に公開）。未公開のプレイスでは DataStore を使えません
2. Studio でテストするときは、**ゲーム設定 → セキュリティ → 「Studio による API サービスへのアクセスを有効にする」** をオンにする

使えない状態でもゲームは動きます。その場合、ベストタイムはそのプレイ中だけ表示され、出力欄に「DataStore を使えません」などの警告が出ます。

- 保存されるのは最速記録だけです。遅いタイムで上書きされることはありません
- 記録をリセットしたいときは `GameServer.server.luau` の `STORE_NAME` を別の名前（例：`_v2`）に変えます

### ランキング

タイトル画面の「ランキング」で、全プレイヤーのベストタイム上位10人を表示します。自分の記録は赤く表示されます。

- OrderedDataStore（`IhenDanchi_Ranking_v1`）に、プレイヤーごとの最速記録を 1/100秒単位の整数で保存します
- サーバーが60秒ごと、または誰かがクリアした直後に読み直します
- 名前は Roblox の表示名を使います
- ランキングだけリセットしたいときは `RANKING_NAME` を変えます。表示人数は `RANKING_SIZE` で変えられます（画面の行数は `UI.client.luau` の `ROWS`）
- ランキングはこの機能を入れた後のクリアから記録されます。それ以前のベストタイムは載りません

## 遊び方とデバッグ

- 起動するとタイトル画面になります。背景では廊下の奥をカメラがゆっくり映します
  - 「はじめる」（または Enter キー）でスタート、「あそびかた」でルール説明
  - クリアすると、クリアタイムとやり直した回数が出て、タイトル画面に戻ります。タイトルにはベストタイムが表示されます
- 一人称視点で、移動は WASD。ジャンプはできません
- 最上階（10F）は必ず正常な廊下です。まずはここで「いつもの廊下」を覚えてください
- 間違えると、見逃した異変が画面に表示されます
- 出力（Output）ウィンドウに `[異変団地] 9F 異変: red_door` のように、その階の答えが出ます。テストのときに使ってください

## 調整できる値（`GameServer.server.luau` の先頭）

| 名前 | 初期値 | 意味 |
|---|---|---|
| `TOP_FLOOR` | 10 | スタートの階 |
| `GOAL_FLOOR` | 1 | 出口がある階 |
| `NORMAL_CHANCE` | 0.35 | 異変が「ない」確率 |
| `ARM_RATIO` | 0.35 | 廊下をどこまで進んだら「引き返し」と判定するか |

## 異変の追加方法

`Anomalies.luau` の `Anomalies.list` に1つ足すだけで追加できます。

```lua
{
	id = "my_anomaly",
	desc = "見逃したときに表示する説明",
	apply = function(refs, ctx)
		-- refs.doors / refs.lights / refs.plant / refs.extinguisher などを書き換える
		refs.doors[2].slab.Transparency = 0.5
	end,
},
```

`refs` に入っているもの（`HallwayBuilder.luau` の `build` を参照）:
`doors`（`slab` `knob` `label` `mat` `model`）、`lights`（`part` `light`）、`windows`、`parapets`、`plant`、`extinguisher`、`meter`、`posterLabel`、`rulesLabel`、`floorLabel`、`endFloorLabel`、`clockSpeed`、`ceiling`、`frontWall`

## 入っている異変（30種類）

ドアの内側からノック（音のみ）／赤いドア／部屋番号の重複／開いたドアの奥の目／ドアが1枚多い／近づいてくるドア／玄関マットが消える／蛍光灯のちらつき／赤い照明／消火器がない／天井の消火器／巨大な鉢植え／逆回りの時計／掲示板の文面が違う／階数表示の食い違い／奥の天井が低い／手すりの欠け／向かいの棟の窓が赤い／向かいの棟が真っ暗／奥に立つ黒い人影
／ドアノブが反対側／部屋番号の並びが逆／蛍光灯が1本ない／垂れ下がって揺れる蛍光灯／止まった時計／枯れた鉢植え／案内板の内容が違う／向かいの窓に人影／濡れた足跡／手すりにかかる手

「ノック」は音だけの異変なので、`knock` の効果音IDを設定したときだけ出題されます（未設定なら29種類から出題）。

## 次にやると良いこと

- 音の異変を増やす（足音がついてくる など）
- 遊んでもらって、気づかれにくすぎる異変・簡単すぎる異変を調整する
- サムネイルとアイコンをオリジナルで作る
