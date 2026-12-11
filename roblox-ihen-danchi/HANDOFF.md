# 引き継ぎ書：異変団地（Roblox）

このドキュメントは、Codex（または次の作業者）が**Roblox への公開と残りの作業**を引き継ぐためのものです。
すべての仕様の詳細は `README.md` にあります。ここには「いまの状態」「やること」「注意点」をまとめます。

- リポジトリ：`13yh820/13yh820.github.io`、フォルダ `roblox-ihen-danchi/`
- 作業ブランチ：`claude/wizardly-planck-59f7i0`（まだ main にマージしていない）
- 作成日：2026-12-11

---

## 1. いまの状態（要約）

| 項目 | 状態 |
|---|---|
| ゲーム本体（廊下・異変30種・判定・クリア） | 実装済み |
| 効果音・BGM・タイトル・チュートリアル・設定 | 実装済み（音は **アセットID未設定** なので無音） |
| ベストタイム保存・ランキング（DataStore） | 実装済み |
| ショップ・ゲームパス・デベロッパープロダクト | 実装済み（**ID未設定**＝すべて 0） |
| 実績・デイリーミッション・ログインボーナス・フレンド招待・期間限定イベント | 実装済み（バッジIDは任意で未設定） |
| ペット・名前・着せ替え・ガチャ | 実装済み |
| **トレード（トレード広場）** | 実装済み（**プレイスID未設定**のため、ボタンを押すと「準備中」になる） |
| ビルド | `rojo build` で 2つの .rbxl を作れることを確認済み（`build/` に置いてある） |
| **Roblox への公開** | **未実施**（下の「2. 公開できなかった理由」） |
| Studio での実行テスト | **未実施**。`luau-compile` と `luau-analyze` だけ通している |

---

## 2. 公開できなかった理由

作業環境（クラウドのコンテナ）からは次の理由で公開できませんでした。

1. **Roblox のアカウントでのログインが必要**：エクスペリエンスと場所（プレイス）を作るのは、持ち主のアカウントで Studio か Creator Dashboard から行う必要がある
2. **Open Cloud の API キー・ユニバースID・プレイスIDがない**：自動で公開する API（Place Publishing API）にはこれらが必要
3. **ネットワークの制限**：作業環境から `apis.roblox.com` への接続が許可されていなかった

---

## 3. 公開の手順（ここから引き継ぎ）

### 3-1. エクスペリエンスと場所を作る（持ち主が手で行う）
1. Roblox Studio で `build/IhenDanchi.rbxl` を開く（または `rojo build default.project.json -o IhenDanchi.rbxl` で作り直す）
2. 「ファイル → Roblox に公開」で新しいエクスペリエンスとして公開する。名前は「異変団地」など、**他作品の名前を入れない**
3. Creator Dashboard → そのエクスペリエンス → **場所（Places）→ 場所を追加** で、トレード広場用の場所を作る
4. 次の3つの数字を控える
   - ユニバースID（エクスペリエンスのID）
   - 廊下のゲームのプレイスID（スタート場所）
   - トレード広場のプレイスID

### 3-2. プレイスIDを書いてビルドし直す
`src/server/Places.luau` を書き換える。

```lua
return {
	MAIN = 123456789,   -- 廊下のゲーム（スタート場所）
	PLAZA = 987654321,  -- トレード広場
	PLAZA_MAX_PLAYERS = 12,
}
```

### 3-3. 公開する（どちらか）
**A. 手で公開**：`rojo build` で2つの .rbxl を作り、それぞれ Studio で開いて、対応する場所に「Roblox に公開」する。

```bash
rojo build default.project.json -o build/IhenDanchi.rbxl
```

```bash
rojo build plaza.project.json -o build/IhenDanchiPlaza.rbxl
```

**B. スクリプトで公開**：Creator Dashboard → Open Cloud → API キーを作る（権限 `universe-places:write`、対象にこのエクスペリエンスを追加、接続元のIPを許可）。キーは**リポジトリに絶対に書かない**こと。

```bash
export ROBLOX_API_KEY=xxxx UNIVERSE_ID=... PLACE_ID_MAIN=... PLACE_ID_PLAZA=...
```

```bash
./tools/publish_roblox.sh
```

まず保存だけしたいときは `VERSION_TYPE=Saved ./tools/publish_roblox.sh`。

### 3-4. 公開後に Creator Dashboard / ゲーム設定で行うこと
- [ ] **廊下のゲームの最大プレイヤー数を 1**、**トレード広場は 12** ほど
- [ ] **セキュリティ → 「Studio から API サービスへのアクセスを有効化」**を ON（Studio で DataStore を試すとき）
- [ ] **エクスペリエンスの質問票**で「有料ランダムアイテムあり」と答える（ガチャ券を Robux で売るため）
- [ ] 他のエクスペリエンス間のテレポートは使っていない（同じエクスペリエンス内の移動だけ）ので、追加の許可は不要
- [ ] アイコン・サムネイルを `marketing/` からアップロード
- [ ] 公開範囲（公開／非公開）、ジャンル、説明文を設定

---

## 4. まだ入れていないID（すべて 0 か空文字）

| ファイル | 場所 | 中身 | 作り方 |
|---|---|---|---|
| `src/server/Places.luau` | `MAIN` / `PLAZA` | プレイスID | 3-1 の手順 |
| `src/server/Sounds.luau` | `Sounds.IDS` | 効果音12個・BGM3曲のアセットID | `sounds/*.ogg` を Creator Hub からアップロード（審査あり）。`"rbxassetid://数字"` の形 |
| `src/server/Shop.luau` | `PASSES` の `id` | ゲームパス14個（flashlight, encyclopedia, pet_bat, pet_maneki, pet_jelly, pet_wardrobe, item_witch, item_flowers, item_bowtie, item_glasses, item_halo, item_headphones, item_bandana, item_heartglasses） | Creator Dashboard → 収益化 → パス |
| `src/server/Shop.luau` | `PRODUCTS` の `id` | デベロッパープロダクト4個（charm1, charm3, ticket1, ticket10） | Creator Dashboard → 収益化 → デベロッパープロダクト |
| `src/server/Achievements.luau` | `badgeId` | バッジ19個（任意。0 ならゲーム内の実績だけ） | Creator Dashboard → バッジ |

ID が 0 の商品はショップで「準備中」になり、買えないだけで、ゲームは動きます。

**IDを変えたら、廊下のゲームとトレード広場の両方をビルドし直して公開すること**（`Shop`・`Pets`・`Gacha`・`PlayerData`・`Places` は両方の場所で使っている）。

---

## 5. 構成（どこに何があるか）

```
roblox-ihen-danchi/
├─ default.project.json   廊下のゲーム：src/server → ServerScriptService/IhenDanchi、src/client/UI.client.luau → StarterPlayerScripts
├─ plaza.project.json     トレード広場：PlayerData, Shop, Pets, Gacha, Places, Trade, PlazaServer → ServerScriptService/IhenDanchi、PlazaUI → StarterPlayerScripts
├─ src/server/            廊下のゲームのサーバー（GameServer が本体、残りは ModuleScript）
├─ src/client/UI.client.luau  画面すべて（約3500行）
├─ src/plaza/             トレード広場だけのスクリプト
├─ build/                 ビルド済みの .rbxl
├─ tools/publish_roblox.sh    ビルドして公開
├─ sounds/  marketing/    音とアイコン・サムネイル
└─ README.md              仕様の詳細
```

### 大事な設計
- **1サーバー1人**：`GameServer` は `Players:GetPlayers()[1]` を前提にしている。だから多人数のトレードは別の場所（トレード広場）で行う
- **通信**：廊下のゲームは RemoteEvent `ReplicatedStorage.IhenDanchiEvent`、トレード広場は `ReplicatedStorage.IhenDanchiPlaza`。サーバーからの一覧などは RemoteEvent や Player の**属性（Attribute）**に JSON で入れている
- **保存**：DataStore `IhenDanchi_Player_v1`（キー `player_<UserId>`）。ほかに `IhenDanchi_BestTime_v1`、OrderedDataStore `IhenDanchi_Ranking_v1`、`IhenDanchi_Invite_v1`
- **セッションロック**：保存データに `lock = { job, t }` を書き、別サーバーが使用中なら読み込みを待ち、上書きしない。テレポート前に `PlayerData.release`、失敗したら `PlayerData.reacquire`（`README.md` の「セッションロック」）
- **トレードの安全策**（`src/plaza/Trade.luau`）：出す内容はサーバーで検査、内容が変わると準備OKが外れる、2人とも準備OKから3秒待って決定、成立直前に所持を再確認、入れ替えてすぐ保存、ログを print
- **Luau のローカル変数の上限（200）**：`UI.client.luau` は上限ぎりぎり。新しい画面は `do ... end` で囲んで追加すること（そうしないと `Out of local registers` でコンパイルできない）

---

## 6. まだ確かめていないこと（テストのお願い）

Studio で動かしたことがありません。公開前に次を確認してください。

- [ ] 廊下のゲーム：タイトル → チュートリアル → 10F→1F クリアまで通る。間違えると10Fに戻る
- [ ] 全ボタン（ランキング・ショップ・ガチャ・図鑑・実績・ペット・設定・デイリー・招待・トレード広場）が開く、重ならない
- [ ] DataStore：退室→再入室でお守り・実績・ペット・ガチャの景品が残る
- [ ] ショップ：テスト購入（Studio）でパスとプロダクトが付与され、二重に付与されない
- [ ] ガチャ：排出、かぶり→かけら、交換所。有料ランダムが制限される国の扱い（`PaidRandomRestricted`）
- [ ] **トレード**（Studio の「テスト → サーバーとクライアント」でプレイヤー2人以上、または公開後に2アカウント）
  - [ ] 申し込み → 受ける／断る／30秒で期限切れ
  - [ ] 出すものを変えると準備OKが外れる
  - [ ] 2人準備OK → 3秒後に決定 → 両方に結果が出て、持ち物が入れ替わる
  - [ ] 相手が持っているものは選べない
  - [ ] 途中で片方が抜けると、もう片方の画面が閉じる
  - [ ] 渡したペット・着せ替えが、自分のペットから外れている
- [ ] **テレポート**：廊下 → 広場 → 廊下で、データが消えたり古くなったりしない（行き来した直後にトレードしたものが残っている）
  - Studio ではテレポートできないので、**公開後に**確かめる
- [ ] `HallwayBuilder.luau` 143行目の未使用変数 `L` の警告は以前からあるもので、動作に影響なし

---

## 7. 気をつけること

- **他作品の名前・キャラクター・見た目を使わない**（ジャンルの仕組みだけを使ったオリジナル作品）
- ガチャに「そろえると特別な景品」（コンプガチャ）を入れない（景品表示法で禁止）
- API キーなどの秘密情報はリポジトリやファイルに書かない
- `Events.FORCE` は期間外のイベントを試すときだけ使い、公開前に `""` に戻す
- トレード広場では `Shop.init` を呼んでいない（広場ではショップを出さないため）。広場にいる間に保留中の購入があると、Roblox は廊下のゲームに戻ったときに再処理するので問題ない想定だが、テストで確認すること

---

## 8. 次にやると良いこと

1. 上の公開手順と ID の設定
2. Studio と公開後の実機でテスト（6章）
3. トレード広場の見た目（いまは集会所をパーツで組み立てただけ）
4. トレードのログを DataStore にも残す（いまは print のみ）
5. 音の異変を増やす、難しさの調整
