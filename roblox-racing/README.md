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
| `src/shared/CarConfig.luau` | ReplicatedStorage > Shared(Folder) | ModuleScript「CarConfig」 |
| `src/server/CarService.server.luau` | ServerScriptService | Script |
| `src/server/TestTrack.server.luau` | ServerScriptService | Script |
| `src/client/*.luau`(Main 以外) | StarterPlayer > StarterPlayerScripts > Client(Folder) | ModuleScript(ファイル名と同じ名前) |
| `src/client/Main.client.luau` | 上と同じ Client フォルダ | LocalScript「Main」 |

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
| `server/CarService` | 車の生成、着席、ネットワーク所有権の付与、スタート直後のゴースト化、速度と瞬間移動のチェック |
| `server/TestTrack` | テストコース(ドリフト用の円形コース、ジャンプ台、コーンのスラローム) |
| `client/VehicleController` | レイキャスト式サスペンション、横グリップ、駆動、旋回補助、ドリフト、ニトロ |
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
- スリップストリーム、パーフェクトスタート(`VehicleController:GiveBoost()` で呼べるようにしてあります)
- 他プレイヤーの車のスモークや炎(現在はタイヤの動きのみ)
- 選択中の車や強化後のステータスの読み込み(`CarService` の TODO。DataStore とつなぐ)
