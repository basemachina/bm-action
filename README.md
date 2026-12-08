# basemachina/bm-action

[BaseMachina](https://basemachina.com) の `bm sync` CLI を GitHub Actions から実行する公式 Composite Action。Linux / macOS で動作します（Windows 非対応）。

主な機能:

- **OIDC 認証**: GitHub Actions の OIDC ID token を BaseMachina に提示します。secret に token を保存する必要はなく、workflow に `permissions: id-token: write` と `audience` を書くだけで認証が通ります
- **PR sticky-comment**: `bm sync` の差分出力を PR コメントとして自動投稿します。dry-run / apply ごとに別コメントとして追跡し、再実行ごとに同じ種別のコメントだけを上書き更新します
- **dry-run 自動判定**: `pull_request` event では差分プレビュー (`--dry`) を実行し、`push` event では実 apply に自動で切り替わります。event ごとに workflow を分けたり `if:` を書く必要はありません
- **GitOps モード向けの apply (beta)**: GitOps モードのプロジェクトでは `bm sync` が使えないため、`bm beta apply` を実行する別の Action (`basemachina/bm-action/apply`) を用意しています。詳しくは [GitOps モード向け apply Action (beta)](#gitops-モード向け-apply-action-beta) を参照してください

詳細仕様は[公式ドキュメント (CI/CD の設定)](https://docs.basemachina.com/code_management/ci_cd/)を参照してください。

## Prerequisites

プロジェクトに `@basemachina/cli` が install されている必要があります。

- `actions/setup-node@v6` などで Node.js をセットアップ
- `npm ci` / `pnpm install` / `yarn install` で `@basemachina/cli` を install
- self-hosted runner で使う場合は `bash`, `curl`, `jq`, `shasum`, `npx` が利用できる必要があります

## Quick Start

```yaml
name: BaseMachina Sync
on:
  pull_request: { branches: [main] }
  push:         { branches: [main] }

permissions:
  contents: read
  id-token: write
  pull-requests: write
  packages: read

jobs:
  sync:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v6
      - uses: actions/setup-node@v6
        with:
          node-version: '24'
      - run: npm ci
      - uses: basemachina/bm-action@v1
        with:
          audience: "https://basemachina.com"
```

[2 ブランチ運用](https://docs.basemachina.com/code_management/examples/two_branch/) / [3 ブランチ運用](https://docs.basemachina.com/code_management/examples/three_branch/) の workflow 例は公式ドキュメントを参照してください。

## Inputs

| Name | Required | Default | Description |
|---|---|---|---|
| `audience` | **Yes** | — | OIDC token の audience。BaseMachina trust policy に登録した値と同じものを指定 |
| `environment-id` | No | `""` | 同期先の環境 ID。未指定なら開発環境へ sync |
| `from` | No | `""` | 同期元の環境 ID (`--from`)。`environment-id` 指定時のみ指定可能で、同期先とは異なる ID が必要 |
| `working-directory` | No | `"."` | `basemachina.config.ts` が存在するディレクトリ |
| `dry` | No | `"auto"` | `auto` は `pull_request` で dry-run / `true` 常時 dry / `false` 常時 apply |
| `with-disable` | No | `"false"` | `true` / `false` を指定。`true` の場合は `--with-disable` を付与。`environment-id` 未指定時は設定ファイルにないアクションを開発環境で無効化、指定時は同期元で無効化されたアクションを同期先にも反映 |
| `pin-version` | No | `"false"` | `true` / `false` を指定。`true` の場合は `--pin-version` を付与。`environment-id` 指定時のみ指定可能。同期先を「常に最新バージョンを使う」のままにせず、同期元がその時点で使っているバージョンに固定する。`@basemachina/cli` 1.5.0 以降が必要で、それ未満がインストールされている場合は `bm sync` を実行する前に Action がエラーで停止する |
| `service-account-email` | No | `""` | OIDC ID Token が複数のサービスアカウント信頼ポリシーに合致する場合に、認証対象のサービスアカウントを明示する。CLI へ `BM_SERVICE_ACCOUNT_EMAIL` として伝播。未指定なら現行どおりの動作 |

## GitOps モード向け apply Action (beta)

[GitOps モード](https://docs.basemachina.com/code_management/gitops_mode/)のプロジェクトでは `bm sync` が使えません。代わりに `bm beta apply` を実行するのが `basemachina/bm-action/apply` です。認証、PR への sticky-comment、dry-run の自動判定は上の sync 用 Action と同じ仕組みで動きます。

> [!WARNING]
> `bm beta apply` は beta 機能です。この Action も beta のため、input の追加・変更を含む破壊的変更がマイナーバージョンで入ることがあります。CLI 側のコマンドが beta を外れたら、この Action も追従します。

`@basemachina/cli` 1.12.0 以降が必要です。それより古い CLI が install されている場合は、`bm beta apply` を実行する前に Action がエラーで停止します。Prerequisites は sync 用 Action と同じです。

### Quick Start

PR では dry-run で差分を確認し、main への push で実際に apply します。`with-shared: true` は、本番ブランチ (ここでは main) の apply のときだけ指定してください。

```yaml
name: BaseMachina Apply
on:
  pull_request: { branches: [main] }
  push:         { branches: [main] }

permissions:
  contents: read
  id-token: write
  pull-requests: write
  packages: read

jobs:
  apply:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v6
      - uses: actions/setup-node@v6
        with:
          node-version: '24'
      - run: npm ci
      - uses: basemachina/bm-action/apply@v1
        with:
          audience: "https://basemachina.com"
          environment-id: "<環境 ID>"
          with-shared: ${{ github.event_name == 'push' }}
```

### Inputs

| Name | Required | Default | Description |
|---|---|---|---|
| `audience` | **Yes** | — | OIDC token の audience。BaseMachina trust policy に登録した値と同じものを指定 |
| `environment-id` | **Yes** | — | apply 先の環境 ID |
| `working-directory` | No | `"."` | `basemachina.config.ts` が存在するディレクトリ |
| `config` | No | `""` | 設定ファイルのパス (`--config`)。未指定なら CLI のデフォルト |
| `dry` | No | `"auto"` | `auto` は `pull_request` で dry-run / `true` 常時 dry / `false` 常時 apply |
| `ref` | No | `""` | apply で作るバージョンの名前 (`--ref`)。前後に空白は指定できない。未指定なら CLI がコミットの SHA (`GITHUB_SHA`) を使う |
| `with-shared` | No | `"false"` | `true` / `false` を指定。`true` の場合は `--with-shared` を付与 |
| `service-account-email` | No | `""` | OIDC ID Token が複数のサービスアカウント信頼ポリシーに合致する場合に、認証対象のサービスアカウントを明示する。CLI へ `BM_SERVICE_ACCOUNT_EMAIL` として伝播。未指定なら現行どおりの動作 |

apply Action は GitHub Marketplace の掲載対象ではありません。Marketplace に表示されるのはルートの sync 用 Action のみで、apply Action は `uses: basemachina/bm-action/apply@v1` の形で参照します。

## License

MIT
