#!/usr/bin/env bash
# Build kbrowse.app: the binary, uBO Lite's Safari build in Resources, signed.
#   --update-ubol   fetch the latest uBO Lite release even when one is cached
#   --install       copy the app to ~/Applications (where kshell finds it)
set -euo pipefail
cd "$(dirname "$0")/.."
update=false install=false
for arg in "$@"; do
  case "$arg" in
    --update-ubol) update=true ;;
    --install) install=true ;;
    *) echo "bundle.sh: unknown option $arg" >&2; exit 2 ;;
  esac
done

cache=".build/ubol"
if [[ ! -f "$cache/manifest.json" || "$update" == true ]]; then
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
	<key>CFBundleURLTypes</key>
	<array>
		<dict>
			<key>CFBundleURLName</key>
			<string>kbrowse commands</string>
			<key>CFBundleURLSchemes</key>
			<array><string>kbrowse</string></array>
		</dict>
		<dict>
			<key>CFBundleURLName</key>
			<string>Web site URL</string>
			<key>CFBundleTypeRole</key>
			<string>Viewer</string>
			<key>CFBundleURLSchemes</key>
			<array><string>http</string><string>https</string></array>
		</dict>
	</array>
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

if [[ "$install" == true ]]; then
  # Quit a running copy first: replacing a running app's signed binary gets it killed.
  osascript -e 'tell application id "dev.kayden.kbrowse" to quit' 2>/dev/null || true
  mkdir -p "$HOME/Applications"
  rm -rf "$HOME/Applications/kbrowse.app"
  ditto "$app" "$HOME/Applications/kbrowse.app"
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$HOME/Applications/kbrowse.app"
  echo "Installed: ~/Applications/kbrowse.app"
fi
