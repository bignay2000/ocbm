#!/bin/sh
# stock_backup_box.sh — read-only full-flash backup of a stock Carlinkit adapter. Shipped as
# tmp/once.sh inside an <TYPE>_Update.img by tools/stock_backup.sh.
#
# Like the survey, it rides the stock updater's once.sh hook, which runs as root BEFORE anything is
# copied to flash and gives up when it fails (update_box.sh: `once.sh || updateErrThenExit`). So this
# copies the flash out to the stick and then exits 1 on purpose: nothing on flash is written and the
# box does not reboot. After a failed update the stock stack keeps CarPlay down until the adapter is
# power-cycled.
#
# It READS the raw flash and WRITES only to the stick. The dump is a byte copy of the whole flash, so
# it contains the unit's secrets (Wi-Fi passphrase, Bluetooth link keys, the per-unit uuid_sign
# activation blob). Keep it local; never put it in a repo, an issue or a log. It is also the only
# restore image that exists for this unit, since this firmware is not in the public archive.
#
# Bench run on any box, no stick:  STICK=/tmp/backup_bench sh stock_backup_box.sh; echo rc=$?
STICK="${STICK:-/mnt/UPAN}"
cd / || exit 1

n=1
while [ -e "$STICK/ocbm_backup_$n" ]; do n=$((n + 1)); done
OUT="$STICK/ocbm_backup_$n"
mkdir -p "$OUT" || exit 1
R="$OUT/report.txt"
t0=$(cut -d. -f1 /proc/uptime)

{
  echo "=== backup $(date)"
  cat /etc/software_version; echo; cat /etc/box_product_type; echo
  uname -a
  echo "--- /proc/mtd"
  cat /proc/mtd
} > "$R" 2>&1

# Dump every MTD partition whole. /proc/mtd lists them as mtdN with a hex size; read the character
# device /dev/mtdN (not mtdblockN) so a short/partial read is visible rather than silently padded.
dumped=""
for m in $(sed -n 's/^\(mtd[0-9][0-9]*\):.*/\1/p' /proc/mtd); do
  name=$(sed -n "s/^$m: *[0-9a-fA-F]* *[0-9a-fA-F]* *\"\\(.*\\)\"/\\1/p" /proc/mtd)
  size=$(sed -n "s/^$m: *\\([0-9a-fA-F]*\\) .*/\\1/p" /proc/mtd)
  f="$OUT/${m}_${name}.bin"
  echo "--- dumping /dev/$m ($name, 0x$size bytes)" >> "$R"
  if dd if="/dev/$m" of="$f" bs=65536 2>>"$R"; then
    dumped="$dumped $f"
  else
    echo "FAILED to read /dev/$m" >> "$R"
  fi
  sync
done

# Also save mtdblock2 (the mounted rootfs) as a sanity cross-check against mtd2, and the live
# userspace log, which carries the per-program startup timing the kernel log does not.
[ -e /dev/mtdblock2 ] && { dd if=/dev/mtdblock2 of="$OUT/mtdblock2_rootfs.bin" bs=65536 2>>"$R" && dumped="$dumped $OUT/mtdblock2_rootfs.bin"; sync; }
[ -e /tmp/ttyLog ] && cp /tmp/ttyLog "$OUT/ttyLog.txt"
[ -e /tmp/userspace.log ] && cp /tmp/userspace.log "$OUT/userspace.log" 2>/dev/null

# Checksums, so the copy on the Mac can be verified byte-for-byte against the device.
( cd "$OUT" && md5sum *.bin ttyLog.txt userspace.log 2>/dev/null ) > "$OUT/MD5SUMS"
sync

{
  echo "seconds=$(( $(cut -d. -f1 /proc/uptime) - t0 ))"
  echo "dumped=$(echo $dumped | wc -w) files"
  ls -la "$OUT"
} > "$OUT/BACKUP_DONE" 2>&1
sync

# Rename the image on the stick so the next insert finds none and hands the stick to the host, letting
# the dump be read without the backup running again.
img="$STICK/$(cat /etc/box_product_type 2>/dev/null)_Update.img"
[ -f "$img" ] && mv "$img" "$img.backed_up"
sync
echo "ocbm backup written to $OUT; stopping the update on purpose" > /dev/console 2>/dev/null
exit 1
