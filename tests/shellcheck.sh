#!/usr/bin/env bash
#
# ワークフロー shellcheck.yml の「Run shellcheck」と「Run shellcheck on composite action
# `run:` blocks」が検査の対象にするファイルを、フィクスチャで検証する。
#
# ステップの `run:` を yq で取り出し、一時ディレクトリに作った git リポジトリでそのまま
# 実行して、shellcheck に渡したファイルと終了コードを期待値と突き合わせる。shellcheck は
# 実物を使う (warning で job が落ちることまで確かめるため)。PATH の先頭に、渡された
# ファイル名を記録してから実物を呼ぶラッパーを置く。
#
# 使い方:
#   bash tests/shellcheck.sh

set -euo pipefail

# 取り出した run: は ${var,,} と read -d '' を使う。
if ((BASH_VERSINFO[0] < 4)); then
  echo "bash 4 以上が必要です (現在: ${BASH_VERSION})" >&2
  exit 2
fi

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
workflow="$repo_root/.github/workflows/shellcheck.yml"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# extract_step <ステップ名> <出力先>: ステップの run: を取り出す。
extract_step() {
  STEP_NAME="$1" yq -r \
    '.jobs.shellcheck.steps[] | select(.name == strenv(STEP_NAME)) | .run' "$workflow" > "$2"
  if ! grep -q 'set -euo pipefail' "$2"; then
    echo "shellcheck.yml から run: を取り出せませんでした (ステップ名: $1)" >&2
    exit 2
  fi
}

files_script="$tmp/run-shellcheck.sh"
actions_script="$tmp/run-shellcheck-actions.sh"
extract_step 'Run shellcheck' "$files_script"
extract_step 'Run shellcheck on composite action `run:` blocks' "$actions_script"
# run_step が実行するステップ。
script="$files_script"

if ! real_shellcheck="$(command -v shellcheck)"; then
  echo "shellcheck が見つかりません" >&2
  exit 2
fi
"$real_shellcheck" --version

# 実行者の git 設定 (core.quotePath・フック・既定ブランチ名など) に結果が左右されないようにする。
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null

# 実物の前に置くラッパー。検査するファイル (-- より後の引数と、- で始まらない引数) を
# 1 行ずつ記録してから実物を呼ぶ。実物は、ラッパーを置く前の PATH で呼ぶ。mise などの
# shim は PATH から実体を引き直すため、ラッパーが先頭にあると呼び出しが循環する。
sc_log="$tmp/shellcheck.log"
mkdir -p "$tmp/stub"
cat > "$tmp/stub/shellcheck" << EOF
#!/usr/bin/env bash
files=0
for arg in "\$@"; do
  if [ "\$files" -eq 0 ] && [ "\$arg" = -- ]; then
    files=1
  elif [ "\$files" -eq 1 ] || [ "\${arg#-}" = "\$arg" ]; then
    printf '%s\n' "\$arg" >> "$sc_log"
  fi
done
PATH="$PATH" exec "$real_shellcheck" "\$@"
EOF
chmod +x "$tmp/stub/shellcheck"

# --- フィクスチャ ---------------------------------------------------------

repo=""
repo_seq=0

new_repo() {
  repo_seq=$((repo_seq + 1))
  repo="$tmp/repo-$repo_seq"
  mkdir -p "$repo"
  git -C "$repo" init -q
}

# put <パス>: 標準入力の内容をファイルに書く。
put() {
  mkdir -p "$(dirname "$repo/$1")"
  cat > "$repo/$1"
}

# 対象は追跡ファイルだけなので、インデックスに載せる (コミットは不要)。
track() {
  git -C "$repo" add -A
}

# 指摘の無い bash スクリプト。
put_clean() {
  put "$1" << 'EOF'
#!/usr/bin/env bash
echo "ok"
EOF
}

# SC2034 (warning: 変数が未使用) を含む bash スクリプト。
put_warning() {
  put "$1" << 'EOF'
#!/usr/bin/env bash
unused=1
EOF
}

# --- 実行と照合 -----------------------------------------------------------

out=""
status=0
total=0
failed=0

run_step() {
  : > "$sc_log"
  set +e
  out="$(cd "$repo" && env PATH="$tmp/stub:$PATH" bash "$script" 2>&1)"
  status=$?
  set -e
}

report() {
  total=$((total + 1))
  if [ "$1" = ok ]; then
    echo "ok - $2"
  else
    failed=$((failed + 1))
    echo "not ok - $2"
    echo "    $3"
    echo "    --- shellcheck に渡したファイル"
    sed 's/^/    /' "$sc_log"
    echo "    --- 出力 (終了コード: $status)"
    printf '%s\n' "$out" | sed 's/^/    /'
  fi
}

# expect_lint <説明> <期待する終了コード> <ファイル>...: 指定したファイルだけを
# (パスのバイト順に 1 回ずつ) shellcheck に渡し、その終了コードで終わること。
expect_lint() {
  local desc="$1" want_status="$2"
  shift 2
  run_step
  local want
  want="$(printf '%s\n' "$@")"
  if [ "$status" -eq "$want_status" ] && [ "$(cat "$sc_log")" = "$want" ] \
    && [[ "$out" != *"スキップします"* ]]; then
    report ok "$desc"
  else
    report ng "$desc" "期待: 終了コード ${want_status} で、次のファイルだけを検査: $*"
  fi
}

# expect_skip <説明>: shellcheck にファイルを渡さず、スキップして成功すること。
expect_skip() {
  run_step
  if [ "$status" -eq 0 ] && [ ! -s "$sc_log" ] && [[ "$out" == *"スキップします"* ]]; then
    report ok "$1"
  else
    report ng "$1" "期待: ファイルを検査せずにスキップ"
  fi
}

# expect_fail <説明>: shellcheck にファイルを渡さず、スキップもせず、失敗で終わること。
expect_fail() {
  run_step
  if [ "$status" -ne 0 ] && [ ! -s "$sc_log" ] && [[ "$out" != *"スキップします"* ]]; then
    report ok "$1"
  else
    report ng "$1" "期待: ファイルを検査せずに失敗"
  fi
}

# expect_output <説明> <文字列>: 直前の実行の出力にその文字列を含むこと。
expect_output() {
  if [[ "$out" == *"$2"* ]]; then
    report ok "$1"
  else
    report ng "$1" "期待: 出力に「$2」を含む"
  fi
}

# --- 拡張子の無いスクリプト ---
new_repo
put_warning bin/tool
track
expect_lint "拡張子の無い bash スクリプトだけでも検査し、warning があれば失敗する" 1 bin/tool

new_repo
put_clean bin/tool
track
expect_lint "拡張子の無い bash スクリプトに指摘が無ければ成功する" 0 bin/tool

new_repo
printf '#!/bin/sh\necho "ok"\n' | put bin/a-sh
printf '#! /bin/bash -eu\necho "ok"\n' | put bin/b-bash-space
printf '#!/usr/bin/env -S bash -e\necho "ok"\n' | put bin/c-env-s
printf '#!/bin/dash\necho "ok"\n' | put bin/d-dash
printf '#!/bin/ksh\necho "ok"\n' | put bin/e-ksh
printf '#!/usr/local/bin/bash\necho "ok"\n' | put bin/f-local-bash
track
expect_lint "sh / bash / dash / ksh のシバンの書き方の違いを受け付ける" 0 \
  bin/a-sh bin/b-bash-space bin/c-env-s bin/d-dash bin/e-ksh bin/f-local-bash

# --- 対象にしないファイル ---
# どれも shellcheck に渡すと失敗する内容にして、誤って渡したときに気づけるようにする。
new_repo
printf '#!/usr/bin/env python3\ndef main():\n    print("ok")\n' | put bin/py
printf '#!/bin/zsh\nrepeat 3 print ok\n' | put bin/zsh-script
printf '#!/usr/bin/env node\nconst a = () => 1;\n' | put bin/js
printf '#!/usr/bin/env bashdb\nunused=1\n' | put bin/not-bash
# 1 行目が sh のシバンでも、先頭 8000 バイト以内に NUL を含むファイルはバイナリとして扱う。
printf '#!/bin/sh\nunused=1\n\000\001\002' | put dist/installer
printf '\177ELF\002\001\001\000\000\000' | put dist/binary
# シバンが 2 行目以降にあるもの (Markdown のコード例など)。
printf '# 使い方\n\n#!/usr/bin/env bash\nunused=1\n' | put docs/usage
track
put_warning bin/untracked
expect_skip "他の言語のシバン・バイナリ・2 行目以降のシバン・追跡していないファイルは対象にしない"
expect_output "スキップするときはシバンでも探したことを出す" "1 行目が sh / bash / dash / ksh のシバン"

new_repo
put_warning vendor/pkg/tool
put_warning lib/Vendor/tool
put_warning web/node_modules/pkg/cli
put_warning vendor/pkg/tool.sh
track
expect_skip "vendor / node_modules 配下は、拡張子の有無も大文字小文字も問わず対象にしない"

new_repo
put README.md << 'EOF'
# fixture
EOF
track
expect_skip "シェルスクリプトが 1 つも無ければスキップする"

# --- 拡張子で決まる対象 ---
new_repo
put_clean lib/a.sh
printf 'echo "ok"\n' | put lib/b.bash
track
expect_lint ".sh と .bash はシバンの有無に関係なく対象にし、重複させない" 0 lib/a.sh lib/b.bash

new_repo
put_clean bin/tool
ln -s tool "$repo/bin/link"
track
expect_lint "シバンで決まる対象はシンボリックリンクを除き、リンク先だけを検査する" 0 bin/tool

new_repo
put_clean 'bin/my tool'
put_clean 'scripts/ツール.sh'
put_clean '-dash.sh'
track
expect_lint "空白・非 ASCII を含むパスと、- で始まるパスをそのまま渡す" 0 \
  '-dash.sh' 'bin/my tool' 'scripts/ツール.sh'

# --- 失敗で終わるべき経路 ---
# 列挙に使う git コマンドが失敗したとき、対象なしと見なして「スキップ」で正常終了しないこと。
# git のスタブは指定したサブコマンドだけを失敗させ、ほかは本物へ渡す。
real_git="$(command -v git)"
for subcommand in ls-files grep; do
  new_repo
  put_warning bin/tool
  track
  cat > "$tmp/stub/git" << EOF
#!/bin/sh
if [ "\$1" = $subcommand ]; then
  echo "fatal: stub" >&2
  exit 128
fi
exec "$real_git" "\$@"
EOF
  chmod +x "$tmp/stub/git"
  expect_fail "git ${subcommand} が失敗したらスキップせずに失敗する"
  rm "$tmp/stub/git"
done

# パスの後半がワークフローコマンドになる名前を、ログに出さずに拒否すること。
# expect_rejected_newline <説明>: 直前に作ったリポジトリでステップが拒否すること。
expect_rejected_newline() {
  expect_fail "$1"
  expect_output "$1 (理由を出す)" "改行を含むファイル名"
  if [[ "$out" == *injected* ]]; then
    report ng "$1 (ファイル名を出さない)" "期待: 出力にファイル名を含まない"
  else
    report ok "$1 (ファイル名を出さない)"
  fi
}

new_repo
put_warning $'x\n::warning::injected.sh'
track
expect_rejected_newline "LF を含むパスのスクリプトは拒否する"

new_repo
put_warning $'x\r::warning::injected.sh'
track
expect_rejected_newline "CR を含むパスのスクリプトは拒否する"

# --- composite action の run: ---
# 検査に渡るのは一時ファイルなので、対象は出力の「lint 対象:」の行で確かめる。
script="$actions_script"

# put_action <パス> <run: の 1 行>: run: を 1 つ持つ composite action を書く。
put_action() {
  put "$1" << EOF
name: fixture
runs:
  using: composite
  steps:
    - name: step
      shell: bash
      run: |
        $2
EOF
}

# expect_actions <説明> <期待する終了コード> <action のパス>...: 指定した action だけを
# (git ls-files の順に) 検査し、その終了コードで終わること。
expect_actions() {
  local desc="$1" want_status="$2"
  shift 2
  run_step
  local want got
  want="$(printf 'lint 対象: %s :: step (shell: bash)\n' "$@")"
  got="$(grep '^lint 対象: ' <<< "$out" || true)"
  if [ "$status" -eq "$want_status" ] && [ "$got" = "$want" ]; then
    report ok "$desc"
  else
    report ng "$desc" "期待: 終了コード ${want_status} で、次の action だけを検査: $*"
  fi
}

new_repo
put_action .github/actions/日本/action.yml 'unused=1'
track
expect_actions "非 ASCII のパスの composite action を検査し、warning があれば失敗する" 1 \
  .github/actions/日本/action.yml
expect_output "指摘を元の action.yml の行番号で報告する" ".github/actions/日本/action.yml:8:"

# 文字数が同じ非 ASCII の名前でも、抽出したスクリプトが上書きし合わないこと。
new_repo
put_action .github/actions/中国/action.yml 'unused=1'
put_action .github/actions/日本/action.yml 'echo "ok"'
track
expect_actions "名前の文字数が同じ非 ASCII の action を、それぞれ検査する" 1 \
  .github/actions/中国/action.yml .github/actions/日本/action.yml

new_repo
put_action '-x/action.yml' 'unused=1'
track
expect_actions "- で始まるパスの composite action を検査し、warning があれば失敗する" 1 \
  '-x/action.yml'
expect_output "- で始まるパスでも、指摘を元の action.yml の行番号で報告する" "-x/action.yml:8:"

new_repo
put_action action.yml 'echo "ok"'
put_action 'my actions/a/action.yaml' 'echo "ok"'
put_action vendor/a/action.yml 'unused=1'
put_action web/Node_Modules/a/action.yml 'unused=1'
printf 'runs:\n  using: node24\n  main: index.js\n' | put js/action.yml
track
expect_actions "vendor / node_modules 配下と composite 以外の action は検査しない" 0 \
  action.yml 'my actions/a/action.yaml'

new_repo
put_action $'x\n::warning::injected/action.yml' 'echo "ok"'
track
expect_rejected_newline "LF を含むパスの composite action は拒否する"

new_repo
put_clean lib/a.sh
track
expect_skip "action 定義が無ければスキップする"

new_repo
printf 'runs: [\n' | put broken/action.yml
track
expect_fail "yq が読めない action.yml があれば、対象外にせず失敗する"

new_repo
put_action action.yml 'unused=1'
track
cat > "$tmp/stub/git" << 'EOF'
#!/bin/sh
echo "fatal: stub" >&2
exit 128
EOF
chmod +x "$tmp/stub/git"
expect_fail "action の列挙で git ls-files が失敗したら、スキップせずに失敗する"
rm "$tmp/stub/git"

echo ""
if [ "$total" -eq 0 ]; then
  echo "テストを 1 件も実行していません" >&2
  exit 2
fi
echo "${total} 件中 ${failed} 件失敗"
[ "$failed" -eq 0 ]
