#!/bin/bash
# Render the production SwiftUI layouts offline using synthetic examples.
set -euo pipefail
cd "$(dirname "$0")/.."
out="$PWD/.layout/previews"
mkdir -p "$out"
cp -R ServiceArtwork "$out/"
xcrun swiftc -parse-as-library -target "$(uname -m)-apple-macosx14.0" \
    Shared/*.swift Widget/CalendarIntents.swift Widget/CalendarFace.swift \
    Widget/ServiceIcon.swift Widget/CalendarDay.swift Widget/MonthlyBalance.swift \
    Widget/UpcomingAgenda.swift Scripts/Preview.swift -o "$out/Preview"
"$out/Preview" "$out"
