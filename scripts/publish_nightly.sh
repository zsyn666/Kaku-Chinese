#!/usr/bin/env bash
set -euo pipefail

[[ ${GITHUB_REF:?} == refs/heads/main ]]
[[ $(git rev-parse HEAD) == "${GITHUB_SHA:?}" ]]
repo="repos/${GITHUB_REPOSITORY:?}"
notes="${RUNNER_TEMP:?}/nightly_notes.md"
test -s "$notes"
date_label=${BUILD_DATE:?}
[[ $date_label =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]]
snapshot="nightly-${date_label//-/}-${GITHUB_SHA:0:8}"
title="Nightly Preview $date_label (${GITHUB_SHA:0:8})"

files=()
for suffix in '' -arm64 -x64; do
  for file in "Kaku-nightly$suffix.dmg" "kaku_for_update$suffix.zip"; do
    files+=("dist/$file" "dist/$file.sha256")
  done
done
files+=(dist/sha256sums.txt)
(cd dist && sha256sum -c sha256sums.txt)
for file in "${files[@]}"; do test -s "$file"; done

retry() {
  local delay
  for delay in 2 5 10; do
    "$@" && return 0
    sleep "$delay"
  done
  "$@"
}

# Publish the dated release from a verified draft before touching /download/nightly.
# Each replacement is independent so a dropped upload does not remove other files.
publish() {
  local tag=$1 state file digest remote="$RUNNER_TEMP/$1.assets"
  if ! gh release view "$tag" >/dev/null 2>&1; then
    gh release create "$tag" --draft --prerelease --target "$GITHUB_SHA" \
      --title "$title" --notes-file "$notes"
  fi
  state=$(gh release view "$tag" --json isPrerelease,isDraft --jq 'select(.isPrerelease) | .isDraft')
  [[ $state == true || $state == false ]]
  if [[ $tag == "$snapshot" && $state == false ]]; then
    [[ $(gh api "$repo/commits/$tag" --jq .sha) == "$GITHUB_SHA" ]]
    # A second build that day can differ in signing timestamps. Preserve
    # the already published snapshot and refresh only the rolling download.
    return 0
  fi
  gh release view "$tag" --json assets --jq '.assets[] | [.name,.digest] | @tsv' > "$remote"
  for file in "${files[@]}"; do
    digest=$(sha256sum "$file" | cut -d' ' -f1)
    if ! grep -Fxq "${file##*/}"$'\t'"sha256:$digest" "$remote"; then
      retry gh release upload "$tag" "$file" --clobber
    fi
  done
  gh release view "$tag" --json assets --jq '.assets[] | [.name,.digest] | @tsv' > "$remote"
  for file in "${files[@]}"; do
    digest=$(sha256sum "$file" | cut -d' ' -f1)
    grep -Fxq "${file##*/}"$'\t'"sha256:$digest" "$remote"
  done
  gh release edit "$tag" --draft=false --prerelease --target "$GITHUB_SHA" \
    --title "$title" --notes-file "$notes"
  gh release view "$tag" --json url --jq .url >> "$GITHUB_STEP_SUMMARY"
}

[[ $(gh api "$repo/commits/main" --jq .sha) == "$GITHUB_SHA" ]]
publish "$snapshot"
[[ $(gh api "$repo/commits/main" --jq .sha) == "$GITHUB_SHA" ]]
publish nightly
# Git tags require an explicit update even when the new commit is a descendant.
# Only advance the rolling tag, and reject concurrent changes or a rollback.
old=$(git ls-remote --refs origin refs/tags/nightly | cut -f1)
if [[ "$old" != "$GITHUB_SHA" ]]; then
  git merge-base --is-ancestor "$old" "$GITHUB_SHA"
  git push --force-with-lease="refs/tags/nightly:$old" origin "$GITHUB_SHA:refs/tags/nightly"
fi
