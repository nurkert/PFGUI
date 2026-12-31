#!/bin/sh
# Runs the self-test against the real firewall. It needs root: uses sudo if that
# works without asking (as on CI), otherwise the macOS password dialog.
set -e
cd "$(dirname "$0")/.."
FLAGS=$(Scripts/sdk-flags.sh)
swift build $FLAGS --product pfgui-selftest >/dev/null
BIN="$(swift build $FLAGS --show-bin-path)/pfgui-selftest"

if [ "$(id -u)" = 0 ]; then
  OUTPUT=$("$BIN" 2>&1) || true
elif sudo -n true 2>/dev/null; then
  OUTPUT=$(sudo "$BIN" 2>&1) || true
else
  OUTPUT=$(osascript -e "do shell script \"'$BIN' 2>&1 || true\" with prompt \"PFGUI wants to test its firewall rules on this Mac.\" with administrator privileges" | tr '\r' '\n')
fi

echo "$OUTPUT"
echo "$OUTPUT" | grep -q "All checks passed."
