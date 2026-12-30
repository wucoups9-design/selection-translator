#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
temp_dir="$(mktemp -d)"
trap 'rm -f "$temp_dir/PopupTests" "$temp_dir/ShortcutTests"; rmdir "$temp_dir"' EXIT
swiftc Sources/SelectionTranslator/{ServiceSelection,OutsideClick}.swift Tests/ServiceSelectionTests.swift -o "$temp_dir/PopupTests"
"$temp_dir/PopupTests"
if [[ "${1:-}" == "--hotkey" ]]; then
  swiftc Sources/SelectionTranslator/CloseShortcut.swift Tests/CloseShortcutTests.swift -o "$temp_dir/ShortcutTests"
  "$temp_dir/ShortcutTests"
fi
