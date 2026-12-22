#!/usr/bin/python3
# Find which SoC GPIO a board pad is wired to, without driving anything: switch the internal
# pull-up/pull-down of unused TLMM pins (MSM8226) and measure the pad with a multimeter.
# Usage: s3ve3g-pullscan.py save | up | down | bit K (pins with bit K set: up, others down) | one N | restore
import ctypes, mmap, os, sys, json
TLMM, SAVE = 0xfd510000, "/run/pullscan.json"
# unclaimed (debugfs pinmux-pins), function 0 (GPIO), excluding the debug UART (8, 9) and the SD slot's CD (38)
PINS = [0,1,2,3,10,11,12,13,14,15,20,21,22,24,26,27,28,29,30,32,34,35,36,37,39,45,46,47,48,51,53,54,55,
        57,58,59,60,61,62,63,74,75,76,77,78,79,80,81,82,83,84,85,86,87,88,89,90,91,92,93,94,95,96,97,
        98,99,100,101,102,103,104,105,109,112,113,115,116]
fd = os.open("/dev/mem", os.O_RDWR | os.O_SYNC); m = mmap.mmap(fd, 0x2000, offset=TLMM)
# 32-bit accesses only (byte-wise copies fault on the TLMM registers)
reg = lambda n: ctypes.c_uint32.from_buffer(m, 0x1000 + 0x10 * n)
cfg = lambda n: reg(n).value
# only plain GPIO inputs: pins the bootloader left as outputs (OE set) stay untouched
PINS = [n for n in PINS if not (cfg(n) >> 2) & 0xf and not (cfg(n) >> 9) & 1]
def set_pull(n, up):
    c = cfg(n)
    assert (c >> 2) & 0xf == 0 and not (c >> 9) & 1, f"gpio{n} not a GPIO input (cfg {c:#x})"
    reg(n).value = (c & ~3) | (3 if up else 1)
cmd = sys.argv[1]
if cmd == "save":
    json.dump({n: cfg(n) for n in PINS}, open(SAVE, "w")); print("saved", len(PINS), "pins")
elif cmd == "restore":
    for n, c in json.load(open(SAVE)).items(): reg(int(n)).value = c
    print("restored")
else:
    assert os.path.exists(SAVE), "run save first"
    for n in PINS:
        if cmd == "up": up = True
        elif cmd == "down": up = False
        elif cmd == "bit": up = bool(n >> int(sys.argv[2]) & 1)
        elif cmd == "one": up = n == int(sys.argv[2])
        set_pull(n, up)
    print(cmd, *sys.argv[2:], "done")
