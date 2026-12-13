#!/bin/bash
# Times Cull on this Mac, and Mole's app listing beside it when Mole is installed (`mo`).
# Read-only: neither tool removes anything here.
set -euo pipefail
cd "$(dirname "$0")/.."

cull=build/Cull.app/Contents/MacOS/Cull
[ -x "$cull" ] || ./scripts/bundle.sh
"$cull" --bench
echo "  App on disk              $(du -sh build/Cull.app | cut -f1 | tr -d ' ')"
if pid=$(pgrep -f "Cull.app/Contents/MacOS/Cull$" | head -1) && [ -n "$pid" ]; then
    echo "  Memory, window open      $(footprint "$pid" | awk '/phys_footprint:/ {print $2, $3}')"
else
    echo "  Memory, window open      open Cull to measure it"
fi

echo
if command -v mo > /dev/null; then
    echo "Mole listing the same apps (mo uninstall --list), three runs"
    for run in 1 2 3; do
        { /usr/bin/time -p mo uninstall --list > /dev/null; } 2>&1 | awk '/^real/ { printf "  %5.0f ms\n", $2 * 1000 }'
    done
else
    echo "Mole is not installed (brew install mole), so there is nothing to compare against."
fi
