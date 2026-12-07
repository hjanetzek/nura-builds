#!/bin/sh
# Redmi Note 2 (hermes) mainline bring-up loop, with TWRP in recovery (r5's kernel, which keeps
# 0xbd900000-0xbd9fffff reserved) and mainline in boot:
#
#   tools/hermes-mainline.sh image N   boot-mainline-N.img from the kernel build (boot shim + Image +
#                                      the hermes DTB; LK gets only bootopt=, the kernel has its
#                                      command line built in: CMDLINE_FORCE)
#   tools/hermes-mainline.sh flash N   write it to boot from TWRP (adb), check, reboot
#   tools/hermes-mainline.sh read N    wait for TWRP, read 0xbd900000 + 1 MiB: earlycon=ramcon's page
#                                      and the ramoops zones -> ramlog-N.bin, mainline-N-*.txt
#
# The log survives warm resets only (watchdog, panic=N; the kernel's hermes_panic_after=<s>
# panics on purpose): forcing a reset with the keys is cold and loses the RAM. LK's fastboot mode
# overwrites the top pages below the framebuffer (0xbd9f0000 on).
set -e
KB=${KB:-$HOME/bastel/github/linux-mt6795-out}
OUT=${OUT:-$HOME/bastel/github/nura-builds/out/hermes/mainline}
TEMPLATE=${TEMPLATE:-$(dirname "$0")/../out/hermes/images/boot.img}
N=$2
case "$1" in
image)
	"$(dirname "$0")/hermes-bootshim/hermes-bootshim.sh" "$KB/arch/arm64/boot/Image" "$OUT/Image-shim$N" >/dev/null
	gzip -9 -n -c "$OUT/Image-shim$N" | cat - "$KB/arch/arm64/boot/dts/mediatek/mt6795-xiaomi-hermes.dtb" > "$OUT/Image-shim$N.gz-dtb"
	python3 - "$TEMPLATE" "$OUT/Image-shim$N.gz-dtb" "$OUT/boot-mainline-$N.img" <<'PY'
import struct, sys, zlib
src, kp, out = sys.argv[1:]
d = open(src, 'rb').read(); ks, ka, rs, ra, ss, sa, ta, ps = struct.unpack('<8I', d[8:40])
pad = lambda b: b + b'\0' * ((-len(b)) % ps)
rd = d[ps + (ks + ps - 1) // ps * ps:][:rs]; k = open(kp, 'rb').read()
z = zlib.decompressobj(16 + zlib.MAX_WBITS); img = z.decompress(k); tail = z.unused_data
assert tail[:4].hex() == 'd00dfeed' and img[0x1000:0x1002] == b'MZ'
hdr = bytearray(d[:ps]); struct.pack_into('<I', hdr, 8, len(k))
cmd = b'bootopt=64S3,32N2,64N2'
hdr[64:576] = cmd + b'\0' * (512 - len(cmd)); hdr[576:608] = b'\0' * 32
o = bytes(hdr) + pad(k) + pad(rd); open(out, 'wb').write(o); print(out, len(o))
PY
	;;
flash)
	adb push -q "$OUT/boot-mainline-$N.img" /tmp/b.img
	adb shell 'dd if=/tmp/b.img of=/dev/block/mmcblk0p7 bs=1048576 2>/dev/null; sync; [ "$(head -c $(stat -c %s /tmp/b.img) /dev/block/mmcblk0p7 | md5sum | cut -c1-32)" = "$(md5sum /tmp/b.img | cut -c1-32)" ] && echo boot MD5-OK && reboot'
	date +%T
	;;
read)
	until adb devices 2>/dev/null | grep -q 'recovery$'; do sleep 1; done
	date +%T
	adb shell 'dd if=/dev/mem bs=4096 skip=$((0xbd900)) count=256 2>/dev/null' > "$OUT/ramlog-$N.bin"
	python3 - "$OUT/ramlog-$N.bin" "$OUT/mainline-$N" <<'PY'
import struct, sys, re
d = open(sys.argv[1], 'rb').read(); base = sys.argv[2]
for i, m in enumerate(re.finditer(b'DBGC', d)):
    o = m.start(); start, size = struct.unpack('<II', d[o+4:o+12])
    if not size: continue
    name = 'ramcon' if o == 0 else f'zone-{0xbd900000 + o:x}'
    data = d[o+12:o+12+size]
    if o == 0 and size == 4084: data = data[start:] + data[:start]
    open(f'{base}-{name}.txt', 'wb').write(data); print(f'{base}-{name}.txt', size)
PY
	;;
*)
	sed -n 2,16p "$0"; exit 1;;
esac
