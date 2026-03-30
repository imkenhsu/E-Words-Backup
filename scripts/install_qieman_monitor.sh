#!/bin/zsh
set -euo pipefail

PLIST_SRC="/Users/zefeng/developer/e-word/scripts/com.zefeng.qieman-monitor.plist"
PLIST_DST="$HOME/Library/LaunchAgents/com.zefeng.qieman-monitor.plist"

mkdir -p "$HOME/Library/LaunchAgents"
cp "$PLIST_SRC" "$PLIST_DST"
launchctl unload "$PLIST_DST" >/dev/null 2>&1 || true
launchctl load "$PLIST_DST"
echo "Installed and loaded: $PLIST_DST"
