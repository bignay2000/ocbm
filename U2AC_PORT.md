# OCBM port to the Carlinkit CPC200-2air (U2AC)

Working notes for bringing OCBM to a Carlinkit CPC200-2air wireless CarPlay dongle, used with a
2018 Chevy Equinox. Started 2026-12-19. Nothing here has been written to the device's flash: the
survey and the full-flash backup are read-only, and the RAM probe runs only from `/tmp`.

## Goal

- Fast wireless CarPlay for two known iPhones.
- No Android Auto, no web UI, no features that are not needed.
- Open userspace in Rust, built from this repo, replacing Carlinkit's closed programs.

## The device

Label: `MODEL: CPC200-2air`, `FCC ID: 2AYC2-CPC200`, 5 V 1 A.

Surveyed 2026-12-19 with `tools/stock_survey.sh` (report: `scratchpad/u2ac_survey/ocbm_survey_1/`,
not committed).

| | Value |
|---|---|
| Box product type | `U2AC_AUTOKIT` |
| Stock firmware | 2024.12.23.1352 |
| SoC | Freescale i.MX6 UltraLite, one Cortex-A7 core |
| Kernel | 3.14.52+g94d07bb, build #242, 21 Mar 2024 |
| RAM | 123 MB total, about 70 MB free with the stock stack running |
| Flash | 16 MB SPI NOR: 256 KB u-boot, 3328 KB kernel, 12800 KB jffs2 rootfs |
| Rootfs free | 1224 KB (90% used) |
| Wi-Fi / Bluetooth | Realtek RTL8822CS, SDIO `0x024c:0xc822`, driver `88x2cs.ko`, interfaces `wlan0` and `sta0` |
| Bluetooth attach | `rtk_hciattach -s 115200 ttymxc2 rtk_h5` |
| I2C | `i2c-0` (`21a0000.i2c`, audio codec wm8960 @0x1a) and `i2c-1` (`21a4000.i2c`); auth chip likely `i2c-1` |
| USB controllers | `ci_hdrc.0` = USB-A host (stick enumerates here), `ci_hdrc.1` = USB-C car side; both OTG/UDC |
| u-boot md5 (`mtd0`) | `6aba63e5970cfb885d9d04a36cc71395` |
| kernel md5 (`mtd1`) | `0b22506245663b6a9fd7d8e77c46da74` |

Ports: USB-C goes to the car (and supplies power). USB-A is a host port, used for the firmware
stick and for a wired phone.

## How it compares to OCBM's target (CPC200-CCPA)

| | CCPA | This U2AC | Status |
|---|---|---|---|
| Kernel | 3.14.52 | 3.14.52 | same |
| Phone-facing USB gadget | `iap2,ncm`, `08e4:01c0` | `iap2,ncm`, `08e4:01c0` | same |
| Radio | six chips supported, RTL8822CS demonstrated | RTL8822CS | same |
| `busybox` | identical binary | identical binary | same |
| Stock updater `update_box.sh` | runs `tmp/once.sh` before any copy | identical script (2024.03 and 2024.07 firmware) | same |
| Update image key | `AutoPlay9uPT4n17` | `CarPlayiHXF1o74i` | differs |
| Update image name | `A15W_Update.img` | `U2AC_AUTOKIT_Update.img` | differs |
| Apple auth chip | `/dev/i2c-1 @0x11` | likely `i2c-1` (bus 0 is the codec) | probe to confirm |
| Far side of the dongle | Android app (Carlink) over the OCBM protocol | the car's factory radio | **different product** |

## The gap

OCBM implements the phone-facing half only: the dongle is a CarPlay accessory to the iPhone, and
hands the encrypted streams to a host app that OCBM's authors also wrote.

On the 2air the far side is the car's radio, which expects a wired iPhone. Stock firmware does
this with:

- `g_iphone.ko`, `f_ptp.ko`, `f_ptp_appledev.ko`, `f_ptp_appledev2.ko`: kernel modules that make the
  USB-C port enumerate as an iPhone. Already on the device and reusable.
- `cdc_ncm.ko`: host-side network driver for the link the car exposes after the USB role switch.
- `fakeiOSDevice` (894 KB, closed, packed): speaks iAP2 in the phone role and runs the CarPlay
  session toward the car.

There is no open implementation of that third piece. A new daemon has to:

1. Bring up the fake-iPhone gadget and handle the car's USB role-switch request.
2. Speak iAP2 in the *device* (phone) role. OCBM has only the accessory role.
3. Open a CarPlay session to the car as the sender. OCBM has only the receiver, and its pairing
   crate is server-side only.
4. Relay video, audio and input between the phone session and the car session, in process,
   replacing the OCBM host app.

Working assumption, not yet tested: this side needs no Apple secret, because in CarPlay the car
authenticates itself to the phone and not the reverse.

## Stock boot timeline

From the kernel log of the surveyed unit. Times are from kernel start; bootloader time is not
included.

| Time | Event |
|---|---|
| 1.2 s | root filesystem mounted |
| 4.0 s | Bluetooth UART driver loaded |
| 6.3–7.2 s | Wi-Fi interface up |
| 7.7 s | phone-facing `iap2,ncm` gadget configured |
| 9.1–10.5 s | Bluetooth pages and connects to a paired phone |
| 13.5 s | fake-iPhone gadget loaded; first moment the car can see the dongle |

`/script/start_main_service.sh` holds three fixed sleeps (3 s, 4 s, 6 s) after starting the main
program. The radios are ready about 6 seconds before the dongle presents itself to the car.

## CarPlay Simulator as a bench: does not work

Tested 2026-12-19 on a Mac with Xcode 27.3, dongle on stock firmware, connected by USB-C.

- The Mac enumerates the dongle as "iPhone", Apple Inc., `05ac:12a8`, with the serial the
  fake-iPhone gadget prints in the dongle's kernel log.
- Xcode does not list it: `xcrun devicectl list devices` and Device Hub show no such device.
- In Xcode 27 CarPlay Simulator is the Device > CarPlay Simulator item in Device Hub and acts on
  the selected device, so with no device listed it cannot be started.

Likely cause, from the dongle's kernel log (not confirmed from the Mac's logs, which returned
nothing readable): the Mac selects the gadget's configuration 3 ("ptp+apple md", the device-pairing
channel) and writes to it about every 6 seconds; the gadget rejects each write (`bad OUT byte,
buf[0] = 12`). The gadget imitates the car-facing part of an iPhone only, not the pairing protocol
a Mac needs before it treats something as a device. A car instead sends the USB role-switch request
the gadget is built to answer.

A bench needs a real wired-CarPlay head unit.

## Flash budget

The four OCBM box programs, as built here:

| Program | Size |
|---|---|
| `carplayd` | 2,071,928 |
| `ocbmd` | 706,680 |
| `btd` | 635,304 |
| `iap2d` | 562,760 |
| Total | about 3.98 MB |

Free space is 1.2 MB, so stock files must be removed first. Largest stock candidates:

| File | Size |
|---|---|
| `/usr/sbin/fakeiOSDevice` | 894,416 (needed until replaced) |
| `/usr/sbin/ui.tar.gz` | 726,254 |
| `/usr/sbin/ARMAndroidAuto` | 599,804 |
| `/usr/sbin/AppleCarPlay` | 318,316 |
| `/usr/sbin/boxImgTools.zip` | 258,163 |
| `/usr/sbin/AAaoaForword` | 244,764 |
| `/usr/sbin/ARMadb-driver` | 227,644 |
| `/usr/sbin/ARMiPhoneIAP2` | 181,400 |

## Building

```sh
export PATH=/opt/homebrew/opt/rustup/bin:$PATH
sh build.sh
```

Needs (all installed on the build Mac with Homebrew): `rustup` with stable and nightly toolchains,
nightly `rust-src`, target `armv7-unknown-linux-musleabihf`, `zig`, `cargo-zigbuild`, and the
fdk-aac 2.0.3 source at `scratchpad/fdk/src`.

## Survey stick

```sh
BOX_TYPES="U2AC_AUTOKIT U2AW_AUTOKIT" tools/stock_survey.sh scratchpad/u2ac_survey
```

Copy the `.img` files to the root of a FAT32 (MBR) stick, power the dongle from USB-C, insert the
stick into USB-A. LED meanings from the stock `etc/rgbLight.conf`:

| LED | Meaning |
|---|---|
| green and red alternating | update image being processed (survey running) |
| amber, 1 s on, 0.5 s off | fault (the survey's deliberate failed update) |

The survey writes only to the stick. Power-cycle the dongle afterwards; stock keeps CarPlay down
after a failed update.

## RAM probe stick

The first run of our own code, RAM-only (zero flash risk, no clip needed). Built with
`tools/ram_probe.sh` (box side: `tools/ram_probe_box.sh`, shipped as `tmp/once.sh`):

```sh
tools/ram_probe.sh            # -> ~/.cache/carlink-artifacts/ram_probe/
```

Copy BOTH `U2AC_AUTOKIT_Update.img` and the sidecar `ocbmd` to the stick root. On insert, `once.sh`
(same aborted-update hook as the survey) copies `ocbmd` to `/tmp` and runs `ocbmd wpa` with no
operand — a path that returns ocbmd's own `usage()` and exits before the pid lock, the Bluetooth
probe or the accessory device are touched (`wpa.rs`, `main.rs:5693`). So it proves the cross-built
static armv7 binary loads and runs on this board without starting the daemon or contending with the
stock stack. It also writes read-only hardware recon to the stick (`ocbm_ramtest_<n>/`): CPU/mem,
i2c buses and auth-chip hints, the `ci_hdrc` USB-controller mapping, loaded modules, Wi-Fi iface
names. Nothing is written to flash; the update aborts.

## Stock update trigger (how our sticks run)

`etc/mdev.conf` runs `etc/mdev/udisk_insert.sh` on `sd[a-z][0-9]` **add** (hotplug), which mounts
the stick at `/mnt/UPAN` and runs `/script/update_box.sh &` (backgrounded). `update_box.sh` unwraps
`<box_product_type>_Update.img`, untars it to `/tmp/update`, and runs `tmp/once.sh ||
updateErrThenExit` — a non-zero `once.sh` exits the whole updater **before** `quickly_update.sh`
copies anything, so nothing reaches flash. Because the mdev trigger fires on hotplug (not only at
boot) and `update_box.sh` is backgrounded, a stick hot-inserted mid-session runs our `once.sh`
concurrently with the live stack. On removal stock reboots only if `update_status` == 2 (success);
our deliberate abort leaves it 3, so removal just unmounts. (Verified against the public U2AC
2024.07 extract; `update_box.sh` is historically byte-stable.)

## Car-session capture stick

Captures the stock adapter's live session with the car. Built with `tools/car_capture.sh` (box
side: `tools/car_capture_box.sh`):

```sh
tools/car_capture.sh          # -> ~/.cache/carlink-artifacts/car_capture/
```

Copy `U2AC_AUTOKIT_Update.img` to the stick root. In the car: power-cycle the dongle, let wireless
CarPlay connect and use it ~1 min, then — with it still running — hot-insert the stick into USB-A.
`once.sh` copies `/tmp/ttyLog` (== `/tmp/userspace.log`, the stock program's own session log),
`dmesg`, a USB/session snapshot, and the full stock `/script` tree to `ocbm_carcap_<n>/`, then
aborts. LED goes to the amber fault; wait ~10-15 s, pull the stick. Keep the output local — the log
may carry secrets. No packet capture: the box has no `tcpdump`/`usbmon`, so a byte-level USB trace
would need a cross-built `usbmon.ko` (future work); this captures the stock program's self-report.

## Rootfs extraction gotcha

The rootfs jffs2 uses a **Carlinkit-modified zlib** (node `compr = 0x16`, a cosmetic `78 5e` zlib
header over a non-standard deflate body). `jefferson` and plain `zlib.decompress` cannot inflate it.
The device decompresses its own fs natively, so grab stock scripts/configs from the unit (the
capture stick copies `/script`) rather than extracting the dump on a workstation. The close public
extract `ludwig-v …/Extracted/U2AC_2024.07.20.0937/` is a readable stand-in for the boot scripts.

## Risks

- **No recovery without hardware.** u-boot is HAB-signed, so USB serial-download recovery does not
  work. Unbricking means rewriting the SPI flash with a clip programmer.
- **Flash dump taken 2026-12-19** (`tools/stock_backup.sh`, verified, kept local). Activation data
  (`/etc/uuid_sign`) is unique to the unit and cannot be regenerated, so this dump is the only
  restore image. A clip programmer is still required before the first flash *write*.
- **Firmware is newer than the public archive.** 2024.12.23.1352 is not in the ludwig-v repo, so
  there is no stock image to restore from other than this unit's own dump.
- **iOS changes.** Carlinkit absorbs CarPlay changes with firmware updates; an own implementation
  has to keep up itself.

## Open questions

- **USB controllers — resolved (RAM probe, 2026-12-19).** `ci_hdrc.0` is the USB-A host port: the
  firmware stick enumerates on it, and it is the OTG port that flips to host role. `ci_hdrc.1` is
  the USB-C car-facing port by elimination — both are gadget-capable UDCs, but ci_hdrc.1 was not
  exercised without a car. Reconfirm when a car session is captured.
- **Apple auth chip — narrowed (RAM probe, 2026-12-19).** Two buses: `i2c-0` (`21a0000.i2c`) and
  `i2c-1` (`21a4000.i2c`). The audio codec is on bus 0 (`i2cdetect -y -a 0 0x1a` → wm8960), so the
  auth chip is almost certainly on `i2c-1`, matching the CCPA's `/dev/i2c-1 @0x11`. Auth runs through
  `libHwDeviceAuthSDK.so` / `libauthagent.so` (`phone_link_deamon.sh`), so no script names the
  address — but `i2cget`/`i2cset`/`i2cdetect` are on the box, so a targeted read of `i2c-1 @0x11`
  can confirm it (not blind-scanned, by design).
- Whether the car verifies anything about the phone during the wired session. Still open; needs a
  bench head unit.

## Next steps

1. ~~Dump the 16 MB flash.~~ Done 2026-12-19 via `tools/stock_backup.sh` (full read-only dump,
   verified, kept off-repo). A SPI clip programmer is still needed before the FIRST flash write.
2. ~~Run the RAM probe.~~ Done 2026-12-19: `ocbmd` (static armv7) runs from `/tmp` on the unit
   (`ocbmd wpa` → `usage()`, exit 2), with ~76 MB RAM free under the stock stack. Recon answered the
   USB-controller and i2c-bus questions above; the fake-iPhone module set (`g_iphone`, `f_ptp*`) is
   loaded and reusable; ifaces are `wlan0`/`sta0`/`ncm0`.
3. Capture a live car session (`tools/car_capture.sh`): the stock program's `/tmp/ttyLog`, `dmesg`
   and USB state, hot-inserted mid-session. Built 2026-12-19; run in the car pending.
4. Capture USB traffic between the stock dongle and the car, or a bench head unit.
5. Run OCBM's phone-facing daemons from `/tmp` alongside stock (still RAM-only), without the car,
   to confirm the phone half works on this board.
6. Write the car-facing daemon.
7. (Side task) Implement RGB LED control. The driver is the stock **`colorLightDaemon`** (30 KB,
   packed, maps `/dev/mem`, no socket/fifo), which OCBM keeps rather than reimplementing
   (`ccpa/installer/ocbm_finish.sh`). The 24-bit colour map is `etc/rgbLight.conf` (`0xRRGGBB`,
   channels capped at `0x7F`); the main program parses it and feeds the daemon a colour, which the
   daemon writes to peripheral registers. Because the binary is packed, the register protocol is
   found on-device, not by disassembly: `tools/led_recon.sh` (built 2026-12-19) snapshots every
   `/dev/mem` region in `colorLightDaemon`'s `/proc/<pid>/maps` three times while the LED blinks —
   diffing the snapshots shows which registers carry the colour (PWM duty or GPIO). Then write
   `ledctl` (mmap `/dev/mem`, set those registers) so a RAM probe can flash a custom "done" colour
   instead of the ambiguous amber Fault, and our firmware drives every colour/pattern directly.

   **Ran `led_recon` 2026-12-19 (`~/CarlinkitBackup/ocbm_ledre_1`).** `colorLightDaemon` (pid 275)
   maps a single page at **GPIO1 `0x0209c000`** and nothing else; launched with no args
   (`start_main_service.sh:81`), no IPC fds. GPIO1 `DR` was **constant (`0xf00002c0`) across all three
   snapshots while the LED visibly blinked** → the colour is **streamed on a GPIO pin (WS2812-style
   addressable LED)**, not a static register/PWM duty. Output pins (GDIR) = 1,2,3,5,6,7,9; currently
   high 6,7,9 (enable lines from `init_gpio.sh`), low 1,2,3,5. Idle WS2812 line = low, so the data
   pin is one of the colourLightDaemon-driven lows (2/3/5 most likely; `init_gpio.sh` owns 1/6/7).
   So there is no simple register to write and no exposed daemon knob. Remaining options, in order of
   leverage: (a) **identify the LED part** (open the case / read the chip, or scope the data line) to
   confirm WS2812 vs APA102/SK9822 — decisive and cheap; (b) LD_PRELOAD shim on a copy of
   colorLightDaemon to log how it learns the colour (maybe a polled file we could reuse); (c) a fast
   GPIO1 `DR` sampler to pin the data line, then a userspace bit-bang (WS2812 timing from Linux
   userspace is jitter-prone and may be unreliable). Our own firmware will drive the LED directly
   once the part/protocol is known; `tools/memread.c` + `tools/led_recon.sh` are the groundwork.
   (Side corroboration: `check_mfg_mode.sh` writes `ci_hdrc.1/inputs/b_bus_req` → ci_hdrc.1 = car.)

## References

- This fork: `bignay2000/ocbm`, from `enigy/ocbm` (itself forked from `lvalen91/ocbm`).
- Stock firmware, extracts and image keys: `ludwig-v/wireless-carplay-dongle-reverse-engineering`.
- Another from-scratch rewrite, in Rust, for a different Carlinkit model: `catplay-labs/catplay`.
