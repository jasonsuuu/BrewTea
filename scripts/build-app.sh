#!/usr/bin/env bash
# Builds BrewTea and packages it as dist/BrewTea.app.
#
# Usage: scripts/build-app.sh [--open] [--native] [--notarize]
#
#   --open       Open the packaged app after building.
#   --native     Build only for the host architecture (default: universal arm64 + x86_64).
#   --notarize   Sign with Developer ID + hardened runtime and submit to Apple notarization.
#                Requires env vars:
#                  DEVELOPER_ID_APPLICATION  e.g. "Developer ID Application: Your Name (TEAMID)"
#                  NOTARY_PROFILE            keychain profile created via
#                                            xcrun notarytool store-credentials <profile>
#                Without --notarize the app is signed ad-hoc (no Apple Developer account needed).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

VERSION="2.1.0"
BUILD_NUMBER="210"

CONFIG="release"
DO_OPEN=0
DO_NATIVE=0
DO_NOTARIZE=0

for arg in "$@"; do
  case "$arg" in
    --open) DO_OPEN=1 ;;
    --native) DO_NATIVE=1 ;;
    --notarize) DO_NOTARIZE=1 ;;
    -h|--help)
      sed -n '2,16p' "$0" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    *)
      echo "error: unknown option $arg" >&2
      exit 2
      ;;
  esac
done

APP="$ROOT/dist/BrewTea.app"
ENTITLEMENTS="$ROOT/Resources/BrewTea.entitlements"

# ---------------------------------------------------------------------------
# Build
# ---------------------------------------------------------------------------
BIN_DIR=""
if [ "$DO_NATIVE" -eq 0 ]; then
  echo "==> Building universal release binary (arm64 + x86_64)…"
  if swift build -c "$CONFIG" --arch arm64 --arch x86_64; then
    BIN_DIR="$(swift build -c "$CONFIG" --arch arm64 --arch x86_64 --show-bin-path)"
  else
    echo "warning: universal build failed (x86_64 SDK missing?); falling back to native architecture." >&2
    BIN_DIR=""
  fi
fi

if [ -z "$BIN_DIR" ]; then
  echo "==> Building native release binary…"
  swift build -c "$CONFIG"
  BIN_DIR="$(swift build -c "$CONFIG" --show-bin-path)"
fi

BIN="$BIN_DIR/BrewTea"
if [ ! -x "$BIN" ]; then
  echo "error: built binary not found at $BIN" >&2
  exit 1
fi

# ---------------------------------------------------------------------------
# Bundle layout
# ---------------------------------------------------------------------------
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/BrewTea"

if [ -f "$ROOT/Resources/AppIcon.icns" ]; then
  cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
fi

# SwiftPM resource bundle (String Catalog compiled to .lproj/Localizable.strings).
RESOURCE_BUNDLE="$BIN_DIR/BrewTea_BrewTea.bundle"
if [ -d "$RESOURCE_BUNDLE" ]; then
  cp -R "$RESOURCE_BUNDLE" "$APP/Contents/Resources/BrewTea_BrewTea.bundle"
else
  echo "warning: resource bundle not found at $RESOURCE_BUNDLE" >&2
fi

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleDevelopmentRegion</key>
	<string>zh-Hans</string>
	<key>CFBundleDisplayName</key>
	<string>BrewTea</string>
	<key>CFBundleExecutable</key>
	<string>BrewTea</string>
	<key>CFBundleIconFile</key>
	<string>AppIcon</string>
	<key>CFBundleIdentifier</key>
	<string>com.brewtea.app</string>
	<key>CFBundleInfoDictionaryVersion</key>
	<string>6.0</string>
	<key>CFBundleLocalizations</key>
	<array>
		<string>zh-Hans</string>
		<string>en</string>
	</array>
	<key>CFBundleName</key>
	<string>BrewTea</string>
	<key>CFBundlePackageType</key>
	<string>APPL</string>
	<key>CFBundleShortVersionString</key>
	<string>${VERSION}</string>
	<key>CFBundleVersion</key>
	<string>${BUILD_NUMBER}</string>
	<key>LSApplicationCategoryType</key>
	<string>public.app-category.developer-tools</string>
	<key>LSMinimumSystemVersion</key>
	<string>15.0</string>
	<key>NSHighResolutionCapable</key>
	<true/>
	<key>NSPrincipalClass</key>
	<string>NSApplication</string>
	<key>NSHumanReadableCopyright</key>
	<string>BrewTea — 一个基于 WailBrew 设计理念的原生 SwiftUI Homebrew 管理器</string>
</dict>
</plist>
PLIST

# ---------------------------------------------------------------------------
# Code signing
# ---------------------------------------------------------------------------
if [ "$DO_NOTARIZE" -eq 1 ]; then
  if [ -z "${DEVELOPER_ID_APPLICATION:-}" ] || [ -z "${NOTARY_PROFILE:-}" ]; then
    echo "error: --notarize requires DEVELOPER_ID_APPLICATION and NOTARY_PROFILE environment variables." >&2
    echo "       See README.md →「公证与发布」for setup steps." >&2
    exit 1
  fi

  echo "==> Signing with Developer ID + hardened runtime…"
  SIGN_ARGS=(--force --options runtime --timestamp --sign "$DEVELOPER_ID_APPLICATION")
  if [ -f "$ENTITLEMENTS" ]; then
    SIGN_ARGS+=(--entitlements "$ENTITLEMENTS")
  fi
  # Sign nested code first, then the app bundle.
  if [ -d "$APP/Contents/Resources/BrewTea_BrewTea.bundle" ]; then
    codesign "${SIGN_ARGS[@]}" "$APP/Contents/Resources/BrewTea_BrewTea.bundle"
  fi
  codesign "${SIGN_ARGS[@]}" "$APP"
  codesign --verify --deep --strict --verbose=2 "$APP"

  ZIP="$ROOT/dist/BrewTea-${VERSION}.zip"
  rm -f "$ZIP"
  echo "==> Submitting to Apple notarization (this can take several minutes)…"
  ditto -c -k --keepParent "$APP" "$ZIP"
  xcrun notarytool submit "$ZIP" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$APP"
  xcrun stapler validate "$APP"
  spctl -a -vv "$APP" || true
else
  echo "==> Signing ad-hoc…"
  if [ -d "$APP/Contents/Resources/BrewTea_BrewTea.bundle" ]; then
    codesign --force --sign - "$APP/Contents/Resources/BrewTea_BrewTea.bundle" >/dev/null 2>&1 || true
  fi
  codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || codesign --force --deep --sign - "$APP"

  ZIP="$ROOT/dist/BrewTea-${VERSION}.zip"
  rm -f "$ZIP"
  echo "==> Packaging release zip…"
  # --norsrc/--noextattr avoid AppleDouble (._*) entries, which break the ad-hoc signature when unzipped.
  ditto --norsrc --noextattr -c -k --keepParent "$APP" "$ZIP"
  echo "SHA256 $(shasum -a 256 "$ZIP" | awk '{print $1}')  $(basename "$ZIP")"
fi

echo "Built $APP ($(lipo -archs "$APP/Contents/MacOS/BrewTea" 2>/dev/null || echo "unknown arch"))"

if [ "$DO_OPEN" -eq 1 ]; then
  open "$APP"
fi
