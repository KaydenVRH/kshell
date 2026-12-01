#!/usr/bin/env bash
# Sign a kshell binary with the Apple Development identity, unless it already is.
#
# macOS keeps kshell's permissions (Screen Recording, Accessibility, Calendar)
# against its signature. Ad hoc — what a bare `swift build` leaves — the
# signature is that one build's hash, so the next build looks like a stranger:
# System Settings still shows kshell switched on, but macOS asks again, and
# workspace switches stop animating. Signed, every build is the same kshell.
#
# Don't sign a binary that is running: rewriting its signature underneath it
# gets it killed. The restart scripts call this between stop and start.
set -euo pipefail
binary="${1:-$(dirname "$0")/../.build/release/kshell}"
binary="$(readlink -f "$binary")"
# Not `codesign | grep -q`: grep quits at the match, and pipefail then counts
# codesign's SIGPIPE as a failure.
if [[ "$(codesign -dvv "$binary" 2>&1)" == *$'\nAuthority=Apple Development:'* ]]; then
  exit 0
fi
identity=$(security find-identity -v -p codesigning 2>/dev/null | sed -n 's/.*"\(Apple Development: .*\)"/\1/p' | head -1)
if [[ -z "$identity" ]]; then
  echo "sign: no Apple Development identity; $binary stays ad hoc" >&2
  exit 0
fi
codesign --force --sign "$identity" --identifier dev.kayden.kshell "$binary"
echo "Signed $binary as $identity"
