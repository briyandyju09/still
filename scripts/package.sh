#!/usr/bin/env bash
# Builds every Still app for iphoneos (unsigned), fake-signs each binary with its
# entitlements via ldid (TrollStore / AppSync keep these), and writes dist/<App>.ipa.
#
# Needs: Xcode 26.x (iOS 15 deployment target), xcodegen, ldid  (brew install xcodegen ldid)
set -euo pipefail
cd "$(dirname "$0")/.."

APPS=(Still Edition Murmur Relay Ask Pane)
ENT=Support/Entitlements

xcodegen generate
xcodebuild -version

rm -rf build dist && mkdir -p dist
set +e
xcodebuild \
  -project Still.xcodeproj \
  -alltargets \
  -configuration Release \
  -sdk iphoneos \
  ARCHS=arm64 ONLY_ACTIVE_ARCH=NO \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
  build > build.log 2>&1
status=$?
set -e
if [ $status -ne 0 ]; then
  echo "---- compiler errors ----"
  grep -E "error:" -A 3 build.log | head -250 || true
  echo "---- tail ----"
  tail -40 build.log
  exit $status
fi
echo "warnings: $(grep -cE 'warning:' build.log || true)"

PRODUCTS=build/Release-iphoneos
for app in "${APPS[@]}"; do
  bundle="$PRODUCTS/$app.app"
  [ -d "$bundle" ] || { echo "missing $bundle"; exit 1; }
  work=$(mktemp -d)
  mkdir -p "$work/Payload"
  cp -R "$bundle" "$work/Payload/"
  # Extensions first, then the app binary.
  if [ -d "$work/Payload/$app.app/PlugIns" ]; then
    for appex in "$work/Payload/$app.app/PlugIns/"*.appex; do
      exe=$(/usr/libexec/PlistBuddy -c 'Print CFBundleExecutable' "$appex/Info.plist")
      ldid -S"$ENT/$exe.entitlements" "$appex/$exe"
    done
  fi
  ldid -S"$ENT/$app.entitlements" "$work/Payload/$app.app/$app"
  (cd "$work" && zip -qry "$OLDPWD/dist/$app.ipa" Payload)
  rm -rf "$work"
  echo "built dist/$app.ipa ($(du -h "dist/$app.ipa" | cut -f1))"
done
