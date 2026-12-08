#!/bin/zsh
# Exercise bundle replacement with stub tools: never sign, touch a Keychain, or build on the host.
set -euo pipefail

ROOT_DIR="${0:A:h:h}"
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/usagebar-packaging.XXXXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
PROJECT="$TEST_DIR/project"
BIN="$TEST_DIR/bin"
mkdir -p "$BIN" "$PROJECT/scripts" "$PROJECT/Resources/BrandMarks"
cp "$ROOT_DIR"/scripts/{build-app.sh,sign-app.sh,Info.plist} "$PROJECT/scripts/"
print 'fixture' > "$PROJECT/Resources/BrandMarks/fixture.svg"

cat > "$BIN/swift" <<'STUB'
#!/bin/sh
set -eu
[ "$1" = build ] && [ "$2" = -c ]
mkdir -p ".build/$3"
printf 'new binary\n' > ".build/$3/UsageBar"
STUB
cat > "$BIN/xcrun" <<'STUB'
#!/bin/sh
[ "${FIXTURE_ACTOOL_FAIL:-0}" != 1 ]
STUB
cat > "$BIN/codesign" <<'STUB'
#!/bin/sh
set -eu
for arg do app="$arg"; done
case "$1" in
  -d)
    if [ -f "$app/.fixture-requirement" ]; then
      printf 'designated => %s\n' "$(cat "$app/.fixture-requirement")" >&2
    fi
    ;;
  --force)
    [ "${FIXTURE_SIGN_FAIL:-0}" != 1 ] || exit 1
    printf '%s\n' "${FIXTURE_IDENTITY:-original-signer}" > "$app/.fixture-requirement"
    ;;
  --verify)
    if [ "$3" = -R ]; then
      [ "$(cat "$app/.fixture-requirement")" = "${4#=}" ]
    fi
    ;;
  *) exit 1 ;;
esac
STUB
cat > "$BIN/mv" <<'STUB'
#!/bin/sh
case "$1" in
  */.usagebar-stage.*/UsageBar.app) [ "${FIXTURE_MOVE_FAIL:-0}" != 1 ] || exit 1 ;;
esac
exec /bin/mv "$@"
STUB
chmod +x "$BIN"/*
export PATH="$BIN:$PATH"
export USAGEBAR_CODESIGN_IDENTITY='UsageBar Fixture Signing'

function fail_test {
  print -u2 "$1"
  exit 1
}

APP="$PROJECT/UsageBar.app"
mkdir -p "$APP/Contents/MacOS" "$PROJECT/Resources/Assets.xcassets"
print 'previous binary' > "$APP/Contents/MacOS/UsageBar"
print 'original-signer' > "$APP/.fixture-requirement"

if FIXTURE_ACTOOL_FAIL=1 zsh "$PROJECT/scripts/build-app.sh" release > "$TEST_DIR/build.log" 2>&1; then
  fail_test 'actool unexpectedly succeeded'
fi
[[ "$(cat "$APP/Contents/MacOS/UsageBar")" == 'previous binary' ]] ||
  fail_test 'failed asset compilation replaced the previous executable'

if FIXTURE_SIGN_FAIL=1 zsh "$PROJECT/scripts/build-app.sh" release > "$TEST_DIR/build.log" 2>&1; then
  fail_test 'signing unexpectedly succeeded'
fi
[[ "$(cat "$APP/Contents/MacOS/UsageBar")" == 'previous binary' ]] ||
  fail_test 'failed signing replaced the previous executable'

if FIXTURE_IDENTITY=different-signer zsh "$PROJECT/scripts/build-app.sh" release > "$TEST_DIR/build.log" 2>&1; then
  fail_test 'different signing requirement was accepted'
fi
[[ "$(cat "$APP/Contents/MacOS/UsageBar")" == 'previous binary' ]] ||
  fail_test 'different signer replaced the previous executable'
[[ "$(cat "$APP/.fixture-requirement")" == 'original-signer' ]] ||
  fail_test 'different signer replaced the previous signature'

if FIXTURE_MOVE_FAIL=1 zsh "$PROJECT/scripts/build-app.sh" release > "$TEST_DIR/build.log" 2>&1; then
  fail_test 'failed bundle replacement unexpectedly succeeded'
fi
[[ "$(cat "$APP/Contents/MacOS/UsageBar")" == 'previous binary' ]] ||
  fail_test 'failed bundle replacement did not restore the previous executable'

zsh "$PROJECT/scripts/build-app.sh" release > "$TEST_DIR/build.log" 2>&1
[[ "$(cat "$APP/Contents/MacOS/UsageBar")" == 'new binary' ]] ||
  fail_test 'successful build did not replace the previous executable'
[[ "$(cat "$APP/.fixture-requirement")" == 'original-signer' ]] ||
  fail_test 'successful build did not keep the original signer'
[[ -z "$(find "$PROJECT" -maxdepth 1 -name '.usagebar-stage.*' -print)" ]] ||
  fail_test 'temporary app bundles remain'

print 'Bundle packaging: asset failure, signer failure, signer mismatch, rollback and replacement passed.'
