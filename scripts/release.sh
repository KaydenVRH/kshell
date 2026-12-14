#!/usr/bin/env bash
# Publish a release: a universal kshell.app (Apple silicon and Intel) with the
# themes' wallpapers, attached to the GitHub release for this version. Prints
# what the Homebrew formula needs.
#
#   scripts/release.sh <folder of theme wallpapers>
#
# The app is signed ad hoc: on each Mac, kshell re-signs itself with the
# certificate `kshell setup` makes there, which keeps macOS's permissions
# across upgrades without a paid Developer ID.
set -euo pipefail
cd "$(dirname "$0")/.."
wallpapers="${1:?usage: scripts/release.sh <folder of theme wallpapers>}"
wallpapers=$(cd "$wallpapers" && pwd)
version=$(sed -n 's/.*version = "\(.*\)".*/\1/p' Sources/KShellCore/Services/KShellInfo.swift)
out="$PWD/.build/release-$version"
rm -rf "$out" && mkdir -p "$out"

# A release is what's in git, built from a clean copy of it: nothing local
# (uncommitted changes, add-ons linked in at Sources/KShellCore/AddOns) gets in.
if [[ -n $(git status --porcelain) ]]; then
  echo "Commit or stash first: a release is built from what's in git." >&2
  exit 1
fi
source="$out/source"
git clone --quiet --no-hardlinks . "$source"

KSHELL_SWIFT_FLAGS="--arch arm64 --arch x86_64" KSHELL_SIGN_IDENTITY="-" KSHELL_WALLPAPERS="$wallpapers" \
  "$source/scripts/bundle.sh" "$out/kshell.app"
lipo -archs "$out/kshell.app/Contents/MacOS/kshell"

asset="$out/kshell-$version-macos.tar.gz"
COPYFILE_DISABLE=1 tar -czf "$asset" -C "$out" kshell.app
notes="${KSHELL_RELEASE_NOTES:-kshell $version}"
gh release view "v$version" >/dev/null 2>&1 || gh release create "v$version" --title "kshell $version" --notes "$notes"
gh release upload "v$version" "$asset" --clobber
# The themes' wallpapers, for a --HEAD build from source.
COPYFILE_DISABLE=1 tar -czf "$out/kshell-wallpapers.tar.gz" -C "$wallpapers" .
gh release upload "v$version" "$out/kshell-wallpapers.tar.gz" --clobber
echo
echo "url \"https://github.com/KaydenVRH/kshell/releases/download/v$version/$(basename "$asset")\""
echo "sha256 \"$(shasum -a 256 "$asset" | cut -d' ' -f1)\""
