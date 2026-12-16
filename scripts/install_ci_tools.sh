#!/usr/bin/env bash
set -euo pipefail

# Homebrew builds LLVM from source on Intel macOS. Use the projects' own
# binary releases on both runner types, without installing system packages.
cd "${RUNNER_TEMP:?}"
work=$(mktemp -d "$RUNNER_TEMP/kaku-tools.XXXXXXXX")
cd "$work"
fetch() {
  local file=${1##*/}
  curl -fsSL --retry 3 --max-time 180 -o "$file" "https://github.com/$1"
  echo "$2  $file" | shasum -a 256 -c -
}

case "$(uname -m)" in
  x86_64)
    arch=x86_64
    hyperfine=8afe204926afefa406ad320cef0672b739e5f676c623fbd6d43d779bacd684e3
    shellcheck=5d7d970bb3b1f4bbc085bb832931732628969873df9e13678cd0204ab540fc65
    ;;
  arm64)
    arch=aarch64
    hyperfine=590b839cfea386b384ce0b42d16daf2910277cf30950656194bb3a5f20dea81e
    shellcheck=c014f7e5f766d68c9ce6f2cd322f8c2b7e531dc7ad7f008b30ec76b6d606a307
    ;;
  *) exit 1 ;;
esac

fetch fish-shell/fish-shell/releases/download/4.9.3/fish-4.9.3.app.zip \
  3619fa92d540ed0dff4816594429290550d21b92226e0523457e5f0242c5e9a8
fetch "sharkdp/hyperfine/releases/download/v2.0.0/hyperfine-v2.0.0-$arch-apple-darwin.tar.gz" "$hyperfine"
fetch "koalaman/shellcheck/releases/download/v0.12.0/shellcheck-v0.12.0.darwin.$arch.tar.gz" "$shellcheck"

unzip -q fish-4.9.3.app.zip
tar xzf "hyperfine-v2.0.0-$arch-apple-darwin.tar.gz"
tar xzf "shellcheck-v0.12.0.darwin.$arch.tar.gz"
for dir in fish-4.9.3.app/Contents/Resources/base/usr/local/bin "hyperfine-v2.0.0-$arch-apple-darwin" shellcheck-v0.12.0; do
  echo "$work/$dir" >> "${GITHUB_PATH:?}"
done
