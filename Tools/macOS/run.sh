#!/bin/bash
set -euo pipefail

mode="${1:-}"
if [[ $# -gt 1 || ( -n "$mode" && "$mode" != "--build-only" && "$mode" != "--test" ) ]]; then
    printf 'Usage: %s [--build-only|--test]\n' "$0" >&2
    exit 2
fi

tools_dir="$(cd "$(dirname "$0")" && pwd)"
root_dir="$(cd "$tools_dir/../.." && pwd)"
if [[ -z "${DEVELOPER_DIR:-}" && "$(xcode-select -p)" == /Library/Developer/CommandLineTools &&
      -d /Applications/Xcode.app/Contents/Developer ]]; then
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi

derived_data="$root_dir/.build/macos-xcode"
action=build
if [[ "$mode" == "--test" ]]; then action="test"; fi

xcrun xcodebuild \
    -project "$root_dir/Swiftfin.xcodeproj" \
    -scheme 'Swiftfin macOS' \
    -configuration Debug \
    -destination "platform=macOS,arch=$(uname -m)" \
    -derivedDataPath "$derived_data" \
    -onlyUsePackageVersionsFromResolvedFile \
    CODE_SIGN_IDENTITY=- "$action"

app="$derived_data/Build/Products/Debug/Swiftfin.app"
resources="$app/Contents/Resources"
codesign --verify --strict "$app"
test -s "$resources/AppIcon-dark-jellyfin.icns"
for artwork in orbital latitude dunes; do
    test -s "$resources/Artwork/$artwork.jpg"
    test -s "$resources/Artwork/$artwork.mp4"
done
for language in fr en; do
    plutil -lint "$resources/$language.lproj/Localizable.strings"
done

if [[ -z "$mode" ]]; then
    xcrun --sdk macosx swift "$tools_dir/CloseRunningApp.swift" "$app"
    open -n "$app"
fi
