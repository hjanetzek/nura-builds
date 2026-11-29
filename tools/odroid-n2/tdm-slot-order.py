#!/usr/bin/env python3
# Which TDM slot lands in which capture channel, per stream start (docs/odroid-n2-cs42448.md,
# step 4). Plays 8 channels on hw:ODROIDN2,0 where slot k carries the tag (k+1) << 28 plus a
# frame counter, records hw:ODROIDN2,3 (CHANNELS, default 6) and prints, for each run, the slot
# found in each capture channel, through the internal loopback (TDMOUT_B -> TDMIN_LB -> TODDR_A):
# no codec involved.
# Usage: tdm-slot-order.py [RUNS] [CHANNELS]
import os, subprocess, sys, time, wave, numpy as np
runs = int(sys.argv[1]) if len(sys.argv) > 1 else 6
cch = int(sys.argv[2]) if len(sys.argv) > 2 else 6
d = os.path.expanduser("~/cs42448"); os.makedirs(d, exist_ok=True)
fs = 48000; n = 2 * fs
cnt = (np.arange(n, dtype=np.int64) & 0xffffff) << 4
x = np.stack([((k + 1) << 28) + cnt for k in range(8)], axis=1).astype(np.uint32).view(np.int32)
src = f"{d}/slots-src.wav"; cap = f"{d}/slots-cap.wav"
with wave.open(src, "wb") as w:
    w.setnchannels(8); w.setsampwidth(4); w.setframerate(fs); w.writeframes(x.tobytes())
mix = (("TDMOUT_B SRC SEL", "IN 0"), ("TDMIN_LB SRC SEL", "IN 1"), ("TODDR_A SRC SEL", "IN 6"))
for a in mix: subprocess.run(["amixer", "-q", "-c", "ODROIDN2", "sset", *a], check=True)
try:
    for r in range(runs):
        rec = subprocess.Popen(["arecord", "-q", "-D", "hw:ODROIDN2,3", "-f", "S32_LE", "-c", str(cch),
                                "-r", "48000", "-d", "3", cap])
        time.sleep(0.3)
        subprocess.run(["aplay", "-q", "-D", "hw:ODROIDN2,0", src], check=True)
        rec.wait()
        with wave.open(cap) as w:
            y = np.frombuffer(w.readframes(w.getnframes()), np.int32).reshape(-1, cch).view(np.uint32)
        live = y[np.any(y != 0, axis=1)]
        if len(live) == 0: print(f"run {r+1}: nothing"); continue
        tags = [np.bincount((live[:, c] >> 28).astype(int), minlength=16).argmax() for c in range(cch)]
        print(f"run {r+1}: capture channel -> slot " + " ".join(f"{c+1}:{t if t else '-'}" for c, t in enumerate(tags)))
finally:
    subprocess.run(["amixer", "-q", "-c", "ODROIDN2", "sset", "TODDR_A SRC SEL", "IN 1"])
    subprocess.run(["amixer", "-q", "-c", "ODROIDN2", "sset", "TDMIN_B SRC SEL", "IN 1"])
