#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

SDK=$(xcrun --sdk iphoneos --show-sdk-path 2>/dev/null || echo "")
if [ -z "$SDK" ]; then
  echo "no iPhoneOS SDK" >&2
  exit 1
fi

xcrun -sdk iphoneos clang++ \
  -arch arm64 \
  -miphoneos-version-min=16.0 \
  -isysroot "$SDK" \
  -fobjc-arc \
  -fmodules \
  -O2 \
  -dynamiclib \
  -install_name @executable_path/Frameworks/NaiwaUnlock.dylib \
  -framework UIKit -framework Foundation \
  -o NaiwaUnlock.dylib \
  NaiwaUnlock.mm

codesign -f -s - NaiwaUnlock.dylib 2>/dev/null || true
echo "built: $(pwd)/NaiwaUnlock.dylib"
ls -la NaiwaUnlock.dylib
