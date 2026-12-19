#!/usr/bin/env bash
# car_capture.sh — build the live-car-session capture stick for a STOCK adapter.
#
#   tools/car_capture.sh [OUT_DIR]     # default ~/.cache/carlink-artifacts/car_capture
#
# Builds <TYPE>_Update.img with once.sh = tools/car_capture_box.sh. Copy it to a FAT32 stick, then
# in the car: power-cycle the dongle, let wireless CarPlay connect and use it for ~1 minute, and
# while it is still running HOT-INSERT the stick into the dongle's USB-A port. The stock mdev
# hotplug path runs our once.sh (backgrounded, no flash write): it copies /tmp/ttyLog (the stock
# program's session log), dmesg, a USB/session snapshot, and the full stock /script tree to the
# stick as ocbm_carcap_<n>/, then aborts the update. LED goes to the amber "fault" as before; wait
# ~10-15 s after it settles, pull the stick. Removal does NOT reboot the dongle.
#
# BOX_TYPES defaults to this unit's U2AC_AUTOKIT. Output stays LOCAL — the log may contain secrets.
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="${1:-$HOME/.cache/carlink-artifacts/car_capture}"

mkdir -p "$OUT"
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
mkdir -p "$stage/tmp"
install -m 755 "$REPO/tools/car_capture_box.sh" "$stage/tmp/once.sh"

for t in ${BOX_TYPES:-U2AC_AUTOKIT}; do
  case "$t" in
    A15W)  k=AutoPlay9uPT4n17 ;;
    U2AC*) k=CarPlayiHXF1o74i ;;
    U2AW*) k=CarPlayBbnF6ecFP ;;
    *) echo "car_capture: no image key known for box type $t" >&2; exit 1 ;;
  esac
  UPDATE_IMG_KEY="$k" "$REPO/tools/make_update_img.sh" pack "$stage" "$OUT/${t}_Update.img"
  mv "$OUT/SHA256SUMS" "$OUT/${t}_Update.img.sha256"
done
echo "copy to the stick root: $(cd "$OUT" && ls *_Update.img)"
exit 0
