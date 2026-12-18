#!/bin/sh
# Checks a built PicoBiner.app without installing it or intercepting input: architectures, version, icon,
# ad-hoc signature, and --check on a valid and an invalid temporary configuration.
set -eu
[ "$(uname -s)" = Darwin ] || { echo "check-app.sh: macOS only" >&2; exit 2; }
[ $# -eq 2 ] || { echo "usage: scripts/check-app.sh APP VERSION" >&2; exit 2; }
app=$1
version=$2
bin=$app/Contents/MacOS/PicoBiner
fail() { echo "check-app.sh: $*" >&2; exit 1; }

archs=$(lipo -archs "$bin")
[ "$(printf '%s\n' $archs | sort | paste -sd ' ' -)" = "arm64 x86_64" ] || fail "unexpected architectures: $archs"
actual=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")
[ "$actual" = "$version" ] || fail "version $actual, expected $version"
[ -s "$app/Contents/Resources/PicoBiner.icns" ] || fail "no icon"
codesign --verify --strict "$app"
codesign -dv "$app" 2>&1 | grep -qx 'Signature=adhoc' || fail "not an ad-hoc signature"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
printf '%s\n' '{"excluded_apps": [], "rules": [{"from": {"key": "home", "modifiers": []}, "key": {"key": "left_arrow", "modifiers": ["left_command"]}}]}' >"$tmp/ok.json"
printf '%s\n' '{"excluded_apps": [], "rules": [{"from": {"key": "no_such_key", "modifiers": []}, "key": {"key": "left_arrow", "modifiers": []}}]}' >"$tmp/bad.json"
status=0
"$bin" --check --config "$tmp/ok.json" >"$tmp/ok.txt" || status=$?
cat "$tmp/ok.txt"
[ "$status" -eq 0 ] || fail "--check on a valid configuration exited with $status"
grep -qxF 'Bundle: io.github.pidmitrius.picobiner' "$tmp/ok.txt" || fail "unexpected bundle identifier"
grep -qxF "Configuration $tmp/ok.json: keyboard rules 1, mouse rules 0, excluded apps 0" "$tmp/ok.txt" || fail "valid configuration not accepted"
status=0
"$bin" --check --config "$tmp/bad.json" >"$tmp/bad.txt" || status=$?
cat "$tmp/bad.txt"
[ "$status" -eq 1 ] || fail "--check on an invalid configuration exited with $status"
grep -qF "Configuration error: $tmp/bad.json: " "$tmp/bad.txt" || fail "invalid configuration not rejected"
echo "check-app.sh: $app $version ok"
