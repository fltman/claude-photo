#!/bin/zsh
# Day-to-day build: build/ClaudeDrop.app, ad hoc signed. Releases: scripts/release.sh.
# An app bundle is needed so the tool can relaunch itself through LaunchServices.
set -euo pipefail
cd "${0:A:h}"
VERSION=$(sed -nE 's/^ *MARKETING_VERSION: "([^"]+)".*/\1/p' project.yml)
APP=build/ClaudeDrop.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Info.plist "$APP/Contents/Info.plist"
plutil -replace CFBundleShortVersionString -string "$VERSION" "$APP/Contents/Info.plist"
cp -R skill "$APP/Contents/Resources/skill"
swiftc -O -o "$APP/Contents/MacOS/claude-drop" Sources/main.swift
codesign --force --sign - "$APP" >/dev/null 2>&1
echo "$PWD/$APP/Contents/MacOS/claude-drop"
