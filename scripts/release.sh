#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

case "${1:-}" in
    "") mode=build ;;
    --from-notarized) mode=package ;;
    *) echo "Usage: $0 [--from-notarized]" >&2; exit 2 ;;
esac

app=dist/Bio.app
scratch="$(mktemp -d)"
mountpoint="$scratch/volume"
cleanup() {
    if [[ -d "$mountpoint" ]]; then
        hdiutil detach "$mountpoint" -quiet || return
    fi
    rm -rf "$scratch"
}
trap 'rc=$?; cleanup; exit "$rc"' EXIT

notarize() {
    xcrun notarytool submit "$1" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$2"
}

if [[ "$mode" == build ]]; then
    if [[ -z "${CODESIGN_IDENTITY:-}" || "$CODESIGN_IDENTITY" == "-" || -z "${NOTARY_PROFILE:-}" ]]; then
        echo "Set CODESIGN_IDENTITY to a Developer ID Application identity and NOTARY_PROFILE to a Keychain profile." >&2
        exit 1
    fi
    ./scripts/build-app.sh
    ditto -c -k --sequesterRsrc --keepParent "$app" "$scratch/submit.zip"
    notarize "$scratch/submit.zip" "$app"
fi
codesign --verify --deep --strict "$app"
xcrun stapler validate "$app"
spctl --assess --type execute -vv "$app"

version="$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")"
arch="$(lipo -archs "$app/Contents/MacOS/Bio")"
base="Bio-$version-$arch"
dmg="dist/$base.dmg"
if [[ "$mode" == build ]]; then
    ./scripts/build-dmg.sh --skip-app-build
    notarize "$dmg" "$dmg"
fi
codesign --verify --strict "$dmg"
xcrun stapler validate "$dmg"
spctl --assess --type open --context context:primary-signature -vv "$dmg"

# Compare the mounted payload with the exact app going into the ZIP.
hdiutil attach -readonly -nobrowse -noautoopen -mountpoint "$mountpoint" "$dmg" >/dev/null
xcrun stapler validate "$mountpoint/Bio.app"
codesign --verify --deep --strict "$mountpoint/Bio.app"
diff --no-dereference -qr "$app" "$mountpoint/Bio.app"

ditto -c -k --sequesterRsrc --keepParent "$app" "$scratch/$base.zip"
mv "$scratch/$base.zip" "dist/$base.zip"

# Sign only the final ZIP. Publish appcast.xml alongside it in the same
# GitHub release so the stable "latest" URL never points at a future build.
feed="$scratch/feed"
mkdir -p "$feed"
./scripts/sparkle.sh "$scratch/sparkle"
cp "dist/$base.zip" "$feed/"
if [[ -n "${BIO_RELEASE_NOTES:-}" ]]; then
    cp "$BIO_RELEASE_NOTES" "$feed/$base.txt"
fi
"$scratch/sparkle/bin/generate_appcast" --account com.bio.monitor \
    --download-url-prefix "https://github.com/xnmeet/Bio/releases/download/v$version/" \
    --link "https://github.com/xnmeet/Bio/releases/tag/v$version" \
    --maximum-deltas 0 --embed-release-notes "$feed"
swift scripts/verify-appcast.swift "$app" "$feed/appcast.xml" "dist/$base.zip"
mv "$feed/appcast.xml" dist/appcast.xml
(cd dist && shasum -a 256 "$base.dmg" "$base.zip" appcast.xml > SHA256SUMS.txt)
echo "Verified release files in dist/ for $base"
