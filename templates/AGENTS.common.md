<!--
AGENTS.md の共通章の正本。公開リポジトリの AGENTS.md に、この章を丸ごと写して使う。
変更するときは各リポジトリではなく genzouw/ci-workflows のこのファイルを直してから写し直す。
-->

## 1. 最重要原則: 公開 OSS で完全無料の SaaS・AI・ツールのみを利用する

本リポジトリの CI/CD と自動化ワークフローでは、公開 OSS リポジトリで完全無料で利用できる SaaS・AI・ツールだけを使います。
「完全無料」は、次のすべてを満たすことです。

1. 公開リポジトリで利用する場合に、課金が一切発生しないこと
2. 従量課金の API キー・トークンを必要としないこと
3. 利用量・レート制限・期間の上限を超えた時点で課金が始まる「無料枠」型でないこと
4. 有料プラン・有料ライセンス・有料トライアル・シート課金・クレジットカード登録を必要としないこと

ひとつでも満たさないサービスを組み込む PR は **MUST NOT** です。
違反はレビューで指摘し、修正または PR のクローズを求めます。
`free-policy` ワークフローは鍵名や課金 API のホスト名などの一部の違反を検出しますが、検出できない違反もあります。CI の成功を準拠の根拠にしないでください。

### 1.1 MUST NOT

- LLM プロバイダの API キー・トークン（`GEMINI_API_KEY`、`GOOGLE_API_KEY`、`OPENAI_API_KEY`、`ANTHROPIC_API_KEY`、`CLAUDE_CODE_OAUTH_TOKEN`、`MISTRAL_API_KEY`、`DEEPSEEK_API_KEY` など）を GitHub Secrets に登録し、CI から使うこと。「無料枠内に収まる前提」の利用も、OpenAI 互換エンドポイント経由の利用も同じです
- 従量課金の API キーが必要な検索・スクレイピング系サービス（`TAVILY_API_KEY`、`SERPAPI_KEY` など）を CI に組み込むこと
- 有料プラン・有料ライセンス・有料トライアル・クレジットカード登録が必要なサービス、公開リポジトリでも有料プランを要求する SaaS を追加すること
- 人手で鍵を発行・更新する新しい Secret の登録を、オーナーに依頼する PR を作ること
- 既存のテスト・lint・セキュリティスキャンをスキップ・無効化・コメントアウトすること
- 導入済みのツールと機能が重複する追加（`.github/workflows/` を事前に確認すること）
- サードパーティの GitHub Action をフルコミット SHA で固定せずに導入すること
- ローカル LLM（Ollama、llama.cpp、LocalAI、vLLM など）を CI の runner で起動し、推論結果を自動化に使うこと。モデル・ランタイム・実行方法（コンテナ、self-hosted runner）を問いません。小型モデルが有害な修正提案を投稿した実例があります（[genzouw/monopo#664](https://github.com/genzouw/monopo/issues/664)）

### 1.2 SHOULD

- GitHub・OpenSSF・主要な OSS 組織か Verified creator が提供する Action・App を優先する
- `permissions:` は `contents: read` を既定にし、書き込み権限は必要なジョブにだけ付ける
- `concurrency:` を設定し、同じ PR・ref への多重起動を抑える
- ジョブに `timeout-minutes` を指定する（reusable workflow を呼ぶジョブには指定できない）
- 判断に迷う場合は PR を作らず、Issue でオーナーに相談する

### 1.3 MAY

- 公開リポジトリ向けの完全無料プランで提供され、API キーの登録が要らない Action・App
- 完全無料で配布されている GitHub Action
- リポジトリ内で完結するスクリプト・Make ターゲット
- 課金を伴わないキャッシュの最適化、並列化、Action の SHA の更新

### 1.4 ローカル環境との区別

このポリシーが禁じるのは CI/CD と自動化ワークフローへの組み込みです。
開発者が自分の端末で、自分のアカウントと費用負担で AI ツールを使うことは **MAY** です。
同じ鍵を GitHub Secrets に登録して CI から参照することは **MUST NOT** です。
