#!/usr/bin/env bash
#
# actionlint.yml の独自検査 (改行を含むファイル名の拒否、`uses:` の SHA ピン留めの強制、
# pull_request_target の禁止、timeout-minutes の欠落の検出) を
# フィクスチャで検証する。
#
# ワークフローの `run:` を yq で取り出し、一時ディレクトリに作ったフィクスチャで
# そのまま実行して、終了コードと検出位置 (パス:行) を期待値と突き合わせる。スクリプトを
# 複製せずワークフローから取り出すのは、テスト対象と実物がずれないようにするため。
#
# フィクスチャはこのスクリプトが実行時に生成する。`.github/` 配下に置くと、
# 本リポジトリの actionlint.yml がフィクスチャ自体を違反として検出するため。
#
# 使い方:
#   bash tests/actionlint.sh

set -euo pipefail

# 取り出した run: は mapfile -d '' を使う。
if ((BASH_VERSINFO[0] < 4 || (BASH_VERSINFO[0] == 4 && BASH_VERSINFO[1] < 4))); then
  echo "bash 4.4 以上が必要です (現在: ${BASH_VERSION})" >&2
  exit 2
fi

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
workflow="$repo_root/.github/workflows/actionlint.yml"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# extract <ステップ名> <出力先>: actionlint.yml からステップの run: を取り出す。
extract() {
  STEP_NAME="$1" yq -r \
    '.jobs.actionlint.steps[] | select(.name == strenv(STEP_NAME)) | .run' "$workflow" > "$2"
  if ! grep -q 'set -euo pipefail' "$2"; then
    echo "actionlint.yml から run: を取り出せませんでした (ステップ名: $1)" >&2
    exit 2
  fi
}

sha_step="$tmp/reject-non-sha.sh"
# shellcheck disable=SC2016 # ステップ名に含まれるバッククォートは文字列のまま渡す。
extract 'Reject non-SHA action references in `uses:`' "$sha_step"
prt_step="$tmp/reject-pull-request-target.sh"
extract 'Reject pull_request_target' "$prt_step"
timeout_step="$tmp/check-timeout-minutes.sh"
extract 'Check timeout-minutes' "$timeout_step"
newline_step="$tmp/reject-newlines.sh"
extract 'Reject newlines in file names' "$newline_step"

# 検査は書式だけを見るため、実在しない SHA とダイジェストでよい。
sha="$(printf '%040d' 0)"
upper_sha="$(printf 'ABCDEF0123%.0s' 1 2 3 4)"
digest="sha256:$(printf '%064d' 0)"
upper_digest="sha256:$(printf 'ABCDEF0123456789%.0s' 1 2 3 4)"
short_digest="sha256:$(printf '%063d' 0)"

# --- フィクスチャ ---------------------------------------------------------

fixture=""
fixture_seq=0

# new_fixture: 空のフィクスチャを作り、そのパスを fixture に入れる。
new_fixture() {
  fixture_seq=$((fixture_seq + 1))
  fixture="$tmp/fixture-$fixture_seq"
  mkdir -p "$fixture/.github/workflows"
}

# put <パス>: 標準入力の内容をフィクスチャのファイルに書く。
put() {
  mkdir -p "$(dirname "$fixture/$1")"
  cat > "$fixture/$1"
}

# put_steps <パス>: 標準入力をステップの並びとして、ジョブ 1 つのワークフローを書く。
# 最初のステップは 6 行目になる。
put_steps() {
  {
    printf 'on: push\njobs:\n  build:\n    runs-on: ubuntu-latest\n    steps:\n'
    cat
  } | put "$1"
}

# --- 実行と照合 -----------------------------------------------------------

out=""
status=0
run_path="$PATH"
total=0
failed=0

# run_step <スクリプト>: フィクスチャで run: を実行し、out と status に結果を入れる。
run_step() {
  set +e
  # run: は mktemp で作ったファイルを消さない (ランナーは使い捨てのため)。
  # TMPDIR を $tmp に向けて、このスクリプトの trap でまとめて消す。
  out="$(cd "$fixture" && PATH="$run_path" TMPDIR="$tmp" bash "$1" 2>&1)"
  status=$?
  set -e
}

# 出力から検出位置を「パス:行」の形で取り出す。
hits() {
  printf '%s\n' "$out" | grep -oE '^\.github/[^:]+:[0-9]+' | LC_ALL=C sort || true
}

report() {
  total=$((total + 1))
  if [ "$1" = ok ]; then
    echo "ok - $2"
  else
    failed=$((failed + 1))
    echo "not ok - $2"
    shift 2
    printf '    %s\n' "$@"
    echo "    --- 出力 (終了コード: $status)"
    printf '%s\n' "$out" | sed 's/^/    /'
  fi
}

# expect <説明> <期待する終了コード> [期待する検出位置 ...]
expect() {
  local desc="$1" want_status="$2" want got
  shift 2
  want="$(printf '%s\n' "$@" | sed '/^$/d' | LC_ALL=C sort)"
  got="$(hits)"
  if [ "$status" -eq "$want_status" ] && [ "$got" = "$want" ]; then
    report ok "$desc"
  else
    report ng "$desc" "期待する終了コード: $want_status" "--- 期待する検出位置" "$want" "--- 実際の検出位置" "$got"
  fi
}

# expect_abort <説明>: 異常終了し、「違反なし」とも報告していないこと。
expect_abort() {
  if [ "$status" -ne 0 ] && [[ "$out" != *"✅"* ]]; then
    report ok "$1"
  else
    report ng "$1" "非ゼロの終了コードで、違反なしの報告が無いことを期待"
  fi
}

# --- Reject pull_request_target --------------------------------------------

# on: の書き方ごとに、pull_request_target を検出すること。
new_fixture
put .github/workflows/ci.yml <<'EOF'
on: pull_request_target
EOF
run_step "$prt_step"
expect "pull_request_target: 文字列 (on: pull_request_target)" 1 .github/workflows/ci.yml:1

new_fixture
put .github/workflows/ci.yml <<'EOF'
on:
  pull_request_target
EOF
run_step "$prt_step"
expect "pull_request_target: 次の行に書いた文字列" 1 .github/workflows/ci.yml:2

new_fixture
put .github/workflows/ci.yml <<'EOF'
on:
  - pull_request_target
EOF
run_step "$prt_step"
expect "pull_request_target: ブロック形式の配列" 1 .github/workflows/ci.yml:2

new_fixture
put .github/workflows/ci.yml <<'EOF'
on: { pull_request_target: { types: [opened] } }
EOF
run_step "$prt_step"
expect "pull_request_target: フロー形式のマップ" 1 .github/workflows/ci.yml:1

new_fixture
put .github/workflows/ci.yml <<'EOF'
on:
  pull_request_target:
    types: [opened]
EOF
run_step "$prt_step"
expect "pull_request_target: ブロック形式のマップ" 1 .github/workflows/ci.yml:2

new_fixture
put .github/workflows/ci.yml <<'EOF'
on: [push, pull_request_target]
EOF
run_step "$prt_step"
expect "pull_request_target: フロー形式の配列" 1 .github/workflows/ci.yml:1

new_fixture
put .github/workflows/ci.yml <<'EOF'
"on":
  "pull_request_target": {}
EOF
run_step "$prt_step"
expect "pull_request_target: クオートしたキー" 1 .github/workflows/ci.yml:2

# エイリアスは展開してから判定する。展開しないと on: の型が取れず素通りする。
new_fixture
put .github/workflows/ci.yml <<'EOF'
name: &trigger pull_request_target
on: *trigger
EOF
run_step "$prt_step"
expect "pull_request_target: エイリアス (on: *trigger)" 1 .github/workflows/ci.yml:2

new_fixture
put .github/workflows/ci.yaml <<'EOF'
on: pull_request_target
EOF
run_step "$prt_step"
expect "pull_request_target: 拡張子 .yaml のワークフロー" 1 .github/workflows/ci.yaml:1

# on: のキー以外に現れる文字列は検出しない。composite action は走査対象外。
new_fixture
put .github/workflows/ci.yml <<'EOF'
# pull_request_target はコメントに書いただけ
on:
  push:
    branches: [pull_request_target]
  pull_request:
jobs:
  pull_request_target:
    name: pull_request_target
    runs-on: ubuntu-latest
    steps:
      - run: |
          echo "on: pull_request_target"
EOF
put .github/actions/setup/action.yml <<'EOF'
on: pull_request_target
runs:
  using: composite
  steps: []
EOF
run_step "$prt_step"
expect "pull_request_target: on: のキー以外の文字列と composite action は検出しない" 0

new_fixture
put .github/workflows/ci.yml <<'EOF'
on: [push
EOF
run_step "$prt_step"
expect_abort "pull_request_target: YAML として読めないワークフローがあれば失敗する"

# 起点のディレクトリがシンボリックリンクでも、リンク先を走査すること。
new_fixture
rmdir "$fixture/.github/workflows"
put shared/ci.yml <<'EOF'
on: pull_request_target
EOF
ln -s ../shared "$fixture/.github/workflows"
run_step "$prt_step"
expect "pull_request_target: .github/workflows がシンボリックリンク" 1 .github/workflows/ci.yml:1

# --- Reject non-SHA action references in `uses:` --------------------------

# uses: の書き方ごとに、SHA で固定されていない参照を検出すること。
new_fixture
put_steps .github/workflows/ci.yml <<'EOF'
      - uses: actions/checkout@v4
EOF
run_step "$sha_step"
expect "uses: ブロック形式のステップ" 1 .github/workflows/ci.yml:6

new_fixture
put_steps .github/workflows/ci.yml <<'EOF'
      - { name: flow, uses: actions/checkout@v4 }
EOF
run_step "$sha_step"
expect "uses: フロー形式のステップ" 1 .github/workflows/ci.yml:6

new_fixture
put_steps .github/workflows/ci.yml <<'EOF'
      - parallel:
          - uses: actions/checkout@v4
EOF
run_step "$sha_step"
expect "uses: parallel: グループ内のステップ" 1 .github/workflows/ci.yml:7

new_fixture
put_steps .github/workflows/ci.yml <<'EOF'
      - uses: >-
          actions/setup-node@v4
EOF
run_step "$sha_step"
expect "uses: 折り返しスカラー (uses: >-)" 1 .github/workflows/ci.yml:6

new_fixture
put_steps .github/workflows/ci.yml <<'EOF'
      - uses:
          actions/cache@v4
EOF
run_step "$sha_step"
expect "uses: 値を次の行に書く形式" 1 .github/workflows/ci.yml:7

new_fixture
put_steps .github/workflows/ci.yml <<'EOF'
      - "uses": "actions/checkout@main"
EOF
run_step "$sha_step"
expect "uses: クオートしたキーと値" 1 .github/workflows/ci.yml:6

new_fixture
put_steps .github/workflows/ci.yml <<'EOF'
      - uses: actions/checkout
EOF
run_step "$sha_step"
expect "uses: ref の無い参照" 1 .github/workflows/ci.yml:6

new_fixture
put_steps .github/workflows/ci.yml <<EOF
      - uses: docker://alpine:latest
      - uses: docker://alpine@${upper_digest}
      - uses: docker://alpine@${short_digest}
EOF
run_step "$sha_step"
expect "uses: タグだけ・形式の誤ったダイジェストの docker:// 参照" 1 \
  .github/workflows/ci.yml:6 .github/workflows/ci.yml:7 .github/workflows/ci.yml:8

new_fixture
put .github/workflows/ci.yml <<'EOF'
on: push
jobs:
  call:
    uses: owner/repo/.github/workflows/ci.yml@main
EOF
run_step "$sha_step"
expect "uses: ジョブ単位の reusable workflow の呼び出し" 1 .github/workflows/ci.yml:4

new_fixture
put_steps .github/workflows/ci.yml <<'EOF'
      - run: echo ok
EOF
put .github/actions/setup/action.yml <<'EOF'
name: setup
runs:
  using: composite
  steps:
    - uses: actions/checkout@v4
EOF
run_step "$sha_step"
expect "uses: composite action のステップ" 1 .github/actions/setup/action.yml:5

# エイリアスは展開してから判定する。
new_fixture
put .github/workflows/ci.yml <<'EOF'
on: push
env:
  CHECKOUT: &checkout actions/checkout@v4
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: *checkout
EOF
run_step "$sha_step"
expect "uses: エイリアス (uses: *checkout)" 1 .github/workflows/ci.yml:8

new_fixture
put_steps ".github/workflows/with space.yaml" <<'EOF'
      - uses: actions/checkout@v4
EOF
run_step "$sha_step"
expect "uses: 空白を含むファイル名・拡張子 .yaml" 1 ".github/workflows/with space.yaml:6"

# SHA・ダイジェストで固定した参照と、同じリポジトリを指す参照は検出しない。
new_fixture
put .github/workflows/ci.yml <<EOF
on: push
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      # uses: actions/checkout@v4 (コメント)
      - uses: actions/checkout@${sha} # v4
        with:
          uses: not-an-action@v1
      - { name: flow, uses: "actions/cache@${sha}" }
      - uses: >-
          actions/setup-node@${sha}
      - uses: actions/setup-python@${upper_sha}
      - uses: ./.github/actions/setup
      - uses: \$/.github/actions/setup
      - uses: docker://alpine@${digest}
      - uses: docker://alpine:3.20@${digest}
      - run: |
          echo "uses: actions/checkout@v4"
  call:
    uses: owner/repo/.github/workflows/ci.yml@${sha}
  local:
    uses: ./.github/workflows/reusable.yml
EOF
put .github/actions/setup/action.yml <<EOF
name: setup
runs:
  using: composite
  steps:
    - uses: actions/checkout@${sha}
EOF
run_step "$sha_step"
expect "uses: 固定済みの参照・ローカル参照・run: やコメント中の文字列・with: のキーは検出しない" 0

# 起点のディレクトリがシンボリックリンクでも、リンク先を走査すること。
new_fixture
put_steps .github/workflows/ci.yml <<'EOF'
      - run: echo ok
EOF
put shared/setup/action.yml <<'EOF'
name: setup
runs:
  using: composite
  steps:
    - uses: actions/checkout@v4
EOF
ln -s ../shared "$fixture/.github/actions"
run_step "$sha_step"
expect "uses: .github/actions がシンボリックリンク" 1 .github/actions/setup/action.yml:5

# 呼び出し元の多くは composite action を持たない。
new_fixture
put_steps .github/workflows/ci.yml <<EOF
      - uses: actions/checkout@${sha}
EOF
run_step "$sha_step"
expect "uses: .github/actions が無いリポジトリでも成功する" 0

new_fixture
put_steps .github/workflows/ci.yml <<EOF
      - uses: actions/checkout@${sha}
EOF
put .github/actions/broken/action.yml <<'EOF'
runs: [
EOF
run_step "$sha_step"
expect_abort "uses: YAML として読めない composite action があれば失敗する"

# --- Check timeout-minutes ----------------------------------------------------

# 検証用のワークフロー: timeout-minutes の無いジョブは require で失敗し、付けると成功する。
new_fixture
put .github/workflows/ci.yml <<'EOF'
on: push
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - run: 'true'
EOF
REQUIRE_TIMEOUT_MINUTES=true run_step "$timeout_step"
expect "timeout-minutes: 無いジョブは require で失敗する" 1 .github/workflows/ci.yml:3
REQUIRE_TIMEOUT_MINUTES=false run_step "$timeout_step"
expect "timeout-minutes: require でなければ報告のみ" 0 .github/workflows/ci.yml:3
REQUIRE_TIMEOUT_MINUTES='' run_step "$timeout_step"
expect "timeout-minutes: 入力が空でも報告のみ" 0 .github/workflows/ci.yml:3

new_fixture
put .github/workflows/ci.yml <<'EOF'
on: push
jobs:
  build:
    runs-on: ubuntu-latest
    timeout-minutes: 10
    steps:
      - run: 'true'
EOF
REQUIRE_TIMEOUT_MINUTES=true run_step "$timeout_step"
expect "timeout-minutes: 付けると成功する" 0

new_fixture
put .github/workflows/ci.yaml <<EOF
on: push
jobs:
  call:
    uses: owner/repo/.github/workflows/ci.yml@${sha}
  step-only:
    runs-on: ubuntu-latest
    steps:
      - run: 'true'
        timeout-minutes: 5
  empty:
    runs-on: ubuntu-latest
    timeout-minutes:
    steps:
      - run: 'true'
EOF
REQUIRE_TIMEOUT_MINUTES=true run_step "$timeout_step"
expect "timeout-minutes: uses は対象外、ステップ指定と空の値は違反、.yaml も走査" 1 \
  .github/workflows/ci.yaml:5 .github/workflows/ci.yaml:10

# --- Reject newlines in file names ------------------------------------------

# パスの後半がワークフローコマンドになる名前を、ログに出さずに拒否すること。
# expect_newline_rejected <説明>
expect_newline_rejected() {
  run_step "$newline_step"
  if [ "$status" -eq 1 ] && [[ "$out" == *"改行を含むファイル名"* && "$out" != *injected* ]]; then
    report ok "$1"
  else
    report ng "$1" "終了コード 1 で、理由を出し、ファイル名を出さないことを期待"
  fi
}

for newline in $'\n' $'\r'; do
  for path in \
    ".github/workflows/x${newline}::warning::injected.yml" \
    ".github/workflows/x${newline}::warning::injected.yaml" \
    ".github/actions/x${newline}::warning::injected/action.yml"; do
    new_fixture
    put "$path" <<< 'on: push'
    expect_newline_rejected "改行: ${path@Q} を拒否する"
  done

  new_fixture
  put shared.txt <<< 'on: push'
  ln -s ../../shared.txt "$fixture/.github/workflows/x${newline}::warning::injected.yml"
  expect_newline_rejected "改行: シンボリックリンクの名前 (${newline@Q}) を拒否する"
done

new_fixture
put ".github/workflows/with space.yml" <<< 'on: push'
put .github/actions/setup/action.yml <<< 'runs: {}'
run_step "$newline_step"
expect "改行: 改行の無いファイル名は拒否しない" 0

new_fixture
rmdir "$fixture/.github/workflows"
run_step "$newline_step"
expect_abort "改行: 列挙に失敗したら失敗する"

# パスを出力するステップより後にあると、拒否する前にファイル名がログに出る。
# 先頭は checkout なので、その直後にあることを確かめる。
out="$(yq -r '.jobs.actionlint.steps[1] | .name + "|" + ((has("if") or has("continue-on-error")) | tostring)' "$workflow")"
status=0
if [ "$out" = 'Reject newlines in file names|false' ]; then
  report ok "改行: checkout の直後に、無条件で実行する"
else
  report ng "改行: checkout の直後に、無条件で実行する" "2 番目のステップであり、if と continue-on-error が無いことを期待"
fi

# --- yq の異常終了を「違反なし」にしない ------------------------------------

mkdir -p "$tmp/stub-yq"
printf '#!/bin/sh\nexit 2\n' > "$tmp/stub-yq/yq"
chmod +x "$tmp/stub-yq/yq"
saved_path="$run_path"
run_path="$tmp/stub-yq:$saved_path"
new_fixture
put_steps .github/workflows/ci.yml <<'EOF'
      - uses: actions/checkout@v4
EOF
run_step "$sha_step"
expect_abort "uses: yq が異常終了したら失敗する"
run_step "$prt_step"
expect_abort "pull_request_target: yq が異常終了したら失敗する"
run_step "$timeout_step"
expect_abort "timeout-minutes: yq が異常終了したら失敗する"
run_path="$saved_path"

echo ""
echo "${total} 件中 ${failed} 件失敗"
[ "$failed" -eq 0 ]
