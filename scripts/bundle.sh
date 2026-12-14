#!/usr/bin/env bash
# Build kshell.app: the release binary plus what it ships — the example config,
# the termusic and widget scripts, and the themes' wallpapers when they're here.
#
#   scripts/bundle.sh [where]       default: .build/kshell.app
#
#   KSHELL_SWIFT_FLAGS      extra `swift build` flags (Homebrew: --disable-sandbox)
#   KSHELL_ARCHS            build for these, joined into one binary ("arm64 x86_64"
#                           for a universal one); default: this Mac's own
#   KSHELL_WALLPAPERS       a folder of theme wallpapers to ship (default: ./wallpapers)
#   KSHELL_SIGN_IDENTITY    who signs it (default: this Mac's "kshell local signing"
#                           certificate, else an Apple Development one, else ad hoc)
set -euo pipefail
cd "$(dirname "$0")/.."
app="${1:-.build/kshell.app}"
version=$(sed -n 's/.*version = "\(.*\)".*/\1/p' Sources/KShellCore/Services/KShellInfo.swift)

echo "Building kshell ${version}…"
# A build folder of its own: sharing .build/release relinked the everyday
# build there and left it signed ad hoc, which costs it its permissions.
# Each architecture is built on its own and joined with lipo: SwiftPM's
# --arch x --arch y hands the build to Xcode's build system, which can't
# resolve SwiftTerm's plugin.
binaries=()
for arch in ${KSHELL_ARCHS:-$(uname -m)}; do
  flags=(-c release --build-path ".build/bundle-$arch" --triple "$arch-apple-macosx14.0")
  # shellcheck disable=SC2086
  swift build "${flags[@]}" ${KSHELL_SWIFT_FLAGS:-}
  # shellcheck disable=SC2086
  binaries+=("$(swift build "${flags[@]}" ${KSHELL_SWIFT_FLAGS:-} --show-bin-path)/kshell")
done
binary=".build/bundle-kshell"
lipo -create -output "$binary" "${binaries[@]}"

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$binary" "$app/Contents/MacOS/kshell"

plist="$app/Contents/Info.plist"
cp Support/Info.plist "$plist"
buddy() { /usr/libexec/PlistBuddy -c "$1" "$plist" >/dev/null; }
buddy "Add :CFBundleExecutable string kshell"
buddy "Add :CFBundlePackageType string APPL"
buddy "Add :CFBundleShortVersionString string $version"
buddy "Add :CFBundleVersion string $version"
buddy "Add :LSMinimumSystemVersion string 14.0"
# A background shell: no Dock icon, no menu bar.
buddy "Add :LSUIElement bool true"

# Laid out as in the source tree, which is where kshell looks for them.
mkdir -p "$app/Contents/Resources/config" "$app/Contents/Resources/scripts"
cp config/config.example.toml "$app/Contents/Resources/config/"
cp -R scripts/termusic scripts/widgets "$app/Contents/Resources/scripts/"
# The flagships' files for kitty, neovim and Claude Code (`kshell setup themes`).
cp -R themes "$app/Contents/Resources/themes"
wallpapers="${KSHELL_WALLPAPERS:-wallpapers}"
if [[ -d "$wallpapers" ]]; then
  cp -R "$wallpapers" "$app/Contents/Resources/wallpapers"
fi

identity="${KSHELL_SIGN_IDENTITY:-}"
if [[ -z "$identity" ]]; then
  identities=$(security find-identity -v -p codesigning 2>/dev/null || true)
  if security find-identity -p codesigning 2>/dev/null | grep -q '"kshell local signing"'; then
    identity="kshell local signing"
  else
    identity=$(sed -n 's/.*"\(Apple Development: .*\)"/\1/p' <<<"$identities" | head -1)
  fi
fi
codesign --force --deep --sign "${identity:--}" --identifier dev.kayden.kshell "$app"
echo "Signed: ${identity:-ad hoc}"
echo "Done: $app"
