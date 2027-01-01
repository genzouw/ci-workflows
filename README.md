# ci-workflows

genzouw 配下の公開リポジトリで共通利用する reusable CI workflows（統一CIベースライン）。

## 提供ワークフロー

| ワークフロー                    | 内容                                                                              | job 名 (= check context)                                 | paths フィルタ推奨                                                                                                                                          |
| ------------------------------- | --------------------------------------------------------------------------------- | -------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `gitleaks.yml`                  | シークレット漏洩スキャン（全ブランチ履歴）                                        | `Scan for leaked secrets`                                | なし（常時実行）                                                                                                                                            |
| `trivy.yml`                     | 脆弱性・設定ミス・シークレットの fs スキャン                                      | `Trivy filesystem scan`                                  | なし（常時実行）                                                                                                                                            |
| `zizmor.yml`                    | GitHub Actions ワークフローのセキュリティ監査                                     | `zizmor`                                                 | なし（常時実行）                                                                                                                                            |
| `actionlint.yml`                | ワークフロー lint + SHAピン留め強制 + pull_request_target 禁止 + timeout-minutes 検査 | `actionlint`                                             | `.github/workflows/**`, `.github/actions/**`                                                                                                                |
| `markdownlint.yml`              | Markdown lint（設定は呼び出し元の `.markdownlint-cli2.jsonc`）                    | `markdownlint-cli2`                                      | `**/*.md`                                                                                                                                                   |
| `hadolint.yml`                  | Dockerfile lint（Dockerfile が無ければスキップ）                                  | `Hadolint (Dockerfile lint)`                             | `**/Dockerfile*`, `**/*.Dockerfile`                                                                                                                         |
| `docker-image.yml`              | イメージのビルド + `trivy image` + スモーク（動作確認）                           | `docker-image (build, scan & smoke test)`                | なし（常時実行）                                                                                                                                            |
| `shellcheck.yml`                | シェルスクリプト lint + composite action の `run:` lint（対象が無ければスキップ） | `ShellCheck (shell script lint)`                         | `**/*.sh`, `**/*.bash`, `.github/actions/**`, `**/action.yml`, `**/action.yaml`, 拡張子の無いスクリプトの置き場所（後述）                                   |
| `free-policy.yml`               | 完全無料ポリシー違反の検出（secrets ホワイトリスト等）                            | `Free-only policy check`                                 | なし（常時実行）                                                                                                                                            |
| `dependency-review.yml`         | PR で追加・更新される依存の脆弱性とライセンスを判定（PR 限定）                    | `dependency-review (new dependencies)`                   | なし（`pull_request` のみ）                                                                                                                                 |
| `pinact.yml`                    | Action 参照のアノテーション整合 + リリース経過日数（cooldown）                    | `pinact (action pin verification)`                       | `.github/workflows/**`, `.github/actions/**`, `**/action.yml`, `**/action.yaml`, `.pinact.yaml`, `.pinact.yml`, `.github/pinact.yaml`, `.github/pinact.yml` |
| `typos.yml`                     | ソースコード・ドキュメント横断のスペルミス検出                                    | `typos (spell check)`                                    | なし（常時実行）                                                                                                                                            |
| `semantic-pr.yml`               | PR タイトルの Conventional Commits 準拠を検査（PR 限定）                          | `semantic-pr (conventional commits)`                     | なし（`pull_request` のみ）                                                                                                                                 |
| `lychee.yml`                    | ドキュメント中のリンク切れ検出（外部 HTTP を伴う）                                | `lychee (broken link check)`                             | `**/*.md`, `**/*.html`, `lychee.toml`                                                                                                                       |
| `fallow.yml`                    | TS/JS の変更ファイル品質ゲート（未使用コード・重複・複雑度）（PR 限定）           | `fallow (changed-file quality gate)`                     | TS/JS の各拡張子, `**/package.json`, `.fallowrc.*`, `fallow.toml`                                                                                           |
| `renovate-config-validator.yml` | Renovate 設定 (`renovate.json` 系) の構文検証（設定が無ければスキップ）           | `renovate-config-validator (renovate.json syntax check)` | `renovate.json*`, `.github/renovate.json*`, `.gitlab/renovate.json*`, `.renovaterc*`                                                                        |

## 提供 composite action

| action                           | 内容                                                                             |
| -------------------------------- | -------------------------------------------------------------------------------- |
| `.github/actions/setup-gitleaks` | gitleaks 公式リリースバイナリのチェックサム検証つきインストール（既定 `8.30.1`） |

`gitleaks` のバージョンはこの action の `inputs.version` の既定値を単一の信頼できる情報源 (Single Source of Truth) とする。
`gitleaks.yml` (本リポジトリの reusable workflow) と、呼び出し側リポジトリが独自に持つ gitleaks 実行ワークフローの
両方がこの action を経由することで、`run:` ブロック内に `GITLEAKS_VERSION` を二重管理する状態を解消する
（`run:` 内の文字列は Renovate の既定では更新対象外だが、`uses:` の SHA ピンは対象になる）。
ただし本リポジトリの `gitleaks.yml` の参照は Renovate の対象外で、手動で更新する（手順は [`gitleaks.yml`](.github/workflows/gitleaks.yml) のコメントを参照）。

```yaml
- name: Setup gitleaks
  uses: genzouw/ci-workflows/.github/actions/setup-gitleaks@<full-commit-SHA> # vX.Y.Z

- name: Run gitleaks
  run: gitleaks detect --no-git --source . --redact --no-banner
```

- バージョンを一時的に固定したい場合のみ `with: { version: '8.30.1' }` で上書きする。通常は指定しない
- 参照は reusable workflow と同じく **full-length commit SHA でピン留め**すること。呼び出し側の更新は Renovate (`github-actions` manager) が自動でPRを出す

## composite action（`.github/actions/**`）の検証範囲

composite action は `.github/workflows/**` の外にあるため、ワークフロー向けの lint がそのままでは届かない。本リポジトリでは以下の形で穴を埋めている。

| 検証内容                        | 担当                                                                 | 備考                                                                                                                                             |
| ------------------------------- | -------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------ |
| `uses:` の SHA ピン留め強制     | `actionlint.yml`「Reject non-SHA action references in `uses:`」      | 走査対象は `.github/workflows` と `.github/actions`（後者はディレクトリが存在する場合のみ）                                                      |
| `run:` ブロックの shell lint    | `shellcheck.yml`「Run shellcheck on composite action `run:` blocks」 | `run:` を抽出し、GitHub Actions の式を固定トークンへ置換して `shellcheck` に渡す                                                                 |
| `run:` ステップの `shell:` 必須 | 同上                                                                 | composite action では `shell:` が必須で、欠落すると実行時にクラッシュするため lint 時に落とす                                                    |
| セキュリティ監査                | `zizmor.yml`                                                         | リポジトリ全体を走査する。既定では SARIF の報告のみで、`fail_on_severity` を渡したときだけ検出でジョブを落とす（後述の `zizmor.yml` の節を参照） |
| 完全無料ポリシー                | `free-policy.yml`                                                    | 走査対象に `action.yml` / `action.yaml` を含む                                                                                                   |

`actionlint` 本体は composite action のスキーマを検証できない（`action.yml` を渡すと workflow スキーマとして解釈し `"jobs" section is missing` で失敗する）。そのため composite action の YAML スキーマ全体の検証は未カバーであり、上表のとおり `shell:` 必須の 1 点のみを個別に検証している。

`run:` からの抽出時に付与する行番号は元の `action.yml` の行番号と一致するため、報告された位置をそのまま該当行として読める。`shell: python` / `pwsh` などのステップは shellcheck の対象から除外される。

`yq` が読めない `action.yml` / `action.yaml` があれば、対象外にせず job を失敗させる。`vendor/` と `node_modules/` の配下は、大文字小文字を問わず対象外とする。

### shellcheck が検査するファイル

`shellcheck.yml` の「Run shellcheck」は、追跡ファイルのうち次のどちらかに当たるものを検査する。`vendor/` と `node_modules/` の配下は、大文字小文字を問わず対象外とする。

- 拡張子が `.sh` / `.bash` のファイル（シバンの有無は問わない）
- 1 行目が `sh` / `bash` / `dash` / `ksh` のシバンのファイル（`#!/bin/sh`、`#!/usr/bin/env bash`、`#!/usr/bin/env -S bash -e` など）

2 つ目は、`bin/` 配下の CLI や husky のフックのように、拡張子を付けないスクリプトを検査するためである。ただし、拡張子もシバンも無いフックは対象にならない。検査したい場合は、1 行目に `#!/usr/bin/env sh` などのシバンを付ける。shellcheck は、拡張子の無いファイルの方言をシバンから判定する。shellcheck が対応していない zsh や、Python・Node.js などのシバンのファイルは対象にしない。先頭 8000 バイト以内に NUL を含むファイルと、`.gitattributes` で `-diff` / `binary` を指定したファイルはバイナリとみなし、1 行目がシバンでも対象にしない（拡張子が `.sh` / `.bash` のファイルは、この場合も検査する）。NUL がそれより後ろにだけあるファイル（シェルのヘッダが長い自己解凍形式のインストーラーなど）は検査する。拡張子の無いそうしたファイルを対象外にしたい場合は、`.gitattributes` で `binary` を指定する。どちらにも当たるファイルが無ければ、探した条件をログに出してスキップし、job は成功する。検査対象（composite action の定義を含む）のパスに改行があれば、ファイル名をログに出さずに job を失敗させる。

対象の列挙は `tests/shellcheck.sh` で検証する。「Run shellcheck」と「Run shellcheck on composite action `run:` blocks」の `run:` を `yq` で取り出し、実行時に生成したフィクスチャ（一時ディレクトリの git リポジトリ）で実行して、shellcheck に渡したファイルと終了コードを期待値と突き合わせる。shellcheck は実物を使い、warning で job が失敗することまで確かめる。

```bash
bash tests/shellcheck.sh
```

- bash 4 以上、`yq`（mikefarah 版）、`shellcheck` が必要
- CI では本リポジトリ専用の `shellcheck-test.yml` が、`shellcheck.yml` かテストを変更したときと、週 1 回（毎週月曜）に実行する。定期実行の目的と失敗通知の届き先は `free-policy-test.yml` と同じである

### shellcheck の版

`shellcheck.yml` はランナー同梱の shellcheck を使わず、公式リリースのバイナリを SHA256 検証つきで取得して使う。同梱版は版が固定されず、呼び出し側の pre-commit フックと版がずれると新しい検査をすり抜けるため。

既定の版と SHA256 は `shellcheck.yml` の「Install shellcheck」ステップの `env` が持つ（README に版のリテラルは書かない）。SHA256 を直書きしているため Renovate の更新対象外で、更新は手動で行う。`actionlint.yml` も `run:` の検査用に同じ版と SHA256 で shellcheck を取得しているため、版を上げるときは両方を直す。呼び出し側で版を変える場合は、`shellcheck_version` と `shellcheck_sha256` を組で指定する（片方だけの指定はエラーにする）。

```yaml
jobs:
  shellcheck:
    uses: genzouw/ci-workflows/.github/workflows/shellcheck.yml@<sha>
    with:
      shellcheck_version: '<版>'
      shellcheck_sha256: '<shellcheck-v<版>.linux.x86_64.tar.xz の SHA256>'
```

### 呼び出し側スタブの `paths` について

reusable workflow 側の `push` / `pull_request` の `paths` は**本リポジトリのセルフテスト用**であり、呼び出し側には効かない。スタブ側の `paths` には、検査の対象になるファイルの置き場所をすべて書くこと。書かなかった場所のファイルだけを変更したコミットでは、lint が起動しない。

- composite action を持つリポジトリでは、`.github/actions/**`、`**/action.yml`、`**/action.yaml` を足す
- 拡張子の無いスクリプトを持つリポジトリでは、その置き場所（`bin/**`、`.husky/**`、ルート直下のファイル名など）を足す。置き場所が多くて書き切れないときは、`paths` を付けずに常に実行する
- スタブ自身（`.github/workflows/shellcheck.yml`）を足す。足さないと、参照する ci-workflows の版を上げる PR で lint が起動せず、新しい版の検査を通るかを確かめられない

```yaml
on:
  pull_request:
    branches: [main, master]
    paths:
      - '**/*.sh'
      - '**/*.bash'
      - '.github/actions/**'
      - '**/action.yml'
      - '**/action.yaml'
      - '.github/workflows/shellcheck.yml'
      # 拡張子の無いスクリプトの置き場所 (リポジトリに合わせる)
      - 'bin/**'
      - '.husky/**'
```

## 使い方（呼び出し側スタブ）

```yaml
name: Gitleaks

on:
  push:
    branches: [main, master]
  pull_request:
    branches: [main, master]
  schedule:
    - cron: '0 20 * * 0'
  workflow_dispatch:

concurrency:
  group: gitleaks-${{ github.ref }}
  cancel-in-progress: true

permissions:
  contents: read
  security-events: write

jobs:
  gitleaks:
    uses: genzouw/ci-workflows/.github/workflows/gitleaks.yml@<full-commit-SHA> # vX.Y.Z
```

- 参照は **full-length commit SHA でピン留め**すること（actionlint が強制する）。更新は各リポジトリの Renovate (`github-actions` manager) が自動でPRを出す
- トリガー・concurrency・permissions は**スタブ側**で定義する（本リポジトリの各ワークフローに付いている `push` / `pull_request` トリガーは本リポジトリ自身のセルフテスト用）

## 呼び出し元の雛形と AGENTS.md の共通章（`templates/`）

呼び出し元に置くファイルの正本は `templates/` にある。変更するときは各リポジトリではなく正本を直してから写す。

- `templates/stubs/<名前>.yml`: 呼び出し元の `.github/workflows/<名前>.yml` に写し、`<full-commit-SHA>` と `vX.Y.Z` を置き換える。置き換え忘れは SHA ピン留めの検査とワークフローの起動で失敗する
- `templates/AGENTS.common.md`: 公開リポジトリの `AGENTS.md` の 1 章に写す

雛形は、次の配置条件を満たすリポジトリにだけ置く。対象の無い検査を置くと、何も検査しないまま緑になる。

配布の区分は、配置条件が「すべてのリポジトリ」のワークフローが「全リポジトリに配布する」、それ以外が「条件を満たすリポジトリだけが使う」である。区分は配置の方針で、各リポジトリが現在呼び出していることは意味しない。

| 雛形                            | 配置条件                                                                                                                              |
| ------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------- |
| `gitleaks.yml`                  | すべてのリポジトリ                                                                                                                    |
| `trivy.yml`                     | すべてのリポジトリ                                                                                                                    |
| `zizmor.yml`                    | すべてのリポジトリ                                                                                                                    |
| `free-policy.yml`               | すべてのリポジトリ                                                                                                                    |
| `actionlint.yml`                | すべてのリポジトリ（呼び出し元のスタブ自体が検査対象になる）                                                                          |
| `pinact.yml`                    | すべてのリポジトリ                                                                                                                    |
| `typos.yml`                     | すべてのリポジトリ                                                                                                                    |
| `markdownlint.yml`              | Markdown ファイルがある（設定ファイル `.markdownlint-cli2.jsonc` もルートに置く）                                                     |
| `hadolint.yml`                  | Dockerfile がある                                                                                                                     |
| `docker-image.yml`              | ルートの Dockerfile からビルドしたイメージを配布し、ビルドと同じワークフローでは公開していない（スモークのスクリプトも置く）          |
| `shellcheck.yml`                | `*.sh` / `*.bash`、`sh` / `bash` / `dash` / `ksh` のシバンを持つ拡張子の無いスクリプト、`action.yml` / `action.yaml` のいずれかがある |
| `lychee.yml`                    | Markdown か HTML にリンクがある                                                                                                       |
| `renovate-config-validator.yml` | Renovate の設定ファイルがある                                                                                                         |
| `dependency-review.yml`         | 依存関係を宣言するファイル（`package.json`・`go.mod` など）がある公開リポジトリ                                                       |
| `fallow.yml`                    | TS/JS がある（knip との併用可）                                                                                                       |
| `semantic-pr.yml`               | PR タイトルを Conventional Commits にそろえる                                                                                         |

`tests/templates.sh` が、reusable workflow と雛形の対応、雛形の `permissions`、共通章に自動クローズの記述が無いことを検証する（CI は `templates-test.yml`）。

## `gitleaks.yml`（シークレット漏洩スキャン）

`git log` はマージコミットの差分を既定では出力しないため、コンフリクトの解消などマージコミットだけで加えた秘密は `--all` の指定では検出できない。
そこで、親の数で 2 回に分けて走査し、検出結果を 1 つの SARIF にまとめてアップロードする。

| 対象のコミット | `--log-opts` の指定                                | 走査する差分                   |
| -------------- | -------------------------------------------------- | ------------------------------ |
| 親が 2 つ以下  | `--all --max-parents=2 --diff-merges=remerge`      | マージは自動マージの結果との差 |
| 親が 3 つ以上  | `--all --min-parents=3 --diff-merges=first-parent` | 第 1 親との差                  |

gitleaks は内部の `git log` が失敗すると走査を打ち切るが、終了コードは 0 のままになる。ログに `ERR [git]` があればジョブを失敗させる。

次の制限がある。

- コンフリクトしたマージコミットで検出すると、ファイルのパスが `b/<パス>` になる。`.gitleaksignore` にはログに出たフィンガープリントをそのまま書く。`.gitleaks.toml` の allowlist の `paths` やルールの `path` を `^` で始めている場合は、このパスに一致しない。ルールの `path` が一致しないと、秘密があってもジョブは成功する。`^(b/)?` で始めれば `b/<パス>` にも一致する
- 3 親以上のマージは、取り込んだブランチの秘密をマージコミット側でも検出する

走査のステップは `tests/gitleaks.sh` で検証する。

```bash
bash tests/gitleaks.sh
```

- `gitleaks` / `jq` / `yq`（mikefarah 版）が必要

## `zizmor.yml`（ワークフローのセキュリティ監査）

zizmor でリポジトリ全体のワークフローと composite action を監査し、結果を SARIF として code scanning（Security タブ）へアップロードする。

zizmor は `--format sarif` で実行すると、検出があっても終了コードが 0 になる。そのため SARIF の生成だけではジョブは失敗しない。合否は、入力 `fail_on_severity` を渡したときだけ、SARIF のアップロード後に `zizmor --format plain --min-severity <値>` を実行して判定する。

zizmor の版は `zizmor.yml` の `env` で固定し、SARIF の生成と判定で同じ版を使う。新しい版への更新は Renovate が PR を出す。

### 入力

| 入力               | 既定 | 用途                                                                                                                            |
| ------------------ | ---- | ------------------------------------------------------------------------------------------------------------------------------- |
| `fail_on_severity` | 空   | `informational` / `low` / `medium` / `high` のいずれか。この深刻度以上の検出があればジョブを失敗させる。空なら SARIF の報告のみ |

既定を空にしているのは、入力を足す前から呼び出していたリポジトリに検出が残るものがあり、既定で落とすとそれらの push が一斉に失敗するためである。既定のままでは、必須チェック `zizmor` が緑でも「zizmor の検出が無い」ことは意味しない。PR で新しく入った検出は、注釈と `Code scanning results` のチェックに出る。このチェックを必須にしていないリポジトリでは、マージは止まらない。

検出を片付けたリポジトリは、スタブで値を渡して赤検知に切り替える。残す検出は、直すか、`.github/zizmor.yml` の `rules.<監査名>.ignore` に理由を添えて登録してから値を渡す。一覧にない値を渡すと zizmor が引数エラー（終了コード 2）で失敗し、判定を飛ばして成功にはならない。

```yaml
jobs:
  zizmor:
    uses: genzouw/ci-workflows/.github/workflows/zizmor.yml@<full-commit-SHA> # vX.Y.Z
    with:
      fail_on_severity: low
```

## `dependency-review.yml`（新規依存のゲート）

### `trivy.yml` との役割分担（重複ではない）

|            | `trivy.yml`                                                | `dependency-review.yml`                 |
| ---------- | ---------------------------------------------------------- | --------------------------------------- |
| 走査範囲   | ツリー全体（既存の依存を含む）                             | PR の差分で**追加・更新された依存**のみ |
| 判定       | 脆弱性は**報告のみ**。misconfig と secret は既定で報告のみ | 閾値以上なら**PR を落とす**             |
| ライセンス | 見ない                                                     | `deny-licenses` で判定できる            |
| 目的       | 今あるものの可視化                                         | これから増やすものの遮断                |

`trivy.yml` の脆弱性検査を報告のみにし、misconfig と secret の検査も既定で報告のみにしているのは、既存の負債で CI を赤くしないための意図的な設定である。
そのため `trivy.yml` だけでは、**脆弱な依存の追加は止まらない**。本ワークフローがその役割を担う。
ただし効くのは、スタブを置いた（または `actions/dependency-review-action` を独自に使う）リポジトリだけである。
区分は「条件を満たすリポジトリだけが使う」で、条件は[配置条件の表](#呼び出し元の雛形と-agentsmd-の共通章templates)にある。

GitHub Actions も依存グラフの対象に含まれるため、`package.json` などのマニフェストを持たない
リポジトリでも `uses:` の更新が検査対象になる。

### トリガーの制約

本 Action は base と head の比較を前提とするため、**`pull_request` 以外では動かない**。
スタブのトリガーは `pull_request` のみにすること（`push` を足すと失敗する）。

```yaml
name: dependency-review

on:
  pull_request:
    branches: [main, master]

concurrency:
  group: dependency-review-${{ github.ref }}
  cancel-in-progress: true

permissions:
  contents: read

jobs:
  dependency-review:
    uses: genzouw/ci-workflows/.github/workflows/dependency-review.yml@<full-commit-SHA> # vX.Y.Z
```

### 閾値と例外

| 入力               | 既定             | 用途                                     |
| ------------------ | ---------------- | ---------------------------------------- |
| `fail_on_severity` | `high`           | `low` / `moderate` / `high` / `critical` |
| `deny_licenses`    | 空（検査しない） | 例: `AGPL-3.0, GPL-3.0`                  |
| `allow_ghsas`      | 空               | 修正版が無い等の暫定例外                 |
| `config_file`      | 空               | 細かい制御は設定ファイルで行う           |

PR へのサマリーコメント投稿（`comment-summary-in-pr`）は `pull-requests: write` を要するため、
最小権限を保つ目的で無効にしている。結果は job summary で読む。

## `actionlint.yml`（ワークフロー lint と独自検査）

`actionlint` 本体の lint に加えて、次の 3 つを独自に検査する。`timeout-minutes` の欠落は、入力を指定しなければ警告のみで、ほかは違反があれば job を失敗させる。

| 検査（ステップ名）                              | 走査対象                                             | 違反とするもの                                                         |
| ----------------------------------------------- | ---------------------------------------------------- | ---------------------------------------------------------------------- |
| 「Reject non-SHA action references in `uses:`」 | `.github/workflows` と `.github/actions` 配下の YAML | コミット SHA（Docker イメージはダイジェスト）で固定していない参照      |
| 「Reject pull_request_target」                  | `.github/workflows` 配下の YAML                      | `on:` に `pull_request_target` を含むワークフロー                      |
| 「Check timeout-minutes」                       | `.github/workflows` 配下の YAML                      | `timeout-minutes` の無いジョブ（reusable workflow を呼ぶジョブを除く） |

いずれも行単位の文字列検索ではなく、`yq` で YAML を解析して判定する。
YAML には同じ値の書き方が複数あり（`on: pull_request_target` のような文字列の形、`- { uses: ... }` のようなフロー形式、値を次の行に書く `uses: >-` など）、行単位の検索ではどれかを見逃すため。
YAML のエイリアス（`*name`）は展開してから判定する。
YAML として読めないファイルがあれば、違反なしとはせず job を失敗させる。

`.github/workflows` と `.github/actions` 配下の YAML のパスに改行（CR を含む）があれば、`actionlint` 本体と独自検査の前に「Reject newlines in file names」で job を失敗させる。
パスの後半がワークフローコマンドとして解釈されるのを防ぐためで、該当するパスはログに出ない。

actionlint 本体の取得は、一時的な 5xx や接続断に備えて再試行し、チェックサムを検証する。

### `uses:` の判定

`uses:` は、ジョブ（reusable workflow の呼び出し）、ジョブのステップ（`parallel:` グループ内を含む）、composite action のステップから読む。
参照の種類ごとの条件は次のとおり。

| 参照の種類                | 例                                                   | 条件                                                                              |
| ------------------------- | ---------------------------------------------------- | --------------------------------------------------------------------------------- |
| 同じリポジトリのファイル  | `./.github/actions/setup`、`$/.github/actions/setup` | 対象外                                                                            |
| Docker イメージ           | `docker://alpine:3.20@sha256:<64桁> # 3.20`          | `@sha256:` のダイジェストで終わる。タグだけの参照（`docker://alpine:3.20`）は違反 |
| Action・reusable workflow | `actions/checkout@<40桁SHA> # v4.2.2`                | 40 桁のコミット SHA で終わる。ref の無い参照（`actions/checkout`）も違反          |

`$/` で始まる参照は、GitHub がワークフロー自身のリポジトリとコミット SHA に解決するため、`./` と同じく対象外とする。

### `pull_request_target` の判定

`on:` はマップ・配列・文字列のどの形でも書けるため、3 つの形すべてで `pull_request_target` を含むかを見る。
`on:` の外（コメント、ジョブ ID、ブランチ名、`run:` の中など）に現れる文字列は検出しない。
composite action には `on:` が無いため、`.github/actions` は走査しない。

### `timeout-minutes` の検査

`timeout-minutes` の無いジョブは、止まると既定の 360 分まで実行枠を占有する。
`jobs.<id>.uses` で reusable workflow を呼ぶジョブは `timeout-minutes` を指定できないため対象外とする。

| 入力                      | 既定    | 用途                                                                               |
| ------------------------- | ------- | ---------------------------------------------------------------------------------- |
| `require_timeout_minutes` | `false` | `true` なら `timeout-minutes` の無いジョブがあれば失敗させる。`false` なら警告のみ |

```yaml
jobs:
  actionlint:
    uses: genzouw/ci-workflows/.github/workflows/actionlint.yml@<full-commit-SHA> # vX.Y.Z
    with:
      require_timeout_minutes: true
```

### 検出ロジックのテスト

検出ロジックは `tests/actionlint.sh` で検証する。
`actionlint.yml` の独自検査とファイル名の検査の `run:` を `yq` で取り出し、実行時に生成したフィクスチャに対して実行して、終了コードと検出位置（パス:行）を期待値と突き合わせる。
`actionlint.yml` 自身のセルフスキャンは本リポジトリの CI 定義しか走査せず、違反を検出する経路を通らないため、別に用意している。

```bash
bash tests/actionlint.sh
```

- bash 4.4 以上と `yq`（mikefarah 版）が必要
- CI では本リポジトリ専用の `actionlint-test.yml` が、`actionlint.yml` かテストを変更したときと、週 1 回（毎週月曜）に実行する。定期実行は、ランナー同梱の `yq` がイメージ更新で変わり、こちらが何も変更していないのに判定が壊れる場合に気づくためのもの
- 判定を変更するときは、変更内容に対応するケースをフィクスチャに足す。フィクスチャをファイルとして `.github/` 配下に置くとセルフスキャンが違反として検出するため、スクリプト内で生成する

## `pinact.yml`（Action 参照の cooldown とアノテーション検証）

`actionlint.yml` の「Reject non-SHA action references」は `uses:` の書式（Action は 40 桁 SHA、Docker イメージは `sha256` ダイジェストでの固定）しか見ない。
SHA ピン留めを通過したあとに Action の参照に残る次の 2 つの穴を、`pinact.yml` が GitHub API 経由で塞ぐ。

| 穴                 | 具体例                                                                | `pinact.yml` の検査                                            |
| ------------------ | --------------------------------------------------------------------- | -------------------------------------------------------------- |
| アノテーション詐称 | `@<悪意のある SHA> # v1.2.3` と書けば、レビューでは `v1.2.3` に見える | `--verify`: コメントのタグが指す SHA と実際の pin が一致するか |
| 取り込みが早すぎる | 上流が侵害された直後のリリースを SHA 固定で取り込む                   | `--min-age`: pin した commit が指定日数より古いか              |

### `actionlint.yml` との役割分担（重複ではない）

|              | `actionlint.yml` の独自検査            | `pinact.yml`                                                       |
| ------------ | -------------------------------------- | ------------------------------------------------------------------ |
| 検査対象     | `uses:` の**書式**（SHA 等で固定か）   | pin の**中身**（タグとの一致・経過日数）                           |
| ネットワーク | 不要                                   | GitHub API を使う（`GITHUB_TOKEN` はレート制限回避の読み取りのみ） |
| 位置づけ     | API 制限や障害時も効き続ける即時ゲート | 書式ゲートを通ったものに対する追加検査                             |

`docker://` の参照は `pinact.yml` の検査対象から外している（`--exclude '^docker://'`）。
`pinact` はダイジェストで固定した `docker://` の参照を `action can't be pinned`（終了コード 2）にするためで、固定の有無は `actionlint.yml` だけが検査する。

`pinact` は実行時に書式チェックも同時に行うが、それは副産物であり、本ワークフローを追加する目的は上表の 2 行である。

### pinact が読めない書き方の拒否

pinact は YAML を解析せず、1 行ずつ正規表現で `uses:` を読む。
次の書き方は読み飛ばされ、アノテーションの一致も cooldown も検査されないまま成功する。
`pinact.yml` は pinact の実行前に、外部参照がキーと値を 1 行で書いた形かを検査して、それ以外を失敗させる。

| 書き方                                   | 結果 |
| ---------------------------------------- | ---- |
| `- uses: owner/repo@<SHA> # v1.2.3`      | 通る |
| `- { uses: owner/repo@<SHA> }`           | 失敗 |
| `uses: >-` / `uses:` の次の行に値を書く  | 失敗 |
| 値やステップのアンカー（`uses: &a ...`） | 失敗 |

`./` と `$/` で始まる参照、`docker://`、ref（`@`）の無い値は対象外である。
検査するファイルは `.github/workflows` と `.github/actions` の YAML、およびリポジトリ直下から 3 階層下までの `action.yml` / `action.yaml` である。
pinact の設定ファイルで `files` を絞っても広げても、この範囲は変わらない。
`files` を広げて足したファイル（例: `templates/*.yml`）の書き方は、この検査の対象外である。
判定は `tests/pinact.sh` で検証し、`pinact-test.yml` が CI で実行する。

pinact の実行前には、パスの改行も拒否する。
pinact はディレクトリへのシンボリックリンクをたどり、`files` で足した場所も読むため、リポジトリ内（`.git` を除く）のファイル・ディレクトリ・リンクの名前に改行（CR を含む）があれば、場所を問わず job を失敗させる。
該当するパスはログに出ない。

### 閾値の設定

- 既定は **3 日**。スタブ側で `with: { min_age: 7 }` のように上書きできる（`0` で経過日数チェックを無効化）
- 呼び出し元に `.pinact.yaml` / `.github/pinact.yaml` がある場合、`--min-age` は渡さず設定ファイルを優先する
  （CLI フラグは設定ファイルの `rules[].min_age` より優先されるため、渡すと Action 単位の例外指定を握り潰す）
- **`.github/renovate.json` の `minimumReleaseAge` と同じ値にすること。**
  値がずれていると、Renovate が出した更新 PR が `pinact` の min-age で落ち続ける

次の例は既定の 3 日に合わせたもの。Renovate 側の日数を変える場合は、`with: { min_age: N }` か
`.pinact.yaml` の `min_age.value` も同じ日数にする（本リポジトリは `.github/renovate.json` と `.pinact.yaml` をどちらも 3 日にしている）。

```json
// .github/renovate.json
{
  "minimumReleaseAge": "3 days"
}
```

> [!NOTE]
> `minimumReleaseAge` を満たさない更新を、Renovate は PR にせず保留する。
> 更新が止まって見える場合は、まず保留されていないかを確認すること。
> Dependency Dashboard が有効なら、その Issue に「Pending Status Checks」として並ぶ。
> 無効（本リポジトリも無効）の場合は Issue が作られないため、Renovate の実行ログを確認する。
> ただし次の 2 つの場合は `minimumReleaseAge` の待機なしで PR になる。
>
> - 脆弱性修正（`vulnerabilityAlerts` で `minimumReleaseAge: null` にしてある）
> - release timestamp を返さないデータソースの更新（`minimumReleaseAgeBehaviour: timestamp-optional` にしてある）
>
> これらが Action の更新なら `pinact` の min-age に引っかかり得るので、必要なら `.pinact.yaml` の
> `rules[].min_age` で当該 Action を個別に緩める。

### 終了コード

| コード | 意味                                                                             | 対処                                                                                                                       |
| ------ | -------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------- |
| 1      | SHA でピン留めされていない                                                       | `pinact run` で SHA へ置換する                                                                                             |
| 1      | `uses:` が 1 行で書かれていない、または YAML を解析できない（pinact の実行前）   | ログに出た行を手で `uses: <値>` の 1 行に直す。解析できない場合は YAML の構文を直す                                        |
| 1      | 検査対象のパスにタブか改行、またはリポジトリ内の名前に改行（pinact の実行前）    | ファイル名かディレクトリ名からタブと改行を取り除く。該当するパスはログに出ない                                             |
| 2      | 自動修正不可（アノテーションと SHA の不一致、または cooldown 未経過）            | アノテーション不一致なら `pinact run` でコメントを実際の SHA に合わせる。cooldown 未経過なら指定日数が経過してから取り込む |
| 3      | GitHub API エラー・CLI フラグの不正な組み合わせなど、pinact 自体の予期しない失敗 | ワークフローのログを確認し、pinact 自体の実行エラーに対処する                                                              |

## `markdownlint.yml`（Markdown lint）

設定は呼び出し元の `.markdownlint-cli2.jsonc` を使う。

### 入力

| 入力   | 既定    | 用途                                                        |
| ------ | ------- | ----------------------------------------------------------- |
| `fail` | `false` | `true` にすると、違反があればワークフロー実行全体が失敗する |

既定の `false` では、ジョブに `continue-on-error` が付く。これは既存ドキュメントの違反を片付けるまでの猶予で、`lychee.yml` の `fail` と同じ考え方である。ただし既定値は `lychee.yml`（`true`）と逆にしている。`fail` を足す前から呼び出していたリポジトリには違反が残るものがあり、既定を `true` にするとそれらの main への push が一斉に失敗するためである。

`continue-on-error` が成功扱いにするのは実行全体の結論だけで、PR のチェック一覧ではジョブ `markdownlint-cli2` が失敗と表示される。違反を片付けたリポジトリは、スタブで `fail: true` を指定して赤検知に切り替える。

```yaml
jobs:
  markdownlint:
    uses: genzouw/ci-workflows/.github/workflows/markdownlint.yml@<full-commit-SHA> # vX.Y.Z
    with:
      fail: true
```

## `hadolint.yml`（Dockerfile lint）

リポジトリ内の全 Dockerfile を hadolint で検査する。
Dockerfile が無ければ何もせず成功する。

### 入力

| 入力   | 既定    | 用途                                                     |
| ------ | ------- | -------------------------------------------------------- |
| `fail` | `false` | `true` にすると、hadolint の指摘があればジョブが失敗する |

名前・型・既定値は `markdownlint.yml` の `fail` にそろえている。
既定の `false` では、`Run hadolint` ステップに `continue-on-error` が付き、指摘があってもジョブは成功する。
その場合も、警告のアノテーションとジョブサマリーに指摘があったことを出す。
`continue-on-error` をジョブでなくステップに付けているのは、hadolint のインストール失敗まで成功扱いにしないためである。
検査対象を列挙する `List Dockerfiles` ステップにも付けないため、`git ls-files` が失敗した場合と、Dockerfile のパスに改行が含まれる場合は `fail: false` でもジョブが失敗する。

検査対象の列挙は `tests/hadolint.sh` で検証し、`hadolint-test.yml` が CI で実行する。

指摘を片付けたリポジトリは、スタブで `fail: true` を指定して赤検知に切り替える。

```yaml
jobs:
  hadolint:
    uses: genzouw/ci-workflows/.github/workflows/hadolint.yml@<full-commit-SHA> # vX.Y.Z
    with:
      fail: true
```

## `trivy.yml`（脆弱性・設定ミス・シークレットの fs スキャン）

リポジトリ全体を Trivy で走査し、CRITICAL と HIGH の指摘を SARIF で Security タブへ上げる。
走査の種類ごとに SARIF の category を分ける。

| 走査の種類            | SARIF の category | 失敗に切り替える入力 |
| --------------------- | ----------------- | -------------------- |
| 脆弱性 (vuln)         | `trivy-fs`        | なし（常に報告のみ） |
| 設定ミス (misconfig)  | `trivy-misconfig` | `fail_on_misconfig`  |
| シークレット (secret) | `trivy-secret`    | `fail_on_secret`     |

指摘が 0 件でも SARIF を上げる。
修正済みの指摘の code scanning alert は、既定ブランチで 0 件の SARIF が上がった時点で閉じる。

### 入力

| 入力                | 既定    | 用途                                                        |
| ------------------- | ------- | ----------------------------------------------------------- |
| `fail_on_misconfig` | `false` | `true` にすると、設定ミスの指摘があればジョブが失敗する     |
| `fail_on_secret`    | `false` | `true` にすると、シークレットの指摘があればジョブが失敗する |

既定の `false` では、指摘があってもジョブは成功する。
その場合も、警告のアノテーションとジョブサマリーに指摘があったことを出す。
ただし PR が新しい CRITICAL / HIGH の指摘を持ち込むと、ジョブが成功しても code scanning の結果チェックは失敗し得る（[GitHub の既定のしきい値](https://docs.github.com/en/code-security/code-scanning/managing-code-scanning-alerts/triaging-code-scanning-alerts-in-pull-requests)の場合）。
指摘の判定は Trivy の実行と別のステップで行うため、Trivy 自体の失敗は入力にかかわらずジョブを失敗させる。

指摘を片付けたリポジトリは、スタブで入力を `true` にして赤検知に切り替える。

```yaml
jobs:
  trivy:
    uses: genzouw/ci-workflows/.github/workflows/trivy.yml@<full-commit-SHA> # vX.Y.Z
    with:
      fail_on_misconfig: true
```

## `docker-image.yml`（イメージのビルド・脆弱性検査・スモーク）

`hadolint.yml` は Dockerfile の書き方を、`trivy.yml` はリポジトリのファイルを検査する。
どちらもイメージを作らないため、ビルドできない Dockerfile や、ビルドできても動かないイメージを検出できない。
本ワークフローは、イメージをビルドし、そのイメージの脆弱性検査とスモーク（イメージを実際に動かす確認）を行う。

1 ジョブの中で、次の順に実行する。

1. `docker build --pull` でビルドする。
   `RUN apk upgrade` などの層を再利用すると、修正版のパッケージが入らないおそれがあるため、ビルドキャッシュは使わない
2. `trivy image` で CRITICAL と HIGH の脆弱性を検査し、SARIF を Security タブへ上げる（category は `trivy-image`）。
   修正版の無い脆弱性は対象にしない
3. 呼び出し元のスモークのスクリプトを実行する
4. `fail_on_vuln` が `true` で、2 の検査に指摘があれば、ジョブを失敗させる

ビルドが成功していれば、2 が失敗しても 3 を実行し、3 が失敗しても 4 を実行する。
片方の失敗で、もう片方の結果を失わないためである。

### 入力

| 入力           | 既定         | 用途                                                                                                 |
| -------------- | ------------ | ---------------------------------------------------------------------------------------------------- |
| `smoke_script` | なし（必須） | スモークのスクリプトのパス（呼び出し元リポジトリのルートから）。ファイルが無ければジョブが失敗する   |
| `context`      | `.`          | ビルドコンテキスト（呼び出し元リポジトリのルートから）。直下の `Dockerfile` をビルドする             |
| `fail_on_vuln` | `false`      | `true` にすると、`trivy image` の指摘があればジョブが失敗する                                        |

`fail_on_vuln` が `false` のときも、警告のアノテーションとジョブサマリーに指摘があったことを出す。
Trivy 自体の失敗は、入力にかかわらずジョブを失敗させる。
PR が新しい指摘を持ち込んでも、code scanning の結果チェックは、`trivy.yml` の指摘と違って通常は失敗しない。
PR に出るのは、[指摘の行がすべて PR の差分に入るアラートだけ](https://docs.github.com/en/code-security/concepts/code-scanning/code-scanning-alerts)である。
イメージの指摘の場所は、イメージ名（OS のパッケージ）かイメージの中のパス（npm などのパッケージ）になり、通常は差分に入らない。
指摘で PR のチェックを失敗させるには、`fail_on_vuln: true` を指定する。

### 使い方

ビルドしたイメージを同じワークフローで公開しているリポジトリには置かない。
`docker-image.yml` はイメージの artifact もダイジェストも出力しないため、既存のビルドのジョブをこれで置き換えると、公開のジョブへイメージを渡せなくなる。

呼び出し元スタブは [`templates/stubs/docker-image.yml`](templates/stubs/docker-image.yml) を写し、`smoke_script` をリポジトリに置いたスクリプトのパスに合わせる。
指摘を片付けたリポジトリは、`fail_on_vuln: true` を指定して赤検知に切り替える。

```yaml
jobs:
  docker-image:
    permissions:
      contents: read
      security-events: write
    uses: genzouw/ci-workflows/.github/workflows/docker-image.yml@<full-commit-SHA> # vX.Y.Z
    with:
      smoke_script: tests/smoke.sh
      fail_on_vuln: true
```

ジョブの `permissions` は消さない。
雛形のワークフロー全体の権限は `contents: read` だけなので、消すと `security-events: write` が足りず、ワークフローが起動しない。

雛形には、`docker-image` の結果を受ける集約ジョブ `docker-build` がある。
必須チェックには `docker-build` を指定し、ジョブ名を変えない。
集約ジョブの `if: ${{ always() }}` と結果の判定は、両方とも残す。
必須チェックは skipped を成功として扱うため、片方が欠けると、ビルドが失敗しても PR をマージできてしまう。

既存のワークフローにジョブ `docker-build` があれば、雛形を置く PR で削除し、そのジョブで行っていた確認をスモークのスクリプトへ移す。
残すと、2 つのワークフローが同じ名前の check を報告する。
`docker-build` が必須チェックの場合は、[判定があいまいになり、PR をマージできなくなることがある](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-protected-branches/about-protected-branches)。

スタブに `paths` は付けない。
付けると、失敗した後の push で再実行されないことがある。
また、`trivy-image` の解析を上げない PR では、code scanning の `Trivy` の結果チェックが、`trivy.yml` の指摘も含めて判定できなくなる。

### スモークの書き方

スクリプトは、呼び出し元リポジトリのルートで `bash -euo pipefail <smoke_script> <イメージ名>` として実行される。
イメージ名は環境変数 `IMAGE` でも受け取れる。
トークンは渡さない。

- 終了コードだけでなく、出力を期待値と比べる。
  失敗しても終了コードが 0 になるイメージがあるためである
- `docker run` に `--network none` を付ける。
  外部のサービスの状態で結果が変わらないようにするためである
- 呼び出し元の README の使用例を実行する。
  使用例と違うことを実行する場合は、理由をスクリプトのコメントに書く

```bash
#!/usr/bin/env bash
set -euo pipefail
IMAGE="${1:?}"

expected='{"x":1,"y":"c"}'
actual="$(echo '{ "x":1, "y":"c" }' | docker run -i --rm --network none "$IMAGE" -c .)"
if [ "$actual" != "$expected" ]; then
  echo "出力が期待値と違います (期待値: $expected / 実際: $actual)" >&2
  exit 1
fi
```

### 自己テスト

本リポジトリ専用の `docker-image-test.yml` が、`tests/docker-image/` のイメージで `docker-image.yml` を呼び出す。
PR では常に実行し、main への push では `docker-image.yml` か自己テストを変更したときに実行する。
このほかに、週 1 回（毎週月曜）の定期実行がある。
PR を `paths` で絞らないのは、`trivy-image` の解析を上げない PR で、code scanning の `Trivy` の結果チェックが判定できなくなるためである。

この呼び出しで通るのは、指摘が無くスモークが成功する経路だけである。
スモークの失敗、スクリプトが無い場合、指摘がある場合、Trivy 自体が失敗した場合の判定は、`tests/docker-image.sh` で検証し、同じワークフローの別のジョブが実行する。
`docker-image.yml` の `run:` を `yq` で取り出し、終了コードだけをまねる `trivy` のスタブと組み合わせて実行する。
ステップを実行する条件（`if:`）は、このテストでは確かめられない。
変更したときは、前のステップを失敗させて、後のステップが実行されることを別に確かめる。

```bash
bash tests/docker-image.sh
```

## `typos.yml`（スペルミス検出）

既存の lint はいずれも**綴り**を見ていない。

| 既存の検査         | 見ているもの                                          | スペル |
| ------------------ | ----------------------------------------------------- | ------ |
| `markdownlint.yml` | Markdown の構造（見出し階層・箇条書き・行末空白など） | 見ない |
| `shellcheck.yml`   | シェルの構文・クォート・未定義変数                    | 見ない |
| `actionlint.yml`   | ワークフローのスキーマ・式・シェル                    | 見ない |
| `hadolint.yml`     | Dockerfile のベストプラクティス                       | 見ない |

`typos` は「よくある綴り間違い」の辞書に基づく検出で、未知語を片端から報告する
一般的なスペルチェッカとは異なり誤検知が少ない。そのため PR を落とす検査として運用できる。
日本語の文章は辞書に載らないため素通りする。

### 誤検知が出たときの逃がし方

呼び出し元リポジトリのルートに `_typos.toml`（`.typos.toml` / `typos.toml` も可）を置く。

```toml
# 固有名詞・意図的な綴りを辞書へ追加する
[default.extend-words]
ans = "ans"

# ファイル単位で除外する
[files]
extend-exclude = ["vendor/**", "*.min.js"]
```

スタブ側で対象を絞ることもできる。

```yaml
jobs:
  typos:
    uses: genzouw/ci-workflows/.github/workflows/typos.yml@<full-commit-SHA> # vX.Y.Z
    with:
      files: 'src docs README.md'
```

## `semantic-pr.yml`（PR タイトルの規約検査）

`AGENTS.md` 4 章は「コミットメッセージおよび PR タイトルは Conventional Commits に従う」と
定めているが、これを機械的に検査する仕組みが無かった。squash merge では **PR タイトルが
そのままデフォルトブランチのコミットメッセージになる**ため、崩れたタイトルは履歴に恒久的に残る。

### 既定で許可する type

`build` / `chore` / `ci` / `docs` / `feat` / `fix` / `perf` / `refactor` / `revert` / `style` / `test`

### 入力

| 入力                     | 既定                     | 用途                                                                                                               |
| ------------------------ | ------------------------ | ------------------------------------------------------------------------------------------------------------------ |
| `types`                  | 上記 11 種（改行区切り） | 許可する type を絞る・増やす                                                                                       |
| `require_scope`          | `false`                  | scope を必須にする                                                                                                 |
| `validate_single_commit` | `true`                   | コミットが 1 つだけの PR では、squash merge 時に GitHub がそのコミットメッセージを既定に使うため、そちらも検査する |

### `pull_request_target` を使わない

本 Action の上流 README は `pull_request_target` を推奨しているが、本リポジトリでは
`actionlint.yml` が `pull_request_target` を禁止している（fork PR からのシークレット漏洩対策）。
本検査はタイトルの**読み取りだけ**で書き込みを伴わないため、fork からの PR で
読み取り専用トークンになっても成立する。スタブのトリガーは `pull_request` のみにすること。

呼び出し元スタブは [`templates/stubs/semantic-pr.yml`](templates/stubs/semantic-pr.yml) を写す。
本文だけの編集で起動した実行が、実行中のタイトル検査を取り消さないように、`concurrency` は付けない。

> [!NOTE]
> Renovate の PR タイトルは、`semanticCommits` が `"disabled"` だと
> `Update X to vY` になり本検査で落ちる。既定値の `"auto"` はコミット履歴からの
> 判定で、履歴の内容によっては `"disabled"` と判定される。
> 展開先の `.github/renovate.json` では `"semanticCommits": "enabled"` を明示し、
> `github-actions` manager に `"semanticCommitType": "ci"` を指定すること。

## `lychee.yml`（リンク切れ検出）

`markdownlint.yml` は Markdown の**構造**しか見ないため、リンクの書式が正しければ
参照先が消えていても通過する。外部サービスの終了やリポジトリのリネームで URL が
静かに死ぬのは、ドキュメント中心の公開リポジトリで実際に起きている。

| 検査               | リンクの書式                | リンク先の生死 |
| ------------------ | --------------------------- | -------------- |
| `markdownlint.yml` | 見る（MD034 bare URL など） | 見ない         |
| `lychee.yml`       | 見ない                      | **見る**       |

### 公式 Action を使わない理由

公式 Action ではなく、リリースバイナリを **公式 `.sha256` で検証**してから導入する
（`actionlint.yml` / `trivy.yml` と同じ方式）。

本リポジトリの Actions 許可リスト（`allowed_actions: selected`）には `lycheeverse/lychee-action` が含まれている。
ただし reusable workflow 内の Action には呼び出し元の許可リストが適用されるため、バイナリを直接導入すると呼び出し元の設定に左右されない。

### 不安定さへの対処

外部ホストへ HTTP を出すため、他のワークフローより不安定になりやすい。既定で次を入れている。

- `--max-retries 3`：一時的な失敗を再試行する
- `--accept 200,204,206,429`：レート制限（429）を失敗扱いにしない
- `--cache --max-cache-age 1d` + `actions/cache`：同じ URL への再問い合わせを減らす
- `schedule`（毎週月曜 06:00 JST）：差分が無くてもリンク腐敗を定期的に拾う

ボット避けで恒久的に 4xx / 999 を返すホスト（LinkedIn・X など）は、
呼び出し元リポジトリのルートに `lychee.toml` を置いて除外する。

```toml
exclude = [
  '^https://www\.linkedin\.com/',
  '^https://(x|twitter)\.com/',
]
```

### 段階導入

既にリンク腐敗があるリポジトリでは、片付けるまで `fail: false` で報告のみにできる
（`free-policy.yml` の `enforce` と同じ考え方）。結果は job summary に出る。

```yaml
jobs:
  lychee:
    uses: genzouw/ci-workflows/.github/workflows/lychee.yml@<full-commit-SHA> # vX.Y.Z
    with:
      fail: false
```

## `free-policy.yml`（完全無料ポリシーチェック）

各リポジトリの `AGENTS.md` が定める完全無料ポリシー（本リポジトリでは 1 章「公開 OSS で完全無料の SaaS・AI・ツールのみを利用する」）のうち、**構文的に判定できる違反パターンのみ**を検出する。違反時のメッセージは章番号を出さず、「完全無料ポリシーの章」として案内する。章番号は呼び出し元のリポジトリごとに異なるため。

### 検出するもの

| #   | 検出内容                                                                                 | 根拠                                        |
| --- | ---------------------------------------------------------------------------------------- | ------------------------------------------- |
| 1   | 許可リストに無い `secrets.*` 参照、および `secrets: inherit`                             | 従量課金 API キーの Secrets 登録は MUST NOT |
| 2   | 従量課金 API キーを示す変数名（`*_API_KEY` / `*_API_TOKEN` / プロバイダ名付きの鍵・URL） | 同上（`vars.*` や平文での指定も検出する）   |
| 3   | 課金可能な LLM / 検索 API のエンドポイントホスト名                                       | OpenAI 互換エンドポイント経由も MUST NOT    |

キー名のブラックリスト維持を避けるため、1 は**ホワイトリスト方式**を採る。既定の許可リストは `GITHUB_TOKEN` のみで、それ以外の参照はすべて違反になる。

1 が見るのは**式（`${{ ... }}`）の内側に現れる `secrets` コンテキストの参照だけ**である。`run:` 内の Python 標準ライブラリ呼び出し（`secrets.token_hex(8)`）やファイル名（`.secrets.baseline`）のように、式の外にある文字列は対象にしない。複数行にまたがる式、`secrets['NAME']` の添字参照、大文字小文字の違い（`SECRETS.name`）も同じ参照として扱う。添字が動的な参照（`secrets[format(...)]`）は、どの Secret を読むか静的に決まらないため常に違反とする。

2 と 3 も大文字小文字を区別しない。2 は行を識別子（英数字と `_` の並び）に分け、大文字に揃えてから鍵名パターンと照合する。`openai-api-key` のようなハイフン区切りの名前は、`-` を `_` に読み替えた名前（`OPENAI_API_KEY`）でも照合する。読み替えた名前は、末尾の語（`KEY` / `TOKEN` など。複数形と連番の数字を含む）が単語の終わりにある場合だけ合致する（`hf-tokenizers` は鍵名とみなさない）。キャッシュのキー名（`hf-cache-key` など、`cache` の直後の `key` / `keys`）の `key` は、読み替えた名前では末尾の語とみなさない。行内マーカーの判定も同じ読み替えをする。ハイフン区切りの名前を許可するときは、`allowed_secrets` に `_` 区切りで指定する。許可した名前を含むハイフン語は、汎用の鍵名パターンでは違反にしない（プロバイダ名付きになる場合は違反にする）。Action の `with:` に小文字で書いた入力名（`anthropic_api_key` / `claude_code_oauth_token`）も、`ANTHROPIC_API_KEY` と同じく検出する。3 はホスト名を大文字小文字を区別せずに照合する（`API.OpenAI.com` も `api.openai.com` と同じく検出する）。

走査対象は、`.github/` 配下の YAML / JSON / JSON5、リポジトリルート直下の Renovate 設定（`renovate.json` / `renovate.json5` / `.renovaterc` / `.renovaterc.json` / `.renovaterc.json5`）、composite action 定義（`action.yml` / `action.yaml`）のみ。ポリシーが禁止しているのは「CI/CD および自動化ワークフローへの組み込み」であり、`AGENTS.md` や README がポリシー解説として鍵名を列挙しているのを誤検知しないための限定である。

### 検出ロジックのテスト

検出ロジックは `tests/free-policy.sh` で検証する。`free-policy.yml` の `run:` を `yq` で取り出し、実行時に生成したフィクスチャ（一時ディレクトリの git リポジトリ）に対して実行して、終了コードと検出行を期待値と突き合わせる。`free-policy.yml` 自身のセルフスキャンは inputs が常に空で、違反を検出する経路と `allowed_secrets` を渡した経路を通らないため、別に用意している。

```bash
bash tests/free-policy.sh
```

- bash 4.4 以上と `yq`（mikefarah 版）が必要
- PATH にある awk 実装（`awk` / `gawk` / `mawk`）のすべてで実行する。`FREE_POLICY_TEST_AWKS="gawk mawk"` のように指定すると、その実装だけで実行する
- CI では本リポジトリ専用の `free-policy-test.yml` が、`free-policy.yml` かテストを変更したときと、週 1 回（毎週月曜）に実行する。定期実行は、ランナー同梱の `yq` / `awk` がイメージ更新で変わり、こちらが何も変更していないのに検出が壊れる場合に気づくためのもの。失敗の通知は、GitHub の既定では最後にこのワークフローの `schedule` を変更した人に届く
- 検出ロジックを変更するときは、変更内容に対応するケースをフィクスチャに足す。フィクスチャをファイルとして `.github/` 配下や `*/action.yml` に置くとセルフスキャンが違反として検出するため、スクリプト内で生成する

### 検出しないもの（レビュー運用でカバー）

- 有料プラン / 有料トライアル / クレジットカード登録を要する SaaS の導入
- リポジトリオーナーへの新規 Secret 発行依頼
- そのサービスが「無料枠」型かどうかの判定

いずれも意味的な判断が必要で、CI では誤検知・見逃しの両方が避けられないため実装しない。なお **Action の SHA ピン留めは `actionlint.yml`（「Reject non-SHA action references in `uses:`」）が強制している**ため、本ワークフローでは重複して実装していない（`zizmor.yml` もピン留めされていない参照を検出するが、`fail_on_severity` を渡さない呼び出しでは報告のみで、マージは止めない）。

### 段階導入と例外

- `enforce`（boolean、既定 `true`）を `false` にすると、違反を検出しても job は成功し `::warning::` のみを出す。新規導入時は `false` で誤検知を観察し、問題がなければ `true`（既定）へ切り替える。警告のみで成功した場合は、ジョブサマリにもその旨を出す
- ただし、**マーカーでも `allowed_secrets` でも除外できない違反（下の 2 項目: プロバイダ名付きの鍵名・課金可能な API のホスト名を含む行、動的な添字や `secrets` コンテキスト全体の参照）が 1 行でもあれば、`enforce: false` でも job は失敗する**。除外する手段が無い違反は、観察しても「該当の処理を CI から取り除く」以外の結論にならないため。通してしまうと、マーカーで通せなくした行を、スタブに `enforce: false` を 1 行足すだけで通せる。`enforce: false` で観察できるのは、マーカーか `allowed_secrets` で除外できる種類の検出だけである
- 走査対象のパスに改行（CR を含む）が含まれる場合も、ファイル名をログに出さずに `enforce: false` でも job を失敗させる
- 正当な例外は、対象行に `free-policy: allow <理由>` を含むコメントを書くことで除外する。別ファイルの allowlist ではなく行内マーカー方式にしているのは、例外の追加が必ず差分レビューに現れるようにするため
- ただし、**プロバイダ名付きの鍵名（`OPENAI_API_KEY` など）か、課金可能な API のホスト名（`api.openai.com` など）を含む行は、マーカーを付けても除外されない**。`AGENTS.md` が名指しで MUST NOT としている鍵を、マーカー 1 つで通せないようにするため（失敗時のログがマーカーを案内するので、制限が無いと CI を通したいエージェントがそのまま足せてしまう）。鍵名・Secret 名・ホスト名は大文字小文字を区別せずに照合する（小文字で書いた `openai_api_key` も `OPENAI_API_KEY` と同じく扱う）。プロバイダ名は識別子の先頭か `_` の直後から始まる場合だけ合致する。`ALEXA_REFRESH_TOKEN`（`EXA` を名前の途中に含むだけ）のような鍵は、プロバイダ名付きの鍵名として扱わない（検出 2 に出ず、`allowed_secrets` にも指定できる）。一方、`MY_HF_TOKEN` のように接頭辞の後ろに `_` を挟んだ名前はプロバイダ名付きの鍵名として扱う
- 判定は変数名とホスト名だけを見て、値は見ない。ランナー上のローカル LLM（Ollama / llama.cpp）に向ける場合も、`OPENAI_BASE_URL: http://localhost:11434/v1` や `OPENAI_API_KEY: ollama` のようにプロバイダ名付きの変数名を書いた行は、マーカーでも `allowed_secrets` でも除外できない。`run:` の中で別名から詰め替える行（`export OPENAI_BASE_URL="$LLM_BASE_URL"`）も走査対象なので同じく違反になる。ワークフローにはプロバイダ名を含まない変数名（`LLM_BASE_URL` など）だけを書き、クライアントへは引数で渡すか、走査対象外のスクリプト（`.github/` の外に置いたシェルスクリプトなど）の中で設定する
- 動的な添字（`secrets[format(...)]` など）と `secrets` コンテキスト全体の参照（`toJSON(secrets)`、ワイルドカードで一括参照する `secrets.*`）も、マーカーを付けても除外されない。どの Secret を読むか静的に決まらず、行にプロバイダ名が現れなくてもプロバイダの鍵を読めるため
- マーカーで除外できるのは、汎用の鍵名パターン（`*_API_KEY` / `*_API_TOKEN` / `*_SECRET_KEY`）だけに合致する行と、`secrets: inherit`、許可リスト外の Secret 名を静的に書いた `secrets.NAME` 形式の参照である。このうち `secrets: inherit` と、プロバイダの鍵を別名で登録した Secret の参照（`secrets.LLM_CRED` のような名前）は、構文からは中身を判定できないためマーカーで通る。マーカーの追加は差分に現れるので、理由の妥当性はレビューで確認する
- 同じ Secret を何度も参照するリポジトリでは、`allowed_secrets`（string、既定は空）に許可する名前をカンマ・空白・改行区切りで渡す。指定した名前は、大文字小文字を区別せずに、検出 1（`secrets.*` 参照）と検出 2（鍵変数名）の両方で除外される。こちらもスタブの差分に現れるため、レビューで可視化される点は行内マーカーと変わらない
- `allowed_secrets` に、検出 2 の鍵名パターンに合致する名前（`OPENAI_API_KEY` などのプロバイダ名付きの名前、`GOOGLE_API_KEY` のような `*_API_KEY` / `*_API_TOKEN` / `*_SECRET_KEY` 形式の名前）を指定すると、設定エラーとして job が失敗する（`enforce: false` でも失敗する）。完全無料ポリシー（本リポジトリの `AGENTS.md` では 1.1）が名指しで MUST NOT としている鍵と未知のプロバイダの鍵を、リポジトリ単位の一括許可で通さないため。例外は名前に `GITHUB` を単語として含み、プロバイダ名付きパターンに合致しないもの（`REVIEWDOG_GITHUB_API_TOKEN` など）で、GitHub 自身の資格情報は課金を伴わないため許可する。プロバイダ名付きかどうかの判定は検出 2 と同じ境界（識別子の先頭か `_` の直後）で行うため、`ALEXA_REFRESH_TOKEN` のようにプロバイダ名を名前の途中に含むだけの名前は指定できる

```yaml
jobs:
  free-policy:
    uses: genzouw/ci-workflows/.github/workflows/free-policy.yml@<full-commit-SHA> # vX.Y.Z
    with:
      enforce: false # 誤検知観察中。観察後に削除して既定の true に戻す
```

```yaml
jobs:
  free-policy:
    uses: genzouw/ci-workflows/.github/workflows/free-policy.yml@<full-commit-SHA> # vX.Y.Z
    with:
      # デプロイ用の OIDC ロールと、reviewdog が GITHUB_TOKEN を受け取る環境変数名。
      # どちらも課金を伴わないため許可する。
      allowed_secrets: |
        AWS_ROLE_ARN
        REVIEWDOG_GITHUB_API_TOKEN
```

## `fallow.yml`（TS/JS の変更ファイル品質ゲート）

[fallow](https://github.com/fallow-rs/fallow) でリポジトリを依存グラフとして読み、**その PR が変更したファイル**の未使用コード・重複・複雑度を判定する。ただし、変更によって新たに生じた未使用ファイル・未使用 export は、変更ファイルの外も対象になる（例: ある export の最後の import を消すと、定義側のファイルを触っていなくても指摘する）。TS/JS を持たないリポジトリから呼ばれた場合は「対象が無ければスキップ」する（`hadolint.yml` / `shellcheck.yml` と同じ方式）。

### 既存の検査との役割分担（重複ではない）

|                  | 各リポジトリの ESLint                | `fallow.yml`                                          |
| ---------------- | ------------------------------------ | ----------------------------------------------------- |
| 解析の単位       | 1 ファイル（ファイル内で閉じた規則） | リポジトリ全体の依存グラフ                            |
| 検出できるもの   | 未使用変数、構文上の不備             | 未使用 export・到達不能ファイル・循環依存・コピペ重複 |
| ファイルをまたぐ | 見ない                               | 見る                                                  |

`typos.yml` は綴り、`markdownlint.yml` は Markdown 構造、`trivy.yml` / `gitleaks.yml` は脆弱性とシークレットを見るもので、いずれもコード品質は扱わない。

### knip との併用

knip を使うリポジトリ（`toique` / `hyakuninissyu` / `monopo`）も、本ワークフローを併用してよい。
未使用 export・到達不能ファイル・未使用依存の検出は knip と重なるが、重複コードと複雑度の判定は knip に無いためである。

併用には次の負担がある。

- fallow は `knip.jsonc` を読まないため、「これは未使用ではない」という除外は両方の設定に書く
- 両者の dead-code の判定は一致するとは限らない

fallow へ一本化する場合は、`knip.jsonc` の除外を fallow の設定へ移し（`fallow migrate` が knip 設定の変換を持つ）、判定の差を切り分けてから knip を廃止する。

この併用は、共通章（`templates/AGENTS.common.md` の 1.1）の「導入済みのツールと機能が重複する追加」の禁止に対する例外として、上の理由で認める。
共通章と各リポジトリの `AGENTS.md` への例外の反映は [#248](https://github.com/genzouw/ci-workflows/issues/248) で扱う。

### なぜ `command: audit`（変更ファイル限定）なのか

導入時点の実測で、対象リポジトリはいずれも既存コードに指摘を持っている。

| リポジトリ     | フルスキャンの結果                    |
| -------------- | ------------------------------------- |
| hyakuninissyu  | dead-code 75 件 / 重複 5 / 複雑度 9   |
| toique         | dead-code 12 件 / 重複 16 / 複雑度 36 |
| monopo         | dead-code 2 件 / 重複 13 / 複雑度 33  |
| kakezan-manabo | dead-code 16 件 / 複雑度 6            |
| dice-api       | dead-code 5 件                        |

フルスキャンを赤検知にすると、その PR と無関係な負債で全 PR が落ちて検査として機能しない。`audit` は判定を merge-base からの変更ファイルと、その変更で新たに生じた未使用ファイル・未使用 export（変更ファイルの外を含む）に限定するため、既存の負債を無視して「これから増えるもの」だけを止められる。`trivy.yml`（今あるものの報告）と `dependency-review.yml`（これから増えるものの遮断）の関係と同じで、本ワークフローは後者にあたる。

### トリガーの制約

`audit` は base との merge-base を必要とするため、**スタブのトリガーは `pull_request` のみ**にすること。checkout は `fetch-depth: 0` で行っている（reusable workflow 側で設定済み）。

これは散文の約束ではなく、**reusable workflow 側が強制する**。`github.event.pull_request.base.sha` が空になる呼ばれ方（`push` / `merge_group` など）では `::error::` + exit 2 で落ちる。CLI の merge-base 自動検出に委ねると、`main` 上での実行では merge-base が HEAD 自身になり、**変更ファイル 0 件のまま `audit` が pass してジョブが緑になる**（起動しているように見えて何も検査していない状態）ため。

```yaml
name: fallow

on:
  pull_request:
    branches: [main, master]
    paths:
      - '**/*.ts'
      - '**/*.tsx'
      - '**/*.mts'
      - '**/*.cts'
      - '**/*.js'
      - '**/*.jsx'
      - '**/*.mjs'
      - '**/*.cjs'
      - '**/*.vue'
      - '**/*.svelte'
      - '**/package.json'
      - '.fallowrc.json'
      - '.fallowrc.jsonc'
      - 'fallow.toml'
      - '.fallow.toml'
      - '.github/workflows/fallow.yml'

concurrency:
  group: fallow-${{ github.ref }}
  cancel-in-progress: true

permissions:
  contents: read

jobs:
  fallow:
    uses: genzouw/ci-workflows/.github/workflows/fallow.yml@<full-commit-SHA> # vX.Y.Z
```

TS/JS のソースの検出は `tests/fallow.sh` で検証し、`fallow-test.yml` が CI で実行する。

### 入力

| 入力             | 既定   | 用途                                                                                    |
| ---------------- | ------ | --------------------------------------------------------------------------------------- |
| `version`        | `""`   | fallow CLI のバージョン。空なら本ワークフロー側の既定値（`FALLOW_DEFAULT_VERSION`、SSoT）を使う。指定するなら 3.59.0 以降（`--fail-on-findings` が必要なため） |
| `fail_on_issues` | `true` | `false` にすると指摘があっても job は成功する（段階導入用）                             |

`version` 入力そのものの既定値は空文字で、実際に使われるバージョンは `.github/workflows/fallow.yml` の job の `env` にある `FALLOW_DEFAULT_VERSION` が持つ。**バージョンのリテラルをこの表に書かない**のは、Renovate が更新するのはワークフロー側だけで、README が古い値を指し続けるのを避けるため。現在の値は [`fallow.yml` の `FALLOW_DEFAULT_VERSION`](.github/workflows/fallow.yml) を参照すること。

### 公式 Action（`fallow-rs/fallow`）を使わない理由

本リポジトリと配布先リポジトリはいずれも Actions の許可リストが **`selected`**（`github_owned` + `verified` + 個別許可パターン）に設定されている。許可されていないサードパーティ Action を参照したワークフローは、**実行される前に `startup_failure` で落ちる**。

この失敗は check context を報告しないため、**PR のチェック一覧にも `gh pr checks` にも現れない**（緑に見えるが実際には何も実行されていない）。実際に公式 Action 版を push して確認した挙動である。

```console
$ gh run list --branch <branch> --json name,conclusion
fallow      startup_failure   ← チェック一覧には出ない
```

Action を使うには対象全リポジトリの許可リスト変更が必要で、かつ許可リストは genzouw.com の Terraform 側にあるため、CI の定義とは別の場所で二重管理になる。CLI は npm から取得してローカルで完結するためこの制約を受けない。`gitleaks` / `hadolint` を公式バイナリの直接実行にしているのと同じ判断。

副次的な利点として、PR コメント用トークンの発行先（`api.fallow.cloud`）を含む外部 SaaS への経路が構成から完全に消える。

### 解析前に依存をインストールする

`node_modules` が無いと fallow は各パッケージの `exports` / conditional exports を読めず、「import と依存が誤報告されうる」と自ら警告する。実測でも差が出た。

| dice-api            | dead-code の検出                        |
| ------------------- | --------------------------------------- |
| `node_modules` あり | 5 件                                    |
| `node_modules` なし | **6 件**（未解決 import が 1 件増える） |

そのため解析の前に依存をインストールする。インストーラは **npm に一本化**している。Node.js と npm だけが runner にプリインストールされているためで、bun / pnpm を入れるには公式 Action か野良スクリプトが必要になり、前者は許可リスト（`selected`）に阻まれ、後者は供給網リスクを持ち込む。

- `package-lock.json` があれば `npm ci`、無ければ `npm install`
- **`npm ci` が失敗したら `npm install` にフォールバックする。** lockfile と `package.json` がずれていると `npm ci` は `EUSAGE` で必ず落ちる（dice-api が実際にこの状態で、`Missing: cac@6.7.14 from lock file`）。ここで諦めると、誤検知が出やすいリポジトリほど `node_modules` 無しで解析されることになるため、lockfile を無視してでも依存を入れる方へ倒している
- `bun.lock` しか無いリポジトリ（toique / monopo / hyakuninissyu）では lockfile どおりの解決にはならないが、fallow が必要とするのは各パッケージの `exports` 情報であってバージョンの厳密一致ではない
- **`npm install` が失敗したら `--legacy-peer-deps` を付けて 1 回だけ再試行する。** npm は peer 依存の衝突を `ERESOLVE` で拒否するが、bun は拒否しない。そのため `bun.lock` しか無いリポジトリでは、bun なら入る依存が npm では入らないことがある（hyakuninissyu が実際にこの状態で、`@babel/core@8` と `@vue/vue3-jest` の peer `@babel/core@7.x` が衝突する）。fallow が読むのは各パッケージの `exports` であって peer の整合ではない。最初から付けないのは、通常どおり入るリポジトリで peer の自動インストールを止めないため
- `--ignore-scripts` を付けて `postinstall` を実行しない。依存を「読む」だけが目的で、ビルドも実行もしないため
- **再試行にも失敗したら、解析を行わずに `::error::` + exit 2 で終了する。** `node_modules` 無しの解析は誤検知が増えることが上表のとおり実測で分かっており、そのまま走らせると「根拠の弱い赤」で無関係な PR を落とすことになる。exit 2 は「fallow 自体の失敗」と同じ扱いで、`fail_on_issues` と無関係に常に失敗する
- `package.json` を持たないリポジトリでは依存のインストールを飛ばすが、同じ理由で `::warning::` を残す。黙って続けると「精度の落ちた解析が緑だった」状態を見分けられなくなるため

### 指摘の出しかた（アノテーション + ジョブサマリー）

解析は **1 回だけ**走らせて JSON を中間成果物（`${{ runner.temp }}/fallow-audit.json`）にし、そこから `fallow report --from` で 2 つの表示面を描画する。

| 表示面               | 形式                 | 出る場所                     |
| -------------------- | -------------------- | ---------------------------- |
| インラインの指摘     | `github-annotations` | PR の Files changed の該当行 |
| 一覧（件数と内訳表） | `github-summary`     | Actions のジョブサマリー     |

`--format human` を標準出力に流すだけだと、赤くなった開発者は Actions のジョブログを開いて該当行まで遡らないと何を指摘されたのか分からない。`fail_on_issues: false`（段階導入用）ではジョブが緑のまま結果がログの奥に埋まるため、「報告のみ」が誰にも報告されない状態になる。

どちらの形式もログベースの workflow command / job summary なので、**write 権限を持たない fork PR でも描画される**（`permissions: contents: read` のまま使える）。描画の失敗は `|| true` で握りつぶし、判定結果（audit の終了コード）には影響させない。

### CLI バージョンの更新は Renovate が行う

CLI は npm 経由で取得されるため SHA ピン留めができず、バージョン固定が再現性を保つ唯一の手段になる。そのため job の `env` の `FALLOW_DEFAULT_VERSION` を単一の信頼できる情報源 (SSoT) とする。

`FALLOW_DEFAULT_VERSION` の直前には `# renovate: datasource=npm depName=fallow` の注釈があり、`.github/renovate.json` の `customManagers` が更新 PR を出す。`minimumReleaseAge`（公開から 3 日）もこの PR に効く。

本リポジトリには TS/JS のソースが無く、取得から audit までがスキップされる。それでは版の更新 PR で取得に失敗しても CI が緑になるため、本リポジトリのセルフテストでだけ「Verify fallow CLI (self-test)」が既定の版を取得して `--version` を実行する。

ただしこの確認は取得までで、`audit` や `report --from` の引数・終了コードの変化は検出できない。更新 PR は、TS/JS を持つ呼び出し元で試してからマージする。

また、外部バイナリを取る既存 6 経路（`actionlint.yml` / `hadolint.yml` / `lychee.yml` / `pinact.yml` / `trivy.yml` / `.github/actions/setup-gitleaks/action.yml`）は `.sha256` を併せて取得して `sha256sum -c` で照合しているが、**npm レジストリ経由で取る fallow と `renovate-config-validator.yml` はこの照合を持たない**。npm レジストリ経由の取得にはリリースごとの公開チェックサムが無いためで、fallow は代わりに npm レジストリの整合性と fallow 自身のバイナリ署名検証（`fallow --version` が `verified: yes ... signed` を出す）に委ねている。任意コード実行の面は `npx --yes --ignore-scripts` で `postinstall` を実行しないことで抑えている（renovate 側は「`renovate-config-validator.yml`」節の「仕様」を参照）。

### 終了コードの扱い

| コード | 意味                    | 本ワークフローの挙動                    |
| ------ | ----------------------- | --------------------------------------- |
| 0      | 指摘なし / verdict pass | 成功                                    |
| 1      | 指摘あり / verdict fail | `fail_on_issues` に従う（既定は失敗）   |
| 2 以上 | fallow 自体の失敗       | **`fail_on_issues` と無関係に常に失敗** |

`audit` には `--fail-on-findings` を付け、**重大度が `warn` の指摘も失敗として扱う**。fallow 4 は複雑度・重複・未解決 import などの既定の重大度が `warn` で、フラグなしでは `warn` だけの指摘が終了コード 0 になり、ゲートを素通りするためである。呼び出し元の設定で `warn` と明示したルールも失敗になる。止めたくないルールは、呼び出し元の fallow の設定（`.fallowrc.json` など）の `rules` で `off` にする。

fallow が定義している終了コードは 0〜8 と 10〜13（4〜6 は runtime coverage サイドカー、7 はネットワーク障害、10〜13 はアップロード系）だが、本ワークフローは `case` の `*)` で 2 以上を一括して落とすため、個別に列挙しない（[fallow README「Output and exit codes」](https://github.com/fallow-rs/fallow#output-and-exit-codes)）。

指摘の検出と fallow 自体の故障を区別している。区別しないと、CLI が壊れて何も解析していない状態が「指摘なし」と同じ緑になる。

ただし `npx` は**パッケージの解決に失敗したときも exit 1 を返す**ため、終了コードだけでは「指摘あり」と区別できない。`fail_on_issues: false` の構成だと、fallow が一度も動いていないのに「指摘を検出したが成功扱いにする」という事実と異なる警告とともに緑になる。そのため audit の前に `fallow --version` で取得可否を単独で確認し、失敗した場合は `fail_on_issues` と無関係に exit 2 で落とす（取得に成功していれば `npx` のキャッシュに載るため、続く audit でダウンロードは発生しない）。

### 課金について

静的解析部分は MIT ライセンスで、ライセンスキー・API キー・Secrets をいずれも必要としない（[LICENSE](https://github.com/fallow-rs/fallow/blob/main/LICENSE) / [docs.fallow.tools](https://docs.fallow.tools/)「Free static analysis of code and styles」）。有料なのは本番トレースを取り込む Fallow Runtime だけで、本ワークフローはこれを使わない。

## `renovate-config-validator.yml`（Renovate 設定の構文検証）

`actionlint.yml` の検査対象は `.github/workflows/**` と `.github/actions/**` だけで、`renovate.json` は見ない。
`schedule` の cron 書式や存在しないオプション名を書き間違えても、Renovate が実行時に設定エラーを報告するまで気づけず、依存更新 PR が黙って止まる。

`renovate-config-validator` は Renovate 自身と同じスキーマ検証を行う。Renovate 本体の探索対象（`lib/config/app-strings.ts` の `configFileNames`）に揃えた次のいずれかが存在すれば検証し、どれも無ければスキップして成功する。

- `renovate.json` / `renovate.jsonc` / `renovate.json5`
- `.github/renovate.json` / `.github/renovate.jsonc` / `.github/renovate.json5`
- `.gitlab/renovate.json` / `.gitlab/renovate.jsonc` / `.gitlab/renovate.json5`
- `.renovaterc` / `.renovaterc.json` / `.renovaterc.jsonc` / `.renovaterc.json5`

`package.json` 内の `renovate` キーは、`package.json` の存在だけでは設定の有無を判定できないため対象外（検証もされない）。

### 仕様

| 項目               | 内容                                                                                                                                                                 |
| ------------------ | -------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| バージョン         | 既定値は workflow の job の `env` にある `RENOVATE_DEFAULT_VERSION`（`inputs.version` で上書き可）。SHA ピンできない npm 経由の取得のため、この既定値が単一の信頼できる情報源 |
| 判定               | `--strict`。非推奨オプションなどの警告も失敗にする                                                                                                                   |
| Node.js            | 既定の版の renovate の engines に合わせた版を `actions/setup-node` で入れる（版は workflow にだけ書く。`inputs.version` で上書きしても変わらない）                   |
| install スクリプト | `--ignore-scripts` で実行しない。ただし RE2 で正規表現（`matchStrings` など）を検証するため、`re2` だけ `npm rebuild` で有効化する。RE2 を読み込めなければ失敗にする |

- バージョンの更新は Renovate が行う（`RENOVATE_DEFAULT_VERSION` の直前の `# renovate: datasource=npm depName=renovate` の注釈を `.github/renovate.json` の `customManagers` が拾う。`minimumReleaseAge` もこの PR に効く）。バージョンは workflow の `RENOVATE_DEFAULT_VERSION` にだけ書く（README には数値を書かない）
- 検出したファイルだけを引数に渡し、`--no-global` で repo config として検証する。`--no-global` が無いと global config として検証され、repo config に対して誤検知する。引数を渡さないと `package.json` 内の `renovate` キーまで検証対象になり、上記の対象外の方針と食い違うため
- 取得物の照合は npm レジストリの整合性（`npm install` が照合する `integrity`）に委ねており、`.sha256` の照合は無い（fallow と同じく、npm 経由の取得にはリリースごとの公開チェックサムが無いため）。任意コード実行の面は `--ignore-scripts` で抑え、install スクリプトを実行するのは `npm rebuild` で有効化する `re2` だけに限っている

### `dependencyDashboard` の真偽値指定が検証で失敗する場合

`dependencyDashboard` を `true` / `false` で指定した設定は、既定のバージョンの `--strict` で要移行と判定されて失敗する。
次のようにキーを削除し、`extends` の末尾にプリセットを追加する。

| 移行前                         | `extends` の末尾に追加するプリセット |
| ------------------------------ | ------------------------------------ |
| `"dependencyDashboard": false` | `:disableDependencyDashboard`        |
| `"dependencyDashboard": true`  | `:dependencyDashboard`               |

プリセットによる指定は、オブジェクト形式（`{"enabled": false}`）を受け付けない旧バージョンの検証にも通る。
そのため呼び出し側は、参照する SHA を更新する前に設定を直せる。

### 呼び出し側スタブ

`paths` を Renovate 設定に絞る（GitHub の `paths` は `{,c,5}` のようなブレース展開に対応しないため `*` で書く）。設定を触らない PR で Node.js と renovate を取得しないための絞り込みで、必須チェックにする場合は paths フィルタを付けないこと（運用契約 2 と同じ理由）。

呼び出し元スタブは [`templates/stubs/renovate-config-validator.yml`](templates/stubs/renovate-config-validator.yml) を写す。

## 運用契約（重要）

1. **job の `name` を変更しない。** 呼び出し側では `<スタブjob名> / <本体job名>`（例: `gitleaks / Scan for leaked secrets`）が check context になり、genzouw.com の Terraform（`terraform/environments/github/main.tf` の `common_required_checks`）が必須チェック名として参照している。本リポジトリ自身の PR ではワークフローを直接実行するため、check context は本体の job 名だけ（例: `typos (spell check)`）になり、同じファイルの `ci-workflows` の定義が参照している。変更する場合は Terraform と同時に更新すること
2. `gitleaks` / `trivy` / `zizmor` / `free-policy` には **paths フィルタを付けない**（必須チェックのため、context が報告されないPRが発生するとマージ不能になる）。本リポジトリでは `actionlint` / `typos` / `renovate-config-validator` / `semantic-pr` / `dependency-review` も必須チェックのため、これらのワークフローの `pull_request` にも付けない。この 5 本の呼び出し側スタブは、必須チェックにしない限り `paths` を付けてよい
3. **reusable workflow 側に workflow レベルの `concurrency` を定義しない。** 呼び出し元スタブと同一グループ名になると「Canceling since a deadlock was detected」で startup_failure する。concurrency はスタブ側でのみ定義する
4. 破壊的変更（job 名変更・チェックの厳格化）はタグのメジャーバージョンを上げる
5. **破壊的変更には Conventional Commits の `!` または `BREAKING CHANGE:` を必ず付ける。** タグは `auto-tag.yml` がコミットメッセージだけを見て自動採番するため、job 名を変えたのに `!` を付けないと、コミット種別に応じて minor（`feat:` 等）または patch（`fix:` / `ci:` 等）としてリリースされ、呼び出し側の必須チェックが黙って壊れる（後述）
6. **`fallow.yml` は本リポジトリでは自己検査されない。** ci-workflows は TS/JS を持たないため `detect` ステップが必ず `found=false` を返し、`Install dependencies` と `Audit changed files` は一度も実行されない（本リポジトリの PR では 5 秒で success する）。`markdownlint.yml` / `typos.yml` が自リポジトリで実動作するのとは対照的に、`case` の分岐ミス・`ENFORCE` の比較崩れ・`installed` フラグの取り違えなど **actionlint が構文で拾えない種類の壊れ方は緑のまま通る**。この 100 行超の bash を変更したときは、TS/JS を持つ対象リポジトリの PR で実挙動を確認すること。導入時は draft PR で次の 6 パターンを確認した
   - TS/JS 無し（`detect` でスキップ）
   - `package-lock.json` あり（`npm ci` 成功）
   - `npm ci` が `EUSAGE` で失敗 → `npm install` へフォールバック
   - `bun.lock` のみ（`npm install` で近似）
   - `npm install` が `ERESOLVE` で失敗 → `--legacy-peer-deps` で再試行（hyakuninissyu、2026-09-26 に追加）
   - 変更ファイルに新規の指摘あり（`fail_on_issues: true` で失敗）
   - 同上を `fail_on_issues: false`（`::warning::` を残して成功）

## リリース

**main へマージすると `auto-tag.yml` がタグを自動で作成する。** 手動でタグを打つ必要はない。呼び出し側は Renovate がタグに対応する SHA へ自動更新する。

`auto-tag.yml` は本リポジトリ自身のリリース運用専用であり、**reusable workflow ではない**（他リポジトリへ配布しない）。`.github/workflows/` 配下で `workflow_call` を持たないワークフロー（`auto-tag.yml` や、テスト専用の `*-test.yml` など）は本リポジトリ専用で、他リポジトリへ配布しない。

### 採番の規則

直近の `vX.Y.Z` タグを起点に、そこから HEAD までのコミットのうち、**配布物（後述の「タグを打たない条件」で判定対象になったファイル）を変更したコミット**のメッセージで bump を決める。配布物を変えないコミット（README だけの変更など）はタグ付けがスキップされて直近タグの後ろに残るため、その `!` や `BREAKING CHANGE:` まで拾うと、後続の別の変更が major としてリリースされてしまう。**判定対象はルールごとに件名（1行目）と本文で異なる**: `<type>!:` と `feat:` はコミット件名だけを見て判定し、`BREAKING CHANGE:` は Conventional Commits の仕様どおり本文のフッターだけを見る。件名まで本文と一緒に判定すると、squash merge のコミット本文（= PR 本文がそのまま入る）中の地の文に `feat:` や `BREAKING CHANGE:` と読める行があるだけで誤爆するため。

| コミット                                    | 判定対象     | bump  |
| ------------------------------------------- | ------------ | ----- |
| `<type>!:`                                  | 件名         | major |
| 本文に `BREAKING CHANGE:`                   | 本文フッター | major |
| `feat:`                                     | 件名         | minor |
| それ以外（`fix:` / `ci:` / `refactor:` 等） | -            | patch |

複数該当する場合は最も強いものを採用する。PR タイトルの Conventional Commits 準拠は `semantic-pr.yml` が別途強制しているため、squash merge のコミット件名は必ずこの形式になる。

### タグを打たない条件

- 直近タグ以降に **`.github/workflows/` と `.github/actions/` のいずれも変更されていない**場合はスキップする。呼び出し側が参照するのはこの 2 つだけなので、README だけの更新でタグ番号を消費しない。`workflow_call` を持たないワークフロー（他リポジトリへ配布しないもの）の変更もこの判定から除外しており、それだけを直した変更ではタグ番号を消費しない
  - 除外対象は手書きのリストではなく、各ワークフローの `on:` に `workflow_call` があるかどうかから導出する。配布しないワークフローを足しても `auto-tag.yml` の修正は要らない
  - 除外するのは、直近タグの時点と HEAD のどちらでも `workflow_call` を持たない（または存在しない）ワークフローだけである。reusable workflow の削除や、`workflow_call` を外す・足す変更は配布物の変更として扱い、タグを打つ
  - YAML として読めないワークフローは配布物として扱い、タグを打つ側に倒す。このとき `::warning::` を出し、読めなかったために対象になったことをログに残す

タグ付けの判定は `tests/auto-tag.sh` で検証する。`auto-tag.yml` は main への push でしか動かず PR 上で確かめられないため、`run:` を `yq` で取り出し、実行時に作った git リポジトリに対して実行して、作られるタグ（またはスキップ）を期待値と突き合わせる。タグを作る `gh api` はスタブに差し替える。CI では本リポジトリ専用の `auto-tag-test.yml` が、`auto-tag.yml` かテストを変更したときと、週 1 回（毎週月曜）に実行する。定期実行の目的と失敗通知の届き先は `free-policy-test.yml` と同じである。

```bash
bash tests/auto-tag.sh
```

- `yq`（mikefarah 版）が必要

算出した番号のタグが checkout 後に他プロセス（手動での先行タグ付け等）から作成されていた場合は、タグ作成 API 呼び出しが 422 で失敗し job が赤くなる。黙ってスキップする経路は設けていない（ローカル ref だけを見る事前ガードは実際の衝突を検出できないため）。

### 自動化の限界

**`auto-tag.yml` はコミットメッセージしか見ない。** job 名を変更したかどうかは判定していないため、運用契約 5 の `!` を付け忘れると、破壊的変更がコミット種別に応じて minor または patch（`fix:` / `ci:` 等）としてリリースされる。この取りこぼしは自動化では塞いでおらず、レビューで担保する。

### タグ作成に `git push` を使わない理由

`git push` でタグを打つには checkout に認証情報を残す（`persist-credentials: true`）必要があり、以後のステップすべてがその認証情報に触れられる状態になる。`gh api repos/{owner}/{repo}/git/refs` なら `GH_TOKEN` を必要なステップにだけ渡せばよく、他のワークフローで徹底している `persist-credentials: false` を崩さない。
