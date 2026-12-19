#!/usr/bin/env bash
# stock_backup.sh — build the read-only full-flash backup stick for a STOCK adapter.
#
#   tools/stock_backup.sh [OUT_DIR]      # default ~/.cache/carlink-artifacts/stock_backup
#
# Copy OUT_DIR/A15W_Update.img to the root of a FAT32 stick and plug it into the stock adapter as for
# a Carlinkit stick update. The image's once.sh (tools/stock_backup_box.sh) writes ocbm_backup_<n>/
# to the stick (the flash dump, report.txt, MD5SUMS, BACKUP_DONE) and then fails the update on
# purpose, so nothing on flash changes. Pull the stick once BACKUP_DONE is there, then power-cycle the
# adapter: stock keeps CarPlay down after a failed update.
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="${1:-$HOME/.cache/carlink-artifacts/stock_backup}"

stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
mkdir -p "$stage/tmp"
install -m 755 "$REPO/tools/stock_backup_box.sh" "$stage/tmp/once.sh"
# BOX_TYPES: the /etc/box_product_type values to build an image for (default: the CCPA's, A15W). The
# stock updater reads only <its own type>_Update.img, so several images can share one stick: a box
# ignores the others. Each type has its own image key (ludwig-v's Firmware_Tools/Firmware*.sh).
for t in ${BOX_TYPES:-A15W}; do
  case "$t" in
    A15W)  k=AutoPlay9uPT4n17 ;;
    U2AC*) k=CarPlayiHXF1o74i ;;
    U2AW*) k=CarPlayBbnF6ecFP ;;
    *) echo "stock_backup: no image key known for box type $t" >&2; exit 1 ;;
  esac
  UPDATE_IMG_KEY="$k" "$REPO/tools/make_update_img.sh" pack "$stage" "$OUT/${t}_Update.img"
  mv "$OUT/SHA256SUMS" "$OUT/${t}_Update.img.sha256"
done
exit 0
