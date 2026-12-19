#!/bin/sh
# led_recon_box.sh — discover the stock RGB LED registers. Shipped as tmp/once.sh by
# tools/led_recon.sh, with a static armv7 `memread` sidecar on the stick.
#
# The stock LED driver colorLightDaemon is packed and drives the LED by writing peripheral
# registers through a /dev/mem mapping (it holds no socket/fifo). /proc/<pid>/maps gives the
# PHYSICAL base of each /dev/mem region it maps (the maps "offset" field). This snapshots those
# exact regions three times, one second apart, while the LED is blinking the update pattern — so
# diffing the snapshots on the Mac reveals which registers carry the colour (PWM duty or GPIO).
#
# Read-only: it only reads /dev/mem regions colorLightDaemon itself maps (guaranteed-safe
# peripheral addresses) plus IOMUXC (standard pinmux block). Writes nothing to flash; exits 1 so
# update_box.sh aborts. Run it at power-on (not mid-session) so the LED is in the Upgrading blink.
#
# Bench run: STICK=/tmp/led_bench sh led_recon_box.sh; echo rc=$?
STICK="${STICK:-/mnt/UPAN}"
cd / || exit 1

n=1
while [ -e "$STICK/ocbm_ledre_$n" ]; do n=$((n + 1)); done
OUT="$STICK/ocbm_ledre_$n"
mkdir -p "$OUT" || exit 1
R="$OUT/report.txt"

[ -f "$STICK/memread" ] && cp "$STICK/memread" /tmp/memread 2>/dev/null && chmod +x /tmp/memread

pid=$(pidof colorLightDaemon 2>/dev/null)
[ -z "$pid" ] && pid=$(ps 2>/dev/null | awk '/colorLightDaemon/ && !/awk/ {print $1; exit}')

{
  echo "=== led recon $(date)"
  cat /etc/box_product_type 2>/dev/null; echo
  uname -a
  echo "colorLightDaemon pid=$pid  memread=$([ -x /tmp/memread ] && echo yes || echo MISSING)"
  echo "--- /proc/$pid/maps"
  cat "/proc/$pid/maps" 2>/dev/null
} > "$R" 2>&1
cp "/proc/$pid/maps" "$OUT/maps.txt" 2>/dev/null

# Snapshot every /dev/mem region colorLightDaemon maps, 3x, 1 s apart (LED blinks between snaps).
if [ -x /tmp/memread ] && [ -n "$pid" ]; then
  grep '/dev/mem' "$OUT/maps.txt" 2>/dev/null | while read range perms phys dev inode path; do
    start="0x${range%-*}"; end="0x${range#*-}"
    span=$(printf '%x' $(( end - start )))
    echo "--- snapshot phys=$phys span=0x$span (x3)" >> "$R"
    for i in 1 2 3; do
      /tmp/memread "0x$phys" "0x$span" > "$OUT/regs_${phys}_$i.bin" 2>>"$R"
      sleep 1
    done
  done
  # IOMUXC pinmux block (standard i.MX6UL peripheral), for pad-mux context.
  /tmp/memread 0x020e0000 0x4000 > "$OUT/iomuxc.bin" 2>>"$R"
fi

{
  echo "=== /sys/class/pwm"; ls -la /sys/class/pwm/ 2>/dev/null
  for c in /sys/class/pwm/pwmchip*; do [ -e "$c/npwm" ] && echo "$c npwm=$(cat "$c/npwm")"; done
  echo "=== /sys/class/gpio (exported)"; ls -la /sys/class/gpio/ 2>/dev/null
  echo "=== colorLightDaemon fds"; ls -la "/proc/$pid/fd" 2>/dev/null
  echo "=== colorLightDaemon smaps (/dev/mem lines)"; grep -A3 -i '/dev/mem' "/proc/$pid/smaps" 2>/dev/null
} >> "$R" 2>&1

{ echo "pid=$pid"; echo "snapshots=$(ls "$OUT"/regs_*.bin 2>/dev/null | wc -l)"; ls -la "$OUT"; } > "$OUT/LEDRE_DONE" 2>&1
sync
img="$STICK/$(cat /etc/box_product_type 2>/dev/null)_Update.img"
[ -f "$img" ] && mv "$img" "$img.ledre"
sync
echo "ocbm led recon written to $OUT; stopping the update on purpose" > /dev/console 2>/dev/null
exit 1
