#!/usr/bin/env python3
# Round-trip latency through JACK ports (docs/odroid-n2-cs42448.md): sends a short click (-6 dBFS,
# 8 samples) every half second on OUT and finds it on IN (first sample above THRESHOLD after the
# click); prints each delay in frames and ms, and min/median/max. For an analog loop (a cable from
# a CS42448 output to an input) or through a NetJACK2 slave. Runs as a JACK client of the server
# it is started against (on a slave: LD_LIBRARY_PATH to jack2's libjack.so.0).
# Usage: jack-impulse-delay.py OUT_PORT IN_PORT [COUNT] [THRESHOLD]
import ctypes.util, sys, time
ctypes.util.find_library = lambda name: "libjack.so.0" if name == "jack" else None
import jack, numpy as np
dst, src = sys.argv[1], sys.argv[2]
count = int(sys.argv[3]) if len(sys.argv) > 3 else 20
thr = float(sys.argv[4]) if len(sys.argv) > 4 else 0.05
c = jack.Client("impulse", no_start_server=True)
out = c.outports.register("out"); inp = c.inports.register("in")
st = {"n": 0, "next": 0, "sent": None, "res": []}
@c.set_process_callback
def process(frames):
    n = st["n"]; o = out.get_array(); o[:] = 0
    fs = c.samplerate
    if st["sent"] is None and n <= st["next"] < n + frames:
        i = st["next"] - n; k = min(8, frames - i); o[i:i + k] = 0.5
        st["sent"] = st["next"]
    if st["sent"] is not None:
        x = inp.get_array(); hit = np.flatnonzero(np.abs(x) > thr)
        if len(hit) and n + hit[0] > st["sent"]:
            st["res"].append(n + int(hit[0]) - st["sent"]); st["sent"] = None
            st["next"] = n + frames + fs // 2
        elif n - st["sent"] > fs:  # lost: nothing within 1 s
            st["res"].append(None); st["sent"] = None; st["next"] = n + frames + fs // 2
    st["n"] = n + frames
with c:
    c.connect(out, dst); c.connect(src, inp)
    fs = c.samplerate
    print(f"{fs} Hz, {c.blocksize} frames; {out.name} -> {dst}, {src} -> {inp.name}", flush=True)
    t0 = time.time()
    while len(st["res"]) < count and time.time() - t0 < count + 10:
        time.sleep(0.1)
r = [x for x in st["res"] if x is not None]
print("delays (frames):", st["res"])
if r:
    print(f"min {min(r)} ({min(r) / fs * 1000:.2f} ms), median {int(np.median(r))} "
          f"({np.median(r) / fs * 1000:.2f} ms), max {max(r)} ({max(r) / fs * 1000:.2f} ms), "
          f"lost {st['res'].count(None)}")
