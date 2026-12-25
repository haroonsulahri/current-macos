#!/bin/zsh -f
set -euo pipefail
cd "${0:A:h:h}"
work=$(mktemp -d)
trap 'if [[ -d "$work" ]]; then /bin/rm -r -- "$work"; fi' EXIT
export HOME="$work/Test User"
mkdir -p "$HOME/Downloads"
ditto -xk "${1:-dist/Current-2.2.0-Setup.zip}" "$HOME/Downloads"
setup="$HOME/Downloads/Current-2.2.0/install.sh"
target="$HOME/Applications/Current.app"
cd "$HOME"
/bin/zsh -f "$setup"
codesign --verify --deep --strict "$target"
[[ "$(plutil -extract CFBundleShortVersionString raw "$target/Contents/Info.plist")" == 2.2.0 ]]
touch "$target/keep"
if /bin/zsh -f "$setup" >retry.log 2>&1; then exit 1; fi
grep -q 'left untouched' retry.log
[[ -f "$target/keep" ]]
mv "$target" "$HOME/Backup.app"
ln -s "$HOME/Backup.app" "$target"
if /bin/zsh -f "$setup" >link.log 2>&1; then exit 1; fi
grep -q 'left untouched' link.log
[[ -L "$target" && -f "$HOME/Backup.app/keep" ]]
print 'PASS  Clean installation, version, signature, duplicate and symlink protection'
