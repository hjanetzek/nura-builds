#!/usr/bin/env python3
# kbtest: rumble (FF_RUMBLE on the gpio-vibrator) for 1 s, the touch key LEDs on, then the touch
# keys' events for SECONDS
import fcntl, os, select, struct, sys, time
def find(name):
    for d in sorted(os.listdir("/sys/class/input")):
        if d.startswith("event"):
            try:
                if open(f"/sys/class/input/{d}/device/name").read().strip() == name:
                    return "/dev/input/" + d
            except OSError:
                pass
secs = float(sys.argv[1]) if len(sys.argv) > 1 else 20
# struct ff_effect (armv7): type u16, id s16, direction u16, trigger (button u16, interval u16),
# replay (length u16, delay u16), padding, union (rumble: strong u16, weak u16; 28 bytes)
FF_RUMBLE, EV_FF = 0x50, 0x15
vib = os.open(find("gpio-vibrator"), os.O_RDWR)
# header 14 bytes, 2 bytes padding (the union is 4-byte aligned), union 28 bytes: 44
eff = bytearray(struct.pack("<HhHHHHH", FF_RUMBLE, -1, 0, 0, 0, 1000, 0) + bytes(2) +
                struct.pack("<HH", 0xffff, 0xffff) + bytes(24))
EVIOCSFF = 0x40000000 | (len(eff) << 16) | (ord('E') << 8) | 0x80
fcntl.ioctl(vib, EVIOCSFF, eff)
eid = struct.unpack_from("<h", eff, 2)[0]
os.write(vib, struct.pack("llHHi", 0, 0, EV_FF, eid, 1))
print("rumble 1 s (effect", eid, ")", flush=True)
open("/sys/class/leds/tm2-touchkey/brightness", "w").write("255")
print("touch key LEDs on", flush=True)
kb = os.open(find("tm2-touchkey"), os.O_RDONLY)
names = {139: "MENU", 158: "BACK"}
end = time.time() + secs
while time.time() < end:
    r, _, _ = select.select([kb], [], [], 0.5)
    if r:
        d = os.read(kb, 16 * 16)
        for i in range(0, len(d), 16):
            _, _, t, c, v = struct.unpack_from("llHHi", d, i)
            if t == 1:
                print(names.get(c, c), "down" if v else "up", flush=True)
open("/sys/class/leds/tm2-touchkey/brightness", "w").write("0")
print("done")
