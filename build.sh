#!/bin/zsh
# Builds "Daily Briefing.app" into Applications, and a "briefing" link in this folder to the same program for Terminal and Shortcuts.
# If you cannot write to Applications, the app stays in this folder. To choose another place: BRIEFING_APPS=<folder> /bin/zsh build.sh
set -eu
cd "$(dirname "$0")"
umask 077
/usr/bin/plutil -lint Info.plist Entitlements.plist
app="Daily Briefing.app"
new=".build/$app"
place="${BRIEFING_APPS:-/Applications}"
if [ ! -d "$place" ] || [ ! -w "$place" ]; then place="$PWD"; fi
target="$place/$app"
# Never replaces a different app that happens to have the same name.
if [ -e "$target" ] && [ "$(/usr/bin/defaults read "$target/Contents/Info" CFBundleIdentifier 2>/dev/null)" != "local.dailybriefing.reader" ]; then
  echo "Stopped: $target is a different app."; exit 1
fi
# Your private writing profile goes inside the program if it is in this folder. Without it, a plain profile is used.
voice=()
if [ -f MyVoice.json ]; then /usr/bin/plutil -convert json -o /dev/null MyVoice.json; voice=(-Xlinker -sectcreate -Xlinker __TEXT -Xlinker __voice -Xlinker "$PWD/MyVoice.json"); fi
rm -rf .build
mkdir -p "$new/Contents/MacOS" "$new/Contents/Resources"
/usr/bin/swiftc -swift-version 5 -O -target arm64-apple-macosx14.0 -parse-as-library Briefing.swift Window.swift Planner.swift Cleaning.swift Interface.swift Ask.swift Prepare.swift Days.swift NewItem.swift Keep.swift Live.swift Cloud.swift Apple.swift Today.swift Voice.swift Reply.swift Replies.swift Learn.swift ReplyTests.swift Settings.swift Popover.swift App.swift -o "$new/Contents/MacOS/briefing" -Xlinker -sectcreate -Xlinker __TEXT -Xlinker __info_plist -Xlinker "$PWD/Info.plist" \
  -Xlinker -sectcreate -Xlinker __TEXT -Xlinker __inbox -Xlinker "$PWD/Inbox.applescript" -Xlinker -sectcreate -Xlinker __TEXT -Xlinker __mailsearch -Xlinker "$PWD/MailSearch.applescript" \
  -Xlinker -sectcreate -Xlinker __TEXT -Xlinker __sentmail -Xlinker "$PWD/SentMail.applescript" "${voice[@]}"  # The Mail scripts are part of the signed program, so they cannot be swapped.
cp Info.plist "$new/Contents/Info.plist"
cp AppIcon.icns "$new/Contents/Resources/"
# With a certificate of this name in the keychain, macOS can recognise later builds as the same app.
sign="-"
if /usr/bin/security find-identity -p codesigning | grep -q '"Daily Briefing Local"'; then sign="Daily Briefing Local"; fi
# The hardened runtime stops other programs from loading their code into the app. Entitlements.plist lists the two things it may still ask for.
/usr/bin/codesign --force --options runtime --entitlements Entitlements.plist --sign "$sign" --identifier local.dailybriefing.reader "$new"
/usr/bin/codesign --verify --strict "$new"
"$new/Contents/MacOS/briefing" --test
# The old version is replaced only once the new one has passed its checks.
rm -rf "$target" "$app" briefing
mv "$new" "$target"
rm -rf .build
ln -s "$target/Contents/MacOS/briefing" briefing
echo "Built $target"
