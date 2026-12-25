#!/usr/bin/env bash
#
# ワークフロー fallow.yml の「Detect TypeScript / JavaScript sources」の判定を、
# フィクスチャで検証する。
#
# ステップの `run:` を yq で取り出し、一時ディレクトリに作った git リポジトリで実行する。
#
# 使い方:
#   bash tests/fallow.sh

set -euo pipefail

# 取り出した run: は mapfile -d '' を使う。
if ((BASH_VERSINFO[0] < 4)); then
  echo "bash 4 以上が必要です (現在: ${BASH_VERSION})" >&2
  exit 2
fi

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
workflow="$repo_root/.github/workflows/fallow.yml"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# extract_step <ステップ名> <出力先>: ステップの run: を取り出す。
extract_step() {
  STEP_NAME="$1" yq -r \
    '.jobs.fallow.steps[] | select(.name == strenv(STEP_NAME)) | .run' "$workflow" > "$2"
  if ! grep -q 'git ls-files\|mapfile' "$2"; then
    echo "fallow.yml から run: を取り出せませんでした (ステップ名: $1)" >&2
    exit 2
  fi
}

# 実行者の git 設定 (core.quotePath・フックなど) に結果が左右されないようにする。
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null

mkdir -p "$tmp/stub-git"
printf '#!/bin/sh\necho "fatal: stub" >&2\nexit 128\n' > "$tmp/stub-git/git"
chmod +x "$tmp/stub-git/git"

repo=""
repo_seq=0

# new_repo <ファイル>...: 指定した空のファイルを追跡するリポジトリを作る。
new_repo() {
  repo_seq=$((repo_seq + 1))
  repo="$tmp/repo-$repo_seq"
  mkdir -p "$repo"
  git -C "$repo" init -q
  local path
  for path in "$@"; do
    mkdir -p "$(dirname "$repo/$path")"
    : > "$repo/$path"
  done
  git -C "$repo" add -A
}

out=""
status=0
total=0
failed=0

# check <説明> <条件>...: 条件のコマンドがすべて成功することを確かめる。
check() {
  local desc="$1" condition
  shift
  total=$((total + 1))
  for condition in "$@"; do
    if ! eval "$condition"; then
      failed=$((failed + 1))
      echo "not ok - $desc"
      echo "    満たさない条件: $condition"
      echo "    --- 出力 (終了コード: $status)"
      printf '%s\n' "$out" | sed 's/^/    /'
      return 0
    fi
  done
  echo "ok - $desc"
}

detect_script="$tmp/detect.sh"
extract_step 'Detect TypeScript / JavaScript sources' "$detect_script"

export GITHUB_OUTPUT="$tmp/output"

# run_detect [PATH の先頭に足すディレクトリ]
run_detect() {
  : > "$GITHUB_OUTPUT"
  set +e
  out="$(cd "$repo" && env PATH="${1:+$1:}$PATH" bash "$detect_script" 2>&1)"
  status=$?
  set -e
}

new_repo '日本/画面.ts' README.md
run_detect
check "非 ASCII のパスのソースを検出する" \
  '[ "$status" -eq 0 ]' '[ "$(cat "$GITHUB_OUTPUT")" = found=true ]'

new_repo README.md
run_detect
check "ソースが無ければスキップする" \
  '[ "$status" -eq 0 ]' '[ "$(cat "$GITHUB_OUTPUT")" = found=false ]'

new_repo index.ts
run_detect "$tmp/stub-git"
check "git ls-files が失敗したら、スキップせずに失敗する" \
  '[ "$status" -ne 0 ]' '[ ! -s "$GITHUB_OUTPUT" ]'

echo ""
if [ "$total" -eq 0 ]; then
  echo "テストを 1 件も実行していません" >&2
  exit 2
fi
echo "${total} 件中 ${failed} 件失敗"
[ "$failed" -eq 0 ]
