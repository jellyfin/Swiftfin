#!/bin/bash
set -euo pipefail

if [[ $# -gt 1 || ( $# -eq 1 && "$1" != "--build-only" ) ]]; then
    printf 'Usage: %s [--build-only]\n' "$0" >&2
    exit 2
fi

prototype_dir="$(cd "$(dirname "$0")" && pwd)"
if [[ -z "${DEVELOPER_DIR:-}" && "$(xcode-select -p)" == /Library/Developer/CommandLineTools &&
      -d /Applications/Xcode.app/Contents/Developer ]]; then
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi

# Use SwiftPM's native backend to bypass the Swift Build SDK module scan failure.
build_command=(xcrun --sdk macosx swift build --build-system native --package-path "$prototype_dir")
"${build_command[@]}"
products_dir="$("${build_command[@]}" --show-bin-path)"
bundle_dir="$prototype_dir/.build/Swiftfin Mac Prototype.app"
resource_name="SwiftfinMacPrototype_SwiftfinMacPrototype.bundle"
stage_dir="$(mktemp -d "$prototype_dir/.build/package.XXXXXX")"
trap 'rm -rf -- "$stage_dir"' EXIT

staged_bundle="$stage_dir/Swiftfin Mac Prototype.app"
staged_resource="$staged_bundle/Contents/Resources/$resource_name"
mkdir -p "$staged_bundle/Contents/MacOS" "$staged_bundle/Contents/Resources"
cp "$prototype_dir/Info.plist" "$staged_bundle/Contents/Info.plist"
cp "$products_dir/SwiftfinMacPrototype" "$staged_bundle/Contents/MacOS/SwiftfinMacPrototype"
ditto "$products_dir/$resource_name" "$staged_resource"
xcrun xcstringstool compile "$prototype_dir/Localizable.xcstrings" --output-directory "$staged_resource"

for artwork in orbital latitude dunes; do
    test -s "$staged_resource/Artwork/$artwork.jpg"
    test -s "$staged_resource/Artwork/$artwork.mp4"
done
for language in fr en; do
    plutil -lint "$staged_resource/$language.lproj/Localizable.strings"
done
codesign --force --sign - "$staged_bundle"
codesign --verify --strict "$staged_bundle"

if [[ -d "$bundle_dir" ]]; then
    if [[ "${1:-}" != "--build-only" ]]; then
        xcrun --sdk macosx swift "$prototype_dir/CloseRunningPrototype.swift" "$bundle_dir"
    fi
    mv "$bundle_dir" "$stage_dir/previous.app"
fi
if ! mv "$staged_bundle" "$bundle_dir"; then
    if [[ -d "$stage_dir/previous.app" ]]; then mv "$stage_dir/previous.app" "$bundle_dir"; fi
    exit 1
fi

if [[ "${1:-}" != "--build-only" ]]; then open -n "$bundle_dir"; fi
