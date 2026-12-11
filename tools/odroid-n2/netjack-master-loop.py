#!/usr/bin/env python3
# On the NetJACK2 master (the N2): loop a slave's channel back to it and also to a CS42448 output,
# by port connections only (docs/odroid-n2-cs42448.md). Usage: netjack-master-loop.py [OUTPUT]
import sys, jack
out = sys.argv[1] if len(sys.argv) > 1 else "system:playback_7"
c = jack.Client("loopcfg", no_start_server=True)
fr = [p.name for p in c.get_ports(name_pattern="from_slave_1$")]
to = [p.name for p in c.get_ports(name_pattern="to_slave_1$")]
assert len(fr) == 1 and len(to) == 1, (fr, to)
for dst in (to[0], out):
    try: c.connect(fr[0], dst)
    except jack.JackErrorCode: pass
print(fr[0], "->", to[0], "+", out)
c.close()
