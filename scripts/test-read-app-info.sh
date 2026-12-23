#!/bin/bash
set -euo pipefail

reader="$(dirname "$0")/read-app-info.sh"
root="$(mktemp -d)"
trap 'rm -rf "$root"' EXIT
app="$root/Example Client.app"
mkdir -p "$app/Contents"
plist="$app/Contents/Info.plist"
cat > "$plist" <<'PLIST'
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>org.example.client</string>
  <key>CFBundleURLTypes</key><array><dict>
    <key>CFBundleURLSchemes</key><array><string>example</string></array>
  </dict></array>
</dict></plist>
PLIST

for format in xml1 binary1; do
    plutil -convert "$format" -o "$root/original" "$plist"
    cp "$root/original" "$plist"
    "$reader" "$app" CFBundleURLTypes json > "$root/result"
    cmp "$root/original" "$plist"
    test "$(plutil -extract 0.CFBundleURLSchemes.0 raw -o - - < "$root/result")" = example
    test "$("$reader" "$app" CFBundleIdentifier raw)" = org.example.client
    if "$reader" "$app" MissingKey raw >/dev/null 2>&1; then
        echo "Missing key unexpectedly succeeded" >&2
        exit 1
    fi
    cmp "$root/original" "$plist"
done
