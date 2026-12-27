#!/bin/bash
# Lokal kontroll uten signering, opplasting eller tilgang til Apple-konto.
set -euo pipefail
cd "$(dirname "$0")/.."
archive="$PWD/ios/.build/GymPack-unsigned-$(date +%Y%m%d-%H%M%S).xcarchive"
xcodebuild -project ios/GymPack.xcodeproj -scheme GymPack -configuration Release \
    -destination 'generic/platform=iOS' -derivedDataPath ios/.build/ArchiveBuild \
    -archivePath "$archive" CODE_SIGNING_ALLOWED=NO archive
app="$archive/Products/Applications/GymPack.app"
plutil -lint "$app/Info.plist" "$app/PrivacyInfo.xcprivacy"
cmp -s config.js "$app/config.js"
test -s "$app/Assets.car"
test "$(plutil -extract CFBundleIcons.CFBundlePrimaryIcon.CFBundleIconName raw "$app/Info.plist")" = AppIcon
test "$(plutil -extract CFBundleSupportedPlatforms.0 raw "$app/Info.plist")" = iPhoneOS
if LC_ALL=C grep -aFq -- '-gympack-fixture' "$app/GymPack"; then
    echo 'Testdata er tilgjengelige i Release.' >&2
    exit 1
fi
uuid() { xcrun dwarfdump --uuid "$1" | awk '{print $2, $3}'; }
binary=$(uuid "$app/GymPack")
test -n "$binary" && test "$binary" = "$(uuid "$archive/dSYMs/GymPack.app.dSYM")" || {
    echo 'Feil eller manglende feilsøkingssymboler.' >&2
    exit 1
}
echo "Kontrollert usignert arkiv: $archive"
