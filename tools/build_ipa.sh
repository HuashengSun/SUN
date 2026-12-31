#!/usr/bin/env bash
# Build a TuJi .ipa on macOS with Xcode. iPhone/iPad do not install .pkg files.
#
# Signed (recommended; needs Xcode + Apple ID/team + registered device for development):
#   DEVELOPMENT_TEAM=ABCDE12345 BUNDLE_ID=com.example.tuji bash tools/build_ipa.sh
#   DEVELOPMENT_TEAM=ABCDE12345 BUNDLE_ID=com.example.tuji EXPORT_METHOD=app-store-connect bash tools/build_ipa.sh
#
# Unsigned (for re-signing tools only; cannot be installed directly on a stock device):
#   SIGN=0 bash tools/build_ipa.sh
#
# Environment:
#   DEVELOPMENT_TEAM  Apple Team ID (10 characters). Required when SIGN=1.
#   BUNDLE_ID         Bundle identifier to build. Default: com.lanting.tuji
#   EXPORT_METHOD     development (default), ad-hoc, app-store-connect, enterprise
#   SIGN              1 = signed archive/export (default), 0 = unsigned IPA
#   SKIP_TESTS=1      Skip unit tests (tests run on a simulator if available).

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCHEME="TuJi"
CONFIGURATION="Release"
BUILD_DIR="$ROOT/build"
ARCHIVE_PATH="$BUILD_DIR/$SCHEME.xcarchive"
EXPORT_DIR="$BUILD_DIR/ipa"
DERIVED_DATA="$BUILD_DIR/DerivedData"

DEVELOPMENT_TEAM="${DEVELOPMENT_TEAM:-}"
BUNDLE_ID="${BUNDLE_ID:-com.lanting.tuji}"
EXPORT_METHOD="${EXPORT_METHOD:-development}"
SIGN="${SIGN:-1}"
SKIP_TESTS="${SKIP_TESTS:-0}"

fail() {
    printf '\n[ERROR] %s\n' "$1" >&2
    exit 1
}

if [[ "$(uname -s)" != "Darwin" ]]; then
    fail "This script must run on macOS. iPhone/iPad packages are .ipa files, and building one needs Xcode."
fi

if ! command -v xcodebuild >/dev/null 2>&1; then
    fail "xcodebuild was not found. Install Xcode, open it once to accept the license, then select it with: sudo xcode-select -s /Applications/Xcode.app/Contents/Developer"
fi

if ! command -v zip >/dev/null 2>&1; then
    fail "The zip command was not found."
fi

if [[ "$SIGN" == "1" && -z "$DEVELOPMENT_TEAM" ]]; then
    fail "DEVELOPMENT_TEAM is empty. Find your Team ID at https://developer.apple.com/account (Membership details) and run: DEVELOPMENT_TEAM=YOURTEAMID BUNDLE_ID=com.example.tuji bash tools/build_ipa.sh"
fi

echo "== TuJi iOS build =="
echo "Xcode: $(xcodebuild -version | tr '\n' ' ')"
echo "Scheme: $SCHEME | Configuration: $CONFIGURATION"
echo "Bundle ID: $BUNDLE_ID"
echo "Mode: $([[ "$SIGN" == "1" ]] && echo "signed ($EXPORT_METHOD)" || echo "unsigned")"
echo "Working directory: $BUILD_DIR"

mkdir -p "$BUILD_DIR"
rm -rf "$ARCHIVE_PATH" "$EXPORT_DIR" "$DERIVED_DATA"
mkdir -p "$EXPORT_DIR"

if [[ "$SKIP_TESTS" != "1" ]]; then
    echo
    echo "== Running unit tests on the iOS Simulator =="
    # The logic tests are also runnable on macOS/Linux via SwiftPM; in Xcode they need a simulator.
    DESTINATIONS_OUTPUT="$(xcodebuild -project "$ROOT/TuJi.xcodeproj" -scheme "$SCHEME" -showdestinations 2>/dev/null || true)"
    if printf '%s\n' "$DESTINATIONS_OUTPUT" | grep -q "platform:iOS Simulator"; then
        SIMULATOR_ID="$(printf '%s\n' "$DESTINATIONS_OUTPUT" | awk '/platform:iOS Simulator/ && /id:/ {gsub(/[{}]/,""); print $0; exit}' | sed -E 's/.*id:([^, ]+).*/\1/')"
        if [[ -n "$SIMULATOR_ID" ]]; then
            xcodebuild test \
                -project "$ROOT/TuJi.xcodeproj" \
                -scheme "$SCHEME" \
                -destination "platform=iOS Simulator,id=$SIMULATOR_ID" \
                -derivedDataPath "$DERIVED_DATA"
        else
            echo "No bootable simulator destination parsed; skipping tests (use SKIP_TESTS=1 to silence this check)."
        fi
    else
        echo "No iOS Simulator runtime is installed; skipping tests. Install a simulator runtime in Xcode > Settings > Components."
    fi
fi

echo
echo "== Archiving =="
if [[ "$SIGN" == "1" ]]; then
    xcodebuild archive \
        -project "$ROOT/TuJi.xcodeproj" \
        -scheme "$SCHEME" \
        -configuration "$CONFIGURATION" \
        -destination "generic/platform=iOS" \
        -archivePath "$ARCHIVE_PATH" \
        -derivedDataPath "$DERIVED_DATA" \
        -allowProvisioningUpdates \
        DEVELOPMENT_TEAM="$DEVELOPMENT_TEAM" \
        PRODUCT_BUNDLE_IDENTIFIER="$BUNDLE_ID" \
        CODE_SIGN_STYLE=Automatic
else
    xcodebuild archive \
        -project "$ROOT/TuJi.xcodeproj" \
        -scheme "$SCHEME" \
        -configuration "$CONFIGURATION" \
        -destination "generic/platform=iOS" \
        -archivePath "$ARCHIVE_PATH" \
        -derivedDataPath "$DERIVED_DATA" \
        PRODUCT_BUNDLE_IDENTIFIER="$BUNDLE_ID" \
        CODE_SIGN_STYLE=Manual \
        CODE_SIGNING_ALLOWED=NO \
        CODE_SIGNING_REQUIRED=NO \
        CODE_SIGN_IDENTITY=""
fi

APP_PATH="$ARCHIVE_PATH/Products/Applications/$SCHEME.app"
[[ -d "$APP_PATH" ]] || fail "Archive did not produce $APP_PATH"

echo
if [[ "$SIGN" == "1" ]]; then
    echo "== Exporting signed IPA ($EXPORT_METHOD) =="
    EXPORT_PLIST="$BUILD_DIR/ExportOptions.plist"
    cat > "$EXPORT_PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>method</key>
    <string>${EXPORT_METHOD}</string>
    <key>signingStyle</key>
    <string>automatic</string>
    <key>teamID</key>
    <string>${DEVELOPMENT_TEAM}</string>
    <key>destination</key>
    <string>export</string>
</dict>
</plist>
EOF
    xcodebuild -exportArchive \
        -archivePath "$ARCHIVE_PATH" \
        -exportPath "$EXPORT_DIR" \
        -exportOptionsPlist "$EXPORT_PLIST" \
        -allowProvisioningUpdates

    IPA_PATH=""
    for candidate in "$EXPORT_DIR"/*.ipa; do
        if [[ -f "$candidate" ]]; then
            IPA_PATH="$candidate"
            break
        fi
    done
    [[ -n "$IPA_PATH" ]] || fail "xcodebuild did not export an .ipa file."
    OUTPUT="$EXPORT_DIR/TuJi-iOS-$EXPORT_METHOD.ipa"
    mv "$IPA_PATH" "$OUTPUT"
    NOTE="Signed IPA ($EXPORT_METHOD). Install only on devices allowed by your provisioning profile (development/ad-hoc), or upload it with Transporter/Xcode Organizer for App Store Connect."
else
    echo "== Packaging unsigned IPA (for re-signing tools only) =="
    rm -rf "$EXPORT_DIR/Payload"
    mkdir -p "$EXPORT_DIR/Payload"
    cp -R "$APP_PATH" "$EXPORT_DIR/Payload/$SCHEME.app"
    OUTPUT="$EXPORT_DIR/TuJi-iOS-unsigned.ipa"
    (cd "$EXPORT_DIR" && zip -qry "$(basename "$OUTPUT")" Payload)
    NOTE="UNSIGNED IPA. It will not install directly on a stock iPhone/iPad. Use AltStore/Sideloadly/Apple Configurator or Xcode re-signing with your own Apple ID/team."
fi

echo
echo "== Done =="
echo "$NOTE"
echo "IPA: $OUTPUT"
echo "Size: $(du -h "$OUTPUT" | awk '{print $1}')"
if command -v shasum >/dev/null 2>&1; then
    echo "SHA-256: $(shasum -a 256 "$OUTPUT" | awk '{print $1}')"
fi
echo "Archive: $ARCHIVE_PATH"
