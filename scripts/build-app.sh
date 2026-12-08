#!/bin/zsh
set -euo pipefail

ROOT_DIR="${0:A:h:h}"
BUILD_CONFIG="${1:-release}"
APP_DIR="$ROOT_DIR/UsageBar.app"

if [[ -d "/Applications/Xcode.app/Contents/Developer" ]]; then
  export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
fi

cd "$ROOT_DIR"
SWIFT_BUILD_ARGS=(-c "$BUILD_CONFIG")
if [[ "${USAGEBAR_DISABLE_SWIFTPM_SANDBOX:-0}" == "1" ]]; then
  SWIFT_BUILD_ARGS+=(--disable-sandbox)
fi
swift build "${SWIFT_BUILD_ARGS[@]}"

# Stage on the same filesystem. An asset compiler or signing failure must leave
# the existing, signed app untouched.
STAGE_DIR="$(mktemp -d "$ROOT_DIR/.usagebar-stage.XXXXXXXX")"
STAGED_APP="$STAGE_DIR/UsageBar.app"
BACKUP_APP="$STAGE_DIR/previous.app"
CONTENTS_DIR="$STAGED_APP/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
function cleanup {
  if [[ ( -e "$BACKUP_APP" || -L "$BACKUP_APP" ) && ! -e "$APP_DIR" && ! -L "$APP_DIR" ]]; then
    # Preserve the backup even if restoration is blocked.
    if ! mv "$BACKUP_APP" "$APP_DIR"; then
      print -u2 "이전 앱을 복구하지 못했습니다. 보관 위치: $BACKUP_APP"
      return
    fi
  fi
  rm -rf "$STAGE_DIR"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

mkdir -p "$MACOS_DIR"
mkdir -p "$RESOURCES_DIR/BrandMarks"
cp ".build/$BUILD_CONFIG/UsageBar" "$MACOS_DIR/UsageBar"
cp "$ROOT_DIR/scripts/Info.plist" "$CONTENTS_DIR/Info.plist"
cp "$ROOT_DIR/Resources/BrandMarks/"*.svg "$RESOURCES_DIR/BrandMarks/"

if [[ -d "$ROOT_DIR/Resources/Assets.xcassets" ]]; then
  xcrun actool "$ROOT_DIR/Resources/Assets.xcassets" \
    --compile "$RESOURCES_DIR" \
    --platform macosx \
    --minimum-deployment-target 14.0 \
    --app-icon AppIcon \
    --output-partial-info-plist "$STAGE_DIR/UsageBar-actool-info.plist"
fi

zsh "$ROOT_DIR/scripts/sign-app.sh" "$STAGED_APP" "$APP_DIR"

# Retain the old bundle until the staged one has been moved into place.
if [[ -e "$APP_DIR" || -L "$APP_DIR" ]]; then
  mv "$APP_DIR" "$BACKUP_APP"
fi
mv "$STAGED_APP" "$APP_DIR"

echo "$APP_DIR"
