#!/usr/bin/env python3
# thd.py WAV [MIN_RMS_DBFS]: find tone segments in a recording; per segment and channel the
# fundamental (Hz, interpolated), level, THD+N and the strongest harmonics/spurs
import sys, wave, numpy as np
w = wave.open(sys.argv[1]); rate = w.getframerate(); ch = w.getnchannels()
x = np.frombuffer(w.readframes(w.getnframes()), dtype=np.int16).reshape(-1, ch).astype(float) / 32768
thr = 10 ** (float(sys.argv[2]) / 20) if len(sys.argv) > 2 else 10 ** (-50 / 20)
blk = rate // 10
rms = np.sqrt((x[:len(x) // blk * blk, 0].reshape(-1, blk) ** 2).mean(1))
on = rms > thr
segs, start = [], None
for i, v in enumerate(list(on) + [False]):
    if v and start is None: start = i
    if not v and start is not None:
        if i - start >= 10: segs.append((start * blk, i * blk))
        start = None
for n, (a, b) in enumerate(segs):
    a, b = a + rate // 4, b - rate // 4              # skip the edges
    print(f"segment {n}: {a / rate:.2f}-{b / rate:.2f} s")
    for c in range(ch):
        y = x[a:b, c]; N = len(y)
        win = np.blackman(N); Y = np.abs(np.fft.rfft(y * win)); f = np.fft.rfftfreq(N, 1 / rate)
        k = np.argmax(Y[5:]) + 5
        # parabolic interpolation of the peak
        al, be, ga = np.log(Y[k - 1] + 1e-20), np.log(Y[k] + 1e-20), np.log(Y[k + 1] + 1e-20)
        f0 = (k + 0.5 * (al - ga) / (al - 2 * be + ga)) * rate / N
        P = Y ** 2; bw = 8
        fund = P[k - bw:k + bw + 1].sum()
        mask = np.ones_like(P, bool); mask[:k - bw] &= f[:k - bw] > 20; mask[k - bw:k + bw + 1] = False
        mask &= f < 20000
        thdn = 10 * np.log10(P[mask].sum() / fund)
        lvl = 20 * np.log10(np.sqrt(np.mean(y ** 2)) + 1e-12)
        spurs = []
        P2 = P.copy(); P2[~mask] = 0
        for _ in range(4):
            j = np.argmax(P2); spurs.append(f"{f[j]:.0f} Hz {10 * np.log10(P2[j] / P[k]):.0f} dBc")
            P2[max(0, j - bw):j + bw + 1] = 0
        print(f"  ch{c}: f0 {f0:.2f} Hz  level {lvl:.1f} dBFS  THD+N {thdn:.1f} dB  spurs: {', '.join(spurs)}")
