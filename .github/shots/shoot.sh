#!/bin/bash
limit() { perl -e 'alarm shift; exec @ARGV' "$@"; }
say() { echo "$(date +%T) $*"; }
APP=$(find build/Build/Products -maxdepth 2 -name '*.app' | head -1)
ID=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$APP/Info.plist")
DEV=$(cat device.txt)
say boot; limit 240 xcrun simctl bootstatus "$DEV" -b | tail -1; say booted
limit 120 xcrun simctl install "$DEV" "$APP"; say installed
DATA=$(limit 30 xcrun simctl get_app_container "$DEV" "$ID" data)/Documents
mkdir -p "$DATA"; cp .github/shots/list.txt "$DATA/list.txt"
limit 120 xcrun simctl launch "$DEV" "$ID"; say launched
for i in $(seq 1 75); do [ -f "$DATA/done" ] && break; sleep 4; done
say "finished: $(ls "$DATA" | grep -c jpg) pictures"
ls -t ~/Library/Logs/DiagnosticReports 2>/dev/null | head -3
F=$(ls -t ~/Library/Logs/DiagnosticReports/Wizard* 2>/dev/null | head -1); [ -n "$F" ] && [ ! -f "$DATA/done" ] && head -c 6000 "$F"
for f in "$DATA"/*.jpg; do base64 -i "$f" | fold -w 4000 | sed "s#^#IMG $(basename "$f") #"; done
# sequential
