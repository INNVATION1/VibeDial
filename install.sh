#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
"$ROOT/build.sh"

TARGET="/Applications/VibeDial.app"
echo "Installing to $TARGET ..."
pkill -TERM -f "VibeDial.app/Contents/MacOS/VibeDial" 2>/dev/null || true
sleep 0.5
rm -rf "$TARGET"
cp -R "$ROOT/VibeDial.app" "$TARGET"
echo "Installed: $TARGET"
echo "Launching..."
open "$TARGET"
