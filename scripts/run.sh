#!/bin/zsh
# Usage: scripts/run.sh path/to/chrono.app
# Starts a fresh copy. Plain `open` would only bring an already running, older build forward.
set -euo pipefail
app=${1:A}
binary=$app/Contents/MacOS/chrono

# The full path matches only this build, so a copy started from Xcode keeps running.
pkill -f "$binary" || true
for _ in {1..20}; do pgrep -f "$binary" >/dev/null || break; sleep 0.1; done

# -n starts this copy even while Xcode's is running. Ignoring saved state always shows the window.
open -n "$app" --args -ApplePersistenceIgnoreState YES
for _ in {1..50}; do pgrep -f "$binary" >/dev/null && { echo "chrono is running"; exit 0; }; sleep 0.1; done
echo "chrono didn't start" >&2
exit 1
