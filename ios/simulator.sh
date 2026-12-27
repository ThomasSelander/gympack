#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
xcodebuild -license check
xcodebuild -checkFirstLaunchStatus
project=(-project ios/GymPack.xcodeproj -scheme GymPack -derivedDataPath "$PWD/ios/.build/Xcode")
xcodebuild "${project[@]}" -destination 'generic/platform=iOS' -configuration Release CODE_SIGNING_ALLOWED=NO build
device="${1:-$(xcrun simctl list devices available -j | node -e '
let data = "";
process.stdin.on("data", b => data += b).on("end", () => {
  const devices = Object.entries(JSON.parse(data).devices)
    .filter(([name]) => name.includes(".iOS-") && Number(name.split("-")[1]) >= 17)
    .sort(([a], [b]) => b.localeCompare(a, "en", {numeric:true}))
    .flatMap(([, devices]) => devices.filter(d => d.name.startsWith("iPhone")));
  console.log((devices.find(d => d.state === "Booted") ?? devices[0])?.udid ?? "");
});')}"
if [[ -z "$device" ]]; then
    echo 'Installer en iOS-simulator i Xcode og prøv igjen.' >&2
    exit 1
fi
xcodebuild "${project[@]}" -destination "platform=iOS Simulator,id=$device" -configuration Debug \
    -parallel-testing-enabled NO -resultBundlePath "$PWD/ios/.build/GymPack-$(date +%Y%m%d-%H%M%S).xcresult" test
