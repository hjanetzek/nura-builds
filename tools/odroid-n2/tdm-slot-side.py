#!/usr/bin/env python3
# Which side of the TDM-B loopback rotates the channels (docs/odroid-n2-cs42448.md, step 4).
# Like tdm-slot-order.py (slot k tagged (k+1) << 28, TDMOUT_B -> TDMIN_LB -> TODDR_A), but one
# side runs on: "cap" restarts only the capture (playback runs throughout), "play" restarts
# only the playback (one capture throughout, the runs separated by gaps of silence).
# Usage: tdm-slot-side.py cap|play [RUNS] [CHANNELS]
import os, subprocess, sys, time, wave, numpy as np
mode = sys.argv[1]; runs = int(sys.argv[2]) if len(sys.argv) > 2 else 8
cch = int(sys.argv[3]) if len(sys.argv) > 3 else 6
d = os.path.expanduser("~/cs42448"); os.makedirs(d, exist_ok=True)
fs = 48000
def tagged(n):
    cnt = (np.arange(n, dtype=np.int64) & 0xffffff) << 4
    return np.stack([((k + 1) << 28) + cnt for k in range(8)], axis=1).astype(np.uint32).view(np.int32)
def wav(path, x, ch):
    with wave.open(path, "wb") as w:
        w.setnchannels(ch); w.setsampwidth(4); w.setframerate(fs); w.writeframes(x.tobytes())
def tags(y):
    live = y[np.any(y != 0, axis=1)]
    if len(live) < 100: return None
    return [int(np.bincount((live[:, c] >> 28).astype(int), minlength=16).argmax()) for c in range(cch)]
amix = lambda *a: subprocess.run(["amixer", "-q", "-c", "ODROIDN2", "sset", *a], check=True)
for a in (("TDMOUT_B SRC SEL", "IN 0"), ("TDMIN_LB SRC SEL", "IN 1"), ("TODDR_A SRC SEL", "IN 6")): amix(*a)
rec_cmd = lambda secs, path: ["arecord", "-q", "-D", "hw:ODROIDN2,3", "-f", "S32_LE", "-c", str(cch), "-r", "48000", "-d", str(secs), path]
read = lambda path: (lambda w: np.frombuffer(w.readframes(w.getnframes()), np.int32).reshape(-1, cch).view(np.uint32))(wave.open(path))
try:
    if mode == "cap":
        wav(f"{d}/side-long.wav", tagged((runs * 3 + 4) * fs), 8)
        play = subprocess.Popen(["aplay", "-q", "-D", "hw:ODROIDN2,0", f"{d}/side-long.wav"])
        time.sleep(1)
        for r in range(runs):
            subprocess.run(rec_cmd(1, f"{d}/side-cap.wav"), check=True)
            print(f"capture start {r+1}: channel -> slot", tags(read(f"{d}/side-cap.wav")))
            time.sleep(0.5)
        play.terminate(); play.wait()
    else:
        wav(f"{d}/side-short.wav", tagged(fs), 8)
        rec = subprocess.Popen(rec_cmd(runs * 2 + 2, f"{d}/side-cap.wav"))
        time.sleep(0.5)
        for r in range(runs):
            subprocess.run(["aplay", "-q", "-D", "hw:ODROIDN2,0", f"{d}/side-short.wav"], check=True)
            time.sleep(1)
        rec.wait()
        y = read(f"{d}/side-cap.wav"); on = np.any(y != 0, axis=1).astype(int)
        edges = np.flatnonzero(np.diff(np.r_[0, on, 0]))
        for i, (a, b) in enumerate(zip(edges[::2], edges[1::2])):
            if b - a > 1000: print(f"playback burst {i+1}: channel -> slot", tags(y[a:b]))
finally:
    amix("TODDR_A SRC SEL", "IN 1")
