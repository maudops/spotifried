#!/usr/bin/env bash
# Signs an IPA with your own certificate and installs it on the iPhone plugged into this Mac.
#
#   scripts/install.sh out/Spotifried-0.60.1.ipa
#
# Put the certificate details in .signing.env (gitignored):
#   SIGN_P12=/path/to/cert.p12
#   SIGN_PROFILE=/path/to/profile.mobileprovision
#   SIGN_P12_PASSWORD=...
# or, for a free Apple ID with no certificate files, SIGN_APPLE_ID=1: plumesign (Impactor's command-line signer) signs
# with the account saved by `plumesign account login` and makes the profile itself. A free account rewrites the bundle
# id to com.spotify.client.<team>, beside the owner's own com.spotify.client, and the app expires after 7 days.
# WIFI=1 installs over Wi-Fi instead of USB (the phone must be paired for wireless sync).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
[ -f "$ROOT/.signing.env" ] && . "$ROOT/.signing.env"
cd "$ROOT"
IN="${1:?usage: $0 <ipa>}"
SIGNED="${IN%.ipa}-signed.ipa"

command -v ideviceinstaller >/dev/null || { echo "missing ideviceinstaller -> brew install ideviceinstaller" >&2; exit 1; }
[ -n "${WIFI:-}" ] || idevice_id -l | grep -q . || { echo "no iPhone on USB: plug it in, unlock it and trust this Mac" >&2; exit 1; }

if [ "${SIGN_APPLE_ID:-0}" = 1 ]; then
  PLUMESIGN="$(command -v plumesign || true)"
  [ -n "$PLUMESIGN" ] || [ ! -x "$HOME/.local/bin/plumesign" ] || PLUMESIGN="$HOME/.local/bin/plumesign"
  [ -n "$PLUMESIGN" ] || { echo "missing plumesign -> download plumesign-macos-universal from github.com/claration/impactor/releases, rename it to plumesign, chmod +x it and put it in ~/.local/bin" >&2; exit 1; }
  "$PLUMESIGN" account list 2>&1 | grep -q 'No accounts' && { echo "no Apple ID in plumesign -> plumesign account login --email <your Apple ID>" >&2; exit 1; }
  echo "==> signing with the Apple ID saved in plumesign"
  rm -f "$SIGNED"
  "$PLUMESIGN" sign --package "$IN" --apple-id -o "$SIGNED"
  [ -s "$SIGNED" ] || { echo "signing failed" >&2; exit 1; }
else
  : "${SIGN_P12:?set SIGN_P12 in .signing.env (or SIGN_APPLE_ID=1)}" "${SIGN_PROFILE:?set SIGN_PROFILE in .signing.env}" "${SIGN_P12_PASSWORD:?set SIGN_P12_PASSWORD in .signing.env}"
  command -v zsign >/dev/null || { echo "missing zsign -> brew install zsign" >&2; exit 1; }

  # The bundle id has to equal the App ID of the profile. iOS may well install a mismatched pair, but
  # MediaRemote launches the now playing app by its application-identifier entitlement rather than by
  # CFBundleIdentifier, so tapping the lock screen card then asks for a bundle that does not exist and
  # nothing opens. A wildcard App ID needs no rewrite: the entitlement takes the IPA's own bundle id.
  PROFILE_PLIST="$(mktemp)"
  security cms -D -i "$SIGN_PROFILE" > "$PROFILE_PLIST" 2>/dev/null
  APP_ID="$(plutil -extract Entitlements.application-identifier raw -o - "$PROFILE_PLIST" 2>/dev/null || true)"
  rm -f "$PROFILE_PLIST"
  APP_ID="${APP_ID#*.}"

  sign() {  # sign [bundle id]
    echo "==> signing${1:+ as $1}"
    zsign -k "$SIGN_P12" -p "$SIGN_P12_PASSWORD" -m "$SIGN_PROFILE" ${1:+-b "$1"} -z 1 -o "$SIGNED" "$IN" >/dev/null
  }

  if [ -n "$APP_ID" ] && [ "$APP_ID" != "*" ]; then sign "$APP_ID"; else sign; fi
fi
echo "==> installing $SIGNED"
ideviceinstaller ${WIFI:+-n} install "$SIGNED" 2>&1 | tail -3
