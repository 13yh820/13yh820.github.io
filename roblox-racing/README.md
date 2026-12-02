# 車育成レーシング 走行プロトタイプ

操作感を作り込むための最初のプロトタイプです。アセットは使わず、車とテストコースはスクリプトで生成します。

## Studioでの動かし方

### Rojo を使う場合(推奨)
1. Rojo をインストールし、Studio に Rojo プラグインを入れる
2. このフォルダで `rojo serve` を実行
3. Studio で新しい Baseplate を開き、Rojo プラグインから Connect
4. Play(F5)で走れます

### 手動でコピーする場合
| ファイル | 置き場所 | 種類 |
|---|---|---|
| `src/shared/*.luau` | ReplicatedStorage > Shared(Folder) | ModuleScript(ファイル名と同じ名前) |
| `src/server/*.server.luau` | ServerScriptService > Server(Folder) | Script(`Bootstrap`、`TestTrack`) |
| `src/server/*.luau`(上以外) | ServerScriptService > Server(Folder) | ModuleScript |
| `src/client/Main.client.luau` | StarterPlayer > StarterPlayerScripts > Client(Folder) | LocalScript「Main」 |
| `src/client/*.luau`(Main 以外) | 上と同じ Client フォルダ | ModuleScript |

## 初戦(オンボーディング)の流れ
1. 参加すると車に乗った状態で始まり、1.5秒後に円形コースのグリッドへ移動(4番手=最後尾)
2. カウントダウン 3・2・1・GO!。GO! の直前0.6秒以内にアクセルを踏み始めるとパーフェクトスタート(スマホは BRAKE を離す)
3. AI 3台と3周(約45秒)。先頭のAIは残り2割まではプレイヤーの少し前を走り、最終盤にペースを落とすので、最後に抜いて勝てる
4. ドリフトとニトロは、場面に合わせて1つずつヒントを出す(PC/スマホ/ゲームパッドで表示を変える)
5. 結果画面でコインをカウントアップ表示。初勝利はボーナス +500
6. 「もう一度走る」で2戦目(速度調整を弱めた通常のレース)

7. 結果画面の「ガレージへ」(初戦後は光る)からガレージへ。初回はチュートリアル: エンジン強化 → 愛車に名前 → 試走

各ステップは `AnalyticsService:LogOnboardingFunnelStepEvent` で記録しているので、Creator Dashboard でどこで離脱しているかを確認できます。
(1 車の生成 / 2 初戦カウントダウン / 3 初戦ゴール / 4 初勝利 / 5 ガレージを開いた / 6 初めての強化 / 7 名前をつけた)

## ガレージ
- 画面上部: 所持コイン、設計図(いまの車のクラス)、「レース」「ガレージ」ボタン(レース中は隠れる)
- 4パーツ(エンジン=加速、ミッション=最高速、足回り=ハンドリング、ニトロ=ニトロ)を強化。足りないときは「あと ○○」と表示
- 強化するとダイノ演出(ステータスとPIのカウントアップ)。走っている車にすぐ反映される
- 限界突破で★を上げるとパーツの上限Lvが上がる(★0=Lv10 … ★5=Lv20)
- 愛車の名前(Robloxのテキストフィルタを通す)と塗装8色。名前は車の上に表示され、他のプレイヤーにも見える
- コストの計算と支払いはすべてサーバー側(`shared/Balance` はバランス表と同じ式。全クラスでSheetの合計値と一致することを確認済み)

## データ保存
- `DataService` が DataStore(`PlayerData_v1`)に保存。60秒ごと、退出時、サーバー終了時
- セッションロックで、同じプレイヤーが別サーバーに入ったときの上書きを防ぐ
- 保存内容: コイン、ジェム、クラス別の設計図、選択中の車、所有車ごとのパーツLv・★・名前・塗装、チュートリアルの進行、レース数と勝利数
- **Studioで保存を試すには** Game Settings → Security →「Enable Studio Access to API Services」をオンにする。オフのときは保存せずに動き、ガレージに「データが保存されません」と表示する

## 操作
| | PC | ゲームパッド | スマホ |
|---|---|---|---|
| アクセル | W / ↑ | R2 | 自動 |
| ブレーキ・後退 | S / ↓ | L2 | BRAKE |
| ハンドル | A D / ← → | 左スティック | ◀ ▶ |
| ドリフト | Shift | R1 | DRIFT |
| ニトロ | Space | A | NITRO |
| リセット | R | Y | ↺ |

ドリフトはハンドルを切りながら押します。ドリフトでニトロが貯まり、1.2秒以上続けて離すとミニブーストが出ます。

## 構成
| ファイル | 役割 |
|---|---|
| `shared/CarConfig` | 物理チューニングの基準値と、バランス表のステータスから物理値への変換 |
| `shared/VehicleController` | レイキャスト式サスペンション、横グリップ、駆動、旋回補助、ドリフト、ニトロ(プレイヤーとAIで共通) |
| `shared/Courses` | コース定義、ウェイポイント、スタートグリッド、進捗(周回と順位)の計算 |
| `shared/Balance` | バランス表の計算式(強化コスト、★の上限、限界突破コスト、ステータス、PI、レース報酬) |
| `server/Bootstrap` | サーバーの入口 |
| `server/DataService` | プレイヤーデータの読み込み・保存・セッションロック |
| `server/GarageService` | ガレージの操作(強化、限界突破、名前、塗装)の検証と支払い |
| `client/GarageClient` | ガレージ画面、上部の所持コイン表示、ダイノ演出、初回チュートリアル、ショーケースのカメラ |
| `server/CarService` | 車の生成、着席、ネットワーク所有権の付与、すり抜け、サーバーからの移動、速度と瞬間移動のチェック |
| `server/CarBuilder` | 車のモデルの組み立て(プレイヤーとAIで共通) |
| `server/RaceService` | レース進行、AIの速度調整(初戦の演出)、順位、報酬、計測 |
| `server/AiDriver` | AIの運転(ウェイポイント追従と速度上限) |
| `server/TestTrack` | テストコース(円形コースとスタートライン、ジャンプ台、コーンのスラローム) |
| `client/RaceClient` | カウントダウン、パーフェクトスタート判定、順位と周回、ヒント、結果画面 |
| `client/InputController` | キーボード、ゲームパッド、タッチの入力の統合とスマホ用ボタン |
| `client/CameraController` | 追従カメラ、速度に応じた画角、先読み、ニトロ中の揺れ |
| `client/VehicleEffects` | タイヤの位置合わせ、スキッド痕、スモーク、ニトロの炎、スピード線、エンジン音 |
| `client/Hud` | 速度、ニトロゲージ、ドリフト表示、ポップアップ |
| `client/Main` | 上をつなぐ入口 |

## 調整するときに触る値(`CarConfig.Base`)
- 曲がりにくい / 曲がりすぎる: `maxYawRate`、`highSpeedSteerScale`
- 滑りやすい: `lateralGrip`
- ドリフトが決まりにくい: `driftRearGrip`(小さいほど滑る)、`driftYawBoost`
- ドリフトで回りすぎる: `maxDriftAngle`、`counterSteerAssist`
- 車体が揺れすぎる / 硬い: `springFrequency`、`dampingRatio`
- 加速や最高速の車種差: `BuildTuning` の変換式

## まだ入っていないもの
- エンジン音とタイヤ音のアセットID(`VehicleEffects` の `ENGINE_SOUND_ID` と `SKID_SOUND_ID` を入れると鳴ります)
- スリップストリーム(`VehicleController:GiveBoost()` で呼べるようにしてあります)
- 他プレイヤーの車のスモークや炎(現在はタイヤの動きのみ)
- 車の購入と乗り換え(データは複数台に対応済み。ショップ画面が未作成)
- 課金(ジェム、パス、パック)と MarketplaceService の購入処理
- 2台目以降のクラスのコース(今はDクラスの円形コースのみ)
- 複数人が同時に初戦を走ると、それぞれのAIが同じコースに重なる(本番では初戦を個別のサーバーかソロ用の場所で行う)
