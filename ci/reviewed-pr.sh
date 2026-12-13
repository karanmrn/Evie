#!/bin/bash
# Invoke from trusted main, never from a PR checkout. Only run reviewed code.
set -euo pipefail
repo=karanmrn/Evie
pr=${1:-}
sha=${2:-}
[[ $pr =~ ^[1-9][0-9]*$ && $sha =~ ^[a-f0-9]{40}$ ]] || {
  echo 'Usage: bash ci/reviewed-pr.sh NUMBER REVIEWED_FULL_SHA' >&2
  exit 2
}
cd "$(dirname "$0")/.."
gate=$PWD/ci/verify.sh
head_sha() {
  gh-axi api "repos/$repo/pulls/$pr" --jq 'select(.state=="open" and .draft==false and .head.repo.full_name=="karanmrn/Evie" and .user.login=="karanmrn" and .base.ref=="main") | .head.sha'
}
status() {
  gh-axi api POST "repos/$repo/statuses/$sha" --raw-field context='Evie / local macOS' \
    --raw-field "state=$1" --raw-field "description=$2" --jq .state
}
[[ $(head_sha) == "$sha" ]] || { echo "Not an eligible reviewed head" >&2; exit 1; }
git fetch --no-tags "https://github.com/$repo.git" "refs/pull/$pr/head"
[[ $(git rev-parse FETCH_HEAD) == "$sha" ]] || exit 1
base=$(gh-axi api "repos/$repo/git/ref/heads/main" --jq .object.sha)
git merge-base --is-ancestor "$base" "$sha" || { echo 'Update branch and review the new SHA first' >&2; exit 1; }
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
status pending 'Checking the reviewed commit on a local Mac'
git archive "$sha" | tar -x -C "$tmp"
if (cd "$tmp" && env -i HOME="$HOME" PATH=/usr/bin:/bin:/usr/sbin:/sbin TMPDIR="${TMPDIR:-/tmp}" /bin/bash "$gate"); then
  [[ $(head_sha) == "$sha" ]] || { echo 'Head changed; not publishing success' >&2; exit 1; }
  status success 'Plist, Swift lint, tests, build and signature passed locally'
else
  status failure 'Local verification failed; see the local runner output'
  exit 1
fi
