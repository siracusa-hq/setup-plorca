# setup-plorca

[日本語](README.ja.md)

A GitHub Action that installs the `plorca` CLI **from your own Plorca server** and configures it to authenticate, so later steps can run `plorca apply` and push images to the Plorca registry.

- The CLI is downloaded over HTTPS from `GET /v1/cli/<os>/<arch>` on your Plorca server, so it always matches the server's version. It is installed only if its SHA-256 matches the `Repr-Digest` header (RFC 9530) of the response.
- Authentication works like `aws-actions/configure-aws-credentials`:
  - **Recommended:** no secret. The GitHub Actions OIDC token is sent as a `client_assertion` to Keycloak (federated client authentication). This needs `permissions: id-token: write`.
  - Or a client secret (client credentials), for networks where Keycloak cannot reach GitHub's OIDC keys.
- Tokens are not stored by the Action. The CLI requests a short-lived token each time it needs one.
- With `registry-login: true`, `docker-credential-plorca` is added to the Docker config (`credHelpers`), so `docker`, `podman` and `crane` can push to the Plorca registry.

## Usage

```yaml
jobs:
  deploy:
    runs-on: ubuntu-24.04
    environment: production
    permissions:
      contents: read
      id-token: write # authenticate to Plorca with the GitHub OIDC token
    steps:
      # Pin to a full commit SHA (see "Versions" below)
      - uses: siracusa-hq/setup-plorca@<commit-sha> # v1.0.0
        with:
          server: https://api.example.com
          project: expense
          issuer: https://auth.example.com/realms/plorca
          client-id: acme-expense-deploy
          registry-login: true

      - run: plorca apply -f plorca.yaml
```

A full example (build, push, keyless signing with a timestamp authority, `plorca apply`) is in the Plorca documentation (`docs/cicd.md`).

## Inputs

| Name | Required | Description |
| --- | --- | --- |
| `server` | yes | Plorca API URL (`https://api.<domain>`) |
| `project` | yes | Plorca project |
| `issuer` | yes | Keycloak realm URL (`https://auth.<domain>/realms/plorca`) |
| `client-id` | yes | Keycloak client ID of the project's ServiceAccount |
| `client-secret` | no | Client secret. If omitted, the GitHub Actions OIDC token is used (needs `id-token: write`) |
| `audience` | no | Audience of the GitHub OIDC token. Defaults to `issuer`, which Keycloak expects |
| `registry-login` | no | `true` to configure `docker-credential-plorca` for the Plorca registry. Default `false` |
| `registry` | no | Plorca registry host. Defaults to the name the server reports |

## Outputs

| Name | Description |
| --- | --- |
| `version` | Installed `plorca` version (same as the server) |

## Requirements

- Linux or macOS runners (`bash` and `curl`). Windows is not supported.
- A Plorca ServiceAccount and its Keycloak client. For OIDC, the client accepts only the `sub` of your workflow (for example `repo:<owner>/<repo>:environment:production`). See `docs/cicd.md` in Plorca.

## Security

- **Pin this Action to a full commit SHA**, as GitHub recommends in "Security hardening for GitHub Actions". Tags can be moved; commit SHAs cannot.
- The client secret, if given, is masked in the log immediately, removed from the environment, and written only to a `0600` file under `RUNNER_TEMP`. It is never passed on a command line or to later steps.
- Only HTTPS is used, redirects are not followed, and the CLI is installed only after its SHA-256 matches the server's `Repr-Digest`.
- Shell tracing (`set -x`) is never used.

## Versions

- Releases follow [Semantic Versioning](https://semver.org/). Each release has a tag `vX.Y.Z`, and the major tag (`v1`) points to the latest `v1.Y.Z`.
- Each release states the Plorca commit it was copied from. The source of truth (and its tests) lives in the Plorca repository under `actions/setup-plorca/`.
- To get the commit SHA of a release (the `^{}` line is the commit; without it you get the annotated tag object):
  ```sh
  git ls-remote https://github.com/siracusa-hq/setup-plorca 'refs/tags/v1.0.0^{}'
  ```

## License

[Apache License 2.0](LICENSE)
