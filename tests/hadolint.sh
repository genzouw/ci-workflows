#!/usr/bin/env bash
#
# ワークフロー hadolint.yml の「List Dockerfiles」と「Run hadolint」が検査の対象にする
# ファイルを、フィクスチャで検証する。
#
# ステップの `run:` を yq で取り出し、一時ディレクトリに作った git リポジトリで順に実行する。
# hadolint は、渡されたファイル名を記録するスタブに差し替える。
#
# 使い方:
#   bash tests/hadolint.sh

set -euo pipefail

# 取り出した run: は mapfile -d '' を使う。
if ((BASH_VERSINFO[0] < 4)); then
  echo "bash 4 以上が必要です (現在: ${BASH_VERSION})" >&2
  exit 2
fi

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
workflow="$repo_root/.github/workflows/hadolint.yml"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# extract_step <ステップ名> <出力先>: ステップの run: を取り出す。
extract_step() {
  STEP_NAME="$1" yq -r \
    '.jobs.hadolint.steps[] | select(.name == strenv(STEP_NAME)) | .run' "$workflow" > "$2"
  if ! grep -q 'git ls-files\|mapfile' "$2"; then
    echo "hadolint.yml から run: を取り出せませんでした (ステップ名: $1)" >&2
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

list_script="$tmp/list.sh"
lint_script="$tmp/lint.sh"
extract_step 'List Dockerfiles' "$list_script"
extract_step 'Run hadolint' "$lint_script"

export RUNNER_TEMP="$tmp/runner"
mkdir -p "$RUNNER_TEMP"
lint_log="$tmp/hadolint.log"
printf '#!/bin/sh\nprintf "%%s\\n" "$@" >> "%s"\n' "$lint_log" > "$RUNNER_TEMP/hadolint"
chmod +x "$RUNNER_TEMP/hadolint"

# run_step <スクリプト> [PATH の先頭に足すディレクトリ]: runner の既定 (bash -e) で実行する。
run_step() {
  set +e
  out="$(cd "$repo" && env PATH="${2:+$2:}$PATH" bash -e "$1" 2>&1)"
  status=$?
  set -e
}

run_list() {
  rm -f "$RUNNER_TEMP/dockerfiles" "$lint_log"
  : > "$lint_log"
  run_step "$list_script" "$@"
}

new_repo Dockerfile '日本/Dockerfile' 'app/Dockerfile.dev' README.md
run_list
check "列挙が成功する" '[ "$status" -eq 0 ]'
run_step "$lint_script"
check "非 ASCII のパスを含む Dockerfile をそのまま hadolint に渡す" \
  '[ "$status" -eq 0 ]' \
  '[ "$(cat "$lint_log")" = "$(printf "%s\n" Dockerfile app/Dockerfile.dev "日本/Dockerfile")" ]'

new_repo README.md
run_list
run_step "$lint_script"
check "Dockerfile が無ければスキップする" \
  '[ "$status" -eq 0 ]' '[[ "$out" == *"スキップします"* ]]' '[ ! -s "$lint_log" ]'

new_repo Dockerfile
run_list "$tmp/stub-git"
check "git ls-files が失敗したら List Dockerfiles が失敗する" '[ "$status" -ne 0 ]'

for newline in $'\n' $'\r'; do
  new_repo "x${newline}::warning::injected/Dockerfile"
  run_list
  check "改行 (${newline@Q}) を含むパスは、ファイル名を出さずに List Dockerfiles で拒否する" \
    '[ "$status" -ne 0 ]' '[[ "$out" == *"改行を含むファイル名"* ]]' '[[ "$out" != *injected* ]]'
done

# 列挙の失敗と拒否は、List Dockerfiles が continue-on-error を持たないことで job の失敗になる。
out="$(yq -r '.jobs.hadolint.steps[] | select(.name == "List Dockerfiles") | has("continue-on-error")' "$workflow")"
status=0
check "List Dockerfiles には continue-on-error を付けない" '[ "$out" = false ]'

echo ""
if [ "$total" -eq 0 ]; then
  echo "テストを 1 件も実行していません" >&2
  exit 2
fi
echo "${total} 件中 ${failed} 件失敗"
[ "$failed" -eq 0 ]
