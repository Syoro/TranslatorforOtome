#!/bin/zsh
set -eu
cd "${0:A:h}/.."
check_dir=$(mktemp -d "${TMPDIR:-/tmp}/otome-capture-errors.XXXXXX")
trap 'rm -rf "$check_dir"' EXIT
xcrun swiftc -swift-version 5 -module-cache-path "$check_dir/modules" \
    Sources/TranslatorforOtome/ScreenOCR.swift Tests/ScreenCaptureErrorChecks/main.swift \
    -o "$check_dir/check"
"$check_dir/check"
