#!/usr/bin/env bash
#
# templates/ の正本が、本リポジトリの reusable workflow と食い違っていないかを検証する。
#
# 使い方:
#   bash tests/templates.sh

set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

failed=0
ng() {
  echo "not ok - $1" >&2
  failed=$((failed + 1))
}

# permissions_of <ファイル>: ワークフローとジョブの permissions を「名前=値」で並べる。
permissions_of() {
  yq -r '(.permissions, .jobs[].permissions) | select(tag == "!!map") | to_entries | .[] | .key + "=" + .value' "$1" | LC_ALL=C sort -u
}

reusable=0
for workflow in .github/workflows/*.yml; do
  # yq の失敗を「workflow_call を持たない」と扱わないように、代入で受ける。
  callable="$(yq -r '.on | (tag == "!!map" and has("workflow_call"))' "$workflow")"
  [ "$callable" = true ] || continue
  reusable=$((reusable + 1))
  name="$(basename "$workflow" .yml)"
  stub="templates/stubs/$name.yml"
  if [ ! -f "$stub" ]; then
    ng "$name: 雛形 $stub がありません"
    continue
  fi
  uses="$(NAME="$name" yq -r '.jobs[strenv(NAME)].uses' "$stub")"
  [ "$uses" = "genzouw/ci-workflows/.github/workflows/$name.yml@<full-commit-SHA>" ] ||
    ng "$name: uses が想定と違います: $uses"
  # 呼び出し元の権限が足りないと startup_failure になる。
  required="$(permissions_of "$workflow")"
  granted="$(permissions_of "$stub")"
  missing="$(LC_ALL=C comm -23 <(printf '%s\n' "$required") <(printf '%s\n' "$granted"))"
  [ -z "$missing" ] || ng "$name: 雛形の permissions が足りません: ${missing//$'\n'/ }"
done
[ "$reusable" -gt 0 ] || ng "reusable workflow を 1 件も見つけられませんでした"

for stub in templates/stubs/*.yml; do
  [ -f ".github/workflows/$(basename "$stub")" ] || ng "$stub: 対応する reusable workflow がありません"
done

# 違反 PR を自動で閉じる仕組みは無いので、あるかのような記述を正本に入れない。
common=templates/AGENTS.common.md
if [ ! -s "$common" ]; then
  ng "$common がありません"
elif grep -nE '自動(的に|で)クローズ|問答無用' "$common" >&2; then
  ng "$common に、実在しない自動クローズの記述があります"
fi

if [ "$failed" -ne 0 ]; then
  echo "${failed} 件失敗" >&2
  exit 1
fi
echo "ok - templates (reusable workflow ${reusable} 件)"
