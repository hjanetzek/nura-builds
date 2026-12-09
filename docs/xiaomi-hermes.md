# Xiaomi Redmi Note 2 (xiaomi-hermes)

MediaTek MT6795T (Helio X10): 8x Cortex-A53 up to 2.158 GHz (aarch64), 2 GB LPDDR3, 32 GB eMMC
(Toshiba), 1080x1920 LCD (NT35596, Tianma on this unit), PowerVR G6200. Not in pmaports; the
nearest ports are pmaports' archived `device-leeco-x3` (LeEco Le 1s, the same SoC, downstream 3.10)
and `device-sony-hollyss` (Xperia M5). Started 2026-12-07 on the branch `hermes`
(worktree `../nura-builds-hermes`, local only).

Plan: first the downstream kernel (3.10: display, touch, USB networking, internal audio work there),
then mainline (7.3.x: the SoC base and the display pipeline are upstream for the Xperia M5; USB,
audio, thermal, cpufreq, charger, GPU and Wi-Fi are not, and nothing for them was ever posted:
`out/hermes/fastboot-and-lore-20261207.md`). Research report: `out/hermes/hermes-research-20261207.md`.

## Hardware (from TWRP 3.3.1, OmniROM 9 kernel 3.10.108)

| Part | Where | Notes |
|---|---|---|
| Touch | i2c-2 0x38 FocalTech FT5346 (bound); 0x4a Atmel mXT336T (other panel variant) | |
| Panel bias | i2c-0 0x3e TPS65132 | panel GPIOs: reset 106, ENN 133, ENP 134, BL_EN 135 |
| Sensors | i2c-3: BMI160 acc/gyro 0x68/0x66, AKM09911 0x0c, YAS537 0x2e, LTR-559 0x23, STK3x1x 0x48 | |
| Fuel gauge | i2c-4 0x62 CW2015 | charger: MT6332 |
| Regulators | i2c-1 0x68 DA9210 (Vproc?), 0x75 TPS6128x | |
| Audio | MediaTek AFE + MT6331 codec (`mt-snd-card`), ACCDET jack detection | |
| Wi-Fi/BT | MT6630 combo | no mainline driver |
| USB | MediaTek SSUSB (downstream MU3D gadget + xHCI) | |

LK passes `lcm=1-nt35596_fhd_tianma_phantom`; the downstream config knows three panels
(NT35532 BOE, NT35596 AUO, NT35596 Tianma), so other units may differ.

## Partitions, backup

GPT on mmcblk0: proinfo, nvram, protect1/2, seccfg, lk, boot (16 MB), recovery (128 MB), secro,
para, logo, expdb, tee1/2, system (2 GB), cache, userdata (26 GB), flashinfo; the preloader is in
mmcblk0boot0. **Backup** (2026-12-07, every partition but system/cache/userdata, plus mmcblk0boot0/1
and the GPT head, MD5-checked against the phone): `out/hermes/backup-20261207/`. TWRP's `dd` wants
`bs=1048576` (not `1M`): `adb exec-out "dd if=/dev/block/mmcblk0pN bs=1048576" > file`.

**Never write** preloader (mmcblk0boot0/1), lk, tee1/2, seccfg, proinfo, nvram (IMEI, calibration,
MACs), protect1/2, secro, expdb or the GPT; never SP Flash Tool's "Format All". Nura goes to `boot`
and `userdata` only; TWRP stays in `recovery` as the way back. Unbrick: mtkclient (MT6795 BROM).

## Bootloader (LK, built 2018-08-01, "version 0.5")

- Fastboot: from TWRP `adb reboot bootloader`, or Power + Volume Down; back with
  `fastboot oem reboot-recovery`. The screen shows Xiaomi's Mitu (stock).
- `getvar all`: unlocked: yes, secure: no, max-download-size 128 MB.
- Commands: download, flash, erase, getvar, continue, reboot, reboot-bootloader, oem append-cmdline,
  oem off-mode-charge, oem p2u, oem reboot-recovery. **No `boot`** (`fastboot boot` uploads, then
  "unknown command"): kernels are tested by flashing `boot`. LK refuses to flash the preloader.
  Sparse images: only RAW and DONT_CARE chunks ("Unknown chunk type" for libsparse's FILL chunks,
  half of a pmbootstrap image): `tools/sparse-raw-split.py` makes pieces below 128 MB with FILL
  expanded, flashed one after the other. The first transfer after `getvar all` once hung at
  "Sending"; it worked after killing fastboot and the device re-enumerating.
- **Power-off charging runs the kernel from `boot`** (MediaTek KPOC: "Kernel Power Off Charging
  Detection", lk.img strings): a phone that is off and gets a charger boots that kernel in charging
  mode. With a kernel that doesn't come up, plugging in loops (preloader, Mi logo, black, reset
  every 25 s) and drains the battery instead of charging it. Before testing a kernel:
  `fastboot oem off-mode-charge 0`; to charge, the original boot.img back (LineageOS charges).
- The stock boot partition: Android boot image v0, page 2048, kernel at 0x40080000 (LK boots a
  64-bit kernel only there), ramdisk 0x44000000, second 0x40f00000, tags 0x4e000000; the kernel is
  Image.gz with the DTB appended; `bootopt=64S3,32N2,64N2` in the command line makes LK/ATF start
  it in AArch64 (no bootshim).
- **The boot image's command line must stay short.** LK puts ~420 characters of its own in front
  (console=ttyMT0, vmalloc, lcm=, fps=, vram=, bootprof.*, boot_reason, serialno, gpt=1) and
  crashes when the total overflows its buffer: a watchdog reset before the kernel (next boot:
  `boot_reason=4 ... wdt_by_pass_pwk`), the Mi logo, a loop every 25 s. And since LK reads
  `boot`'s header on every start, recovery (TWRP) and charging then fail too: the whole phone
  seems bricked while only `boot` is wrong. pmbootstrap's line (~170 characters: quiet, console,
  pmos_boot_uuid, pmos_root_uuid, pmos_rootfsopts) does it; the stock 73 characters don't.
  `tools/hermes-image.sh` rewrites it to `bootopt=64S3,32N2,64N2 loglevel=8` (33): the initramfs
  finds `pmOS_boot`/`pmOS_root` by their labels. A kernel update on the phone (boot-deploy) writes
  a long line into /boot/boot.img again: don't flash that one as it is.

## The overlay (overlays/hermes, device/testing)

- **linux-xiaomi-hermes** (3.10.108): ibilux/android_kernel_xiaomi_hermes, branch lineage-16.0 @
  da55e26df621, modelled on pmaports' archived linux-leeco-x3. Config: `hermes_defconfig` plus
  DEVTMPFS(_MOUNT), FHANDLE, DEVMEM, SYSVIPC, TMPFS_POSIX_ACL, VT/VT_CONSOLE/FRAMEBUFFER_CONSOLE,
  IKCONFIG(_PROC), AUTOFS4, POSIX_MQUEUE, cgroups; ANDROID_PARANOID_NETWORK off. Patches: the loop
  driver without O_DIRECT (from overlays/kminilte: postmarketOS' `losetup --direct-io=on` on a
  pre-4.4 loop driver) and leeco-x3's ARM64 section-flag patch (its YYLOC patch is in this tree
  already). Builds Image.gz-dtb (DTB "hermes"), which downstreamkernel_package installs as vmlinuz.
- **linux-postmarketos-mediatek-mt6795** (mainline 7.3.6): kernel.org's tarball plus the bring-up
  series of the kernel fork, <https://github.com/hjanetzek/linux> branch `linux-xiaomi-hermes-7.3.6`
  (developed in `~/bastel/github/linux-mt6795`, branch `mt6795-hermes-smp`), as numbered patches;
  `_fork_branch`/`_fork_commit` in the APKBUILD name the tree. Config: `xiaomi_hermes_defconfig`, in the series
  (clang, LLVM=1; command line built in with CMDLINE_FORCE). The kernel in the boot image is
  `hermes-bootshim.sh`'s stub + Image, gzipped, with the DTB appended (/boot/vmlinuz): LK loads
  it at 0x40080000, the stub moves the Image to a 2 MB aligned address (`bootshim.S`).
  Kernel update: push the branch to the fork, then

      tools/kernel-fork-patches.py overlays/hermes/device/testing/linux-postmarketos-mediatek-mt6795 \
          linux-xiaomi-hermes-7.3.6 --ref mt6795-hermes-smp --tree ~/bastel/github/linux-mt6795

  (rewrites the patches, source=, sha512sums, `_fork_commit`; it refuses a tip that isn't on the
  fork, `--local` for a test build), raise pkgrel and commit. Fork branches carry the kernel
  release they're based on (`linux-<device>-<version>`): a rebase onto a newer release is a new
  branch (old ones stay, so older recipes still resolve); set pkgver, run the tool with it.
- **device-xiaomi-hermes**: the offsets above (base 0x40000000), fastboot, rootfs to `userdata`,
  gzip initramfs (the 3.10 kernel has no zstd), `kernel-cmdline.conf` with bootopt, DHCP on rndis0
  (unudhcpd, as the S5 mini's: the Android gadget's interface is rndis0). Two kernel subpackages,
  chosen at `pmbootstrap init`: `kernel-downstream` (linux-xiaomi-hermes) and `kernel-mainline`
  (linux-postmarketos-mediatek-mt6795 with the sound card's UCM, hermes-powerkey, the hermes-mdt
  session, alsa-utils, pipewire-jack).
- **CI**: `.github/workflows/xiaomi-hermes.yml` (`targets/hermes.sh`, build-target.yml) builds
  the mainline kernel and the device package on pushes to `hermes*` branches; the .apk files are
  the run's artifact `new-hermes-aarch64`. The downstream kernel is built locally only (its tree
  runs a prebuilt x86 tool, tools/dct/DrvGen, which GitHub's arm64 runners can't run).

## Build, flash

    TARGET=hermes PMB_WORK=$PWD/out/hermes/pmb-dist tools/s3ve3g-builder.sh build   # packages only
    tools/hermes-image.sh                                     # image: out/hermes/images
    adb reboot bootloader                                     # from TWRP or Android
    fastboot oem off-mode-charge 0                            # see the bootloader section
    fastboot flash boot out/hermes/images/boot.img
    for f in out/hermes/images/userdata-raw.*.img; do fastboot flash userdata "$f"; done
    fastboot reboot

The kernel tarball is kept in `out/hermes/pmb-dist/cache_distfiles` (the host's pmbootstrap
distfiles directory belongs to root); the builder copies it to the VM. The image's user password
is in `out/hermes/user-password.txt`; SSH over USB at 172.16.45.1 (device r6 on: the phone's own /24, PC 172.16.45.2; before: 172.16.42.1).

Back to Android/TWRP: `fastboot flash boot out/hermes/backup-20261207/boot.img` (with a broken
`boot`, TWRP doesn't start either, see above), then `fastboot oem reboot-recovery`.

Without fastboot: when the initramfs doesn't find its root, postmarketOS' debug shell is on telnet
172.16.45.1:23 (r6 on; 172.16.42.1 before) (USB network up, DHCP from the phone); `tools/hermes-netflash.py IMAGE /dev/mmcblk0pN`
writes an image through it (`nc -l` on the phone) and compares MD5 sums: p7 = boot, p17 = userdata
(`/sys/block/mmcblk0/mmcblk0pN/uevent` PARTNAME). 25 MB/s, no key presses, no sparse limits.

## Debugging a boot that shows nothing

- **TWRP's ramdisk with our kernel** (as on the S5 mini, `tools/kminilte-twrp-repack.py`): our
  Image.gz-dtb plus TWRP's ramdisk and command line in an Android boot image. Too big for `boot`
  (16 MB: TWRP's ramdisk alone is 11.9 MB, and our kernel unpacks only gzip), so it goes to
  `recovery` (128 MB; the original TWRP: `out/hermes/recovery-twrp.img`, the backup's recovery
  trimmed to its image size). If adb comes up (`uname -r`: 3.10.108-LOS-16.0 #1-postmarketOS), the
  kernel is fine and the problem is in the initramfs or in front of the kernel. On the screen: 8
  penguins (the framebuffer console's logo, one per CPU). That TWRP-on-our-kernel is in `recovery`
  since 2026-12-07.
- In that TWRP: postmarketOS' initramfs unpacked to /tmp and run through `chroot` (TWRP's toybox
  `losetup` has no `-P`; util-linux' wants /dev/loopN: links to /dev/block/loopN), the
  initramfs' stage 1 step by step with `set -x`; the kernel log streamed to the host (`adb shell cat
  /proc/kmsg`); a test that could reset the phone logs to `/cache` instead (ext4, survives).
- **A debug initramfs**: postmarketOS' one with a wrapper as `/init` that mounts `cache`
  (mmcblk0p16), writes a marker and `dmesg` there every second (synced), then execs the real init
  (`init.pmos`, with the hook `10-verbose-initfs.sh` for `set -x`). No marker after a reset: the
  kernel never ran `/init` (that was the command line).
- The kernel logs every syscall it doesn't have (`do_ni_syscall`, e.g. 278 = getrandom: 3.17;
  TWRP's bionic tools fall back). Useful to see what 2026 userspace asks of 3.10.
- `/proc/last_kmsg` (TWRP): empty after these resets ("ram console header ... corrupted").
- LineageOS' encryption leaves a crypto footer at the end of `userdata`; TWRP tries to decrypt it
  at start. Zeros over the last 16 MB of `userdata` (55172096 sectors) remove it.

## Audio reference (LineageOS 15.1)

`system` holds LineageOS 15.1 (unofficial, 2020-04-22), the backup's boot.img its kernel (ibilux,
3.10.108-LOS-15.1). Register dumps of the AFE and the MT6331 codec (debugfs `mtksocaudio`,
`mtksocanaaudio`, readable as shell: SELinux permissive) and tinymix, idle / speaker / microphone /
headphones: `out/hermes/los-audio-20261207/` (README there). The speaker uses the codec's internal
amplifier (Speaker_Amp_Switch, no GPIO); two microphones; the driver measures the headphones'
impedance. Not dumped: the MT6332 speaker amp registers, a headset mic. Vendor firmware (MT6630
Wi-Fi/BT, WMT configs, touch): `out/hermes/lineage151-vendor/`.

## Status

- 2026-12-07: inventory, backup, fastboot tested, overlay and image script written. Kernel builds
  (after: the duplicate shm_rcu_free, O=out for the MediaTek include paths, DEBUG_INFO off). First
  image flashed (boot + userdata in 11 pieces): **boot loop**, Mi logo, black after ~20 s, reset
  every 25 s, no USB gadget; on the charger the same (power-off charging boots our kernel), the
  battery ran empty, TWRP and fastboot became hard to reach (BootROM 0e8d:0003 still appeared
  when keys were held). Recovered: fastboot, the original boot.img, LineageOS charges.
  Found with TWRP's ramdisk on our kernel (it boots: penguins, adb), stage 1 of the initramfs in a
  chroot there (partitions, /boot, the RNDIS gadget all work), and the debug initramfs (no marker):
  **LK crashed on the long command line** before starting the kernel. With 33 characters: the
  initramfs runs, the USB network comes up; image and boot written through the debug shell
  (`tools/hermes-netflash.py`). **Nura edge boots** (3.10.108, OpenRC, SSH over USB after 82 s,
  the rootfs grown to 25 GB). off-mode-charge is 0 (power-off charging would boot Nura).
- Framebuffer console: only the 8 penguins, then nothing. Two mtkfb bugs (kernel r1, patch 0003):
  mtkfb_setcolreg() refused every colour but 0 (`1 << bpp` with bpp 32), so fbcon drew in
  0x00000000; and the display takes a new frame only on a pan (Android pans every frame, fbcon
  never; mtkfb also ignores the first pan after boot). Found by filling /dev/fb0 with random data
  (no change) and panning to another page (the noise appeared), and by reading back page 0 (only
  black and transparent black). Now the kernel log and the console show; with loglevel=8 the
  MediaTek drivers' messages (charger, battery, hotplug) fill it.
- With a bigger font (setfont) the text landed on framebuffer page 2 while the display showed page
  0: fbcon scrolled by panning across the 4 pages (Android's page flipping) and its offset and the
  displayed page got out of step. Kernel r2: one page (yres_virtual = yres, patch 0003). Device r2:
  `kernel.printk = 4 4 1 7` once up (/etc/sysctl.d, OpenRC sysctl; the boot keeps loglevel=8), and
  Terminus bold 16x32 (font-terminus, OpenRC consolefont, set in post-install: 67 x 60 characters).
  Readable through the camera (out/hermes/screens/redmi-13-crop.jpg).
- The display then froze at the end of the boot (~33 s; the console's buffer, /dev/vcs1, had the
  login prompt; a VT switch or a pan through sysfs showed it): the refresh work never ran, because
  mtkfb's set_fb_fix() puts cfb_* back into the fb_ops at every mode set. Kernel r4: set_fb_fix()
  sets the wrappers, and the work pans through the core's fb_pan_display() with the console locked
  (as sysfs does); dmesg logs "mtkfb: console refresh N (kicks M)" at the first and every 256th
  run. The login prompt and new output show live. Device r3: `debug.exception-trace = 0` (the
  register dumps for each missing syscall filled the log buffer in minutes).
- MediaTek's kernel logs "Dump cpuinfo" at error level for every read of /proc/cpuinfo (logins,
  OpenRC), and the eMMC's HS400 tuning during the boot: harmless.
- Writing userdata while Nura runs from it doesn't work (the rootfs is on it): a boot image with
  `pmos.debug-shell` (50 characters) stops the initramfs in the telnet shell before mounting
  (`losetup -d /dev/loop0` first), then `tools/hermes-netflash.py` for userdata and boot.
