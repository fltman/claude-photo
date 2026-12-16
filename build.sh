#!/bin/zsh
# Bygger build/ClaudeDrop.app (en riktig app-bundle behövs för att Continuity Camera ska hitta appen).
set -euo pipefail
cd "${0:A:h}"
APP=build/ClaudeDrop.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp Info.plist "$APP/Contents/Info.plist"
swiftc -O -o "$APP/Contents/MacOS/claude-drop" Sources/main.swift
codesign --force --sign - "$APP" >/dev/null 2>&1
echo "$PWD/$APP/Contents/MacOS/claude-drop"
