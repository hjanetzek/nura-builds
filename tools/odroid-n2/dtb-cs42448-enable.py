#!/usr/bin/env python3
# Step 4 of docs/odroid-n2-cs42448.md, on the device: the dtb of linux-postmarketos-amlogic-rt r2
# (0100 patch) with the CS42448 in use: its node (cirrus,cs42448 @ 0x48 on i2c2) "okay" and the
# only codec of dai-link-6 (TDM-B on the header) instead of the stand-in codecs.
# Usage: dtb-cs42448-enable.py IN.dts OUT.dts (a dts decompiled from /boot/meson-g12b-odroid-n2.dtb)
import re, sys
src = open(sys.argv[1]).read()
used = {int(x, 16) for x in re.findall(r"phandle = <(0x[0-9a-f]+)>;", src)}
m = re.search(r"(\n\t+audio-codec@48 \{\n\t+compatible = \"cirrus,cs42448\";\n(?:\t+[^\n]*\n)*?)(\t+)status = \"disabled\";\n", src)
assert m, "cs42448 node"
node = m.group(1)
e = re.search(r"phandle = <(0x[0-9a-f]+)>;", node)
ph = int(e.group(1), 16) if e else max(used) + 1
new = node + m.group(2) + "status = \"okay\";\n" + ("" if e else m.group(2) + f"phandle = <{ph:#x}>;\n")
src = src[:m.start()] + new + src[m.end():]
d = re.search(r"(\n\t\tdai-link-6 \{\n(?:\t\t\t[^\n]*\n)*?\t\t\tdai-format = \"dsp_a\";\n(?:\t\t\t[^\n]*\n)*?\t\t\tmclk-fs = <0x200>;\n)((?:.|\n)*?)(\n\t\t\};\n)", src)
assert d, "dai-link-6 (dsp_a, mclk-fs 512)"
codecs = f"\n\t\t\tcodec-0 {{\n\t\t\t\tsound-dai = <{ph:#x}>;\n\t\t\t}};"
src = src[:d.start(2)] + codecs + src[d.end(2):]
open(sys.argv[2], "w").write(src)
print(f"cs42448 phandle {ph:#x}")
