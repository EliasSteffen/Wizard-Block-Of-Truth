#!/bin/bash
# shoot.sh SHARD COUNT
limit() { perl -e 'alarm shift; exec @ARGV' "$@"; }
say() { echo "$(date +%T) $*"; }
APP=$(find build/Build/Products -maxdepth 2 -name '*.app' | head -1)
ID=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$APP/Info.plist")
DEV=$(cat device.txt)
mkdir -p shots
say boot; limit 240 xcrun simctl bootstatus "$DEV" -b | tail -1
say booted
limit 20 xcrun simctl status_bar "$DEV" override --time 9:41 --batteryState charged --batteryLevel 100
limit 90 xcrun simctl install "$DEV" "$APP"; say installed
shoot() {
  SIMCTL_CHILD_SHOT=$1 limit 40 xcrun simctl launch --terminate-running-process "$DEV" "$ID" -app.language $2 -app.colorScheme $3 >/dev/null || say "launch failed: $1"
  sleep "${4:-2.5}"
  limit 20 xcrun simctl io "$DEV" screenshot --type=png "shots/$1.$2.$3.png" >/dev/null 2>&1 || say "no screenshot: $1"
  say "$1"
}
shoot games de dark 6; rm -f shots/*.png
while read -r name lang scheme; do shoot $name $lang $scheme; done < <(awk -v s=$1 -v n=$2 'NR%n==s' .github/shots/list.txt)
for f in shots/*.png; do sips -Z 1300 "$f" >/dev/null; done
say done
