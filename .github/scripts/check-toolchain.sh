#!/usr/bin/env bash
# CI guard for "did Theos actually give us a cross compiler?"
#
# On Linux Theos insists on $THEOS/toolchain/linux/<arch>/bin/clang and
# $THEOS/toolchain/linux/<arch>/bin/ld64.  When those are missing the build
# still compiles (the preprocessing/compile steps can fall back to whatever
# clang is on PATH) but linking dies with:
#
#   /usr/bin/bash: line 1: .../toolchain/linux/iphone/bin/clang: No such file
#
# Print exactly what exists so the log says which piece is missing instead of
# failing 400 lines later inside a make rule.
set -euo pipefail

echo "=== THEOS=$THEOS"
ls -l "$THEOS" 2>/dev/null || { echo "::error::THEOS directory missing"; exit 1; }

echo "=== toolchain"
find "$THEOS/toolchain" -maxdepth 4 -name "clang*" -o -maxdepth 4 -name "ld64*" 2>/dev/null || true

for arch in iphone iphoneos iphonesimulator simulator; do
  d="$THEOS/toolchain/linux/$arch/bin"
  [ -d "$d" ] || continue
  echo "--- $d"
  ls -1 "$d" | head -20
  if [ -x "$d/clang" ]; then
    echo "clang: $("$d/clang" --version 2>&1 | head -1)"
  fi
  if [ -x "$d/ld64" ]; then
    echo "ld64: ok"
  fi
done

echo "=== host clang"
command -v clang && clang --version | head -1 || echo "no host clang"
command -v ld.lld && ld.lld --version | head -1 || echo "no lld"

echo "=== sdks"
ls -1 "$THEOS/sdks" 2>/dev/null | head -10 || echo "no sdks"
