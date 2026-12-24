#!/bin/zsh
set -eu
cd "${0:A:h}"
mkdir -p dist
swiftc -D TESTING Sources/*.swift Art/Preview.swift -o dist/Preview
dist/Preview
