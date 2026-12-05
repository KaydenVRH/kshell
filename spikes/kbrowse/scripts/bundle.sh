#!/usr/bin/env bash
# Build kbrowse.app: the binary, uBO Lite's Safari build in Resources, signed.
# `--update-ubol` fetches the latest uBO Lite release even when one is cached.
set -euo pipefail
cd "$(dirname "$0")/.."

cache=".build/ubol"
if [[ ! -f "$cache/manifest.json" || "${1:-}" == "--update-ubol" ]]; then
  echo "Fetching uBO Lite (Safari build)…"
  rm -rf "$cache" .build/ubol-zip
  mkdir -p .build/ubol-zip
  gh release download --repo uBlockOrigin/uBOL-home -p '*.safari.zip' -D .build/ubol-zip
  unzip -q .build/ubol-zip/*.safari.zip -d "$cache"
fi

echo "Building kbrowse…"
swift build -c release

app=".build/kbrowse.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp .build/release/kbrowse "$app/Contents/MacOS/kbrowse"
cp -R "$cache" "$app/Contents/Resources/ubol"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleIdentifier</key>
	<string>dev.kayden.kbrowse</string>
	<key>CFBundleName</key>
	<string>kbrowse</string>
	<key>CFBundleExecutable</key>
	<string>kbrowse</string>
	<key>CFBundlePackageType</key>
	<string>APPL</string>
	<key>CFBundleShortVersionString</key>
	<string>0.1</string>
	<key>LSMinimumSystemVersion</key>
	<string>15.4</string>
	<key>NSHighResolutionCapable</key>
	<true/>
	<key>NSMicrophoneUsageDescription</key>
	<string>Web pages you allow can use the microphone.</string>
	<key>NSCameraUsageDescription</key>
	<string>Web pages you allow can use the camera.</string>
</dict>
</plist>
PLIST

identity=$(security find-identity -v -p codesigning 2>/dev/null | sed -n 's/.*"\(Apple Development: .*\)"/\1/p' | head -1)
if [[ -n "$identity" ]]; then
  codesign --force --deep --sign "$identity" "$app"
  echo "Signed with $identity"
else
  codesign --force --deep --sign - "$app"
  echo "No Apple Development identity; signed ad hoc"
fi
echo "Done: $app"
