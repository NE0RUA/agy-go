#!/usr/bin/env bash
# Builds an Android APK for AGY Go with an automatic monotonic build number.
#
# Usage:
#   bash tooling/build-apk.sh                 # release arm64 APK
#   bash tooling/build-apk.sh --with-appine   # bundle Appine runner + Debian 13 rootfs first
#   bash tooling/build-apk.sh --debug         # debug arm64 APK
#   bash tooling/build-apk.sh --abi x64       # x86_64 emulator APK
set -euo pipefail

HERE="$(CDPATH= cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(dirname "$HERE")"
MODE="release"
ABI="arm64"
WITH_APPINE=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --debug) MODE="debug" ;;
    --release) MODE="release" ;;
    --with-appine) WITH_APPINE=1 ;;
    --abi) ABI="${2:?missing abi}"; shift ;;
    -h|--help)
      echo "Usage: $0 [--debug|--release] [--with-appine] [--abi arm64|x64|all]"
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      exit 1
      ;;
  esac
  shift
done

case "$ABI" in
  arm64) TARGET="android-arm64" ;;
  x64) TARGET="android-x64" ;;
  all) TARGET="android-arm64,android-x64" ;;
  *) echo "Unsupported ABI: $ABI" >&2; exit 1 ;;
esac

if [[ "$WITH_APPINE" -eq 1 ]]; then
  echo "[build-apk] building Appine engine + Debian 13 rootfs bundle..."
  bash "$ROOT/runtime/build-appine.sh" --with-rootfs
fi

if [[ "$ABI" == "arm64" || "$ABI" == "all" ]]; then
  APPINE_SO="$ROOT/runtime/out/arm64-v8a/jniLibs/arm64-v8a/libappine_run.so"
  APPINE_ROOTFS="$ROOT/runtime/out/arm64-v8a/assets/runtime/appine-debian13.tar.gz"
  if [[ ! -f "$APPINE_SO" || ! -f "$APPINE_ROOTFS" ]]; then
    echo "[build-apk] warning: Appine Debian 13 bundle incomplete (missing libappine_run.so or appine-debian13.tar.gz)." >&2
    echo "[build-apk] hint: pass --with-appine or run: bash runtime/build-appine.sh --with-rootfs" >&2
  fi
fi

# Monotonic build number: (year - 2026) * 1e8 + MMDDhhmm (UTC+8)
BUILD_NUM="$(python3 -c 'import datetime; t=datetime.datetime.now(datetime.timezone(datetime.timedelta(hours=8))); print((t.year-2026)*100000000 + t.month*1000000 + t.day*10000 + t.hour*100 + t.minute)')"

echo "[build-apk] mode=$MODE target=$TARGET build-number=$BUILD_NUM"
cd "$ROOT/app"
flutter pub get
flutter build apk "--$MODE" --target-platform "$TARGET" --build-number "$BUILD_NUM"
echo "[build-apk] output: $ROOT/app/build/app/outputs/flutter-apk/app-$MODE.apk"
