#!/bin/bash
APP=$(find build/Build/Products -maxdepth 2 -name '*.app' | head -1)
ID=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$APP/Info.plist")
DEV=$(xcrun simctl list devices available | grep -E 'iPhone 1[67]' | grep -v 'Pro Max\|Plus\|Air' | head -1 | grep -oE '[0-9A-F-]{36}')
xcrun simctl boot "$DEV"; xcrun simctl bootstatus "$DEV" -b >/dev/null
xcrun simctl status_bar "$DEV" override --time 9:41 --batteryState charged --batteryLevel 100
xcrun simctl install "$DEV" "$APP"
mkdir -p shots
shoot() { # name language scheme
  SIMCTL_CHILD_SHOT=$1 xcrun simctl launch --terminate-running-process "$DEV" "$ID" -app.language $2 -app.colorScheme $3 >/dev/null
  sleep 2.5
  xcrun simctl io "$DEV" screenshot --type=png "shots/$1.$2.$3.png" >/dev/null 2>&1
}
shoot games de dark; sleep 2; rm -f shots/*.png
while read -r name lang scheme; do shoot $name $lang $scheme; done < <(awk -v s=$1 -v n=$2 'NR%n==s' .github/shots/list.txt)
for f in shots/*.png; do sips -Z 1300 "$f" >/dev/null; done
