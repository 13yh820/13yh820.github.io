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
   │  └─ Anomalies.luau          … ModuleScript：異変の一覧（19種類）
   └─ client/
      └─ UI.client.luau          → StarterPlayer/StarterPlayerScripts の LocalScript：暗転・階数表示
```

廊下などのマップはすべてスクリプトで生成します。Studio でパーツを置く必要はありません。

## Roblox Studio への入れ方（コピペする方法）

1. Roblox Studio で **Baseplate** テンプレートから新しいプレイスを作る
2. エクスプローラーの **ServerScriptService** に **Folder** を作り、名前を `IhenDanchi` にする
3. そのフォルダの中に次の3つを作り、それぞれ同じ名前のファイルの中身を貼り付ける
   - **Script** … 名前 `GameServer`（`GameServer.server.luau`）
   - **ModuleScript** … 名前 `HallwayBuilder`（`HallwayBuilder.luau`）
   - **ModuleScript** … 名前 `Anomalies`（`Anomalies.luau`）
4. **StarterPlayer → StarterPlayerScripts** に **LocalScript** を作り、`UI.client.luau` の中身を貼り付ける
5. ▶ **プレイ** を押す

ModuleScript の名前は `HallwayBuilder`、`Anomalies` と完全に同じにしてください（`require` で名前から読み込むため）。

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

## 遊び方とデバッグ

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
`doors`（`slab` `knob` `label` `mat` `model`）、`lights`（`part` `light`）、`windows`、`parapets`、`plant`、`extinguisher`、`meter`、`posterLabel`、`floorLabel`、`endFloorLabel`、`clockSpeed`、`ceiling`、`frontWall`

## 入っている異変（19種類）

赤いドア／部屋番号の重複／開いたドアの奥の目／ドアが1枚多い／近づいてくるドア／玄関マットが消える／蛍光灯のちらつき／赤い照明／消火器がない／天井の消火器／巨大な鉢植え／逆回りの時計／掲示板の文面が違う／階数表示の食い違い／奥の天井が低い／手すりの欠け／向かいの棟の窓が赤い／向かいの棟が真っ暗／奥に立つ黒い人影

## 次にやると良いこと

- 効果音（足音・蛍光灯のジー音・ドアのきしみ）を Creator Store の音源で追加する
- タイトル画面とクリアタイムの記録（DataStore）
- 異変を増やす（目標30種類以上）。気づきにくい異変と、すぐ分かる異変を混ぜる
- サムネイルとアイコンをオリジナルで作る
