#!/usr/bin/env bash
# Spotify's launch screen (LaunchScreen.storyboard) is its logo on #121212, shown by iOS before any tweak code runs and
# then followed by the theme's opening (tweak/Sources/*/Opening). Its one image is named "Default" in the view's nib;
# renamed to one the catalog does not have, the image view stays empty and the screen is plain #121212.
#   scripts/plain-launch-screen.sh <ipa>
set -e
IPA="$1"
NIB="$(unzip -Z1 "$IPA" | grep -E '^Payload/[^/]+\.app/LaunchScreen\.storyboardc/.*-view-.*\.nib$' | head -1)"
[ -n "$NIB" ] || { echo "    no launch screen nib"; exit 0; }
WORK="$(mktemp -d)"
unzip -q "$IPA" "$NIB" -d "$WORK"
python3 - "$WORK/$NIB" <<'PY'
import sys
path = sys.argv[1]
data = open(path, 'rb').read()
if data.count(b'Default') != 1:
    sys.exit(f"    launch nib: 'Default' found {data.count(b'Default')} times, left as it is")
open(path, 'wb').write(data.replace(b'Default', b'NoLogo_'))   # same length: the archive's offsets hold
PY
IPA_ABS="$(cd "$(dirname "$IPA")" && pwd)/$(basename "$IPA")"
(cd "$WORK" && zip -q "$IPA_ABS" "$NIB")
rm -rf "$WORK"
echo "    launch screen: plain"
