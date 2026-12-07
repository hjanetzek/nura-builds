import mmap, os, struct, sys
# usage: regdump.py BASE LEN [BASE LEN ...]  (hex), 32-bit reads through /dev/mem mmap
fd = os.open('/dev/mem', os.O_RDONLY | os.O_SYNC)
a = sys.argv[1:]
for base, n in zip(a[::2], a[1::2]):
    base, n = int(base, 16), int(n, 16)
    page = base & ~0xfff
    m = mmap.mmap(fd, ((base - page + n + 0xfff) // 0x1000) * 0x1000, mmap.MAP_SHARED, mmap.PROT_READ, offset=page)
    for o in range(0, n, 4):
        v = struct.unpack('<I', m[base - page + o:base - page + o + 4])[0]
        print('%08x %08x' % (base + o, v))
    m.close()
