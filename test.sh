#!/bin/zsh
set -eu
cd "${0:A:h}"
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
swiftc -parse-as-library -D PAUSE_HELPER Sources/PauseGuard.swift -o "$scratch/CurrentPauseGuard"
swiftc -D TESTING Sources/*.swift Tests/*.swift -o "$scratch/CurrentTests"
"$scratch/CurrentTests"
