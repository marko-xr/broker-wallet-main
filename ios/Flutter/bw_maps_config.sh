#!/bin/sh
# Broker Wallet: puts the Google Maps key of the selected environment into the
# Info.plist of the app being built. Run by the Runner target's "Google Maps
# Key" build phase, after Info.plist is processed and before code signing.
# docs/GOOGLE_MAPS_KEYS.md, "Environment contract".
#
# The selection is the one every platform shares, passed to Flutter as
#   --dart-define=BW_MAPS_ENV=development   or   =production
# Flutter hands the defines to Xcode as DART_DEFINES (base64 entries separated
# by commas, in Generated.xcconfig); this script reads BW_MAPS_ENV from there
# and nothing else. The Dart code of the same build is compiled from the same
# DART_DEFINES, so the two cannot disagree.
#
# The key comes from the build setting of the same name, defined in the
# git-ignored ios/Flutter/MapsKeys.xcconfig (see MapsKeys.xcconfig.example), or
# from an environment variable of that name on a build server:
#   BW_MAPS_IOS_API_KEY_DEVELOPMENT   local builds, simulator and development
#   BW_MAPS_IOS_API_KEY_PRODUCTION    TestFlight and App Store
# Only the selected key is written, as BWMapsApiKey, next to BWMapsEnvironment.
# AppDelegate.swift hands it to GMSServices.provideAPIKey.
#
# No fallback: with no selection nothing is written and the app shows "Map not
# available"; a selection whose key is missing, malformed or retired fails the
# build; an archive (ACTION=install: TestFlight, App Store) needs production.
# The key is never printed.
set -eu

PLIST="${TARGET_BUILD_DIR}/${INFOPLIST_PATH}"
BUDDY=/usr/libexec/PlistBuddy
RETIRED="${SRCROOT}/../config/maps/retired_maps_keys.sha256"

fail() {
  echo "error: Broker Wallet Maps: $1 (docs/GOOGLE_MAPS_KEYS.md)" >&2
  exit 1
}

clear_keys() {
  "$BUDDY" -c "Delete :BWMapsApiKey" "$PLIST" >/dev/null 2>&1 || true
  "$BUDDY" -c "Delete :BWMapsEnvironment" "$PLIST" >/dev/null 2>&1 || true
}

[ -f "$PLIST" ] || fail "the built Info.plist was not found"

environment=""
for entry in $(printf '%s' "${DART_DEFINES:-}" | tr ',' ' '); do
  decoded=$(printf '%s' "$entry" | /usr/bin/base64 --decode 2>/dev/null || true)
  case "$decoded" in
    BW_MAPS_ENV=*) environment="${decoded#BW_MAPS_ENV=}" ;;
  esac
done

archive=0
[ "${ACTION:-}" = "install" ] && archive=1

clear_keys

if [ -z "$environment" ]; then
  if [ "$archive" = 1 ]; then
    fail "an archive (TestFlight / App Store) needs --dart-define=BW_MAPS_ENV=production"
  fi
  echo "note: Broker Wallet: Maps off in this build (no BW_MAPS_ENV); maps show \"Map not available\"."
  exit 0
fi

case "$environment" in
  development) name=BW_MAPS_IOS_API_KEY_DEVELOPMENT ;;
  production) name=BW_MAPS_IOS_API_KEY_PRODUCTION ;;
  *) fail "BW_MAPS_ENV must be development or production" ;;
esac

if [ "$archive" = 1 ] && [ "$environment" != "production" ]; then
  fail "an archive is for TestFlight / App Store and needs BW_MAPS_ENV=production"
fi

eval "key=\${$name:-}"
[ -n "$key" ] || fail "$name is missing (ios/Flutter/MapsKeys.xcconfig or the environment variable of that name)"
printf '%s' "$key" | grep -Eq '^AIza[0-9A-Za-z_-]{35}$' ||
  fail "$name is not a Google API key (expected 39 characters starting with AIza)"

if [ -f "$RETIRED" ]; then
  digest=$(printf '%s' "$key" | /usr/bin/shasum -a 256 | cut -d ' ' -f 1)
  if grep -v '^#' "$RETIRED" | tr 'A-F' 'a-f' | grep -qx "$digest"; then
    fail "$name is a retired key (config/maps/retired_maps_keys.sha256); use the company key for $environment"
  fi
fi

"$BUDDY" -c "Add :BWMapsEnvironment string $environment" "$PLIST"
"$BUDDY" -c "Add :BWMapsApiKey string $key" "$PLIST"
echo "note: Broker Wallet: Maps environment $environment; the $environment iOS key is in Info.plist."
