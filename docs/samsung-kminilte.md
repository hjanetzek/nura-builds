# Samsung Galaxy S5 mini (samsung-kminilte)

SM-G800F, Exynos 3470 (chip ID `0xe3470221`: rev 2.1, 4x Cortex-A7, Mali-400), 1.5 GB RAM, armv7.
Bootloader G800FXXU1CVG5. Branch `kminilte` (local): `overlays/kminilte`, built with
`tools/s3ve3g-builder.sh TARGET=kminilte` / `tools/kminilte-image.sh`. Goal: a mainline kernel as on the
S III Neo; first the downstream kernel on Nura as the baseline (working drivers, register dumps).

## Status 2026-11-29

**Mainline 7.3.6 boots Nura from the eMMC** (`KERNEL=mainline`, linux-postmarketos-exynos3470, see
"Mainline" below): USB networking, eMMC in DDR52, four CPUs, the PMIC (read-only), no display driver yet (the console on the
bootloader's framebuffer). The downstream kernel stays the default.

Nura (edge, console UI, OpenRC) also boots on pmaports' archived downstream kernel 3.4.113 (Spookcity's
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
- **device-samsung-kminilte r103:** two kernel subpackages, `kernel-downstream` and
  `kernel-mainline` (pmbootstrap's `kernel` setting; `tools/kminilte-image.sh` sets it from
  `KERNEL`); for mainline the DTB is appended to the zImage (`deviceinfo_append_dtb_mainline`).
- **linux-postmarketos-exynos3470 7.3.6-r4:** the mainline kernel, see below (r1: SMP, PMIC; r2: power off,
  keys, eMMC vqmmc, TMU, cpufreq; r3: the display through DRM; r4: brightness, GPU; r5: touch; r6: audio playback; r7: capture, jack detection, 16 bit only, UCM; r8: charger, fuel gauge, burn-in protection; r9: Wi-Fi; r10: 1400 MHz with ABB, schedutil; r11: panel DCS fix; r12: PMU, no debug options; r13: arch counter as clocksource; r14: vibrator, touch keys; r15: sensors; r16: Hall sensor; r17: display kept over s2idle).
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

## Mainline (linux-postmarketos-exynos3470)

v7.3.6 plus the series from `~/bastel/github/linux-exynos3470` (branch `exynos3470`, built there
with `make O=../linux-exynos3470-out ARCH=arm LLVM=1`). Published on the kernel fork as
`linux-samsung-kminilte-7.3.6` (docs/kernel-fork.md): `tools/kernel-fork-push.sh
linux-samsung-kminilte-7.3.6 exynos3470` pushes it, the fork's CI makes the series and builds the
kernel, and nura-builds' `kernel-fork.yml` puts the series into the recipe on main and builds the
packages (`samsung-kminilte.yml`, artifact `new-kminilte-armv7`). The config is the series'
`kminilte_defconfig`. Build and flash locally:

    KERNEL=mainline tools/kminilte-image.sh
    heimdall flash --BOOT out/kminilte/images-mainline/boot.img \
            --USERDATA out/kminilte/images-mainline/samsung-kminilte-sparse.img

**Works:** boot to the Nura userspace from USERDATA; serial-less console on the bootloader's
framebuffer (simplefb, `fbcon=font:TER16x32`); USB networking (dwc2 + Exynos 3250 USB2 PHY, the
SM5502 MUIC on i2c-gpio with extcon-sm5502); eMMC (dw_mmc, 8 bit, DDR52: 55 MB/s); pinctrl (both
banks' controllers, EINTs); the clock tree (CMU); MCT timer; SMP (4 cores); the S2MPU01A PMIC's
regulators (read-only); reboot (PMU SWRESET); the kernel log
in Samsung's sec_log ring across warm resets. **Not yet:** see "Roadmap".

What the bring-up found (details in the kernel tree's commit messages):

- **S-Boot jumps to the kernel with MMU, D-cache and alignment check on** (SCTLR 0x00c5187f,
  identity map at TTBR0 0x84110000). The zImage cleans the D-cache and turns them off at entry
  (`kminilte_mmu_off` in `arch/arm/boot/compressed/head.S`); without it `cache_on` hangs.
- **S-Boot ignores the boot image's command line and passes ATAGs only:** the DTB is appended,
  `CONFIG_ARM_ATAG_DTB_COMPAT` folds the ATAGs in, the bootargs are in the DTS
  (`CMDLINE_EXTEND`; S-Boot's own 878 characters need `COMMAND_LINE_SIZE` 2048).
- **The SoC watchdog doesn't reset the phone, and a hang needs the battery pulled** (the RAM is lost
  then). PMU SWRESET (PMU + 0x400, `syscon-reboot`) is a warm reset: `panic=10` restarts, and
  Samsung's sec_log ring (0x86000000, 2 MB, magic `LOGM` at -8, index at -4) survives. The kernel's
  `seclog` console writes there; TWRP (with our downstream kernel) shows it as `/proc/last_kmsg`,
  a running mainline kernel can read it with `kminilte-memdump`.
- **Debugging without UART** (`CONFIG_DEBUG_KMINILTE_BRINGUP`): coloured stripes per boot phase and
  register values as rows of bit boxes on the splash framebuffer (0x9ec00000, 720x1280, 32 bpp),
  read with the camera (`tools/s3ve3g-screenshot.sh`). This found the hardest bug: in the zImage
  decompressor, `sp` after `restart:` lies inside the appended DTB, so a debug marker's push there
  corrupted DTBs larger than ~5 KB -> no unflattened tree -> no timer -> hang in `calibrate_delay`.
- **Download mode/TWRP without keys:** write 0x12345671 (download) or 0x12345674 (recovery) to INFORM
  (0x1002080c) and reboot
  (`kminilte-memdump w 0x1002080c 0x12345671`). heimdall sometimes leaves the phone hung at its
  reboot after flashing (since the start): a hang right after a flash can be that.
- **Clocks:** the 3250 clock driver fits the 3470's register layout (BUS_TOP 0x10030000, CPU block
  0x10044000), but the MPLL that feeds the system (800 MHz) is the one in the DMC block (+0x108),
  not BUS_TOP + 0xc110, and the TOP muxes take it directly (no 3250-style MPLL / 2): the variant
  `samsung,exynos3470-cmu` / `-cmu-dmc`. S-Boot leaves the MMC dividers different from boot to boot.
  The Exynos 3475 (ivoszbg's 6.10 tree) is no template: its CMUs are Exynos7-style.
- **dw_mmc timing:** the driver puts the first `samsung,dw-mshc-*-timing` cell into the CLKSEL
  sample field (the binding calls it tx): downstream's drive 2/sample 0 is `<0 2>`; with sclk_mmc0
  from the 800 MHz MPLL and CIU divider 3, as downstream, high speed and DDR52 work.
- **pinctrl:** the driver picks the bank set by the `pinctrl0/1` aliases; S-Boot can leave EINTs
  pending, so the 3470 masks them at probe (else the probe hung in 2 of 8 boots).
- **The image's password:** `tools/kminilte-image.sh` reads `out/kminilte/user-password.txt` of the
  checkout it runs from (a worktree has its own `out/`, and the script makes a random one when it's
  missing): copy the file there before building, or the image gets a new password.
- **PMIC registers with side effects:** a read of DVS_DATA (0x24) advances DVS_PTR (0x23), INT1-3
  clear on read; the regmap marks them precious.
- Reading 0x10040000-0x10043fff (ISP) hangs the bus; the PMU (0x10020000) is not readable from
  user space (bus error); the downstream kernel's `/dev/mem` reads it.

## Display (inventory 2026-11-29)

**Panel: EA8061V** (Samsung Display "SDC_300297", ID 30 02 97; S-Boot's `lcdtype=151` = 0x97), an
OCTA AMOLED, 720x1280, 56x99 mm, made 2015-10-14 (this unit). Downstream: `ea8061v_mipi_lcd.c`
(LineageOS 14.1 kernel, also TWRP's), the only panel in its config (the S6E8AA4 is the other
option in the board file). **No mainline driver**: the one new piece of work (a DRM panel driver).

From downstream's board file and the live registers (TWRP with our downstream kernel,
`out/kminilte/backup-20261129/display-twrp/`):

- **Path:** FIMD0 (0x11c00000, SPI 84-86) -> MIPI DSIM0 (0x11c80000, SPI 83) -> panel; MIPI PHY in
  the PMU (+0x710); sysreg DISP1BLK_CFG (0x10010210) = 0x00780001. All as the 3250 (mainline:
  `samsung,exynos3250-fimd`, `samsung,exynos3250-mipi-dsi`, `samsung,s5pv210-mipi-video-phy`).
- **DSI:** video mode, burst, 4 lanes, RGB888; PLL P 3, M 120, S 1 -> HS 480 MHz, escape 15 MHz
  (20 asked). Live: MDRESOL 0x850002d0, MHPORCH 0x00050005, MVPORCH 0x40020008, MSYNC
  0x00800005, CONFIG 0x5640707f, PLLCTRL 0x08806782.
- **Timings:** HFP 5, HBP 5, HSYNC 5, VFP 14, VBP 8, VSYNC 2; pixel clock 800 MHz / 14 = 57.1 MHz
  (SRC_LCD 0x1006, DIV_LCD 0x0070000d) = 60 Hz.
- **Power:** VLCD_1.8V (LDO30) and VLCD_3.0V (LDO29), on from S-Boot; reset GPX2(4) (high, 5 ms
  low, high).
- **Brightness:** downstream computes gamma (0xCA), AID (0xB6) and ELVSS per candela level from the
  panel's calibration ("dynamic AID", ~1200 lines). Its sysfs `gamma_table` printed the finished
  tables to the log (`gamma-aid-dmesg.txt`): a mainline driver can carry them as fixed data.
- **Mainline has:** FIMD, DSIM (samsung-dsim), the MIPI video PHY, the clocks (CLK_SCLK_FIMD0,
  CLK_FIMD0, CLK_DSIM0, CLK_SCLK_MIPI0), CMA (96 MB; the FIMD SysMMU can come later).
- **Done (r3):** the DT nodes, `panel-samsung-ea8061v`, the console through exynos-drm (S-Boot's
  simple-framebuffer disabled: exynos-drm doesn't take it over). Two fixes were needed:
  exynos-drm dereferences a failed IOMMU mapping when the FIMD has no SysMMU node
  (CONFIG_EXYNOS_IOMMU off for now), and **the DSI PLL only locks with downstream's sequence**
  (P/M/S with the PLL off, then on; plus AFC and its timer): with mainline's single write it
  never did, although every register matched downstream's in the end.
- **The camera** sees only a few green lines when the panel is dark (blanked console) and bands
  from the AMOLED's pulsed emission; read text after `echo 0 > /sys/class/graphics/fb0/blank`.

## Roadmap

Mainline, roughly in order (state 2026-11-29):

- [x] Boot, console on the bootloader's framebuffer, reboot, logs across resets
- [x] USB networking (dwc2, USB2 PHY, SM5502 via i2c-gpio + extcon)
- [x] pinctrl, clock driver (3250 variant), eMMC DDR52
- [x] A package in the overlay (`KERNEL=mainline`)
- [x] SMP: all four Cortex-A7 (r1; the 3250's secondary boot: PMU core reset, boot address at
      SYSRAM_NS + 0x1c, SYSRAM_NS at 0x0206f000 on the 3470)
- [x] PMIC, first step (r1): the board has an **S2MPU01A** (not the S2MPU01; the A's register map
      fits the phone's dump), on I2C0 (GPD1(0)/(1)) at 0x66. Driver in sec-core/s2mps11; the 21
      regulators S-Boot has on are registered read-only (always on, no voltage constraints), all 37
      visible in /sys/class/regulator with the expected voltages. Register dump and decoding:
      `out/kminilte/registers-s2mpu01-mainline.txt`.
- [x] Power off (r2): PS_HOLD through syscon-poweroff (PMU + 0x330c), as the other Exynos boards
- [x] Keys (r2): power (GPX0(7), the PMIC's ONOB), home GPX0(1), volume GPX1(4)/(5) as gpio-keys
      (elogind ignores the power key, pmOS' default)
- [x] eMMC I/O supply (r2): vqmmc = LDO4, really 1.8 V in DDR52 now (58.7 MB/s)
- [x] Thermal (r2): the TMU as the 3250's with downstream's gain 5; 33 C idle, ~53 C at 1300 MHz
      full load; four passive trips as downstream (95/100/105/110 C), critical 115 C
- [x] cpufreq (r2): 500-1300 MHz, cpufreq-dt with this chip's ASV voltages (group 5, from the
      downstream log), the 3470's APLL/divider tables in the clock driver, vdd_arm (BUCK2) through
      the PMIC's DVS table (all eight entries written, entry 1 read, DVS_SEL 1 as downstream).
      Throttling tested with emulated temperatures.
- [ ] cpufreq: 400 and 1400 MHz (need ABB, adaptive body bias, PMU registers); the bus (MIF/INT)
      devfreq; whether vdd_arm really follows the DVS table can't be measured yet (fuel gauge)
- [ ] PMIC: panel LDO29/30 and touch LDO32/37 as consumers (with display/touch), the interrupt
      (EINT6 = GPX0(6)), RTC
- [x] Display (r3): FIMD + DSIM through exynos-drm, a new EA8061V panel driver (init as downstream,
      fixed 183 cd/m2), the console on the panel; DPMS off/on works (console blanking after 300 s)
- [x] Brightness (r4): backlight `panel`, levels 0-64 = 2-350 cd/m2 (default 53 = 183), fixed tables
      from the TWRP dump and downstream's rev. E tables; the panel supplies switch off on DPMS off
      (before: powered in reset, lines on the panel)
- [ ] Display, next: the FIMD SysMMU (IOMMU off for now), the LCD0 power domain
- [x] Touch (r5): CYTTSP5 at 0x24 on I2C3 (GPA1(2)/(3)), interrupt GPX3(5), supplies LDO32 3.3 V /
      LDO37 1.8 V; the mainline driver needed reinit_completion() before each command (the power-on
      and launch-app reset sentinels completed the wrong commands). Corners map correctly.
- [x] Battery/charger (r8): the RT5033 at 0x34 on I2C6 (gpc1-3/4, interrupt GPX0(3)): charger with
      extcon from the SM5502's micro-USB connector, regulators (SAFE_LDO left as set, the camera's
      LDO/BUCK unused); its fuel gauge at 0x35 on bit-banged I2C (SDA GPF0(7), SCL GPF1(5)), alert
      GPX2(3). Battery EB-BG800BBE 2100 mAh: 1500 mA, 150 mA termination, 4.375 V (downstream 4.39 V;
      the RT5033 has 25 mV steps). Tested on the host's USB port: USB mode, fast charge, CV 4.375 V,
      the gauge reads 4.37 V / 100 %. A wall charger: detected as DCP (connector type 6), the
      charger in charging mode (up to 1.5 A); back on the PC: SDP (type 5), USB mode. The charge
      current isn't readable (mainline's rt5033-battery has no current). Not yet tested: discharging, the
      fuel gauge's capacity over a cycle (mainline's rt5033-battery reads the chip's SOC directly,
      without downstream's compensation tables), the flash LED (rt5033-led wants a DT node)
- [x] Burn-in protection (device package r105, kernel-mainline subpackage): `kminilte-powerkey`
      (OpenRC, default runlevel): the power key switches the screen off and on, the screen goes off
      5 minutes after it was switched on (TIMEOUT), a 3 s press powers off; touch inhibited while
      dark; logind ignores the key. The EA8061V driver switches the display off (DCS 0x28) while
      the backlight is blanked (bl_power 4): level 0 alone still glows. Works with a DRM master too.
- [x] Touch at boot: S-Boot leaves the TT21000 powered with its application running, so the
      driver's "launch application" timed out (-110) on some boots; without a reset line the driver
      now power cycles the supplies (100 ms) before starting
- [x] Audio playback (r6): WM1811 on I2C1 (0x1a, IRQ GPX1(6), LDO1 GPM0(7)), I2S0 in the Exynos 4
      style AUDSS (0x03830000, PDMA0 12/11/10, pins gpz in a third pin controller at 0x03860000),
      MCLK1 = CLKOUT from XUSBXTI (parent set explicitly), the midas-audio card with downstream's
      routing. Speaker = SPKOUT, earpiece = HPOUT2, headphones = HPOUT1; LINEOUT2 unused.
      Mixer for the speaker: DAC1L/R Mixer AIF1.1, DAC1, SPKL/SPKR DAC1, Speaker Mixer Volume 3;
      headphones: Left/Right Headphone Mux DAC. No alsa-utils on the image: `tools/kminilte-debug/
      alsa.py` (list/set controls, sine through hw:0,0 via libasound and ctypes)
- [x] Audio, part 2 (r7, device package r104):
      - Capture works (hw:0,0). Main mic (bottom): IN2LN against IN2LP, MIXINL +30 dB, left
        channel; sub mic: IN1R, right channel; IN1L/IN2R open without a headset. The boot message
        "dma-names has 'rx' but request failed (-19)" is the playback-only secondary DAI (i2s-sec)
        asking for the primary's RX channel: harmless (Midas has it too).
      - Jack detection: insertion/removal reported (JACKDET), headphones detected. The WM1811 needs
        downstream's `jd_ext_cap` (MICBIAS2 on for mic detection) and `micd_lvl_sel = 0x87`: new DT
        properties `wlf,jd-ext-cap`, `wlf,micd-lvl-sel` (wm8994-core). Headset mic and the 3 buttons
        untested: the only headset at hand has a broken mic contact (open circuit, flat IN1L).
        Downstream classifies 3/4-pole by the SoC ADC (channel 0, zones up to 3150), mainline by the
        codec's mic detection; mainline's button levels: 0x04 media, 0x08 BTN_1 (volume up), 0x10
        BTN_2 (volume down), downstream has 0x08/0x10 the other way round: check with a good headset.
      - 24-bit samples come out garbled (loopback through the UCA222, `tools/kminilte-debug/thd.py`):
        at 256 fs the codec (clock master) makes 51-BCLK frames; at 384 fs the frame is right (48
        BCLKs, I2S BLC 24, BFS 48) but the samples arrive scrambled in a 10-sample pattern. The card
        has its own compatible `samsung,kminilte-audio` and offers S16_LE only (PipeWire chose
        S24_32 before: a ringing tone). 16 bit: THD+N -51 dB at -20 dBFS, the rest is the 1 kHz
        USB ground-loop grid of the recording setup.
      - UCM profile (device package, kernel-mainline subpackage, needs alsa-ucm-conf):
        `conf.d/Galaxy_S5_mini/Galaxy S5 mini.conf` and `Samsung/kminilte/HiFi.conf`, devices
        Speaker, Earpiece, Headphones (JackControl "Headphone Jack"), Mic, Headset (JackControl
        "Headset Mic Jack"). Tested with PipeWire/WirePlumber: the profile follows the jack
        (Headphones when plugged), S16LE, no xruns. For tests over SSH (no UI session):
        the user in group `audio`, `tools/kminilte-debug/pwsession.sh`.
      - Tools: `alsa.py` (list/set, `sine` with S16/S24, `record` with levels per 0.5 s),
        `jackread.py` (EV_SW/EV_KEY of the headset input), `micsweep.sh` (which input carries a mic),
        `thd.py` (host: f0, THD+N, spurs per tone segment of a recording)
- [ ] Audio, next: headset mic and buttons with a working headset, the AUDSS root from the EPLL (now
      fin_pll; fine while the codec is clock master), 24 bit (DMA/FIFO path), voice call routing
- [x] Wi-Fi (r9, firmware package r103, device package r106): BCM4334/3 on SDIO, dw_mmc channel 1
      (0x12520000), 4 bit, 50 MHz (sdr_timing <0 4>, ciu-div 3), pins GPK1 pulled up at drive
      strength 2, WLAN_EN GPF2(4) as mmc-pwrseq-simple reset; brcmfmac (module) with linux-firmware's
      brcmfmac4334-sdio.bin (6.10, 2012) and the board's NVRAM as
      brcmfmac4334-sdio.samsung,kminilte.txt. Samsung's bcmdhd_sta.bin_b2 (6.10.58.116.5) loads and
      scans, but every association ends in status 16 (authentication timeout), on 2.4 and 5 GHz.
      Tested: NetworkManager to a WPA2 AP on 5 GHz, 0 % loss, ~7 ms to the router; over SSH
      3.8 MB/s to the phone, 2.0 MB/s from it (CPU-bound encryption). Open: the MAC address is
      random per boot (the NVRAM has Broadcom's placeholder, downstream reads /efs/wifi/.mac.info),
      no clm_blob, the out-of-band host wake (header GPX0(0) vs. resource EINT16), Bluetooth (UART)
- [x] CPU scaling (r10): 1400 MHz at 1.25 V with the ARM body bias (exynos3470-abb: PMU ABB_ARM
      0x788, X060 from 1400 MHz on, bypass below; downstream's rev2 ASV table, group 5); schedutil
      as the default governor (ondemand switched ~70000 times, each switch ~0.2 ms, and gave MDT
      xruns). Two minutes of all cores at 1400 MHz: 62 C. The memory runs at 400 MHz, the 3470's
      top MIF level (downstream bus_mif LV_0): nothing to gain; the DREX is secure (TrustZone): a
      read of 0x10600000 hangs the phone.
- [x] MicroDexed-touch (r104) measured as on the S3 (zynthian-stuff results/2026-11-27-s3-mdt-
      performance.md, the user's performance, sequencer stopped, play_k.py), 2 audio threads,
      1400 MHz, schedutil, B/Q: quantum 960: idle 0.21, K=1 0.39, K=4 0.47, K=8 0.60, K=15 0.81
      (ERR +1); quantum 480: 0.38/0.41/0.50/0.56, K=15 0.88 (ERR +47), with 3 threads 0.64 (ERR +3).
      About 15 % behind the S3 (1.19 GHz). Default: 960 frames, 2 threads (3 for heavy ones).
- [x] Panel at boot (r11): the DRM core's backlight enable right after the panel's sent the
      brightness sequence again in video mode; a timed-out DCS write left the DSI stuck (the
      AMOLED fading). DCS from the backlight now only for a change.
- [x] MicroDexed-touch session (device package r108): `kminilte-mdt` (OpenRC, not enabled by
      default): MDT on the display (kmsdrm, rotated 90), PipeWire/WirePlumber (Pro Audio profile,
      fixed quantum JACK_PERIOD, default 960) and pw-jack, MDT's audio threads (MDT_THREADS,
      default 2) over its control port once it answers, the screen and touch on at start; keys
      through `kminilte-mdt-keys` (volume = encoder, home = enter / held: back, volume up + down =
      sequencer). The output (speaker/headphones) follows the jack: `kminilte-audio`. Settings:
      /etc/conf.d/kminilte-mdt. Tested: headphones, 960 frames, 2 threads, mlockall, pattern
      playing at -21 dBFS.
- Test kernels: built with CONFIG_LOCALVERSION_AUTO off and LOCALVERSION=-test (release
  7.3.6-test), so their modules (brcmfmac) are installed once instead of after every commit
  (a new git suffix left Wi-Fi without its module)
- [x] Performance analysis (r12, 2026-11-30), MicroDexed-touch r104 with the user's performance:
      - The bring-up config had lockdep and friends (PROVE_LOCKING, DEBUG_LOCK_ALLOC,
        DEBUG_SPINLOCK, DEBUG_MUTEXES, PROVE_RCU, DEBUG_ATOMIC_SLEEP): ~30 % of MDT's perf samples
        were in the kernel. Without them (r12), B/Q at 960 frames: idle 0.18, K=1 0.32, K=4 0.40,
        K=8 0.58, K=15 0.74 (ERR 0; was 0.81); at 480: 0.29/0.36/0.41/0.54, K=15 0.82 (ERR +1; was
        0.88, ERR +47): the S3's level (0.69/0.81 at K=15). The boot takes 20 s instead of 36.
      - PMU: the A7 PMU node (SPI 18-21): only the cycle counter counts, the event counters stay
        at 0 (the secure firmware). perf record -e cycles works: MDT's top symbols are its synthesis
        (neon_fm_kernel, applyGainThenAdd, the plate reverb, the multiband compressor, Dexed).
      - Memory (tools/kminilte-debug/membench.c, one core): L1 read 4.0 GB/s, L2 3.6 GB/s, DRAM read
        1.43 GB/s, write 3.0 GB/s, copy 1.1-1.25 GB/s, latency 160-187 ns; the L2 is 512 KB. The S3
        Neo (same binary, MDT running): DRAM read 1.68, write 2.54, copy 0.58 GB/s, latency
        152-175 ns, but a 1 MB L2 (19 ns at 512 KB): the remaining gap at K=15.
      - Time (r13): the architected counter runs at 24 MHz in sync, but S-Boot leaves CNTFRQ 0 and
        CNTVOFF random per core (tools/kminilte-debug/archtimer_probe.c): the virtual counter (and
        so the ARM vDSO, which always reads it) is unusable; a first try with it made the time jump
        (RCU stall reports). r13: the timer node with arm,cpu-registers-not-fw-configured (the
        physical counter), the driver disabling the vDSO in that case, clocksource=arch_sys_counter
        on the command line (the MCT keeps the clock events): clock_gettime ~900 -> ~550 ns,
        monotonic across the cores; in MDT's profile exynos4_frc_read is gone.
      - MicroDexed-touch r110 (multicore-plugins: clock reads every 256th spin pass, per-object
        timing every 64th block): K=15 B/Q 0.74 -> 0.67 at 960, 0.82 (+1) -> 0.74 (0) at 480; the
        clock_gettime path ~6.5 -> ~3.3 % (r13: ~2.2 %); MDT's kernel share ~17 -> ~12.5 %. 480
        frames now run clean with 15 instruments: below the S3's numbers.
      - MicroDexed-touch r111 (the serial tail overlapped with the next block's parallel phase, a
        CAS fix in the scheduler): K=15 B/Q at 960 frames 0.68 (2 threads, overlap off) -> 0.53
        (overlap on) -> 0.39 (3 threads); at 480 frames 0.79 (+1) -> 0.58 -> 0.42, all clean. The
        session's defaults since device package r109: JACK_PERIOD 480 (10 ms), MDT_THREADS 3.
- [x] Vibrator and touch keys (r14, device package r110): the vibrator is a DC motor on MOTOR_EN
      GPM3(2) (no PWM on this board): gpio-vibrator, force-feedback rumble. The touch keys (menu,
      back) are an ABOV controller at 0x20 on bit-banged I2C (SDA GPM3(0), SCL GPM2(4)), interrupt
      GPX0(5) with the pull-up (open drain: without it only the power-on interrupt arrives), power
      TOUCH_KEY_EN GPF0(6), LEDs on LDO33 (dimmed through the voltage), I/O LDO35: mainline's
      tm2-touchkey, midas variant (the ABOV speaks the S III's protocol). The MDT key relay uses
      menu (S1 / held: sequencer) and back; kminilte-powerkey inhibits the keys and switches their
      LEDs off with the screen. The phone has no notification LED; the RT5033's flash (torch) has
      no mainline driver. Test: tools/kminilte-debug/kbtest.py (rumble, LEDs, key events).
- [x] Sensors (r15): I2C7 (0x138d0000, gpd0-2/3): MPU-6515 accel/gyro at 0x68 (interrupt GPX3(0),
      inv_mpu6050), Alps HSCDTD008A magnetometer at 0x0c (ak8974); bit-banged I2C GPF2(1)/(2):
      CM36686 light/proximity at 0x60 (interrupt GPX2(7), IR LED on LDO34; vcnl4000 driver,
      "capella,cm36686"); supplies LDO35 2.8 V and the 1.8 V rail. Mount matrices from downstream
      (accel: diag(-1, 1, -1), magn: (0 -1 0; 1 0 0; 0 0 1)); checked: +9.8 m/s2 on z face up, x on
      the left edge, y upright; proximity 3.6 -> ~300 covered. Not checked: the magnetometer's
      and gyroscope's signs (needs a rotation test). No driver: ADPD142 heart rate (0x64, same
      bus). Live view: tools/kminilte-debug/sensorwatch.py.
- [x] Hall sensor (r16, device package r111): GPX0(2), no pull, low with a magnet: gpio-keys SW_LID,
      wakeup source; logind ignores the lid switch (no suspend). The spot is small: a loose magnet
      has to be moved around until the line toggles.
- [x] Standby (s2idle, device package r112): /sys/power/mem_sleep only offers s2idle (no Exynos 3470
      entry in mach-exynos/suspend.c, no PMU sleep table). kminilte-powerkey: power held >= 3 s =
      screen off and s2idle, a press wakes with the screen on (the wake press itself is ignored),
      >= 8 s = power off. Tested: suspend/resume of all drivers (152 devices), Wi-Fi reconnects,
      the display comes back by itself. USB networking (SSH) and audio stop while suspended.
      Display (r17): restoring the pipeline after s2idle (drm_mode_config_helper_resume) was
      unreliable: intermittently dark although FIMD scanned out, the DSIM registers matched a
      working state and the panel took its commands; a display off/on after such a resume left it
      dark until the next boot (pm_test=devices/platform didn't break it, only the real sleep).
      Since r17 exynos-drm and samsung-dsim keep the pipeline over s2idle (the panel goes dark
      through the backlight before); tested: four cycles in a row, the screen back each time. Deep sleep (SoC sleep mode) would need the
      suspend.c entry, a PMU sleep table from downstream's pmu-exynos3470.c, the secure
      monitor's SMC_CMD_SLEEP, wakeup routing and the 3470 CMU save/restore. Test scripts:
      tools/kminilte-debug/s2test.sh (pm_test), s2real.sh, dispregs.sh.
- [ ] RTC (S2MPU01A): the clock starts at 1970 on every boot; files installed by hand then carry
      1970 and OpenRC's deptree (dated from the image build) ignores new init scripts: touch them
- [ ] eMMC HS200 (needs the switchable 1.8 V I/O supply: PMIC)
- [x] GPU (r4): Mali-400 MP4 with lima (the 3250's node, G3D power domain), fixed 266 MHz; kmscube
      (Mesa 26.3.1 GLES 2.0) at 60 frames/s. Test service: `tools/kminilte-debug/kmscube.initd`
      as `/etc/init.d/kmscube` (`rc-service kmscube start|stop`; kmscube needs a stdin that never
      delivers; stop it again: a static white background on the AMOLED)
- [ ] GPU, next: devfreq (downstream: 266-533 MHz, 850-1000 mV at ASV group 5; vdd_g3d BUCK4)
- [ ] Clean-up: the bring-up debug code behind its option, nf_tables and zram in the config, the
      CPU power register writes the 3250 driver does (exynos3_core_down_clock) checked for the 3470

## The host

The phone's USB interface on the host is named after the USB port (as for the S III Neo, see
docs/samsung-s3ve3g.md "Network over USB"). A udev rule can name it `s5mini`
(`ATTRS{manufacturer}=="SAMSUNG", ATTRS{product}=="SAMSUNG_Android"`: the downstream Android gadget's
serial is the placeholder `0123456789ABCDEF`).
