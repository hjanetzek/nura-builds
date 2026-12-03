#!/usr/bin/env python3
"""Samsung Galaxy S5 mini (docs/samsung-kminilte.md): TWRP's ramdisk and command line with another boot image's kernel (Android boot image header v0, no dt).
Usage: repack.py twrp.img boot.img out.img"""
import hashlib, struct, sys
HDR = "<8s10I16s512s32s1024s"
def pad(b, p): return b + b"\0" * (-len(b) % p)
def read(path):
    d = open(path, "rb").read()
    f = struct.unpack_from(HDR, d)
    assert f[0] == b"ANDROID!", path
    ksz, ka, rsz, ra, ssz, sa, ta, page, dtsz, _ = f[1:11]
    o = page
    k = d[o:o + ksz]; o += -(-ksz // page) * page
    r = d[o:o + rsz]; o += -(-rsz // page) * page
    s = d[o:o + ssz]; o += -(-ssz // page) * page
    return dict(ka=ka, ra=ra, sa=sa, ta=ta, page=page, dtsz=dtsz, name=f[11], cmd=f[12], extra=f[14], k=k, r=r, s=s)
t, b = read(sys.argv[1]), read(sys.argv[2])
assert t["dtsz"] == 0 and b["dtsz"] == 0
k, r, page = b["k"], t["r"], t["page"]
sha = hashlib.sha1()
for blob in (k, r, b""):
    sha.update(blob); sha.update(struct.pack("<I", len(blob)))
hdr = struct.pack(HDR, b"ANDROID!", len(k), t["ka"], len(r), t["ra"], 0, t["sa"], t["ta"], page, 0, 0,
                  t["name"], t["cmd"], sha.digest().ljust(32, b"\0"), t["extra"])
out = pad(hdr, page) + pad(k, page) + pad(r, page)
open(sys.argv[3], "wb").write(out)
print(f"{sys.argv[3]}: {len(out)} bytes, kernel {len(k)} (from {sys.argv[2]}), ramdisk {len(r)} (TWRP), cmdline {t['cmd'].rstrip(bytes(1))!r}")
