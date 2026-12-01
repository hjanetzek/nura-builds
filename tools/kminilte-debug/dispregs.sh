#!/bin/sh
# dispregs: FIMD (0x11c00000) and DSIM (0x11c80000) registers, one line each
f=$(/tmp/memdump 0x11c00000 0x40 | od -An -tx4 | tr -s ' \n' ' ')
d=$(/tmp/memdump 0x11c80000 0x40 | od -An -tx4 | tr -s ' \n' ' ')
echo "FIMD 00-3c:$f"
echo "DSIM 00-3c:$d"
