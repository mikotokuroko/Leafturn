#!/bin/bash
# Local-only build. No account mutation, profile provisioning, downloads,
# system installation, permission changes, or manual extension registration.
set -euo pipefail
cd "$(dirname "$0")/.."
root="$PWD"
mode="${1:-run}"
stop() { printf '%s\n' "$1" >&2; exit 64; }
[ "$(uname -s)" = Darwin ] || stop "Leafturn needs macOS 14 or later and Xcode."
major="$(/usr/bin/sw_vers -productVersion | /usr/bin/cut -d. -f1)"
[ "$major" -ge 14 ] || stop "Desktop widgets require macOS 14 or later."
[ "$mode" = run ] || [ "$mode" = check ] || stop "Choose run or check."
if [ -z "${DEVELOPER_DIR:-}" ] && [ -d /Applications/Xcode.app/Contents/Developer ]; then
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi
/usr/bin/xcodebuild -version >/dev/null 2>&1 || stop "This build needs full Xcode 15 or later. Xcode Command Line Tools alone cannot build a widget."
project=(-project "$root/LeafturnWidget.xcodeproj" -scheme Leafturn -configuration Release
         -destination "platform=macOS" -derivedDataPath "$root/.build-xcode/$mode"
         -disableAutomaticPackageResolution -skipPackageUpdates)

validate_bundle() {
    local app="$1" ext="$1/Contents/PlugIns/LeafturnCalendar.appex"
    [ -x "$app/Contents/MacOS/Leafturn" ] || stop "The setup executable is missing."
    [ -x "$ext/Contents/MacOS/LeafturnCalendar" ] || stop "The widget executable is missing."
    [ "$(/usr/libexec/PlistBuddy -c 'Print :LSUIElement' "$app/Contents/Info.plist")" = true ] || stop "Unexpected Dock policy."
    [ "$(/usr/libexec/PlistBuddy -c 'Print :NSExtension:NSExtensionPointIdentifier' "$ext/Contents/Info.plist")" = com.apple.widgetkit-extension ] || stop "Unexpected extension type."
    [ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$ext/Contents/Info.plist")" = local.leafturn.desktop.calendar ] || stop "Unexpected widget identifier."
}

if [ "$mode" = check ]; then
    /usr/bin/xcrun swift test --jobs 3
    /usr/bin/xcodebuild "${project[@]}" CODE_SIGNING_ALLOWED=NO build
    validate_bundle "$root/.build-xcode/check/Build/Products/Release/Leafturn.app"
    printf '%s\n' 'Swift tests and unsigned macOS compilation passed. Signing and desktop placement are separate steps.'
    exit 0
fi

# The OU of the matching public certificate is the team ID. The characters
# in parentheses at the end of a certificate name may identify a person.
team="${DEVELOPMENT_TEAM:-}"
identity="Apple Development"
if [ -z "$team" ]; then
    records="$(/usr/bin/security find-identity -v -p codesigning |
        /usr/bin/awk -F'"' '$2 ~ /^Apple Development: / { print $0 }')" || stop "Could not read existing development identities. Select the same team for both targets in Xcode."
    [ -n "$records" ] || stop "No existing Apple Development signing identity found. See README.md for the Xcode path or run Verify Leafturn.command for a compile check."
    count="$(printf '%s\n' "$records" | /usr/bin/wc -l | /usr/bin/tr -d ' ')"
    [ "$count" = 1 ] || stop "Multiple Apple Development identities are available. Select the same team for both targets in Xcode or pass DEVELOPMENT_TEAM to this command."
    name="$(printf '%s\n' "$records" | /usr/bin/awk -F'"' '{print $2}')"
    identity="$(printf '%s\n' "$records" | /usr/bin/awk '{print $2}')"
    cert="$(/usr/bin/security find-certificate -c "$name" -p)" || stop "Could not identify the signing certificate. Use the Xcode path in README.md."
    fingerprint="$(printf '%s\n' "$cert" | /usr/bin/openssl x509 -noout -sha1 -fingerprint | /usr/bin/cut -d= -f2 | /usr/bin/tr -d ':' | /usr/bin/tr 'a-f' 'A-F')"
    [ "$fingerprint" = "$identity" ] || stop "More than one certificate matches this name. Select your signing team in Xcode."
    team="$(printf '%s\n' "$cert" | /usr/bin/openssl x509 -noout -subject -nameopt sep_multiline |
        /usr/bin/awk -F= '/^[[:space:]]*OU[[:space:]]*=/ {gsub(/[[:space:]]/, "", $2); print $2; exit}')"
fi
[[ "$team" =~ ^[A-Z0-9]{10}$ ]] || stop "Could not identify the Apple team. Select the team for both targets in Xcode."
group="$team.local.leafturn.desktop"
out="$root/Build"
app="$out/Leafturn.app"
ext="$app/Contents/PlugIns/LeafturnCalendar.appex"
/usr/bin/xcodebuild "${project[@]}" "CONFIGURATION_BUILD_DIR=$out" \
    CODE_SIGN_STYLE=Manual "CODE_SIGN_IDENTITY=$identity" "DEVELOPMENT_TEAM=$team" build
validate_bundle "$app"
for bundle in "$ext" "$app"; do
    /usr/bin/codesign --verify --strict "$bundle"
    actual="$(/usr/bin/codesign -dv --verbose=4 "$bundle" 2>&1 | /usr/bin/awk -F= '/^TeamIdentifier=/{print $2}')"
    [ "$actual" = "$team" ] || stop "The signing team differs from the expected team."
    metadata="$(/usr/libexec/PlistBuddy -c 'Print :LeafturnGroup' "$bundle/Contents/Info.plist")"
    [ "$metadata" = "$group" ] || stop "The App Group setting was not expanded correctly."
    signed="$(/usr/bin/codesign -d --entitlements - "$bundle" 2>/dev/null)"
    printf '%s' "$signed" | /usr/bin/grep -Fq "$group" || stop "The signed App Group is missing. See README.md."
done
if [ "${LEAFTURN_INSTALL_IN_USER_APPLICATIONS:-0}" = 1 ]; then
    destination="$HOME/Applications/Leafturn.app"
    [ -d "$HOME/Applications" ] || stop "The user Applications folder is unavailable."
    if [ -e "$destination" ] || [ -L "$destination" ]; then
        stop "A copy of Leafturn already exists in the user Applications folder. Left it untouched."
    fi
    /bin/mv -n "$app" "$destination"
    [ ! -e "$app" ] || stop "The app could not be installed safely."
    app="$destination"
    validate_bundle "$app"
    /usr/bin/codesign --verify --deep --strict "$app"
fi
printf 'Built %s\n' "$app"
printf '%s\n' 'Right-click the desktop, choose Edit Widgets, search Leafturn and add the large calendar.'
if [ "${LEAFTURN_BUILD_ONLY:-0}" != 1 ]; then
    /usr/bin/open "$app"
fi
