#!/usr/bin/env python3
# NetJACK2 check between the ODROID N2 (jackd -d alsa on the CS42448, netmanager) and a NetJACK2
# slave (a phone; docs/odroid-n2-cs42448.md). Runs on the slave: sends a sample counter (float,
# exact up to 2^24) on its JACK output to the master and reads it back on its input, which the
# master loops back (its from_slave_N -> to_slave_N, by port connections only). Per block: the
# round trip in frames (counter now - counter returned) and gaps in the returned sequence (lost or
# late packets show as jumps). Prints a summary every REPORT seconds and at the end.
# Usage: netjack-counter.py SECONDS [REPORT]   (libjack from LD_LIBRARY_PATH: libjack.so.0)
import ctypes.util, sys, threading, time
ctypes.util.find_library = lambda name: "libjack.so.0" if name == "jack" else None
import jack, numpy as np
secs = float(sys.argv[1]) if len(sys.argv) > 1 else 60
report = float(sys.argv[2]) if len(sys.argv) > 2 else 60
M = 1 << 24
c = jack.Client("counter")
out = c.outports.register("out"); inp = c.inports.register("in")
st = {"n": 0, "blocks": 0, "gaps": 0, "gap_frames": 0, "rt_min": None, "rt_max": None, "rt_last": None,
      "last_in": None, "zero_blocks": 0, "xruns": 0}
rts = []
lock = threading.Lock()
@c.set_process_callback
def process(frames):
    n = st["n"]
    out.get_array()[:] = (np.arange(n, n + frames) % M).astype(np.float32)
    x = inp.get_array()
    st["n"] = n + frames; st["blocks"] += 1
    if not x.any():
        st["zero_blocks"] += 1; st["last_in"] = None; return
    v = x.astype(np.int64)
    if st["last_in"] is not None:
        exp = (st["last_in"] + 1) % M
        if v[0] != exp: st["gaps"] += 1; st["gap_frames"] += int((v[0] - exp) % M)
    d = np.diff(v) % M
    bad = int(np.count_nonzero(d != 1))
    if bad: st["gaps"] += bad
    st["last_in"] = int(v[-1])
    rt = int((n - v[0]) % M)
    st["rt_last"] = rt
    if st["rt_min"] is None or rt < st["rt_min"]: st["rt_min"] = rt
    if st["rt_max"] is None or rt > st["rt_max"]: st["rt_max"] = rt
@c.set_xrun_callback
def xrun(delay):
    st["xruns"] += 1
with c:
    fs = c.samplerate; bs = c.blocksize
    c.connect(out, "system:playback_1"); c.connect("system:capture_1", inp)
    print(f"client counter: {fs} Hz, {bs} frames ({bs / fs * 1000:.2f} ms), out -> system:playback_1, "
          f"system:capture_1 -> in; the master loops from_slave_1 -> to_slave_1", flush=True)
    t0 = time.time(); nxt = t0 + report
    while time.time() - t0 < secs:
        time.sleep(0.2)
        if time.time() >= nxt or time.time() - t0 >= secs:
            nxt += report
            rt = st["rt_last"]
            print(f"{time.time() - t0:7.0f} s: blocks {st['blocks']}, no-signal blocks {st['zero_blocks']}, "
                  f"gaps {st['gaps']} ({st['gap_frames']} frames), round trip now {rt} frames"
                  + (f" ({rt / fs * 1000:.2f} ms)" if rt is not None else "")
                  + f", min {st['rt_min']} max {st['rt_max']}, client xruns {st['xruns']}", flush=True)
