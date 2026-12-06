# setup-plorca

[English](README.md)

`plorca` の CLI を、**つなぐ Plorca 自身から**取って入れ、名乗れるように設定する GitHub Action です。後の step で `plorca apply` を流したり、Plorca のレジストリにイメージを push したりできます。

- CLI は、Plorca の `GET /v1/cli/<os>/<arch>` から HTTPS で取ります。サーバーと同じ版の CLI がいつも入ります。応答の `Repr-Digest` (RFC 9530) と中身の SHA-256 が合うときだけ入れます。
- 名乗り方は `aws-actions/configure-aws-credentials` と同じ形です。
  - **勧め:** 秘密を使いません。GitHub Actions の OIDC の名札を `client_assertion` にして、Keycloak に名乗ります (federated client authentication)。`permissions: id-token: write` が要ります。
  - または client secret (client credentials)。Keycloak が GitHub の OIDC の鍵に届かない網で使います。
- Action はトークンを持ちません。CLI が、要るたびに短い期限のトークンを取ります。
- `registry-login: true` なら、Docker の設定 (`credHelpers`) に `docker-credential-plorca` を足します。`docker`・`podman`・`crane` が、Plorca のレジストリに push できるようになります。

## 使い方

```yaml
jobs:
  deploy:
    runs-on: ubuntu-24.04
    environment: production
    permissions:
      contents: read
      id-token: write # GitHub の OIDC の名札で Plorca に名乗る
    steps:
      # コミットの SHA で固定する (下の「版」を参照)
      - uses: siracusa-hq/setup-plorca@<コミットの SHA> # v1.0.0
        with:
          server: https://api.example.jp
          project: expense
          issuer: https://auth.example.jp/realms/plorca
          client-id: acme-expense-deploy
          registry-login: true

      - run: plorca apply -f plorca.yaml
```

build → push → 時刻認証局のタイムスタンプ付きの keyless の署名 → `plorca apply` の見本は、Plorca の文書 (`docs/cicd.md`) にあります。

## 入力

| 名前 | 必須 | 説明 |
| --- | --- | --- |
| `server` | はい | Plorca の API の URL (`https://api.<domain>`) |
| `project` | はい | Plorca の Project |
| `issuer` | はい | Keycloak の realm の URL (`https://auth.<domain>/realms/plorca`) |
| `client-id` | はい | Project の ServiceAccount の、Keycloak の client ID |
| `client-secret` | いいえ | client secret。なければ GitHub Actions の OIDC の名札を使う (`id-token: write` が要る) |
| `audience` | いいえ | GitHub の OIDC の名札の宛先。既定は `issuer` (Keycloak が求める値) |
| `registry-login` | いいえ | `true` なら、Plorca のレジストリ向けに `docker-credential-plorca` を設定する。既定は `false` |
| `registry` | いいえ | Plorca のレジストリの名前。既定はサーバーが知らせる名前 |

## 出力

| 名前 | 説明 |
| --- | --- |
| `version` | 入れた `plorca` の版 (サーバーと同じ) |

## 要るもの

- Linux か macOS のランナー (`bash` と `curl`)。Windows は使えません。
- Plorca の ServiceAccount と、その Keycloak の client。OIDC のときは、client はあなたのワークフローの `sub` だけを受けます (例: `repo:<owner>/<repo>:environment:production`)。Plorca の `docs/cicd.md` を見てください。

## 守り

- **この Action は、コミットの SHA で固定してください。** GitHub の「Security hardening for GitHub Actions」の勧めです。タグは動かせますが、コミットの SHA は動かせません。
- client secret を渡したときは、すぐに記録から隠し、環境変数から消して、`RUNNER_TEMP` の下の `0600` のファイルにだけ置きます。命令の引数や後の step には渡しません。
- HTTPS だけを使い、転送 (3xx) は追いません。CLI は、SHA-256 がサーバーの `Repr-Digest` と合ってから入れます。
- 命令の記録 (`set -x`) は使いません。

## 版

- 版の付け方は [Semantic Versioning](https://semver.org/) に従います。
  - リリースごとにタグ `vX.Y.Z` を付けます。
  - 大きい版のタグ (`v1`) は、最新の `v1.Y.Z` を指します。
- リリースごとに、写した元の Plorca のコミットを書きます。元の中身 (と試験) は、Plorca のリポジトリの `actions/setup-plorca/` にあります。
- リリースのコミットの SHA は、次で分かります (`^{}` を付けるとコミットを指す。付けないと注釈付きのタグそのものの SHA になる)。
  ```sh
  git ls-remote https://github.com/siracusa-hq/setup-plorca 'refs/tags/v1.0.0^{}'
  ```

## ライセンス

[Apache License 2.0](LICENSE)
