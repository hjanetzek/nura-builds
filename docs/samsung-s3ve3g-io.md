# Galaxy S III Neo (s3ve3g): I/O beyond the stock features

Ways to get signals in and out of the S III Neo, beyond its stock features (clock sync, gates, MIDI), and what we found out
(2026-12-10/11). Kernel 7.3.6 (fork branch `linux-samsung-s3ve3g-7.3.6`), main page:
[samsung-s3ve3g.md](samsung-s3ve3g.md).

Source for the board: the Samsung service manual `SM-i9301i-TSHOO_6.pdf` (troubleshooting
flowcharts with schematic excerpts, no full schematic and no GPIO table), kept locally in
`out/s3ve3g/Samsung i9301i_sch_sm_Vietmobile/`. It matches our phone:
- **Board:** the shared I9300I (dual SIM) / I9301I board. The board print reads "I9300I_SWA/I9301I 2014.01.23".
- **Chips:** MSM8226, PM8226 and the WCD9306 codec.
- **Page numbers:** "p" below means the PDF page.

## microSD slot (sdhc_2, mmc1)

**Pins:** the slot's CLK/CMD/DATA are dedicated SDC pads (TLMM pins 120–122, `sdc2_*`). The pin
controller only sets their pull and drive strength: no GPIO mode, no other function. The SD controller has no SPI mode and
no bit-bang mode either. The only real GPIO on the slot is its card detect, **GPIO 38** (active low,
the slot's switch).

**Card supply fix:** `pm8226_l18` (vmmc) needs `regulator-allow-set-load`. Without it,
sdhci-msm's load request has no effect and the RPM keeps the LDO in low-power mode ("idle" in
`regulator_summary`). The effect:
- **Real SD card:** detected as SDR104, the partition table is read, then about 20 s later every read
  fails ("recovery failed", tuning -5).
- **SDIO expander:** it didn't answer at all.

With the fix: SDR104 at 200 MHz, 51 MB/s direct reads. Kernel commit "ARM: dts: qcom:
msm8226-samsung-s3ve3g: let sdhci-msm set the SD card supply's load" (local, 2026-12-10).

### The Pico SDIO expander in the slot

The pico-sd-expander project: a Raspberry Pi Pico 2 as an SDIO card (vendor 0x4D44, device 0x5845) with
a kernel driver (`sdio_expander.ko`, /dev/expanderN, ALSA rawmidi). It ran on the phone on 2026-12-10:
- **Test DT (not for commit):** `broken-cd` (polling: the Pico has no card detect switch, and soldering to
  GPIO 38 was postponed) and `max-frequency = <20000000>` (jumper wires).
- **OCR:** the Pico has to advertise OCR 0xFF8000 (2.7–3.6 V). The slot's vmmc is fixed at 2.95 V
  (`Vdd 17`), and a card claiming only 3.2–3.4 V is rejected with "error -22 whilst initialising SDIO card".
- **Result:** "new SDIO card", 4-bit at 20 MHz.
  - `sdio_expander_test`: all ok (CMD53 4 KiB in about 0.5–0.7 ms, IRQ latency 38–66 µs, the card's clock in
    step with the host's).
  - `sdio_expander`: /dev/expander0, ALSA card "Expander" with `midiC1D0`.
- **Modules:** built out of tree against the kernel build dir (clang, `W=1`, no source changes):
  `make -C <O> ARCH=arm LLVM=1 LOCALVERSION= M=<driver dir> EXP_PROTOCOL=<protocol dir> modules`.

## The second SIM's pads (SIM601)

The single-SIM I9301I has the second SIM holder's footprint unpopulated: 6 small pads plus 4 large
anchor pads, next to the microSD/SIM holder. Service manual p24:

| Pad | Net |
|---|---|
| C1 | `VDD_UIM2_3.0V` |
| C2 | `UIM2_RESET` |
| C3 | `UIM2_CLK` |
| C7 | `UIM2_DATA` (pull-up R634 to `VDD_UIM2_3.0V`) |
| C5, G1–G4 | ground |
| C6 | not connected |

- **Straight to the SoC:** each line has only a capacitor to ground (C643, C646, C647, C648). There is no switch,
  level shifter or ESD part, so the lines go straight to the SoC's UIM2 pins.
- **Possibly unpopulated:** on single-SIM phones R634 and C647 may be missing (p23 lists them as check points).
- **SIM1 (p22, p24):** SIM600, combined with the microSD slot. `UIM1_RESET/CLK/DATA`, VCC from
  `VDD_UIM1_3.0V` (R622) or `VDD_UIM1_NFC_2.8V` (R623), `NFC_SWP` on C6.

**Which GPIOs?** Not yet known (the manual names only UIM2_*).
- **Ruled out by measuring:** all 65 unused TLMM pins that are plain inputs, switched to pull-up
  (`tools/s3ve3g-pullscan.py`). All 6 pads stayed at 0 V.
- **Candidates:** the pins the bootloader leaves as low outputs, **53–55 and 57–59** (UIM1 and UIM2?),
  and 14, 15, 35–37, 105.
- **Supply:** the UIM pads are probably in their own power domain, fed by the SIM supply. That would
  explain the 0 V. PM8226 **L11 and L13** are the LDOs that appear in neither the downstream AP
  regulator list nor ours, so they are the modem's: presumably VDD_UIM1 and VDD_UIM2.
- **Next test (2026-12-11):** a DT with L11 and L13 at 1.8 V always-on, measure C1. Then drive 57–59 (or 53–55) high
  one at a time and measure C2, C3 and C7.

If they are usable: 3 GPIOs at 1.8 V, for clock in/out with kernel timestamps (gpio-cdev line
events, about 10–100 µs jitter). They need a level shifter or transistor for 5 V devices.

### tools/s3ve3g-pullscan.py

Finds which GPIO a pad is wired to, without driving anything. It switches only the internal pulls of the
unused TLMM pins through /dev/mem (32-bit accesses only: Python's byte-wise mmap copies fault with
SIGBUS on the TLMM registers):

```sh
sudo s3ve3g-pullscan.py save       # first: the current settings to /run/pullscan.json
sudo s3ve3g-pullscan.py up         # all pull-up (or: down)
sudo s3ve3g-pullscan.py bit K      # pins with bit K of their number pull-up, the others pull-down
sudo s3ve3g-pullscan.py one N      # only pin N pull-up
sudo s3ve3g-pullscan.py restore
```

Measure with a multimeter (DC volts against ground). A pad that follows the pulls is wired to one of the pins, and 7
`bit` steps give the pin number. libgpiod (`gpioget -b`, `gpiomon -b`) did not change the bias on
this kernel. The kernel's `debugfs/gpio` shows the result.

## Audio outputs and the headset jack (service manual p10, p15)

**WCD9306 outputs** (the codec has independent RX paths over SLIMbus; today only SLIMBUS_0_RX
with 2 channels is set up):

| Output | Path | Notes |
|---|---|---|
| Headphones | `HPH_L`/`HPH_R`/`HPH_REF` → ferrites → `EARSPK_L/R` → sub-board HDC500 | **DC-coupled**: no series capacitors, ground-referenced (charge pump `NCP_VNEG`). So CV and gates can be output, about ±1 V. |
| Speaker | `SPKR_DRVP/M` → `SPK_OUT_P/N` | The codec's own driver, no external amplifier. A separate path, so a sync out without giving up headphone stereo. |
| Earpiece | `EAROP/EAROM` → `RCV_P/N` | Another separate path. |
| LINE_OUT1/2 | → `VPS_L`/`VPS_R` | Off the page; where they go is unknown. |

**Mics:**
- MIC1: the main mic (`MAIN_MIC_P/M`, `VDD_MIC_BIAS1_1.8V`).
- MIC2: the headset mic (`EAR_MIC_P/M`, from `EAR_MIC_3.5_P`).
- MIC3–5, `MBHC_HSDET` and MIC_BIAS3: not connected.

**Headset jack (CTIA):**
- **Buttons:** read through the ADC net `EAR_ADC_3.5` (divider R513–R515 from `VDD_MIC_BIAS2_2.8V`).
- **Jack detect:** `EAR_DETECT_EARLEFT` (pull-up to L6 1.8 V), GPIO 69 in our DT.

**Clock sync ideas:**
- **In:** on the headset mic contact, through a divider. AC coupling doesn't matter for pulse edges, and
  detection is sample-accurate in the audio callback.
- **Out:** on the speaker or earpiece path (keeps headphone stereo), or one headphone channel (mono plus
  sync, like the Pocket Operators).
- **Codec channels:** a third and fourth channel need more SLIMbus RX channels or a second backend in the
  DT and machine driver.
- **Not tested yet:** whether the headset mic records on mainline.

## Test points (service manual)

None for JTAG or UART. The debug UART is blsp1_uart3 (GPIO 8/9); Samsung routes it through the USB
socket with a JIG resistor. Named test points:
- **SLIMbus and codec:** `TP_SLIMBUS_CLK`, `TP_SLIMBUS_DATA`, `TP_CODEC_RST`, `TP_CODEC_INT` (p15).
- **Wi-Fi/Bluetooth, near the WCN3660 (p45–48):** TP205 `BT_SSBI`, TP206 `WLAN_SET`, TP207 `BT_DATA`, TP208 `BT_CTL`, TP210
  `WLAN_DATA0`, TP212 `WLAN_CLK`. TP209/TP211 unnamed.
- **Other:** TP500 `VIB_PWM` (p20); NFC TP203/TP204/`TP_NFC_CLK_I` (p51); `TP PS_HOLD` (p4).

## A second phone (s3neo2, 2026-12-10)

A second S III Neo serves as the reference for the SD slot:
- **Recovery:** TWRP 3.7.0 in RECOVERY. heimdall's session hangs after `print-pit --no-reboot`, so re-enter download mode
  and flash in one call.
- **Install:** pmOS from TWRP.
  - The image is pmbootstrap's (an Android sparse image, so `simg2img` first).
  - Write it to USERDATA (mmcblk0p26) and the boot image to BOOT (mmcblk0p14).
  - **Not with `adb exec-in dd`:** it silently dropped the image's last ~50 KB. Instead, `adb push` 64 MB
    chunks to /tmp, `dd seek=` on the phone, and compare checksums per chunk.
- **Stock backup:** EFS, modemst1/2, fsg, backup and boot in `out/s3ve3g/second-phone-stock-20261210/`.
- **USB network:** the same address and fixed MAC as the first phone (172.16.43.1), so only one of the two
  on USB at a time.
