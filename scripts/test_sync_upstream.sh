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
export GITHUB_OUTPUT="$tmp/outputs"
export GITHUB_STEP_SUMMARY="$tmp/summary"

git init -q -b main upstream
cd upstream
mkdir -p .github/workflows kaku assets/shell-integration docs
echo original > .github/workflows/checks.yml
echo original > README.md
echo original > code.rs
echo 'version = "1.0.0"' > kaku/Cargo.toml
mkdir kaku-gui
cp kaku/Cargo.toml kaku-gui/
echo '# V1.0.0 Test' > .github/RELEASE_NOTES.md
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
cp "$scripts/previous_release_tag.py" "$scripts/sync_upstream.sh" "$scripts/push_upstream_sync.sh" scripts/
# This fixture exercises git only. Metadata checks run on the real repository.
touch scripts/check_release_config.sh scripts/check_config_release_readiness.sh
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
# Linux no-op runs must not accidentally merge later commits on a moving branch.
pinned=$(git rev-parse upstream/main)
git -C ../upstream commit -qm later --allow-empty
before=$(git rev-parse HEAD)
SYNC_REVISION=$pinned bash scripts/sync_upstream.sh
[[ $(git rev-parse HEAD) == "$before" ]]
bash scripts/sync_upstream.sh
[[ $(git rev-parse HEAD^2) == $(git -C ../upstream rev-parse HEAD) ]]
export EXPECTED_HEAD
EXPECTED_HEAD=$(git rev-parse HEAD)
MIRROR_TAG=true bash scripts/push_upstream_sync.sh
[[ $(git -C ../origin rev-parse main) == "$EXPECTED_HEAD" ]]
[[ $(git -C ../origin rev-parse 'V1.0.0^{}') == "$EXPECTED_HEAD" ]]

grep -Fxq 'tag=V1.0.0' "$GITHUB_OUTPUT"
grep -Fxq "commit=$EXPECTED_HEAD" "$GITHUB_OUTPUT"
tagged=$EXPECTED_HEAD
GITHUB_SHA=$EXPECTED_HEAD
: > "$GITHUB_OUTPUT"
bash scripts/sync_upstream.sh
MIRROR_TAG=true bash scripts/push_upstream_sync.sh
[[ $(git rev-parse HEAD) == "$GITHUB_SHA" ]]

# Retry the original tag, even after a fork-only commit. Opting out emits nothing.
git commit --allow-empty -qm followup
EXPECTED_HEAD=$(git rev-parse HEAD)
: > "$GITHUB_OUTPUT"
MIRROR_TAG=true bash scripts/push_upstream_sync.sh
grep -Fxq 'tag=V1.0.0' "$GITHUB_OUTPUT"
grep -Fxq "commit=$tagged" "$GITHUB_OUTPUT"
[[ $(git -C ../origin rev-parse 'V1.0.0^{}') == "$tagged" ]]
GITHUB_SHA=$EXPECTED_HEAD
: > "$GITHUB_OUTPUT"
MIRROR_TAG=false bash scripts/push_upstream_sync.sh
[[ ! -s "$GITHUB_OUTPUT" ]]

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
git tag v0.19.0
git tag V0.33.0
[[ $(python3 scripts/previous_release_tag.py 0.34.0) == V0.33.0 ]]
[[ $(python3 scripts/previous_release_tag.py 0.33.0) == v0.19.0 ]]
echo "Sync regression tests passed"
