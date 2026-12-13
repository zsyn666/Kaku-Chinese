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
if [[ ${MIRROR_TAG:-false} == true ]]; then
  # Query remote names only. Fetching upstream tags into refs/tags would
  # shadow the fork's own tags (including nightly) and tag upstream code.
  version=$(awk -F'"' '/^version = / {print $2; exit}' kaku/Cargo.toml)
  [[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
  tags=$(git ls-remote --tags upstream "refs/tags/[vV]${version}" "refs/tags/[vV]${version}^{}")
  tag=$(awk '$2 !~ /\^/ {sub("refs/tags/", "", $2); print $2; exit}' <<<"$tags")
  existing=$(git ls-remote --refs origin "refs/tags/[vV]${version}")
  if [[ -n $tag && -z $existing ]]; then
    # Prefer the peeled commit of an annotated tag.
    target=$(awk -v ref="refs/tags/$tag" '$2 == ref {sha=$1} $2 == ref "^{}" {sha=$1; exit} END {print sha}' <<<"$tags")
    if git merge-base --is-ancestor "$target" upstream/main; then
      git tag -a "$tag" -m "$tag synced from upstream"
      refs+=("refs/tags/$tag")
    else
      echo "Skipping $tag until its commit is merged."
    fi
  fi
fi

if [[ $EXPECTED_HEAD == "$GITHUB_SHA" && ${#refs[@]} == 1 ]]; then
  echo "Already synchronized. Nothing to push."
  exit 0
fi
git push --atomic origin "${refs[@]}"
