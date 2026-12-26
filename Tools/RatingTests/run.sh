#!/bin/sh

# Tests the rating logic of Shared/ on macOS, without building the app.

set -eu
cd "$(dirname "$0")/../.."

build=$(mktemp -d)
trap 'rm -rf "$build"' EXIT

# The packages are replaced by Stubs.swift
for file in AccessibleFormatStyle AdditionalRatings Displayable ItemRating ItemRatingFormatStyle ItemViewAttributes TextBuilder; do
    sed -E '/^import (Get|JellyfinAPI)$/d' "Shared/Objects/$file.swift" > "$build/$file.swift"
done

xcrun swiftc -swift-version 5 -o "$build/tests" \
    "$build"/*.swift \
    Shared/Extensions/Text.swift \
    Shared/Strings/Strings.swift \
    Tools/RatingTests/Stubs.swift \
    Tools/RatingTests/main.swift

"$build/tests"
