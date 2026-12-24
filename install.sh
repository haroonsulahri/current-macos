#!/bin/zsh -f
# Build the enclosed source with Apple's tools. Never replace an existing app.
set -eu
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
unset CURRENT_SIGN_IDENTITY
cd "${0:A:h}"

fail() { print -ru2 -- "$1"; exit 1; }
(( EUID != 0 )) || fail "Run this as your own account, without sudo."
[[ "$(uname -s)" == Darwin ]] || fail "Current needs macOS 26 or later."
os=$(sw_vers -productVersion)
(( ${os%%.*} >= 26 )) || fail "Current needs macOS 26 or later. This Mac runs $os."
[[ -f build.sh && -f Sources/Current.swift && -f Packaging/update-public.key ]] ||
  fail "Extract the whole ZIP first. Keep install.sh beside build.sh and the Sources folder."

apps="$HOME/Applications"
target="$apps/Current.app"
for existing in "$target" /Applications/Current.app; do
  if [[ -e "$existing" || -L "$existing" ]]; then
    fail "Current already exists at $existing. It was left untouched. To upgrade, quit Current and compress the old app for backup, then move it to Trash."
  fi
done

print '1/3  Checking Apple developer tools…'
xcode-select -p >/dev/null 2>&1 || fail "Install Apple Command Line Tools by running xcode-select --install in Terminal. After installation, run this setup again."
sdk=$(xcrun --sdk macosx --show-sdk-version 2>/dev/null) ||
  fail "Could not find a macOS SDK. Update Command Line Tools or finish setting up Xcode."
(( ${sdk%%.*} >= 26 )) || fail "Found SDK $sdk. Update Apple Command Line Tools or Xcode to version 26 or later."

mkdir -p "$apps"
work=$(mktemp -d "$apps/.current-install.XXXXXXXX")
trap 'if [[ -d "$work" ]]; then /bin/rm -r -- "$work"; fi' EXIT
mkdir "$work/Art" "$work/Packaging"
cp build.sh LICENSE "$work/"
cp Art/icon.swift "$work/Art/"
cp Packaging/update-public.key "$work/Packaging/"
cp -R Sources "$work/"
print '2/3  Building Current locally. This may take a few minutes…'
/bin/zsh -f "$work/build.sh" || fail "Build failed. Check the messages above. No app was installed."
print '3/3  Verifying and installing Current…'
# Tagged 1.0.0 setup kits build a loose bundle in this hidden directory.
# Newer checkouts publish a ZIP so ordinary builds cannot appear as apps.
if [[ -f "$work/dist/Current.app.zip" ]]; then
  ditto -xk "$work/dist/Current.app.zip" "$work/dist"
fi
app="$work/dist/Current.app"
codesign --verify --deep --strict "$app"
[[ "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" == com.haroone.current ]] ||
  fail "Unexpected application identifier. Installation stopped."
# Atomic, same-volume move with exclusive creation, even if two installers race.
swift -e 'import Darwin
if renamex_np(CommandLine.arguments[1], CommandLine.arguments[2], UInt32(RENAME_EXCL)) != 0 {
  perror("Could not install Current")
  exit(1)
}' "$app" "$target"
print "Installed at $target"
print 'Open Current from Spotlight, or enter ~/Applications in Finder using Shift-Command-G.'
