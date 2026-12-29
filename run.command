#!/bin/zsh
set -euo pipefail

BASE="$(cd "$(dirname "$0")" && pwd)"
APP="$BASE/macos/SelectionTranslator.app"
LOCAL="$BASE/macos/译选.app"
INSTALLED="/Applications/译选.app"

# Never silently send a local user's selections to an online build.
if [[ -e "$INSTALLED" || -e "$LOCAL" ]]; then
  APP="$INSTALLED"
  if [[ ! -e "$APP" ]]; then
    APP="$LOCAL"
  fi
  INFO="$APP/Contents/Info.plist"
  if [[ ! -x "$APP/Contents/MacOS/SelectionTranslator" ]] ||
     ! codesign --verify --strict "$APP" ||
     [[ "$(plutil -extract CFBundleIdentifier raw -o - "$INFO")" != com.yixuan.selectiontranslator ]] ||
     [[ "$(plutil -extract UseLocalTranslation raw -o - "$INFO")" != true ]]; then
    print -u2 "无法确认本机版，已停止启动。请检查 $APP 或重新构建本机版。"
    exit 1
  fi
elif [[ ! -x "$APP/Contents/MacOS/SelectionTranslator" ]]; then
  "$BASE/macos/build.command"
fi

open "$APP"
