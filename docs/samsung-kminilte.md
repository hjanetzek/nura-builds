# Samsung Galaxy S5 mini (samsung-kminilte)

SM-G800F, Exynos 3470 (chip ID `0xe3470221`: rev 2.1, 4x Cortex-A7, Mali-400), 1.5 GB RAM, armv7.
Bootloader G800FXXU1CVG5. Branch `kminilte` (local): `overlays/kminilte`, built with
`tools/s3ve3g-builder.sh TARGET=kminilte` / `tools/kminilte-image.sh`. Goal: a mainline kernel as on the
S III Neo; first the downstream kernel on Nura as the baseline (working drivers, register dumps).

## Status 2026-11-29

Nura (edge, console UI, OpenRC) boots on pmaports' archived downstream kernel 3.4.113 (Spookcity's
fork). USB networking with DHCP (`ssh user@172.16.42.1`, the user's keys; password in
`out/kminilte/user-password.txt`), rootfs 11 GB on USERDATA. No firewall: the kernel has no
nf_tables (`nftables` stops), so keep it on the cable until there is one.

## The overlay (pmaports' archived recipes at 6b904fc480, in device/testing)

pmbootstrap's `init` loops on archived devices (as on the S III Neo), hence device/testing. Changes:

- **linux-samsung-kminilte r111:** `CONFIG_DEVMEM` (register reads), `CONFIG_FHANDLE` (udev), patch
  0004: the loop driver drops `O_DIRECT` of its backing file. pmOS' initramfs uses `losetup
  --direct-io=on`; this loop driver has no direct I/O mode (4.4), and the first write (the root
  partition resize) became direct I/O on a kernel buffer: NULL pointer in `get_user_pages_fast`,
  panic, reset.
- **device-samsung-kminilte r102:** rootfs to USERDATA (`flash_heimdall_partition_rootfs`; without it
  `flash_rootfs` writes SYSTEM, 2.3 GB, Android's), initramfs gzip (mkinitfs' default zstd: "rootfs
  image is not initramfs (junk in compressed archive)", "Unable to mount root fs", a reset every
  13 s), DHCP on `rndis0` (`unudhcpd.rndis0`: the system's instance is for `usb0` only, so after the
  initramfs nobody answered DHCP).
- **firmware-samsung-kminilte r102:** its post-install no longer fails on a missing
  `/etc/conf.d/wpa_supplicant` (installed later; NetworkManager doesn't use it).
- **The image's ext4** (in `tools/kminilte-image.sh`): without `metadata_csum`, `metadata_csum_seed`,
  `orphan_file` ("unsupported optional features (2000)"). pmbootstrap drops `metadata_csum` only for
  devices in its downstream categories, and ours is in device/testing.

## Flashing, recovery

Download mode: Volume Down + Home + Power, then Volume Up. Recovery: Volume Up + Home + Power.
`heimdall flash --BOOT out/kminilte/images/boot.img --USERDATA out/kminilte/images/samsung-kminilte-sparse.img`
(the rootfs image is sparse already). Partitions (PIT, `out/kminilte/kminilte.pit`): BOOT 10 MB,
RECOVERY 12 MB, SYSTEM 2.3 GB, USERDATA 12 GB.

- **TWRP 3.4.0-0** (twrp.me, kminilte) works, but its kernel has neither `/proc/last_kmsg` nor
  `/dev/mem`. **RECOVERY now has TWRP with our kernel** (`tools/kminilte-twrp-repack.py twrp.img
  boot.img out.img`: TWRP's ramdisk and command line, our zImage): `/proc/last_kmsg` (the RAM log of
  the previous boot, e.g. a panic and "Rebooting in 5 seconds") and `/dev/mem`. If our kernel ever
  breaks it: download mode, flash the original TWRP.
- **Backup** (2026-11-29, all partitions but USERDATA, SHA-256 checked against the phone):
  `out/kminilte/backup-20261129/` with the PIT, `/proc/cmdline` (878 characters from the bootloader:
  `lcdtype=151`, `s3cfb.bootloaderfb=0x9ec00000`, logs at 0x86000000; RAM from 0x80000000),
  `/proc/iomem`, and from TWRP's kernel the clock tree, GPIO, regulators, interrupts
  (`twrp-state/`).
- **The bootloader ignores the boot image's command line** (TWRP's `buildvariant=eng` is not in
  `/proc/cmdline`), so pmOS' `pmos_boot_uuid`/`pmos_root_uuid` don't arrive; the initramfs finds the
  partitions by label instead.

## Registers (for the mainline clock driver)

`out/kminilte/backup-20261129/registers/`, read with `tools/kminilte-memdump.c` (mmap of `/dev/mem`;
`read()` refuses I/O memory on ARM), SHA-256 in the directory: chip ID, the CMU blocks BUS_TOP
(0x10030000), ACP (0x10450000), DMC (0x105c0000), the CPU clocks (0x10044000: APLL 1400 MHz,
`APLL_CON0` 0xa0af0300), GPIO1/2. Not read: the rest of CPU_ISP (0x10040000: bus error; one page of
0x10040000-0x1004ffff hung the bus and froze the phone) and the PMU (0x10020000: bus error, probably
secure-only).

## The host

The phone's USB interface on the host is named after the USB port (as for the S III Neo, see
docs/samsung-s3ve3g.md "Network over USB"). A udev rule can name it `s5mini`
(`ATTRS{manufacturer}=="SAMSUNG", ATTRS{product}=="SAMSUNG_Android"`: the downstream Android gadget's
serial is the placeholder `0123456789ABCDEF`).
