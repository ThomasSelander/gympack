#!/bin/bash
# Fra en ren utsjekk kjøres npm ci i prosjektroten først.
set -euo pipefail
cd "$(dirname "$0")/.."
build="$PWD/ios/.build"
mkdir -p "$build"
export TZ=Europe/Oslo

plutil -lint ios/{GymPack,Widget}/{Info.plist,Score.entitlements} ios/GymPack/PrivacyInfo.xcprivacy ios/GymPack.xcodeproj/project.pbxproj
node --test ios/Verification/DeleteAccountChecks.mjs
deno="$PWD/node_modules/.bin/deno"
config=supabase/functions/deno.json
"$deno" lint --config "$config" ios/Server/delete-account
"$deno" check --config "$config" --frozen ios/Server/delete-account/index.ts
"$deno" test --config "$config" --frozen ios/Server/delete-account/index_test.ts
node ios/Verification/parity.mjs > "$build/scoring.json"

# SwiftUI på macOS brukes til lokale tester med samme visninger og modeller som i appen.
(
    if [[ -d /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk ]]; then
        export DEVELOPER_DIR=/Library/Developer/CommandLineTools
        sdk="$DEVELOPER_DIR/SDKs/MacOSX26.5.sdk"
    else
        sdk=$(xcrun --sdk macosx --show-sdk-path)
    fi
    sources=(ios/GymPack/*/*.swift)
    options=(-swift-version 5 -target "$(uname -m)-apple-macosx14.0" -sdk "$sdk" -j 6)
    swiftc "${options[@]}" -typecheck -strict-concurrency=complete -warnings-as-errors "${sources[@]}"
    swiftc "${options[@]}" -DDEBUG "${sources[@]}" ios/Verification/{NetworkChecks,TrackChecks,ClubChecks,Run}.swift -o "$build/check"
    "$build/check" "$build/scoring.json"
    swiftc "${options[@]}" -O ios/GymPack/Core/*.swift ios/Verification/Benchmark.swift -o "$build/benchmark"
    "$build/benchmark"
    if [[ "${1:-}" == "--render" ]]; then
        swiftc "${options[@]}" -DDEBUG "${sources[@]}" ios/Verification/Render.swift -o "$build/render"
        "$build/render" "$build/Previews"
        node ios/Verification/gallery.mjs "$build/Previews"
    fi
)

if [[ "${1:-}" == "--ios" ]]; then
    ios/simulator.sh
else
    echo "Lokale tester fullført. Kjør ios/simulator.sh for iOS-bygg og UI-tester i Xcode."
fi
