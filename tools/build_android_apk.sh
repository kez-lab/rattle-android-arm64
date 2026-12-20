#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"

if [ -n "${ANDROID_HOME:-}" ]; then
  SDK="$ANDROID_HOME"
elif [ -n "${ANDROID_SDK_ROOT:-}" ]; then
  SDK="$ANDROID_SDK_ROOT"
elif [ -d "$HOME/Library/Android/sdk" ]; then
  SDK="$HOME/Library/Android/sdk"
elif [ -d "$HOME/Android/Sdk" ]; then
  SDK="$HOME/Android/Sdk"
else
  echo "error: Android SDK not found; set ANDROID_HOME or ANDROID_SDK_ROOT" >&2
  exit 1
fi

BUILD_TOOLS="${ANDROID_BUILD_TOOLS:-$(ls -1d "$SDK/build-tools/"* 2>/dev/null | sort -V | tail -n 1)}"
PLATFORM_DIR="${ANDROID_PLATFORM_DIR:-$(ls -1d "$SDK/platforms/android-"* 2>/dev/null | sort -V | tail -n 1)}"
PLATFORM_JAR="$PLATFORM_DIR/android.jar"

if [ ! -x "$BUILD_TOOLS/aapt2" ] || [ ! -f "$PLATFORM_JAR" ]; then
  echo "error: Android build-tools or platform android.jar missing under $SDK" >&2
  exit 1
fi

APP_DIR="$ROOT/android-app"
OUT_DIR="$ROOT/build/apk"
SO_FILE="$ROOT/build/arm64-v8a/librattle_arm64.so"

if [ ! -f "$SO_FILE" ]; then
  echo "error: $SO_FILE not found; run tools/rattlec_arm64.py first" >&2
  exit 1
fi

rm -rf "$OUT_DIR"
mkdir -p "$OUT_DIR/classes" "$OUT_DIR/dex" "$OUT_DIR/stage/lib/arm64-v8a"

echo "[1/5] Linking AndroidManifest.xml with aapt2..."
"$BUILD_TOOLS/aapt2" link \
  -I "$PLATFORM_JAR" \
  --manifest "$APP_DIR/AndroidManifest.xml" \
  -o "$OUT_DIR/unaligned.apk"

echo "[2/5] Compiling Java sources against android-36..."
javac --release 11 \
  -cp "$PLATFORM_JAR" \
  -d "$OUT_DIR/classes" \
  "$APP_DIR/src/com/rattle/androidpoc/RattleBridge.java" \
  "$APP_DIR/src/com/rattle/androidpoc/MainActivity.java"

echo "[3/5] Dexing bytecode with d8..."
"$BUILD_TOOLS/d8" \
  --lib "$PLATFORM_JAR" \
  --min-api 28 \
  --output "$OUT_DIR/dex" \
  $(find "$OUT_DIR/classes" -name '*.class')

echo "[4/5] Packaging classes.dex and uncompressed arm64-v8a/librattle_arm64.so..."
cp "$OUT_DIR/dex/classes.dex" "$OUT_DIR/stage/classes.dex"
cp "$SO_FILE" "$OUT_DIR/stage/lib/arm64-v8a/librattle_arm64.so"
(
  cd "$OUT_DIR/stage"
  zip -q "$OUT_DIR/unaligned.apk" classes.dex
  # extractNativeLibs="false" requires uncompressed (-0) page-aligned .so inside APK
  zip -q -0 "$OUT_DIR/unaligned.apk" lib/arm64-v8a/librattle_arm64.so
)

"$BUILD_TOOLS/zipalign" -P 16 -f 4 "$OUT_DIR/unaligned.apk" "$OUT_DIR/aligned.apk"

KEYSTORE="$ROOT/build/debug.keystore"
if [ ! -f "$KEYSTORE" ]; then
  keytool -genkeypair \
    -keystore "$KEYSTORE" \
    -storepass android \
    -keypass android \
    -alias androiddebugkey \
    -keyalg RSA \
    -keysize 2048 \
    -validity 10000 \
    -dname "CN=Android Debug,O=Android,C=US" >/dev/null 2>&1
fi

FINAL_APK="$ROOT/build/rattle-android-poc.apk"
echo "[5/5] Signing APK with apksigner..."
"$BUILD_TOOLS/apksigner" sign \
  --ks "$KEYSTORE" \
  --ks-pass pass:android \
  --key-pass pass:android \
  --out "$FINAL_APK" \
  "$OUT_DIR/aligned.apk"

"$BUILD_TOOLS/apksigner" verify "$FINAL_APK"
echo "SUCCESS: Built signed APK at $FINAL_APK ($(wc -c < "$FINAL_APK") bytes)"
