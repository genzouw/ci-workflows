#!/usr/bin/env bash
#
# ワークフロー docker-image.yml の「Run smoke test」と「Check vulnerability findings」が、
# 失敗させるべきときにジョブを失敗させることを検証する。
#
# docker-image-test.yml が docker-image.yml を呼び出す自己テストは、指摘が無くスモークが
# 成功する経路しか通らない。そこで、ステップの `run:` を yq で取り出して実行する。
# trivy は、終了コードだけをまねるスタブに差し替える。
#
# 使い方:
#   bash tests/docker-image.sh

set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
workflow="$repo_root/.github/workflows/docker-image.yml"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# extract_step <ステップ名> <取り出せたことを確かめる文字列> <出力先>: ステップの run: を取り出す。
extract_step() {
  STEP_NAME="$1" yq -r \
    '.jobs["docker-image"].steps[] | select(.name == strenv(STEP_NAME)) | .run' "$workflow" > "$3"
  if ! grep -qF -- "$2" "$3"; then
    echo "docker-image.yml から run: を取り出せませんでした (ステップ名: $1)" >&2
    exit 2
  fi
}

smoke_step="$tmp/smoke-step.sh"
findings_step="$tmp/findings-step.sh"
extract_step 'Run smoke test' '"${SMOKE_SCRIPT}"' "$smoke_step"
extract_step 'Check vulnerability findings' 'trivy convert' "$findings_step"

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

# run_step <スクリプト> <環境変数の代入>...: runner の既定 (bash -e) で実行する。
run_step() {
  local script="$1"
  shift
  set +e
  out="$(cd "$tmp/workspace" && env "$@" bash -e "$script" 2>&1)"
  status=$?
  set -e
}

mkdir -p "$tmp/workspace" "$tmp/bin" "$tmp/runner"

# --- Run smoke test ---

# new_smoke <ファイル名>: 標準入力の内容を、呼び出し元のスモークのスクリプトとして置く。
new_smoke() {
  cat > "$tmp/workspace/$1"
}

# run_smoke <SMOKE_SCRIPT の値>
run_smoke() {
  run_step "$smoke_step" IMAGE=docker-image:ci SMOKE_SCRIPT="$1"
}

new_smoke ok.sh <<'SMOKE'
echo "IMAGE=$IMAGE arg=$1"
SMOKE
run_smoke ok.sh
check "スモークが成功すれば成功し、イメージ名を環境変数と第 1 引数で渡す" \
  '[ "$status" -eq 0 ]' '[ "$out" = "IMAGE=docker-image:ci arg=docker-image:ci" ]'

run_smoke missing.sh
check "smoke_script のファイルが無ければ、理由を出して失敗する" \
  '[ "$status" -ne 0 ]' '[[ "$out" == *"::error::smoke_script に指定したファイルがありません: missing.sh"* ]]'

# スクリプト自身は set -e を書かない。途中の失敗で止めるのはワークフローの役目である。
new_smoke fail-midway.sh <<'SMOKE'
echo before
false
echo after
SMOKE
run_smoke fail-midway.sh
check "スモークの途中のコマンドが失敗したら、そこで止まって失敗する" \
  '[ "$status" -ne 0 ]' '[ "$out" = before ]'

new_smoke fail-pipe.sh <<'SMOKE'
false | cat
echo after
SMOKE
run_smoke fail-pipe.sh
check "スモークのパイプの途中が失敗しても失敗する" '[ "$status" -ne 0 ]' '[ -z "$out" ]'

# --- Check vulnerability findings ---

# TRIVY_RESULT に応じた終了コードを返す。指摘ありの終了コードは、trivy と同じく
# --exit-code の値 (省略時は 0) にする。
cat > "$tmp/bin/trivy" <<'STUB'
#!/usr/bin/env bash
exit_code=0
while [ "$#" -gt 0 ]; do
  if [ "$1" = --exit-code ]; then
    exit_code="$2"
    shift
  fi
  shift
done
case "$TRIVY_RESULT" in
  clean) exit 0 ;;
  findings) exit "$exit_code" ;;
  error) exit 1 ;;
  *) echo "不明な TRIVY_RESULT: $TRIVY_RESULT" >&2; exit 99 ;;
esac
STUB
chmod +x "$tmp/bin/trivy"

summary="$tmp/summary.md"

# run_findings <TRIVY_RESULT の値> <FAIL_ON_VULN の値>
run_findings() {
  : > "$summary"
  run_step "$findings_step" PATH="$tmp/bin:$PATH" RUNNER_TEMP="$tmp/runner" \
    GITHUB_STEP_SUMMARY="$summary" TRIVY_RESULT="$1" FAIL_ON_VULN="$2"
}

for fail_on_vuln in false true; do
  run_findings clean "$fail_on_vuln"
  check "指摘が無ければ成功し、警告を出さない (fail_on_vuln: $fail_on_vuln)" \
    '[ "$status" -eq 0 ]' '[[ "$out" != *"::warning"* ]]' '[ ! -s "$summary" ]'

  run_findings error "$fail_on_vuln"
  check "trivy 自体が失敗したら失敗し、指摘があったとは報告しない (fail_on_vuln: $fail_on_vuln)" \
    '[ "$status" -eq 1 ]' '[[ "$out" != *"::warning"* ]]' '[ ! -s "$summary" ]'
done

run_findings findings false
check "指摘があっても fail_on_vuln: false なら成功し、警告とサマリーを出す" \
  '[ "$status" -eq 0 ]' '[[ "$out" == *"::warning"* ]]' \
  'grep -qF "ジョブを失敗させません" "$summary"'

run_findings findings true
check "指摘があり fail_on_vuln: true なら失敗し、警告とサマリーを出す" \
  '[ "$status" -ne 0 ]' '[[ "$out" == *"::warning"* ]]' \
  'grep -qF "このジョブは失敗します" "$summary"'

# ステップの失敗は、continue-on-error を持たないことでジョブの失敗になる。
for step in 'Run smoke test' 'Check vulnerability findings'; do
  out="$(STEP_NAME="$step" yq -r \
    '.jobs["docker-image"].steps[] | select(.name == strenv(STEP_NAME)) | has("continue-on-error")' "$workflow")"
  status=0
  check "$step には continue-on-error を付けない" '[ "$out" = false ]'
done

echo ""
if [ "$total" -eq 0 ]; then
  echo "テストを 1 件も実行していません" >&2
  exit 2
fi
echo "${total} 件中 ${failed} 件失敗"
[ "$failed" -eq 0 ]
