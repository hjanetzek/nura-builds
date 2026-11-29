#!/usr/bin/env python3
# Full-duplex check of the CS42448 on the ODROID N2 (docs/odroid-n2-cs42448.md): all 8 outputs
# play at once (each its own tone, -12 dBFS, phase-continuous) while all 6 inputs record, for
# SECONDS. Streams through pipes (no files: SD stalls stay out). Every second, per input: which
# output's tone arrives (by frequency, any cabling), its level, THD+N (everything but that tone,
# 20 Hz-20 kHz) and the crosstalk from the other tones. A dropout or xrun shows as a bad second.
# Usage: cs42448-duplex.py [SECONDS] [PERIOD_FRAMES]
import queue, subprocess, sys, threading, time, numpy as np
secs = int(sys.argv[1]) if len(sys.argv) > 1 else 60
period = int(sys.argv[2]) if len(sys.argv) > 2 else 256
fs = 48000
freqs = np.array([500, 700, 1100, 1300, 1700, 1900, 2300, 2900])  # outputs 1-8, 1 s blocks: exact bins
amp = 10 ** (-12 / 20)
for a in (("TDMOUT_B SRC SEL", "IN 0"), ("TDMIN_B SRC SEL", "IN 1"), ("TODDR_A SRC SEL", "IN 1")):
    subprocess.run(["amixer", "-q", "-c", "ODROIDN2", "sset", *a], check=True)
common = ["-t", "raw", "-f", "S32_LE", "-r", str(fs), f"--period-size={period}", f"--buffer-size={period * 4}"]
rec = subprocess.Popen(["arecord", "-D", "hw:ODROIDN2,3", "-c", "6", *common], stdout=subprocess.PIPE, stderr=subprocess.PIPE)
play = subprocess.Popen(["aplay", "-D", "hw:ODROIDN2,0", "-c", "8", *common], stdin=subprocess.PIPE, stderr=subprocess.PIPE)
stop = threading.Event()
def writer():
    n0 = 0; blk = fs // 10
    try:
        while not stop.is_set() and n0 < (secs + 4) * fs:
            t = (n0 + np.arange(blk))[:, None] / fs
            x = (amp * np.sin(2 * np.pi * freqs[None, :] * t) * 2**31).astype(np.int32)
            play.stdin.write(x.tobytes()); n0 += blk
    except BrokenPipeError:
        pass
    finally:
        try: play.stdin.close()
        except BrokenPipeError: pass
threading.Thread(target=writer, daemon=True).start()
db = lambda p: 10 * np.log10(max(p, 1e-30))
w = np.hanning(fs); wn = np.sum(w ** 2)
f = np.fft.rfftfreq(fs, 1 / fs); audio = (f >= 20) & (f <= 20000)
tone_bins = [np.flatnonzero(np.abs(f - fr) <= 3) for fr in freqs]  # the tone and its window leakage
stats = {k: [] for k in range(6)}; bad = []; got = 0
# reading in its own thread (only I/O), so the analysis can't hold up the capture
blocks = queue.Queue()
def reader():
    rec.stdout.read(2 * fs * 6 * 4)  # skip 2 s: ADC high-pass and coupling capacitors settle
    while True:
        b = rec.stdout.read(fs * 6 * 4)
        blocks.put(b)
        if len(b) < fs * 6 * 4: break
threading.Thread(target=reader, daemon=True).start()
while got < secs:
    b = blocks.get()
    if len(b) < fs * 6 * 4: break
    y = np.frombuffer(b, np.int32).reshape(-1, 6).astype(float) / 2**31
    got += 1
    for k in range(6):
        v = y[:, k] - y[:, k].mean()
        p = np.abs(np.fft.rfft(v * w)) ** 2 / wn * 2 / fs  # power per bin, sums to mean square
        tp = np.array([p[b_].sum() for b_ in tone_bins]); src = int(np.argmax(tp))
        total = p[audio].sum(); others = tp.sum() - tp[src]
        level = db(tp[src] * 2)  # peak level of the sine, dBFS
        thdn = db(total - tp[src]) - db(tp[src])
        xt = db(others) - db(tp[src])
        stats[k].append((src, level, thdn, xt))
        if level > -40 and thdn > -60: bad.append((got, k + 1, src + 1, round(float(level), 1), round(float(thdn), 1)))
stop.set(); rec.terminate()
for pr in (play, rec):
    try: pr.wait(timeout=10)
    except subprocess.TimeoutExpired: pr.kill()
rerr = rec.stderr.read().decode().strip(); perr = play.stderr.read().decode().strip()
print(f"{got} s analysed, period {period} frames ({period / fs * 1000:.1f} ms), buffer {period * 4}")
print("arecord:", rerr or "-", "| aplay:", perr or "-")
for k in range(6):
    s = stats[k]
    if not s: continue
    srcs = sorted({x[0] for x in s}); lv = [x[1] for x in s]; th = [x[2] for x in s]; xt = [x[3] for x in s]
    if max(lv) < -40:
        print(f"input {k+1}: no tone (strongest {max(lv):.1f} dBFS)"); continue
    print(f"input {k+1}: output(s) {','.join(str(x+1) for x in srcs)}, level {min(lv):.2f}..{max(lv):.2f} dBFS, "
          f"THD+N median {np.median(th):.1f} worst {max(th):.1f} dB, crosstalk from the others median {np.median(xt):.1f} dB")
print(f"bad seconds (THD+N > -60 dB on a connected input): {len(bad)}" + (f", first: {bad[:5]}" if bad else ""))
