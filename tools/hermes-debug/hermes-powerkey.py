#!/usr/bin/python3
# nura-builds DEBUG (Redmi Note 2 mainline bring-up): the power key (mtk-pmic-keys) reboots,
# warm, so the RAM log survives and holding Volume Up gets to TWRP
import glob, os, struct, subprocess, time
KEY_POWER = 116
for _ in range(60):
    for d in glob.glob('/sys/class/input/event*'):
        try:
            name = open(d + '/device/name').read().strip()
        except OSError:
            continue
        if 'pmic' in name.lower() or 'keys' in name.lower():
            dev = '/dev/input/' + os.path.basename(d)
            break
    else:
        time.sleep(1)
        continue
    break
else:
    raise SystemExit('no PMIC keys input device')
open('/dev/kmsg', 'w').write(f'hermes-powerkey: watching {dev} ({name})\n')
fmt = 'llHHi'
size = struct.calcsize(fmt)
with open(dev, 'rb') as f:
    while True:
        _, _, typ, code, value = struct.unpack(fmt, f.read(size))
        if typ == 1:
            open('/dev/kmsg', 'w').write(f'hermes-powerkey: key {code} value {value}\n')
        if typ == 1 and code == KEY_POWER and value == 1:
            open('/dev/kmsg', 'w').write('hermes-powerkey: power key, reboot\n')
            subprocess.run(['sh', '-c', 'dmesg > /var/log/mainline-dmesg-powerkey.txt; sync'])
            subprocess.run(['reboot'])
