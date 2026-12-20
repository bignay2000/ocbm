# Resume brief — Carlinkit CarPlay dongle → OCBM port

Paste this into a fresh session to pick the work back up. Read `U2AC_PORT.md` first;
it is the living survey/roadmap and the source of truth. This file is a short pointer.

## Who / what

Ryan (GitHub `bignay2000`). Carlinkit CPC200-2air wireless CarPlay adapter
(box type `U2AC_AUTOKIT`, firmware 2024.12.23.1352), used with a 2018 Chevy Equinox.
Long-term goal: replace the slow closed firmware with an open-source Rust build
(fork of `enigy/ocbm`), optimized to connect my and Emily's iPhones, with Android Auto
and unneeded features stripped.

## Repo

`/Users/ryannaylor/git/github/ocbm` — fork `bignay2000/ocbm` (origin), upstream `enigy/ocbm`.
Work branch `u2ac-survey` (main is protected). Survey/roadmap: `U2AC_PORT.md`.
Tooling: `tools/` (stock_backup, ram_probe, car_capture, led_recon, memread.c, make_update_img.sh).

## Hardware (confirmed)

- SoC i.MX6UL (Cortex-A7, armv7l + NEON), kernel 3.14.52, 123 MB RAM (~76 MB free under stock).
- 16 MB SPI NOR flash: uboot 0x40000 / kernel 0x340000 / rootfs 0xc80000 (jffs2 with a
  Carlinkit-modified zlib, node `compr=0x16` — jefferson/plain zlib can't inflate it).
- Wi-Fi/BT = RTL8822CS. USB: ci_hdrc.0 = USB-A host, ci_hdrc.1 = USB-C car (device role).
- u-boot is HAB-signed → a boot-chain brick needs a CH341A SPI clip. All RAM-only work is
  clip-free and zero-risk. Only a flash *write* needs the clip as insurance.

## Firmware update mechanism (how our sticks run)

mdev rule runs `udisk_insert.sh` on USB hotplug (any time) → mounts stick at `/mnt/UPAN` →
runs `/script/update_box.sh &` backgrounded. Our sticks ship an `once.sh` that does its work
then calls `updateErrThenExit` (writes `/tmp/update_status`=3, exits before anything reaches
flash). Stick removal reboots only if update_status==2, so our abort never reboots/flashes.

## Done

- Full verified flash backup (`~/CarlinkitBackup/ocbm_backup_1/`).
- Proved our cross-built static-armv7-musl `ocbmd` runs on the board (`ocbmd wpa` → usage, exit 2).
- Built the hot-insert updater-ride mechanism (RAM-only, never writes flash).
- LED fully characterized: packed `colorLightDaemon` drives a **WS2812-style serial LED on a
  GPIO1 pin** (phys 0x0209c000), launched with no args, no IPC knob. GPIO1 DR constant across
  snapshots while blinking → color is streamed, not a static register. So no simple poke.

## Next step (decided)

1. **Run `car_capture` in the car** — the main-line goal, feeds the car-facing daemon.
   Re-image the stick for a live in-car run (hot-insert mid-session). After it runs, analyze
   `~/CarlinkitBackup/ocbm_carcap_1/` (ttyLog == userspace.log, dmesg, stock `/script` tree).
2. **LED is parked** (cosmetic) — gated on one free action: photograph the LED chip next time
   the case is open (confirms WS2812 vs easy-SPI APA102/SK9822). Our firmware will drive the
   LED directly once the part/protocol is known. Groundwork: `tools/memread.c`, `tools/led_recon.sh`.
3. Longer roadmap (see `U2AC_PORT.md` next-steps): run OCBM phone-facing daemons from /tmp,
   write the car-facing daemon, buy the SPI clip before any first flash write.

## Durable outputs (local, NEVER a repo)

`~/CarlinkitBackup/`: `ocbm_backup_1/` (flash dump), `ocbm_ramtest_1/`, `ocbm_ledre_1/`.

## Standing constraints (still in effect)

- Never print/echo/log/commit a secret. The flash dump and anything containing a Wi-Fi
  passphrase / BT keys / pairings / uuid_sign stays LOCAL only — never a repo/issue/log.
- Stage by name (`git add <path>`), never `git add -A` / `git add .`; check
  `git diff --cached --name-only` before each commit. No attribution lines in commits or PRs.
- Do NOT flash or write to the dongle unless I ask.
- Do NOT reintroduce a passwordless remote-shell/telnet network service.
- This project lives under `~/git/github`, outside the hivesystems estate rules.
