#!/usr/bin/env bash
set -euo pipefail

[[ ${TAG:?} =~ ^[vV][0-9]+\.[0-9]+\.[0-9]+$ ]]
title=$(head -1 .github/RELEASE_NOTES.md)
[[ "$title " == "# V${TAG:1} "* ]]
notes="${RUNNER_TEMP:?}/release-notes.md"
{
  echo '中文版安装包未经 Apple 公证。Apple Silicon 请下载 `Kaku-arm64.dmg`，Intel 请下载 `Kaku-x64.dmg`，通用版为 `Kaku.dmg`。'
  echo
  echo 'These Kaku-Chinese packages are not notarized by Apple. Use `Kaku.dmg` for a universal build.'
  echo
  tail -n +2 .github/RELEASE_NOTES.md
} > "$notes"

cd dist
files=()
for suffix in '' -arm64 -x64; do
  for file in "Kaku$suffix.dmg" "kaku_for_update$suffix.zip"; do
    test -s "$file"
    sha256sum "$file" | diff -u "$file.sha256" -
    files+=("$file" "$file.sha256")
  done
done
cat ./*.sha256 > sha256sums.txt
sha256sum --check sha256sums.txt
files+=(sha256sums.txt)

# Verify the immutable ref again just before upload. Manual branch dispatch
# may create a new tag, but must never publish over a different commit.
commit=$(git rev-parse HEAD)
remote=$(gh api "repos/$GITHUB_REPOSITORY/git/matching-refs/tags/$TAG" --jq '.[].ref')
flags=()
if grep -Fxq "refs/tags/$TAG" <<< "$remote"; then
  test "$(gh api "repos/$GITHUB_REPOSITORY/commits/$TAG" --jq .sha)" = "$commit"
  flags+=(--verify-tag)
else
  [[ "$GITHUB_REF_TYPE" == branch ]]
fi
if [[ $PRERELEASE == true ]]; then flags+=(--prerelease); fi
# gh uploads assets to a draft first. Make the release public only after
# checking that GitHub received the complete set and matching digests.
gh release create "$TAG" --draft --target "$commit" --title "${title#\# }" \
  --notes-file "$notes" "${flags[@]}" "${files[@]}"
gh release view "$TAG" --json assets --jq '.assets[] | [.name,.digest] | @tsv' > "$RUNNER_TEMP/remote-assets"
for file in "${files[@]}"; do
  digest=$(sha256sum "$file" | cut -d' ' -f1)
  grep -Fxq "$file"$'\t'"sha256:$digest" "$RUNNER_TEMP/remote-assets"
done
if [[ $DRAFT != true ]]; then
  if [[ $PRERELEASE == true ]]; then
    gh release edit "$TAG" --draft=false --prerelease
  else
    gh release edit "$TAG" --draft=false --latest
  fi
fi
gh release view "$TAG" --json url --jq .url >> "$GITHUB_STEP_SUMMARY"
