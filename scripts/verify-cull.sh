#!/bin/zsh
# Read-only check of the quick-cull path against the real Photos library.
# Reads the library (albums, newest-first order, iCloud-only detection, preview
# download) and exercises the cursor/mark/undo state machine. It never deletes
# and never touches the pending-deletion bin.
#
#   scripts/verify-cull.sh [/Applications/照片快清.app]
set -euo pipefail
app="${1:-/Applications/照片快清.app}"
out="$(mktemp -d "${TMPDIR:-/tmp}/culltest.XXXXXX")"
[[ -d "$app" ]] || { echo "app not found: $app"; exit 1; }
# Launch through LaunchServices so the process carries the app's Photos (TCC) grant;
# running Contents/MacOS/Winnow directly gets a different identity and is denied.
open -a "$app" --args --selftest --culltest --out "$out"
for _ in {1..60}; do [[ -f "$out/report.txt" ]] && break; sleep 2; done
[[ -f "$out/report.txt" ]] || { echo "no report — is Photos access allowed for the app?"; exit 1; }
cat "$out/report.txt"
grep -q "^FAIL" "$out/report.txt" && exit 1
echo
echo "report kept at $out/report.txt"
