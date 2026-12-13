#!/usr/bin/env bash
# Exercise the actual merge and publish steps using only disposable, local remotes.
set -euo pipefail
scripts=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
export GIT_AUTHOR_NAME=sync-test GIT_COMMITTER_NAME=sync-test
export GIT_AUTHOR_EMAIL=sync@example.invalid GIT_COMMITTER_EMAIL=sync@example.invalid
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GITHUB_STEP_SUMMARY="$tmp/summary"

git init -q -b main upstream
cd upstream
mkdir -p .github/workflows kaku assets/shell-integration docs
echo original > .github/workflows/checks.yml
echo original > README.md
echo original > code.rs
echo 'version = "1.0.0"' > kaku/Cargo.toml
echo 1 > assets/shell-integration/config_version.txt
printf '1\tHello\n1\t你好\n' > assets/shell-integration/config_update_highlights.tsv
echo '| v1 | initial |' > docs/config-versions.md
touch Cargo.lock
git add .
git commit -qm base
git clone -q --bare . ../origin
git clone -q ../origin ../fork
cd ../fork
git remote add upstream ../upstream
mkdir scripts
cp "$scripts/sync_upstream.sh" "$scripts/push_upstream_sync.sh" scripts/
echo localized > README.md
echo localized > README.zh-CN.md
echo localized > code.rs
git add .
git commit -qm fork
git push -q origin main
export GITHUB_SHA
GITHUB_SHA=$(git rev-parse HEAD)

# Both clean workflow edits and conflicting READMEs stay fork-owned.
echo upstream > ../upstream/README.md
echo upstream > ../upstream/.github/workflows/checks.yml
echo new > ../upstream/.github/workflows/new.yml
echo new > ../upstream/new.rs
git -C ../upstream add .
git -C ../upstream commit -qm update
git -C ../upstream tag -a V1.0.0 -m release
bash scripts/sync_upstream.sh
[[ $(cat README.md) == localized && $(cat .github/workflows/checks.yml) == original ]]
[[ ! -e .github/workflows/new.yml && -e new.rs ]]
[[ $(git rev-parse HEAD^2) == $(git rev-parse upstream/main) ]]
[[ -z $(git tag) ]]
export EXPECTED_HEAD
EXPECTED_HEAD=$(git rev-parse HEAD)
MIRROR_TAG=true bash scripts/push_upstream_sync.sh
[[ $(git -C ../origin rev-parse main) == "$EXPECTED_HEAD" ]]
[[ $(git -C ../origin rev-parse 'V1.0.0^{}') == "$EXPECTED_HEAD" ]]

GITHUB_SHA=$EXPECTED_HEAD
bash scripts/sync_upstream.sh
MIRROR_TAG=true bash scripts/push_upstream_sync.sh
[[ $(git rev-parse HEAD) == "$GITHUB_SHA" ]]

# A source conflict must be actionable and leave no merge in progress.
echo upstream > ../upstream/code.rs
git -C ../upstream commit -qam conflict
result=0
bash scripts/sync_upstream.sh || result=$?
[[ $result == 2 && $(cat code.rs) == localized && -z $(git status --porcelain) ]]
grep -Fxq code.rs "$GITHUB_STEP_SUMMARY"
[[ $(git rev-parse HEAD) == "$GITHUB_SHA" && ! -e .git/MERGE_HEAD ]]

# A concurrent main update is never overwritten.
git clone -q ../origin ../concurrent
git -C ../concurrent commit -qm concurrent --allow-empty
git -C ../concurrent push -q origin main
git commit -qm candidate --allow-empty
EXPECTED_HEAD=$(git rev-parse HEAD)
if bash scripts/push_upstream_sync.sh; then exit 1; fi
[[ $(git -C ../origin rev-parse main) == $(git -C ../concurrent rev-parse HEAD) ]]
echo "Sync regression tests passed"
