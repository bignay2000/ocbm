#!/usr/bin/env bash
# ram_probe.sh — build the RAM-only first-run probe stick for a STOCK adapter.
#
#   tools/ram_probe.sh [OUT_DIR]     # default ~/.cache/carlink-artifacts/ram_probe
#
# Builds <TYPE>_Update.img (once.sh = tools/ram_probe_box.sh) and stages the cross-built static
# armv7 `ocbmd` next to it as a plain sidecar file. Copy BOTH OUT_DIR/<TYPE>_Update.img and
# OUT_DIR/ocbmd to the root of a FAT32 stick, then plug it into the stock adapter as for a stick
# update. The image's once.sh copies ocbmd to /tmp, runs `ocbmd wpa` (proof of execution, no
# hardware touched), writes ocbm_ramtest_<n>/ to the stick, and fails the update on purpose — so
# NOTHING is written to flash. Pull the stick once RAMTEST_DONE is there, then power-cycle the
# adapter (stock keeps CarPlay down after a failed update).
#
# BOX_TYPES defaults to this unit's U2AC_AUTOKIT. The box reads only <its own type>_Update.img.
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="${1:-$HOME/.cache/carlink-artifacts/ram_probe}"
BIN="$REPO/target/armv7-unknown-linux-musleabihf/release/ocbmd"

[ -f "$BIN" ] || { echo "ram_probe: missing $BIN — run build.sh first" >&2; exit 1; }
file "$BIN" | grep -q 'ARM, EABI5' || { echo "ram_probe: $BIN is not an armv7 binary" >&2; exit 1; }

mkdir -p "$OUT"
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
mkdir -p "$stage/tmp"
install -m 755 "$REPO/tools/ram_probe_box.sh" "$stage/tmp/once.sh"

for t in ${BOX_TYPES:-U2AC_AUTOKIT}; do
  case "$t" in
    A15W)  k=AutoPlay9uPT4n17 ;;
    U2AC*) k=CarPlayiHXF1o74i ;;
    U2AW*) k=CarPlayBbnF6ecFP ;;
    *) echo "ram_probe: no image key known for box type $t" >&2; exit 1 ;;
  esac
  UPDATE_IMG_KEY="$k" "$REPO/tools/make_update_img.sh" pack "$stage" "$OUT/${t}_Update.img"
  mv "$OUT/SHA256SUMS" "$OUT/${t}_Update.img.sha256"
done

# Stage the open-source ocbmd binary as the sidecar the stick carries (NOT embedded in the image).
install -m 755 "$BIN" "$OUT/ocbmd"
( cd "$OUT" && shasum -a 256 ocbmd > ocbmd.sha256 )
echo "staged $OUT/ocbmd ($(wc -c < "$BIN" | tr -d ' ') bytes, armv7 static)"
echo "copy to the stick root: $(cd "$OUT" && ls *_Update.img) + ocbmd"
exit 0
