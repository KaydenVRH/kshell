#!/usr/bin/env bash
# Build kshell (release by default).
set -euo pipefail
cd "$(dirname "$0")/.."
CONFIG="${1:-release}"
echo "Building kshell ($CONFIG)…"
swift build -c "$CONFIG"

# Sign with a real identity when there is one. An ad-hoc signature changes on
# every build, and macOS forgets the permissions it gave the old one (calendar
# access for the dashboard, Accessibility for the clipboard's paste).
"$(dirname "$0")/sign.sh" ".build/$CONFIG/kshell"
echo "Done: .build/$CONFIG/kshell"
