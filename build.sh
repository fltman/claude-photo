#!/bin/zsh
# Day-to-day build: build/ClaudePhoto.app, ad hoc signed. Releases: scripts/release.sh.
# An app bundle is needed so the tool can relaunch itself through LaunchServices.
set -euo pipefail
cd "${0:A:h}"
VERSION=$(sed -nE 's/^ *MARKETING_VERSION: "([^"]+)".*/\1/p' project.yml)
APP=build/ClaudePhoto.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Info.plist "$APP/Contents/Info.plist"
plutil -replace CFBundleShortVersionString -string "$VERSION" "$APP/Contents/Info.plist"
cp -R skill "$APP/Contents/Resources/skill"
swiftc -O -o "$APP/Contents/MacOS/claude-photo" Sources/main.swift
codesign --force --sign - "$APP" >/dev/null 2>&1
echo "$PWD/$APP/Contents/MacOS/claude-photo"
