#!/bin/sh
# car_capture_box.sh — capture a stock Carlinkit adapter's LIVE session with the car. Shipped as
# tmp/once.sh inside an <TYPE>_Update.img by tools/car_capture.sh.
#
# Unlike the survey/backup/probe (which are inserted at power-on), this stick is HOT-INSERTED while
# a real wireless CarPlay session is running in the car. The stock mdev rule for sd[a-z][0-9] runs
# etc/mdev/udisk_insert.sh on add, which mounts the stick and runs `update_box.sh &` BACKGROUNDED —
# so this once.sh runs concurrently with the live session without blocking it. update_box.sh's
# `once.sh || updateErrThenExit` means our `exit 1` aborts the update BEFORE quickly_update.sh, so
# NOTHING is written to flash. On removal stock does not reboot (update_status stays 3, not 2).
#
# It copies, read-only:
#   - /tmp/ttyLog (== /tmp/userspace.log): the stock main program's own account of the iAP2/CarPlay
#     session with the car — the reason this capture exists. (start_main_service.sh symlinks them.)
#   - dmesg: kernel USB / OTG / role-switch events for the session (ci_hdrc.0 = USB-A, ci_hdrc.1 = car).
#   - a USB/session state snapshot.
#   - BONUS: the full stock /script tree + boot configs, natively decompressed. The rootfs jffs2 uses
#     a Carlinkit-modified zlib (compr 0x16) the Mac cannot inflate, so the device itself is the only
#     reliable source for these.
#
# NOTE: /tmp/ttyLog may contain secrets if the stock program logs them. Keep the output local; never
# put it in a repo, an issue or a log. No packet capture here: the box has no tcpdump/usbmon.
#
# Bench run (no car): STICK=/tmp/cc_bench sh car_capture_box.sh; echo rc=$?
STICK="${STICK:-/mnt/UPAN}"
cd / || exit 1

n=1
while [ -e "$STICK/ocbm_carcap_$n" ]; do n=$((n + 1)); done
OUT="$STICK/ocbm_carcap_$n"
mkdir -p "$OUT" || exit 1
t0=$(cut -d. -f1 /proc/uptime)

# --- the prize: the stock main program's own session log ---------------------------------------
for f in /tmp/ttyLog /tmp/userspace.log; do
  [ -e "$f" ] && cp "$f" "$OUT/${f##*/}.txt" 2>/dev/null
done
dmesg > "$OUT/dmesg.txt" 2>&1

# --- session / USB state snapshot (read-only) --------------------------------------------------
{
  echo "=== uptime / date"; cat /proc/uptime; date
  echo "=== android_usb accessory functions/state"
  for p in /sys/class/android_usb_accessory/android0/functions \
           /sys/class/android_usb_accessory/android0/state \
           /sys/class/android_usb/android0/functions \
           /sys/class/android_usb/android0/state; do
    [ -e "$p" ] && { printf '%s = ' "$p"; cat "$p"; }
  done
  echo "=== udc state (ci_hdrc.0 = USB-A, ci_hdrc.1 = USB-C / car)"
  for u in /sys/class/udc/*/state /sys/class/udc/*/current_speed; do
    [ -e "$u" ] && { printf '%s = ' "$u"; cat "$u"; }
  done
  echo "=== net (ncm / wlan / sta)"; (ip addr 2>/dev/null || ifconfig -a 2>/dev/null)
  echo "=== processes"; ps 2>/dev/null
  echo "=== /tmp listing"; ls -la /tmp 2>/dev/null
  echo "=== box/carplay tmp state"
  for f in /tmp/update_status /tmp/carplay* /tmp/*box* /tmp/projection* /tmp/*.lock; do
    [ -e "$f" ] && { echo "--- $f"; cat "$f" 2>/dev/null; }
  done
} > "$OUT/session_state.txt" 2>&1

# --- bonus: authoritative stock scripts + boot config (native jffs2 decompression) -------------
mkdir -p "$OUT/stock/etc"
cp -r /script "$OUT/stock/script" 2>/dev/null
cp -r /etc/mdev "$OUT/stock/etc/mdev" 2>/dev/null
cp -r /etc/init.d "$OUT/stock/etc/init.d" 2>/dev/null
cp /etc/inittab /etc/mdev.conf "$OUT/stock/etc/" 2>/dev/null
cp /proc/cmdline "$OUT/stock/cmdline.txt" 2>/dev/null
[ -e /proc/config.gz ] && cp /proc/config.gz "$OUT/stock/config.gz" 2>/dev/null
cp /lib/modules/*/modules.dep /lib/modules/*/modules.alias "$OUT/stock/" 2>/dev/null
lsmod > "$OUT/stock/lsmod.txt" 2>/dev/null

{
  echo "seconds=$(( $(cut -d. -f1 /proc/uptime) - t0 ))"
  echo "ttyLog_bytes=$(wc -c < /tmp/ttyLog 2>/dev/null)"
  ls -la "$OUT"
} > "$OUT/CARCAP_DONE" 2>&1
sync

# Rename so a second insert does not re-run, and hand the stick back to the host.
img="$STICK/$(cat /etc/box_product_type 2>/dev/null)_Update.img"
[ -f "$img" ] && mv "$img" "$img.captured"
sync
echo "ocbm car capture written to $OUT; stopping the update on purpose" > /dev/console 2>/dev/null
exit 1
