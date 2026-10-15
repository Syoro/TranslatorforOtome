#!/bin/zsh
set -eu
cd "${0:A:h}/.."
./scripts/build-app.sh
open "$PWD/dist/TranslatorforOtome.app"
