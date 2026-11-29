#!/usr/bin/env python3
# Analog loopback check of the CS42448 board on the ODROID N2 (docs/odroid-n2-cs42448.md, step 4):
# a cable from an output pair to an input pair. Plays 8 channels (S32_LE, 48 kHz) on hw:ODROIDN2,0:
# 3 s silence (the ADC's high-pass and the board's coupling capacitors settle after the capture
# starts), 2 s 1 kHz at -6 dBFS on the pair's left output only, 2 s 1.5 kHz at -6 dBFS on its
# right output only, 2 s silence; records the 6 inputs on hw:ODROIDN2,3 meanwhile. Reports for
# each sine the input it arrives on (whichever carries it), its level, frequency and THD+N, the
# crosstalk into the other inputs, and the noise floor of each input after settling.
# Usage: cs42448-loopback.py [OUT_PAIR 1-4]
import os, subprocess, sys, time, wave, numpy as np
fs = 48000
d = os.path.expanduser("~/cs42448"); os.makedirs(d, exist_ok=True)
op = int(sys.argv[1]) if len(sys.argv) > 1 else 1
lo, ro = 2 * (op - 1), 2 * (op - 1) + 1
amp = 10 ** (-6 / 20)
pre, seg, post = 3 * fs, 2 * fs, 2 * fs
t = np.arange(seg) / fs
x = np.zeros((pre + 2 * seg + post, 8), np.int32)
x[pre:pre+seg, lo] = (amp * np.sin(2 * np.pi * 1000 * t) * 2**31).astype(np.int32)
x[pre+seg:pre+2*seg, ro] = (amp * np.sin(2 * np.pi * 1500 * t) * 2**31).astype(np.int32)
for a in (("TDMIN_B SRC SEL", "IN 1"), ("TODDR_A SRC SEL", "IN 1")):
    subprocess.run(["amixer", "-q", "-c", "ODROIDN2", "sset", *a], check=True)
with wave.open(f"{d}/cs-src.wav", "wb") as w:
    w.setnchannels(8); w.setsampwidth(4); w.setframerate(fs); w.writeframes(x.tobytes())
dur = len(x) // fs + 3
rec = subprocess.Popen(["arecord", "-q", "-D", "hw:ODROIDN2,3", "-f", "S32_LE", "-c", "6", "-r", "48000",
                        "-d", str(dur), f"{d}/cs-cap.wav"], stderr=subprocess.PIPE, text=True)
time.sleep(0.5)
p = subprocess.run(["aplay", "-q", "-D", "hw:ODROIDN2,0", f"{d}/cs-src.wav"], capture_output=True, text=True)
_, rerr = rec.communicate()
print("aplay rc", p.returncode, p.stderr.strip(), "| arecord rc", rec.returncode, rerr.strip())
with wave.open(f"{d}/cs-cap.wav") as w:
    y = np.frombuffer(w.readframes(w.getnframes()), np.int32).reshape(-1, 6).astype(float) / 2**31
db = lambda v: 20 * np.log10(max(v, 1e-15))
rms = lambda v: np.sqrt(np.mean(v ** 2))
def tone(v, f0):  # level at f0 (narrow band), frequency of the peak, THD+N
    w = np.hanning(len(v)); sp = np.abs(np.fft.rfft(v * w)); fr = np.fft.rfftfreq(len(v), 1 / fs)
    k = int(np.argmax(sp)); band = (fr > f0 * 0.9) & (fr < f0 * 1.1); audio = (fr > 20) & (fr < 20000)
    p_f = np.sum(sp[band] ** 2); p_all = np.sum(sp[audio] ** 2)
    return fr[k], p_f, 10 * np.log10(max(p_all - p_f, 1e-30) / max(p_f, 1e-30))
# the 1 kHz segment: where the 1 kHz band energy (any input) starts, after the settling time
win = fs // 10
def band_energy(k, f0):
    e = []
    for i in range(0, len(y) - win, win):
        _, p_f, _ = tone(y[i:i+win, k], f0); e.append(p_f)
    return np.array(e)
e1 = np.max([band_energy(k, 1000) for k in range(6)], axis=0)
on = np.flatnonzero(e1 > 0.1 * e1.max())
if len(on) == 0:
    print("no 1 kHz on any input"); raise SystemExit(1)
s1 = on[0] * win; s2 = s1 + seg; s3 = s2 + seg
m = fs // 4
print(f"output pair {op} (outputs {lo+1}/{ro+1}), the 1 kHz segment starts at {s1/fs:.2f} s")
for name, a, f0, out in (("1 kHz on output %d" % (lo + 1), s1, 1000, lo + 1), ("1.5 kHz on output %d" % (ro + 1), s2, 1500, ro + 1)):
    v = y[a+m:a+seg-m]
    if len(v) < fs: print(f"  {name}: capture too short"); continue
    res = [tone(v[:, k], f0) for k in range(6)]
    src = int(np.argmax([r[1] for r in res]))
    f, p_f, thdn = res[src]
    peak = db(rms(v[:, src]) * np.sqrt(2))
    xt = ", ".join(f"in{k+1} {10*np.log10(max(res[k][1],1e-30)/p_f):.0f}" for k in range(6) if k != src)
    print(f"  {name} (-6 dBFS): arrives on input {src+1}: {f:.1f} Hz, peak {peak:.2f} dBFS "
          f"(gain {peak + 6:+.2f} dB), THD+N {thdn:.1f} dB; crosstalk (dB): {xt}")
q = y[s3+m:s3+post-m]
if len(q) > fs // 2:
    print("  noise after settling (dBFS RMS, 20 Hz-20 kHz): " +
          ", ".join(f"in{k+1} {db(rms(q[:, k] - np.mean(q[:, k]))):.1f}" for k in range(6)))
