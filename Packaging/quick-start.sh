#!/bin/zsh -f
# Package the checked-out release commit with the current installation helper and instructions.
set -euo pipefail
cd "${0:A:h:h}"
mkdir -p dist
work=$(mktemp -d "$PWD/dist/quick-start.XXXXXXXX")
trap 'if [[ -d "$work" ]]; then /bin/rm -r -- "$work"; fi' EXIT
root=Current-2.2.0
git archive --prefix="$root/" HEAD Sources Art/icon.swift build.sh LICENSE Packaging/update-public.key |
  tar -xf - -C "$work"
cp install.sh "$work/$root/"
cp Packaging/QuickStart.txt "$work/$root/START HERE.txt"
(cd "$work"; zip -q -X -r "$root-Setup.zip" "$root")
mv "$work/$root-Setup.zip" dist/
(cd dist; shasum -a 256 "$root-Setup.zip" > "$root-Setup.zip.sha256")
