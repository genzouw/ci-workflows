#!/usr/bin/env bash
#
# docker-image.yml の自己テストで使うスモーク。docker-image-test.yml から実行する。
#
# 使い方:
#   IMAGE=<イメージ名> bash tests/docker-image/smoke.sh <イメージ名>

set -euo pipefail

# docker-image.yml は、イメージ名を環境変数 IMAGE と第 1 引数の両方で渡す。
if [ "${IMAGE:-}" != "${1:-}" ]; then
  echo "環境変数 IMAGE (${IMAGE:-}) と第 1 引数 (${1:-}) が一致しません" >&2
  exit 1
fi

# 終了コードだけでなく出力も比べる。非 root で動くことも uid で確かめる。
expected="docker-image-test uid=65534"
actual="$(docker run --rm --network none "$IMAGE")"
if [ "$actual" != "$expected" ]; then
  echo "出力が期待値と違います (期待値: $expected / 実際: $actual)" >&2
  exit 1
fi
echo "ok - $actual"
