#!/usr/bin/env bash
# 異変団地を Roblox に公開する（Open Cloud の Place Publishing API を使う）
#
# 必要なもの
#   - rojo（https://github.com/rojo-rbx/rojo/releases）
#   - Creator Dashboard で作った API キー（権限: universe-places:write、対象のエクスペリエンスを追加）
#   - ユニバースID（エクスペリエンスのID）と、2つのプレイスID（廊下のゲーム / トレード広場）
#
# 使い方
#   export ROBLOX_API_KEY=...        # ← API キー（リポジトリに書かないこと）
#   export UNIVERSE_ID=...
#   export PLACE_ID_MAIN=...          # 廊下のゲーム（スタート場所）
#   export PLACE_ID_PLAZA=...         # トレード広場
#   ./tools/publish_roblox.sh          # 公開する（Published）
#   VERSION_TYPE=Saved ./tools/publish_roblox.sh   # 保存だけ（公開しない）
#
# 先に src/server/Places.luau の MAIN / PLAZA に同じプレイスIDを書いてから実行すること。
set -euo pipefail
cd "$(dirname "$0")/.."

: "${ROBLOX_API_KEY:?ROBLOX_API_KEY を設定してください}"
: "${UNIVERSE_ID:?UNIVERSE_ID を設定してください}"
: "${PLACE_ID_MAIN:?PLACE_ID_MAIN を設定してください}"
: "${PLACE_ID_PLAZA:?PLACE_ID_PLAZA を設定してください}"
VERSION_TYPE="${VERSION_TYPE:-Published}"

if grep -qE '^\s*(MAIN|PLAZA) = 0' src/server/Places.luau; then
  echo "src/server/Places.luau の MAIN / PLAZA がまだ 0 です。プレイスIDを書いてください" >&2
  exit 1
fi

mkdir -p build
rojo build default.project.json -o build/IhenDanchi.rbxl
rojo build plaza.project.json -o build/IhenDanchiPlaza.rbxl

publish() {
  local place="$1" file="$2"
  echo "公開中: place ${place} ← ${file} (${VERSION_TYPE})"
  curl --fail-with-body -sS -X POST \
    "https://apis.roblox.com/universes/v1/${UNIVERSE_ID}/places/${place}/versions?versionType=${VERSION_TYPE}" \
    -H "x-api-key: ${ROBLOX_API_KEY}" \
    -H "Content-Type: application/octet-stream" \
    --data-binary "@${file}"
  echo
}

publish "$PLACE_ID_MAIN" build/IhenDanchi.rbxl
publish "$PLACE_ID_PLAZA" build/IhenDanchiPlaza.rbxl
echo "完了しました"
