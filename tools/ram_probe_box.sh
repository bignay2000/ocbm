#!/bin/sh
# ram_probe_box.sh — RAM-only first-run probe for a stock Carlinkit adapter. Shipped as tmp/once.sh
# inside an <TYPE>_Update.img by tools/ram_probe.sh.
#
# Like the survey and the backup, it rides the stock updater's once.sh hook, which runs as root
# BEFORE anything is copied to flash and gives up when it fails (update_box.sh: `once.sh ||
# updateErrThenExit`). So this writes NOTHING to flash and the box does not reboot. After a failed
# update the stock stack keeps CarPlay down until the adapter is power-cycled.
#
# It does two things, both read-only to flash:
#   1. Proof of execution. Copies the cross-built static armv7 ocbmd from the stick to /tmp (tmpfs)
#      and runs `ocbmd wpa` with no operand. That path returns ocbmd's own usage() and exits BEFORE
#      the pid lock, the Bluetooth probe or the accessory device are touched (ccpa/ocbmd/src/wpa.rs,
#      main.rs:5693) — so it proves our binary loads and runs std on this board without starting the
#      daemon or contending with the stock stack for any hardware.
#   2. Hardware recon. Answers the open questions in U2AC_PORT.md non-invasively: the i2c buses and
#      any auth-chip hints, which ci_hdrc USB controller serves which role, the loaded kernel
#      modules (the fake-iPhone gadget set), the Wi-Fi interface names, and free RAM headroom.
#
# NO i2c blind-scan: probing unknown addresses can disturb a live device, so this only lists buses
# and greps the stock scripts/log for the address. It touches no flash and starts no network service.
#
# Bench run on any box, no stick:  STICK=/tmp/ramtest_bench sh ram_probe_box.sh; echo rc=$?
STICK="${STICK:-/mnt/UPAN}"
cd / || exit 1

n=1
while [ -e "$STICK/ocbm_ramtest_$n" ]; do n=$((n + 1)); done
OUT="$STICK/ocbm_ramtest_$n"
mkdir -p "$OUT" || exit 1
R="$OUT/report.txt"
t0=$(cut -d. -f1 /proc/uptime)

{
  echo "=== ram probe $(date)"
  cat /etc/software_version 2>/dev/null; echo
  cat /etc/box_product_type 2>/dev/null; echo
  uname -a
} > "$R" 2>&1

# ---- 1. proof of execution: run the cross-built ocbmd from RAM ----------------------------------
EXEC_LOG="$OUT/ocbmd_exec.log"
{
  echo "=== ocbmd proof-of-execution"
  if [ -f "$STICK/ocbmd" ]; then
    cp "$STICK/ocbmd" /tmp/ocbmd 2>&1 && chmod +x /tmp/ocbmd
    echo "--- file /tmp/ocbmd"; ls -la /tmp/ocbmd
    echo "--- /tmp/ocbmd wpa   (expect usage() text + non-zero exit; no hardware touched)"
    /tmp/ocbmd wpa; echo "exit=$?"
  else
    echo "MISSING: $STICK/ocbmd was not on the stick — copy it next to the .img and retry"
  fi
} > "$EXEC_LOG" 2>&1

# ---- 2. hardware recon (all read-only) ----------------------------------------------------------
R2="$OUT/hardware.txt"
{
  echo "=== CPU / memory"
  cat /proc/cpuinfo
  echo "--- free"; free 2>/dev/null
  echo "--- meminfo head"; head -5 /proc/meminfo

  echo; echo "=== i2c buses (open question: Apple auth chip bus/address)"
  ls -la /dev/i2c-* 2>/dev/null
  for d in /sys/class/i2c-dev/*/name; do [ -f "$d" ] && printf '%s = ' "$d" && cat "$d"; done 2>/dev/null
  echo "--- auth-chip hints from stock scripts/binaries (non-invasive grep, no bus access)"
  grep -rniE 'i2c|0x11|mfi|auth|coprocessor' /script 2>/dev/null | head -40
  for b in /usr/sbin/fakeiOSDevice /usr/sbin/ARMiPhoneIAP2; do
    [ -f "$b" ] && { echo "--- strings $b | i2c/auth"; strings "$b" 2>/dev/null | grep -iE 'i2c|/dev/i2c|mfi|auth' | head -20; }
  done

  echo; echo "=== USB controllers (open question: which ci_hdrc is USB-C vs USB-A)"
  ls -d /sys/bus/platform/devices/*ci_hdrc* 2>/dev/null
  for u in /sys/bus/platform/devices/*ci_hdrc*; do
    [ -d "$u" ] || continue
    echo "--- $u"
    for f in mode role maximum_speed; do [ -f "$u/$f" ] && printf '  %s=' "$f" && cat "$u/$f"; done
  done
  echo "--- udc"; ls /sys/class/udc 2>/dev/null
  echo "--- dmesg ci_hdrc / otg / role"; dmesg 2>/dev/null | grep -iE 'ci_hdrc|otg|role.?switch|usb.*gadget' | tail -40

  echo; echo "=== kernel modules (expect fake-iPhone set: g_iphone/f_ptp*, radio 88x2cs, cdc_ncm)"
  lsmod 2>/dev/null || cat /proc/modules

  echo; echo "=== network interfaces (open question: real iface names, not assumed wlan0)"
  for w in /sys/class/net/*/wireless; do [ -d "$w" ] && echo "wireless: $w"; done 2>/dev/null
  (ip addr 2>/dev/null || ifconfig -a 2>/dev/null) | sed -n '1,60p'
} > "$R2" 2>&1

# ---- done marker, then fail the update on purpose (nothing written to flash) --------------------
{
  echo "seconds=$(( $(cut -d. -f1 /proc/uptime) - t0 ))"
  echo "ocbmd_present=$([ -f "$STICK/ocbmd" ] && echo yes || echo no)"
  ls -la "$OUT"
} > "$OUT/RAMTEST_DONE" 2>&1
sync

# Rename the image so the next insert finds none and hands the stick back to the host.
img="$STICK/$(cat /etc/box_product_type 2>/dev/null)_Update.img"
[ -f "$img" ] && mv "$img" "$img.ram_tested"
sync
echo "ocbm ram probe written to $OUT; stopping the update on purpose" > /dev/console 2>/dev/null
exit 1
