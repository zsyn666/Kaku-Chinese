#!/usr/bin/env bash
set -euo pipefail

# Never push an unvalidated commit or a merge made against a stale checkout.
git fetch --no-tags origin main
if [[ $(git rev-parse HEAD) != "${EXPECTED_HEAD:?}" ]] ||
   [[ $(git rev-parse origin/main) != "${GITHUB_SHA:?}" ]] ||
   ! git merge-base --is-ancestor origin/main HEAD; then
  echo "HEAD or origin/main changed during synchronization. Re-run from main." >&2
  exit 1
fi

refs=(HEAD:refs/heads/main)
release_tag=
if [[ ${MIRROR_TAG:-false} == true ]]; then
  # Don't import upstream tags. They point to upstream, not localized commits.
  version=$(awk -F'"' '/^version = / {print $2; exit}' kaku/Cargo.toml)
  [[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
  tags=$(git ls-remote --tags upstream "refs/tags/[vV]${version}" "refs/tags/[vV]${version}^{}")
  tag=$(awk '$2 !~ /\^/ {sub("refs/tags/", "", $2); print $2; exit}' <<<"$tags")
  if [[ -n $tag ]]; then
    target=$(awk -v ref="refs/tags/$tag" '$2 == ref {sha=$1} $2 == ref "^{}" {sha=$1; exit} END {print sha}' <<<"$tags")
    existing=$(git ls-remote --refs origin "refs/tags/[vV]${version}")
    if ! git merge-base --is-ancestor "$target" upstream/main || ! git merge-base --is-ancestor "$target" HEAD; then
      echo "Skipping $tag until its commit is merged."
    elif [[ -z $existing ]]; then
      # Check release metadata even when the code was merged before the tag appeared.
      test "$version" = "$(awk -F'"' '/^version = / {print $2; exit}' kaku-gui/Cargo.toml)"
      title=$(head -1 .github/RELEASE_NOTES.md)
      [[ "$title " == "# V$version "* ]]
      bash scripts/check_release_config.sh
      bash scripts/check_config_release_readiness.sh
      git tag -a "$tag" -m "$tag synced from upstream"
      refs+=("refs/tags/$tag")
      release_tag=$tag
    else
      # A previous run may have tagged successfully but failed before publication.
      # Never move that tag, even if main has since advanced.
      release_tag=$(awk '{sub("refs/tags/", "", $2); print $2; exit}' <<<"$existing")
      git fetch --no-tags origin "refs/tags/$release_tag:refs/tags/$release_tag"
      git merge-base --is-ancestor "$target" "refs/tags/$release_tag"
      git merge-base --is-ancestor "refs/tags/$release_tag" HEAD
    fi
  fi
fi

if [[ $EXPECTED_HEAD == "$GITHUB_SHA" && ${#refs[@]} == 1 ]]; then
  echo "Already synchronized. Nothing to push."
else
  git push --atomic origin "${refs[@]}"
fi

# Only request a release once the remote tag exists.
if [[ -n $release_tag && -n ${GITHUB_OUTPUT:-} ]]; then
  echo "tag=$release_tag" >> "$GITHUB_OUTPUT"
  echo "commit=$(git rev-parse "refs/tags/$release_tag^{commit}")" >> "$GITHUB_OUTPUT"
fi
