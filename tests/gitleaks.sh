#!/usr/bin/env bash
# gitleaks.yml の「Run gitleaks」ステップを、フィクスチャのリポジトリに対して実行して検証する。
#
#   bash tests/gitleaks.sh
#
# 判定は workflow の run: から yq で取り出して実行する (写しを持たない)。
# gitleaks / jq / yq (mikefarah 版) が必要。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORKFLOW="${ROOT}/.github/workflows/gitleaks.yml"

TMP="$(mktemp -d)"
trap 'rm -rf "${TMP}"' EXIT

# 利用者の git 設定 (署名・フック・merge.conflictStyle など) に結果を左右させない。
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com
export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com

STEP='Run gitleaks' yq -r \
  '.jobs.gitleaks.steps[] | select(.name == strenv(STEP)) | .run' "${WORKFLOW}" >"${TMP}/step.sh"
if [ ! -s "${TMP}/step.sh" ]; then
  echo "gitleaks.yml から走査ステップを取り出せませんでした" >&2
  exit 1
fi

total=0
failed=0

# ダミーの秘密鍵を出力する。このファイル自体が検出されないように、実行時に組み立てる。
secret() {
  local label='PRIVATE KEY'
  printf -- '-----BEGIN RSA %s-----\n' "${label}"
  head -c 96 /dev/urandom | base64
  printf -- '-----END RSA %s-----\n' "${label}"
}

commit() {
  git add -A
  git commit -qm "$1"
}

# 秘密を含まないリポジトリを作り、その中へ移動する。
new_repo() {
  total=$((total + 1))
  git init -q -b main "${TMP}/case${total}"
  cd "${TMP}/case${total}"
  echo base >file
  commit base
}

# main と side が file を別の内容に変えた状態で side をマージし、衝突したまま止める。
start_conflict() {
  git switch -qc side
  echo side >file
  commit side
  git switch -q main
  echo main >file
  commit main
  if git merge -q side >/dev/null 2>&1; then
    echo "衝突するはずのマージが成功しました" >&2
    exit 1
  fi
}

# main から 3 本のブランチを作り、3 親以上のマージを途中で止める。
start_octopus() {
  local i
  for i in 1 2 3; do
    git switch -qc "octopus${i}" main
    echo "${i}" >"octopus${i}"
    commit "octopus${i}"
  done
  git switch -q main
  git merge -q --no-commit octopus1 octopus2 octopus3 >/dev/null 2>&1
}

# check <名前> <期待する終了コード> <期待する検出件数> [出力に含むべき文字列]
check() {
  local name="$1" expected="$2" count="$3" needle="${4:-}" status=0 output actual
  output="$(bash --noprofile --norc -eo pipefail "${TMP}/step.sh" 2>&1)" || status=$?
  actual="$(jq '.runs[0].results | length' gitleaks.sarif)"
  if [ "${status}" -ne "${expected}" ] || [ "${actual}" != "${count}" ] || [[ "${output}" != *"${needle}"* ]]; then
    failed=$((failed + 1))
    printf 'NG: %s (exit %s、期待 %s / 検出 %s 件、期待 %s 件)\n%s\n' \
      "${name}" "${status}" "${expected}" "${actual}" "${count}" "${output}"
  fi
}

new_repo
start_conflict
echo resolved >file
commit merge
start_octopus
commit octopus
check '秘密の無いマージは成功する' 0 0

new_repo
secret >key
commit add
check '通常のコミットで加えた秘密' 1 1

new_repo
start_conflict
secret >file
commit merge
check '衝突の解消で加えた秘密' 1 1

new_repo
git switch -qc side
echo side >side
commit side
git switch -q main
echo main >main
commit main
git merge -q --no-commit side >/dev/null 2>&1
secret >key
commit merge
check '衝突の無いマージで加えた秘密' 1 1

new_repo
git switch -qc side
secret >key
commit side
git switch -q main
echo main >main
commit main
git merge -q --no-edit side >/dev/null
check '取り込んだブランチの秘密はマージコミット側で二重に数えない' 1 1

new_repo
start_octopus
secret >key
commit octopus
check '3 親以上のマージで加えた秘密' 1 1

new_repo
secret >key
commit add
start_octopus
secret >key2
commit octopus
check '2 回の走査の検出が 1 つの SARIF にまとまる' 1 2

# blob を壊して git log を途中で失敗させる。
new_repo
echo next >file
commit next
blob="$(git rev-parse HEAD:file)"
rm -f ".git/objects/${blob:0:2}/${blob:2}"
check 'git log の失敗は検出 0 件でも失敗にする' 1 0 '履歴を走査しきれていません'

if [ "${failed}" -ne 0 ]; then
  echo "${failed} / ${total} 件が失敗しました" >&2
  exit 1
fi
echo "${total} 件すべて成功しました"
