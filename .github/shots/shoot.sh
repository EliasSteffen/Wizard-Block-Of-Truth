#!/bin/bash
say() { echo "$(date +%T) $*"; }
APP=$(find build/Build/Products -maxdepth 2 -name '*.app' | head -1)
BIN="$APP/Contents/MacOS/$(/usr/libexec/PlistBuddy -c 'Print CFBundleExecutable' "$APP/Contents/Info.plist")"
export SHOTS=$PWD/shots; mkdir -p "$SHOTS"; cp .github/shots/list.txt "$SHOTS/"
codesign --force --deep --sign - "$APP" 2>&1 | tail -1
say start; open -n --env SHOTS="$SHOTS" --stdout "$PWD/app.log" --stderr "$PWD/app.log" "$PWD/$APP"; sleep 3; PID=$(pgrep -f "$BIN" | head -1)
for i in $(seq 1 90); do [ -f "$SHOTS/done" ] && break; kill -0 $PID 2>/dev/null || { say "app ended"; break; }; sleep 2; done
say "finished: $(ls "$SHOTS" | grep -c jpg) pictures"; kill $PID 2>/dev/null
tail -c 3000 app.log
if [ ! -f "$SHOTS/done" ]; then sleep 3; F=$(ls -t ~/Library/Logs/DiagnosticReports/* 2>/dev/null | head -1); echo "$F"; head -c 7000 "$F"; fi
for f in "$SHOTS"/*.jpg; do base64 -i "$f" | fold -w 4000 | sed "s#^#IMG $(basename "$f") #"; done
# catalyst
