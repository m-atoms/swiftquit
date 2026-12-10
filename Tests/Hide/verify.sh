#!/bin/bash
# Run on the disposable CI desktop. Only the probe is eligible for a quit.
set -euo pipefail
app="$1"
fixture="$(cd "$(dirname "$0")" && pwd)/main.swift"
probe="$(cd -P "$RUNNER_TEMP" && pwd)/HideProbe.app"
mkdir -p "$probe/Contents/MacOS"
cat > "$probe/Contents/Info.plist" <<'PLIST'
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>test.swiftquit.HideProbe</string>
<key>CFBundleExecutable</key><string>HideProbe</string>
<key>CFBundleName</key><string>HideProbe</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>NSPrincipalClass</key><string>NSApplication</string>
</dict></plist>
PLIST
swiftc "$fixture" -o "$probe/Contents/MacOS/HideProbe"
codesign --force --sign - "$probe"

run_probe() {
    "$probe/Contents/MacOS/HideProbe" "$@" | tee "$RUNNER_TEMP/hide-probe.log"
    grep -Fx 'PASS hidden without a window past the quit delay' "$RUNNER_TEMP/hide-probe.log"
}
run_probe --baseline
grep -Fx 'PASS control stayed running after the visible close' "$RUNNER_TEMP/hide-probe.log"

defaults write onebadidea.Swift-Quit SwiftQuitSettings -dict excludeBehaviour includeApps closeDelay 2 launchHidden true
defaults write onebadidea.Swift-Quit SwiftQuitExcludedApps -array "$probe"
"$app/Contents/MacOS/Swift Quit" &
monitor=$!
trap 'kill "$monitor" 2>/dev/null || true' EXIT
run_probe
grep -Fx 'PASS quit after restoring and closing the last window' "$RUNNER_TEMP/hide-probe.log"
kill -0 "$monitor"
