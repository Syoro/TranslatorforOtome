#!/bin/zsh
set -eu
cd "${0:A:h}/.."
check_dir=$(mktemp -d "${TMPDIR:-/tmp}/otome-appearance.XXXXXX")
trap 'rm -rf "$check_dir"' EXIT
xcrun swiftc -swift-version 5 -module-cache-path "$check_dir/modules" \
    Sources/TranslatorforOtome/Preferences.swift Tests/AppearanceChecks/main.swift \
    -o "$check_dir/OtomePreferencesChecks_20261015"
"$check_dir/OtomePreferencesChecks_20261015"
