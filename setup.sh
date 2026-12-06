#!/bin/bash
# setup-plorca の中身 (action.yml から呼ぶ)。入力は INPUT_* の環境変数 (GitHub が action.yml の env で渡す)。
#
# 守ること:
#   - client secret は受けたらすぐ ::add-mask:: で記録から隠し、環境変数から消して、0600 のファイルにだけ置く。
#     命令の引数・後の step の環境変数には入れない (CLI にはファイルの場所だけを渡す)
#   - 取ってくるのは https だけ (curl --proto =https。転送 (3xx) は追わない)。TLS の証明書は、ランナーの信用の束で確かめる
#   - 取った CLI は、応答の Repr-Digest (RFC 9530) の sha-256 と中身の SHA-256 が合うときだけ置く
#   - 命令の記録 (xtrace) は使わない (値を記録に出さない)
set -euo pipefail
umask 077

die() { printf '::error title=setup-plorca::%s\n' "$*"; exit 1; }

# client secret を最初に隠す (行ごと。GitHub の記録は行ごとに隠す)
secret=${INPUT_CLIENT_SECRET-}
unset INPUT_CLIENT_SECRET
if [ -n "$secret" ]; then
  while IFS= read -r line; do
    [ -n "$line" ] && printf '::add-mask::%s\n' "$line"
  done <<<"$secret"
fi

server=${INPUT_SERVER-}; server=${server%/}
project=${INPUT_PROJECT-}
issuer=${INPUT_ISSUER-}
client_id=${INPUT_CLIENT_ID-}
audience=${INPUT_AUDIENCE-}
registry=${INPUT_REGISTRY-}
registry_login=${INPUT_REGISTRY_LOGIN:-false}
[ -n "$server" ] && [ -n "$project" ] && [ -n "$issuer" ] && [ -n "$client_id" ] || die "server, project, issuer and client-id are required"
case $server in https://*) ;; *) die "server must be an https:// URL" ;; esac
case $issuer in https://*) ;; *) die "issuer must be an https:// URL" ;; esac
case $registry_login in true|false) ;; *) die "registry-login must be true or false" ;; esac
[ -z "$secret" ] || [ -z "$audience" ] || die "audience is only used without client-secret (GitHub Actions OIDC)"
[ -n "${RUNNER_TEMP-}" ] && [ -n "${GITHUB_ENV-}" ] && [ -n "${GITHUB_PATH-}" ] && [ -n "${GITHUB_OUTPUT-}" ] || die "run this in GitHub Actions"
if [ -z "$secret" ] && { [ -z "${ACTIONS_ID_TOKEN_REQUEST_URL-}" ] || [ -z "${ACTIONS_ID_TOKEN_REQUEST_TOKEN-}" ]; }; then
  die "no client-secret and no GitHub Actions OIDC token (add permissions: id-token: write to the job)"
fi

case $(uname -s) in Linux) os=linux ;; Darwin) os=darwin ;; *) die "unsupported OS $(uname -s)" ;; esac
case $(uname -m) in x86_64|amd64) arch=amd64 ;; aarch64|arm64) arch=arm64 ;; *) die "unsupported CPU $(uname -m)" ;; esac

dir=$RUNNER_TEMP/plorca
bin=$dir/bin
rm -rf "$dir"
mkdir -p "$bin"
tmp=$(mktemp -d "$dir/dl.XXXXXX")

# CLI を取る。TLS 1.2 以上・https だけ・転送は追わない (転送の応答には Repr-Digest がなく、下で断る)
url="$server/v1/cli/$os/$arch"
if ! curl -fsS --proto '=https' --tlsv1.2 --retry 3 --retry-connrefused --max-time 300 \
    -D "$tmp/headers" -o "$tmp/plorca" "$url"; then
  die "cannot download the CLI from $url"
fi

# 応答の Repr-Digest: sha-256=:<base64>: (最後の応答の見出しだけを見る)。合わなければ置かない
want=$(tr -d '\r' <"$tmp/headers" | awk '/^HTTP\//{d=""} tolower($1)=="repr-digest:"{d=$0} END{print d}' |
  sed -n 's/^[^:]*:[[:space:]]*\(.*\)$/\1/p' | tr ',' '\n' | sed -n 's/^[[:space:]]*sha-256=:\([A-Za-z0-9+\/=]*\):[[:space:]]*$/\1/p' | head -n 1)
[ -n "$want" ] || die "the server did not send Repr-Digest: sha-256 for the CLI"
want=$(printf '%s' "$want" | base64 -d 2>/dev/null | od -An -v -tx1 | tr -d ' \n') || die "malformed Repr-Digest"
[ ${#want} -eq 64 ] || die "malformed Repr-Digest"
if command -v sha256sum >/dev/null; then
  got=$(sha256sum "$tmp/plorca" | cut -d' ' -f1)
else
  got=$(shasum -a 256 "$tmp/plorca" | cut -d' ' -f1)
fi
[ "$got" = "$want" ] || die "the CLI digest does not match (got sha256:$got, the server says sha256:$want)"

chmod 0755 "$tmp/plorca"
mv "$tmp/plorca" "$bin/plorca"
ln -s plorca "$bin/docker-credential-plorca"
rm -rf "$tmp"

export PLORCA_CONFIG=$dir/config.json
login=(login --server "$server" --project "$project" --issuer "$issuer" --client-id "$client_id")
if [ -n "$secret" ]; then
  printf '%s' "$secret" >"$dir/client-secret"
  chmod 0600 "$dir/client-secret"
  login+=(--client-secret-file "$dir/client-secret")
else
  login+=(--github-oidc)
  [ -z "$audience" ] || login+=(--audience "$audience")
fi
secret=
[ -z "$registry" ] || login+=(--registry "$registry")
"$bin/plorca" "${login[@]}" || die "plorca login failed"

if [ "$registry_login" = true ]; then
  if [ -n "$registry" ]; then
    "$bin/plorca" registry configure-docker --registry "$registry" || die "plorca registry configure-docker failed"
  else
    "$bin/plorca" registry configure-docker || die "plorca registry configure-docker failed"
  fi
fi

version=$("$bin/plorca" version)
{
  echo "PLORCA_CONFIG=$PLORCA_CONFIG"
} >>"$GITHUB_ENV"
echo "$bin" >>"$GITHUB_PATH"
echo "version=$version" >>"$GITHUB_OUTPUT"
echo "installed $version (sha256:$got) to $bin"
