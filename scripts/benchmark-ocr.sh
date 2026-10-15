#!/bin/zsh
set -eu
cd "${0:A:h}/.."
if [[ $# -ne 1 ]]; then
    print -u2 '用法：./scripts/benchmark-ocr.sh "/绝对路径/预翻译.sqlite"'
    exit 1
fi
swift build -c release --product TranslatorforOtome --disable-sandbox >&2
binary_dir=$(swift build -c release --show-bin-path)
bench_dir=$(mktemp -d "${TMPDIR:-/tmp}/otome-ocr-benchmark.XXXXXX")
trap 'rm -rf "$bench_dir"' EXIT
xcrun swiftc -O -swift-version 5 -module-cache-path "$bench_dir/modules" \
    -I "$binary_dir/Modules" -I Sources/CSQLite \
    "$binary_dir/TranslationCore.build/TranslationStore.swift.o" \
    Sources/TranslatorforOtome/ScreenOCR.swift Tests/OCRBenchmark/main.swift \
    -o "$bench_dir/OtomeOCRBenchmark"
"$bench_dir/OtomeOCRBenchmark" "$1"
