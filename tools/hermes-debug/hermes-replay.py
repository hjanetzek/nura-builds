#!/usr/bin/python3
# nura-builds DEBUG (Redmi Note 2 mainline bring-up): replays register writes from
# /etc/hermes-mainline-replay, one step per line: "delay_s address value [comment]" (hex,
# 32-bit writes through /dev/mem), each step logged to the kernel log
import mmap, os, struct, sys, time
fd = os.open('/dev/mem', os.O_RDWR | os.O_SYNC)
def log(s):
    open('/dev/kmsg', 'w').write('hermes-replay: ' + s + '\n')
for line in open('/etc/hermes-mainline-replay'):
    f = line.split('#')[0].split()
    if len(f) < 3:
        continue
    delay, addr, val = float(f[0]), int(f[1], 16), int(f[2], 16)
    time.sleep(delay)
    page = addr & ~0xfff
    m = mmap.mmap(fd, 0x1000, mmap.MAP_SHARED, mmap.PROT_READ | mmap.PROT_WRITE, offset=page)
    o = addr - page
    old = struct.unpack('<I', m[o:o + 4])[0]
    m[o:o + 4] = struct.pack('<I', val)
    new = struct.unpack('<I', m[o:o + 4])[0]
    m.close()
    log('%s: %08x <- %08x (was %08x, now %08x)' % (line.split('#', 1)[1].strip() if '#' in line else '', addr, val, old, new))
    time.sleep(0.5)
    w = []
    for wa in (0x11280710, 0x11280718, 0x1127340c):	# IP_PW_STS1, OTG_STS, DEVICE_CONTROL
        m = mmap.mmap(fd, 0x1000, mmap.MAP_SHARED, mmap.PROT_READ, offset=wa & ~0xfff)
        w.append('%08x=%08x' % (wa, struct.unpack('<I', m[wa & 0xfff:(wa & 0xfff) + 4])[0]))
        m.close()
    log('  watch ' + ' '.join(w))
log('done')
