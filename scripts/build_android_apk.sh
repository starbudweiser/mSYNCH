#!/bin/zsh
# Compile le client Android mSYNCH pour tablette Huion X50 et exporte dist/mSYNCH-HuionX50.apk
set -euo pipefail
cd "$(dirname "$0")/.."

ROOT="$(pwd)"
TOOLS_CACHE="$HOME/Library/Caches/mSYNCH-AndroidTools"
mkdir -p "$ROOT/dist" "$ROOT/android/app/src/main/res/mipmap-xxxhdpi" "$TOOLS_CACHE"

# 1. Icône Android (192x192 xxxhdpi) depuis AppIcon-1024.png
if [ -f "$ROOT/assets/AppIcon-1024.png" ]; then
  sips -z 192 192 "$ROOT/assets/AppIcon-1024.png" --out "$ROOT/android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png" >/dev/null
fi

# 2. Java 17 exact (Temurin 17 portable dans le cache, car Gradle 8.9 ne supporte pas JDK 25/27)
if [ -d "$TOOLS_CACHE/jdk17/Contents/Home" ]; then
  export JAVA_HOME="$TOOLS_CACHE/jdk17/Contents/Home"
else
  echo "Téléchargement de Temurin JDK 17 (arm64 macOS)..."
  curl -fsSL "https://api.adoptium.net/v3/binary/latest/17/ga/mac/aarch64/jdk/hotspot/normal/eclipse" -o "$TOOLS_CACHE/jdk17.tar.gz"
  mkdir -p "$TOOLS_CACHE/jdk17_tmp"
  tar -xzf "$TOOLS_CACHE/jdk17.tar.gz" -C "$TOOLS_CACHE/jdk17_tmp"
  mv "$TOOLS_CACHE/jdk17_tmp"/jdk-* "$TOOLS_CACHE/jdk17"
  rm -rf "$TOOLS_CACHE/jdk17_tmp" "$TOOLS_CACHE/jdk17.tar.gz"
  export JAVA_HOME="$TOOLS_CACHE/jdk17/Contents/Home"
fi
export PATH="$JAVA_HOME/bin:$PATH"
echo "JAVA_HOME=$JAVA_HOME"

# 3. Gradle 8.9 (compatible AGP 8.7.3)
GRADLE_BIN="$TOOLS_CACHE/gradle-8.9/bin/gradle"
if [ ! -x "$GRADLE_BIN" ]; then
  echo "Téléchargement de Gradle 8.9..."
  curl -fsSL "https://services.gradle.org/distributions/gradle-8.9-bin.zip" -o "$TOOLS_CACHE/gradle-8.9.zip"
  unzip -q -o "$TOOLS_CACHE/gradle-8.9.zip" -d "$TOOLS_CACHE"
  rm -f "$TOOLS_CACHE/gradle-8.9.zip"
fi

# 4. Android SDK command-line tools
export ANDROID_HOME="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
mkdir -p "$ANDROID_HOME/cmdline-tools"
SDKMANAGER="$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager"
if [ ! -x "$SDKMANAGER" ]; then
  echo "Téléchargement de Android Command-Line Tools..."
  curl -fsSL "https://dl.google.com/android/repository/commandlinetools-mac-11076708_latest.zip" -o "$TOOLS_CACHE/cmdline-tools.zip"
  rm -rf "$ANDROID_HOME/cmdline-tools/latest" "$TOOLS_CACHE/cmdline_tmp"
  mkdir -p "$TOOLS_CACHE/cmdline_tmp"
  unzip -q -o "$TOOLS_CACHE/cmdline-tools.zip" -d "$TOOLS_CACHE/cmdline_tmp"
  mv "$TOOLS_CACHE/cmdline_tmp/cmdline-tools" "$ANDROID_HOME/cmdline-tools/latest"
  rm -rf "$TOOLS_CACHE/cmdline_tmp" "$TOOLS_CACHE/cmdline-tools.zip"
fi

if [ ! -d "$ANDROID_HOME/platforms/android-35" ] || [ ! -d "$ANDROID_HOME/build-tools/35.0.0" ]; then
  echo "Installation du SDK Android 35 et build-tools 35.0.0..."
  yes | "$SDKMANAGER" --sdk_root="$ANDROID_HOME" --licenses >/dev/null 2>&1 || true
  "$SDKMANAGER" --sdk_root="$ANDROID_HOME" "platform-tools" "platforms;android-35" "build-tools;35.0.0"
fi

echo "sdk.dir=$ANDROID_HOME" > "$ROOT/android/local.properties"

# 5. Compilation de l'APK signé
cd "$ROOT/android"
"$GRADLE_BIN" assembleRelease --no-daemon

APK_SRC="$ROOT/android/app/build/outputs/apk/release/app-release.apk"
if [ ! -f "$APK_SRC" ]; then
  APK_SRC="$ROOT/android/app/build/outputs/apk/release/app-release-unsigned.apk"
fi
cp "$APK_SRC" "$ROOT/dist/mSYNCH-HuionX50.apk"
ls -lh "$ROOT/dist/mSYNCH-HuionX50.apk"
echo "OK : $ROOT/dist/mSYNCH-HuionX50.apk"
