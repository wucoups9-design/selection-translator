#!/bin/zsh
set -euo pipefail

BASE="$(cd "$(dirname "$0")" && pwd)"
APP="$BASE/macos/SelectionTranslator.app"

if [[ ! -x "$APP/Contents/MacOS/SelectionTranslator" ]]; then
  "$BASE/macos/build.command"
fi

open "$APP"
