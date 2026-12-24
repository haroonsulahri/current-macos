#!/bin/zsh
# Local packages have a detached release signature. Developer ID mode also
# signs and notarizes both the app and installer, failing closed on errors.
set -eu
cd "${0:A:h}"
mode=${1:---local}
case "$mode" in
  --developer-id)
    : "${CURRENT_SIGN_IDENTITY:?Developer ID Application identity required}"
    : "${CURRENT_INSTALLER_IDENTITY:?Developer ID Installer identity required}"
    : "${CURRENT_NOTARY_PROFILE:?notarytool Keychain profile required}"
    [[ "$CURRENT_SIGN_IDENTITY" == 'Developer ID Application:'* && "$CURRENT_INSTALLER_IDENTITY" == 'Developer ID Installer:'* ]] || exit 2
    ;;
  --local) unset CURRENT_SIGN_IDENTITY ;;
  *) echo "Use --local or --developer-id"; exit 2 ;;
esac
./build.sh
work=$(mktemp -d "$PWD/dist/.pkg.XXXXXX")
trap 'rm -rf "$work"' EXIT
ditto -x -k "$PWD/dist/Current.app.zip" "$work"
app="$work/Current.app"
codesign --verify --strict --deep "$app"
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
release="$PWD/dist/$version"
mkdir -p "$release" "$work/root"
archive="$release/Current-$(uname -m).zip"
package="$release/Current-$version-$(uname -m).pkg"
notarize(){
  xcrun notarytool submit "$1" --keychain-profile "$CURRENT_NOTARY_PROFILE" --wait --output-format json >"$work/result.json"
  [[ "$(plutil -extract status raw "$work/result.json")" == Accepted ]] || { cat "$work/result.json"; exit 1; }
}
signargs=()
if [[ "$mode" == --developer-id ]]; then
  ditto -c -k --keepParent "$app" "$work/notary.zip"
  notarize "$work/notary.zip"
  xcrun stapler staple "$app"
  xcrun stapler validate "$app"
  spctl -a -t exec "$app"
  signargs=(--sign "$CURRENT_INSTALLER_IDENTITY" --timestamp)
fi
ditto -c -k --keepParent "$app" "$archive"
ditto "$app" "$work/root/Current.app"
pkgbuild --analyze --root "$work/root" "$work/components.plist"
plutil -replace 0.BundleIsRelocatable -bool false "$work/components.plist"
pkgbuild --root "$work/root" --component-plist "$work/components.plist" --identifier com.haroone.current --version "$version" --install-location /Applications "$work/Current-component.pkg"
productbuild --distribution Packaging/Distribution.xml --package-path "$work" "${signargs[@]}" "$package"
if [[ "$mode" == --developer-id ]]; then
  notarize "$package"
  xcrun stapler staple "$package"
  xcrun stapler validate "$package"
  spctl -a -t install "$package"
fi
pkgutil --expand-full "$package" "$work/expanded"
codesign --verify --strict --deep "$work/expanded/Current-component.pkg/Payload/Current.app"
swift Tools/Sign.swift "$archive"
swift Tools/Sign.swift "$package"
(cd "$release"; shasum -a 256 Current-* >SHA256SUMS)
echo "$mode package verified at $package"
