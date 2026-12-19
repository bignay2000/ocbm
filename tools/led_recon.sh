#!/usr/bin/env bash
# led_recon.sh — build the RGB LED register-discovery stick for a STOCK adapter.
#
#   tools/led_recon.sh [OUT_DIR]     # default ~/.cache/carlink-artifacts/led_recon
#
# Cross-builds the static armv7 `memread` helper and packs <TYPE>_Update.img with once.sh =
# tools/led_recon_box.sh. Copy BOTH OUT_DIR/<TYPE>_Update.img and OUT_DIR/memread to a FAT32 stick,
# then insert it at the dongle's POWER-ON (so the LED is blinking the green/red "Upgrading" pattern
# while the snapshots are taken). once.sh reads colorLightDaemon's /dev/mem register regions three
# times and writes ocbm_ledre_<n>/ to the stick, then aborts the update (nothing is flashed).
#
# BOX_TYPES defaults to this unit's U2AC_AUTOKIT.
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="${1:-$HOME/.cache/carlink-artifacts/led_recon}"

command -v zig >/dev/null 2>&1 || { echo "led_recon: need zig to build memread" >&2; exit 1; }
mkdir -p "$OUT"
zig cc -target arm-linux-musleabihf -static -Os -s -o "$OUT/memread" "$REPO/tools/memread.c"
file "$OUT/memread" | grep -q 'ARM, EABI5' || { echo "led_recon: memread is not armv7" >&2; exit 1; }

stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
mkdir -p "$stage/tmp"
install -m 755 "$REPO/tools/led_recon_box.sh" "$stage/tmp/once.sh"

for t in ${BOX_TYPES:-U2AC_AUTOKIT}; do
  case "$t" in
    A15W)  k=AutoPlay9uPT4n17 ;;
    U2AC*) k=CarPlayiHXF1o74i ;;
    U2AW*) k=CarPlayBbnF6ecFP ;;
    *) echo "led_recon: no image key known for box type $t" >&2; exit 1 ;;
  esac
  UPDATE_IMG_KEY="$k" "$REPO/tools/make_update_img.sh" pack "$stage" "$OUT/${t}_Update.img"
  mv "$OUT/SHA256SUMS" "$OUT/${t}_Update.img.sha256"
done
( cd "$OUT" && shasum -a 256 memread > memread.sha256 )
echo "staged $OUT/memread ($(wc -c < "$OUT/memread" | tr -d ' ') bytes, armv7 static)"
echo "copy to the stick root: $(cd "$OUT" && ls *_Update.img) + memread"
exit 0
