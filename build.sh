#!/bin/zsh
set -eu
cd "${0:A:h}"
mkdir -p dist
stage=$(mktemp -d "$PWD/dist/.stage.XXXXXX")
trap 'rm -rf "$stage"' EXIT
dest="$stage/Current.app"
mkdir -p "$dest/Contents/"{MacOS,Resources,Helpers} "$stage/Current.iconset"
swiftc -O -parse-as-library -D PAUSE_HELPER -target "$(uname -m)-apple-macos26.0" Sources/PauseGuard.swift -o "$dest/Contents/Helpers/CurrentPauseGuard"
swiftc -O -target "$(uname -m)-apple-macos26.0" Sources/*.swift -o "$dest/Contents/MacOS/Current"
(cd "$stage"; swift ../../Art/icon.swift; iconutil -c icns Current.iconset)
cp LICENSE "$dest/Contents/Resources/"
cp Packaging/update-public.key "$dest/Contents/Resources/"
cp "$stage/Current.icns" "$dest/Contents/Resources/"
cat > "$dest/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Current</string>
<key>CFBundleIdentifier</key><string>com.haroone.current</string>
<key>CFBundleName</key><string>Current</string>
<key>CFBundleIconFile</key><string>Current</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>2.2.0</string>
<key>CFBundleVersion</key><string>11</string>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
identity=${CURRENT_SIGN_IDENTITY:--}
args=(--force --sign "$identity" --options runtime)
if [[ "$identity" != "-" ]]; then args+=(--timestamp); fi
codesign "${args[@]}" "$dest/Contents/Helpers/CurrentPauseGuard"
codesign "${args[@]}" "$dest"
codesign --verify --strict --deep "$dest"
plutil -lint "$dest/Contents/Info.plist"
# Keep loose app bundles out of Spotlight and Launch Services. Publish only
# the archive, replacing the previous build after verification succeeds.
ditto -c -k --keepParent "$dest" "$stage/Current.app.zip"
mv -f "$stage/Current.app.zip" dist/Current.app.zip
echo "Built dist/Current.app.zip"
