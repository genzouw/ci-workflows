#!/usr/bin/env bash
# pinact.yml の「pinact が読めない書き方の uses: を拒否する」ステップを、
# フィクスチャに対して実行して検証する。
#
#   bash tests/pinact.sh
#
# 判定は workflow の run: から yq で取り出して実行する (写しを持たない)。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORKFLOW="${ROOT}/.github/workflows/pinact.yml"
SHA=11bd71901bbe5b1630ceea73d27597364c9af683

TMP="$(mktemp -d)"
trap 'rm -rf "${TMP}"' EXIT

# shellcheck disable=SC2016 # バッククォートはステップ名の文字で、展開させない。
STEP='Reject `uses:` that pinact cannot read' yq -r \
  '.jobs.pinact.steps[] | select(.name == strenv(STEP)) | .run' "${WORKFLOW}" >"${TMP}/step.sh"
if [ ! -s "${TMP}/step.sh" ]; then
  echo "pinact.yml から検査ステップを取り出せませんでした" >&2
  exit 1
fi

total=0
failed=0

# check_file <名前> <期待する終了コード> <ファイルのパス> <ファイルの全文> [出力に含むべき文字列]
# パスに injected を含むときは、それが出力に現れないことも確かめる。
# DIR_LINK にパスを渡すと、ファイルを置いたうえで、DIR_TARGET へのディレクトリのリンクを作る。
check_file() {
  local name="$1" expected="$2" path="$3" content="$4" needle="${5:-}"
  local dir="${TMP}/case${total}" status=0 output
  total=$((total + 1))
  # .github/workflows は呼び出し元に必ずあるため、対象がほかの場所でも作る。
  mkdir -p "${dir}/.github/workflows" "$(dirname "${dir}/${path}")"
  if [ -n "${LINK:-}" ]; then
    printf '%s\n' "${content}" >"${dir}/target.txt"
    ln -s "${dir}/target.txt" "${dir}/${path}"
  else
    printf '%s\n' "${content}" >"${dir}/${path}"
  fi
  if [ -n "${DIR_LINK:-}" ]; then
    ln -s "${dir}/${DIR_TARGET}" "${dir}/${DIR_LINK}"
  fi
  output="$(cd "${dir}" && bash "${TMP}/step.sh" 2>&1)" || status=$?
  if [ "${status}" -ne "${expected}" ] || [[ "${output}" != *"${needle}"* || "${output}" == *injected* ]]; then
    failed=$((failed + 1))
    printf 'NG: %s (exit %s、期待 %s)\n%s\n' "${name}" "${status}" "${expected}" "${output}"
  fi
}

# check <名前> <期待する終了コード> <steps の下に書く YAML> [出力に含むべき文字列]
check() {
  local head=$'name: t\non: push\njobs:\n  t:\n    runs-on: ubuntu-latest\n    steps:\n'
  check_file "$1" "$2" .github/workflows/t.yml "${head}$3" "${4:-}"
}

LOC='.github/workflows/t.yml:'

# Issue #189 の 4 ケース
check 'flow・未固定' 1 '      - { uses: actions/checkout@v4 }' "${LOC}7:"
check 'flow・誤アノテーション' 1 "      - { uses: actions/checkout@${SHA} } # v4.1.0" "${LOC}7:"
check 'block scalar・未固定' 1 $'      - uses: >-\n          actions/checkout@v4' "${LOC}7:"
check 'block scalar・誤アノテーション' 1 $'      - uses: >- # v4.1.0\n          actions/checkout@'"${SHA}" "${LOC}7:"

# pinact の行の正規表現に掛からないその他の書き方
check 'literal block scalar' 1 $'      - uses: |-\n          actions/checkout@v4'
check '値を次の行に書く' 1 $'      - uses:\n          actions/checkout@'"${SHA} # v4.1.0" "${LOC}8:"
check 'キーの後のアンカー' 1 '      - uses: &ref actions/checkout@v4'
check 'キーの前のアンカー' 1 $'      - &step\n        name: a\n      - &other uses: actions/checkout@v4'
check 'エイリアスの値' 1 $'      - env:\n          REF: &ref actions/checkout@v4\n        run: "true"\n      - uses: *ref'

# 通す書き方
check '1 行' 0 "      - uses: actions/checkout@${SHA} # v4.2.2"
check 'キーと値のクオート' 0 "      - \"uses\": 'actions/checkout@${SHA}' # v4.2.2"
check 'name の後の uses' 0 $'      - name: a\n        uses: actions/checkout@'"${SHA} # v4.2.2"
check 'コメントと --- の後' 0 $'      # c\n      - uses: actions/checkout@v4\n---\n# c\nname: u'
check 'ローカル参照と docker' 0 $'      - { uses: ./.github/actions/a }\n      - { uses: $/.github/actions/a }\n      - { uses: "docker://alpine:latest" }'
check '@ を含む docker とローカル参照' 0 $'      - { uses: "docker://alpine@sha256:0123" }\n      - { uses: ./actions/a@b }\n      - { uses: $/actions/a@b }'
check '値の直後に } が続く' 1 $'      - {\n          uses: actions/checkout@v4}' "${LOC}8:"
check 'with の uses キー' 0 $'      - uses: actions/checkout@v4\n        with: { uses: a/b@v1 }'
check 'run 内の文字列' 0 $'      - run: |\n          echo "{ uses: a/b@v1 }"'

# ジョブのステップ以外で uses: を読む場所
check_file 'reusable workflow の呼び出し' 1 .github/workflows/t.yml \
  $'on: push\njobs:\n  t: { uses: o/r/.github/workflows/x.yml@v1 }' "${LOC}3:"
check 'parallel 内のステップ' 1 $'      - parallel:\n          - { uses: actions/checkout@v4 }' "${LOC}8:"
check_file '.github/actions の composite action' 1 .github/actions/a/action.yml \
  $'runs:\n  using: composite\n  steps:\n    - { uses: actions/checkout@v4 }' '.github/actions/a/action.yml:4:'

# .github の外の action.yml は、pinact の既定と同じく直下から 3 階層下まで読む
COMPOSITE=$'runs:\n  using: composite\n  steps:\n    - { uses: actions/checkout@v4 }'
check_file '直下の action.yml' 1 action.yml "${COMPOSITE}" 'action.yml:4:'
check_file '3 階層下の action.yaml' 1 a/b/c/action.yaml "${COMPOSITE}" 'a/b/c/action.yaml:4:'
check_file '4 階層下の action.yml' 0 a/b/c/d/action.yml "${COMPOSITE}"

# パスのタブと LF は「パス<TAB>行<TAB>値」の区切りを壊し、ファイル名の後半が sed に渡る。
# LF と CR は、パスを出力したときに行頭へワークフローコマンドを差し込める。
PINNED=$'on: push\njobs:\n  t:\n    uses: o/r/.github/workflows/x.yml@'"${SHA}"
check_file 'タブを含むファイル名' 1 $'.github/workflows/a\t1e id;#.yml' "${PINNED}" 'タブか改行を含むファイル名'
for newline in $'\n' $'\r'; do
  check_file "改行 (${newline@Q}) を含むファイル名" 1 ".github/workflows/a${newline}::warning::injected.yml" \
    "${PINNED}" 'タブか改行を含むファイル名'
  check_file "改行 (${newline@Q}) を含むディレクトリの action.yml" 1 "a${newline}::warning::injected/action.yml" \
    "${COMPOSITE}" 'タブか改行を含むファイル名'
  LINK=1 check_file "改行 (${newline@Q}) を含むシンボリックリンク" 1 ".github/workflows/a${newline}::warning::injected.yml" \
    "${PINNED}" 'タブか改行を含むファイル名'
  # pinact はディレクトリへのリンクをたどり、リンク名とリンク先の下の名前を含むパスを出力する。
  DIR_LINK=".github/actions/y${newline}::warning::injected" DIR_TARGET=.github/actions/setup \
    check_file "改行 (${newline@Q}) を含むディレクトリへのリンク" 1 .github/actions/setup/action.yml \
    "${COMPOSITE}" 'タブか改行を含むファイル名'
  DIR_LINK=l DIR_TARGET=p/q/r/s \
    check_file "リンク経由で読める、深い階層の改行 (${newline@Q}) を含むディレクトリ" 1 \
    "p/q/r/s/x${newline}::warning::injected/action.yml" "${COMPOSITE}" 'タブか改行を含むファイル名'
  # pinact の設定の files で足せる場所。
  check_file "走査対象の外の、改行 (${newline@Q}) を含むファイル名" 1 \
    "templates/a${newline}::warning::injected.yml" "${PINNED}" 'タブか改行を含むファイル名'
done
LINK=1 check_file '改行の無いシンボリックリンク' 0 .github/workflows/link.yml "${PINNED}" 'スキップします'

# 構文エラーは成功にしない
check 'YAML の構文エラー' 1 '      - { uses: a/b@v1' 'YAML を解析できませんでした'

echo "${total} 件中 ${failed} 件失敗"
[ "${failed}" -eq 0 ]
