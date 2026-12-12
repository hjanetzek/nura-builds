#!/usr/bin/env python3
# Logs a JACK server's xruns with a timestamp (its xrun callback) and its DSP load once a second,
# for matching against test windows (e.g. MDT's dexed_poly.py), where pw-top isn't available
# (pure jack2; docs/odroid-n2-netjack2.md). Lines: "<unix time> xrun <delay us>" and
# "<unix time> load <percent>". Usage: jack-xrun-log.py [SECONDS]  (on a NetJACK2 slave:
# LD_LIBRARY_PATH to jack2's libjack.so.0)
import ctypes.util, sys, time
ctypes.util.find_library = lambda name: "libjack.so.0" if name == "jack" else None
import jack
secs = float(sys.argv[1]) if len(sys.argv) > 1 else 3600
c = jack.Client("xrunlog", no_start_server=True)
@c.set_xrun_callback
def xrun(delay):
    print(f"{time.time():.3f} xrun {delay:.0f}", flush=True)
with c:
    t0 = time.time()
    while time.time() - t0 < secs:
        time.sleep(1)
        print(f"{time.time():.3f} load {c.cpu_load():.1f}", flush=True)
