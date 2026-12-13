#!/bin/bash
# Times Cull beside other Mac app removers that can be driven from a command line, and measures
# what each takes on disk. Read-only: every command here lists or previews; none removes anything.
# It measures whatever is installed and skips what is not. `.github/workflows/bench.yml` installs
# them all on a GitHub runner, so the figures in the README come from a Mac that is nobody's.
#
#   ./scripts/compare.sh ["App Name"]     the app whose leftover files each tool is asked to find
set -uo pipefail
cd "$(dirname "$0")/.."

target=${1:-Google Chrome}
target_path="/Applications/$target.app"
cull=build/Cull.app/Contents/MacOS/Cull
[ -x "$cull" ] || ./scripts/bundle.sh
pear=/Applications/Pearcleaner.app/Contents/MacOS/Pearcleaner

# Runs a command three times with nothing on its input and a two-minute limit, and prints each
# time in milliseconds, or what went wrong.
times() {
    local out=""
    for _ in 1 2 3; do
        local start end status
        start=$(perl -MTime::HiRes=time -e 'printf "%.0f", time * 1000')
        perl -e 'alarm 120; exec @ARGV' "$@" > /tmp/compare.out 2> /tmp/compare.err < /dev/null
        status=$?
        end=$(perl -MTime::HiRes=time -e 'printf "%.0f", time * 1000')
        if [ $status -ne 0 ]; then out="$out failed($status)"; else out="$out $((end - start))"; fi
    done
    echo "$out ms"
}
lines() { wc -l < /tmp/compare.out | tr -d ' '; }
size() { [ -e "$1" ] && du -sh "$1" | cut -f1 | tr -d ' ' || echo "not installed"; }

echo "Machine: $(sysctl -n machdep.cpu.brand_string), macOS $(sw_vers -productVersion), $(ls -d /Applications/*.app 2>/dev/null | wc -l | tr -d ' ') apps in /Applications"
echo
echo "Listing every installed app"
echo "  Cull   --list                  $(times "$cull" --list)   $(lines) apps"
if command -v mo > /dev/null; then
    echo "  Mole   mo uninstall --list     $(times mo uninstall --list)   $(grep -c '"name"' /tmp/compare.out) apps"
fi
echo "  Pearcleaner, PureMac and AppCleaner have no command for this."
echo
echo "Finding the files that would go with one app ($target)"
if [ -d "$target_path" ]; then
    # Each tool's answer is printed under its time, so the times can be read beside what was found.
    echo "  Cull          --plan           $(times "$cull" --plan "$target")"
    sed 's/^/      /' /tmp/compare.out
    if [ -x "$pear" ]; then
        echo "  Pearcleaner   list             $(times "$pear" list "$target_path")"
        grep '^/' /tmp/compare.out | sort | sed 's/^/      /'
    fi
    if command -v mo > /dev/null; then
        echo "  Mole          --dry-run        $(times mo uninstall --dry-run "$target")"
        grep -E '/|~' /tmp/compare.out | cut -c1-160 | sed 's/^ */      /'
    fi
else
    echo "  $target is not installed here."
fi
echo
echo "On disk"
echo "  Cull          $(size build/Cull.app)"
command -v mo > /dev/null && echo "  Mole          $(size "$(brew --prefix mole 2>/dev/null)/")   $(mo --version 2>/dev/null | grep -m1 -i version)"
for app in Pearcleaner PureMac AppCleaner; do
    plist="/Applications/$app.app/Contents/Info.plist"
    version=$([ -f "$plist" ] && /usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$plist" 2>/dev/null)
    echo "  $(printf '%-13s' "$app") $(size "/Applications/$app.app")   ${version:+version $version}"
done
