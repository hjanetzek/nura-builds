#!/usr/bin/env python3
# alsa.py: minimal amixer/aplay replacement through libasound (ctypes), for a phone without alsa-utils
#   alsa.py list [FILTER]                 controls (name, type, values)
#   alsa.py set NAME VALUE[,VALUE...]     set a control (int, bool on/off/1/0, enum by item name)
#   alsa.py sine SECONDS [FREQ] [DEVICE] [FORMAT]  play a sine on hw:0,0 (48 kHz, stereo; FORMAT
#                                          S16_LE (default), S24_LE (24 bit in 32) or S32_LE)
#   alsa.py record SECONDS [FILE] [DEVICE] capture from hw:0,0 (48 kHz, S16_LE, stereo): levels per
#                                          0.5 s (peak, RMS in dBFS per channel), optionally a WAV
import ctypes as C, math, struct, sys

a = C.CDLL("libasound.so.2")
P = C.c_void_p
for fn, res in [("snd_ctl_open", C.c_int), ("snd_ctl_elem_list_malloc", C.c_int),
                ("snd_ctl_elem_list", C.c_int), ("snd_ctl_elem_list_get_count", C.c_uint),
                ("snd_ctl_elem_list_alloc_space", C.c_int), ("snd_ctl_elem_list_get_name", C.c_char_p),
                ("snd_ctl_elem_list_get_numid", C.c_uint), ("snd_ctl_elem_info_malloc", C.c_int),
                ("snd_ctl_elem_id_malloc", C.c_int), ("snd_ctl_elem_value_malloc", C.c_int),
                ("snd_ctl_elem_info", C.c_int), ("snd_ctl_elem_info_get_type", C.c_int),
                ("snd_ctl_elem_info_get_count", C.c_uint), ("snd_ctl_elem_info_get_items", C.c_uint),
                ("snd_ctl_elem_info_get_item_name", C.c_char_p), ("snd_ctl_elem_info_get_min", C.c_long),
                ("snd_ctl_elem_info_get_max", C.c_long), ("snd_ctl_elem_read", C.c_int),
                ("snd_ctl_elem_write", C.c_int), ("snd_ctl_elem_value_get_integer", C.c_long),
                ("snd_ctl_elem_value_get_boolean", C.c_int), ("snd_ctl_elem_value_get_enumerated", C.c_uint),
                ("snd_strerror", C.c_char_p), ("snd_pcm_open", C.c_int), ("snd_pcm_set_params", C.c_int),
                ("snd_pcm_writei", C.c_long), ("snd_pcm_drain", C.c_int), ("snd_pcm_close", C.c_int),
                ("snd_pcm_recover", C.c_int), ("snd_pcm_readi", C.c_long)]:
    getattr(a, fn).restype = res
a.snd_ctl_elem_list_get_name.argtypes = [P, C.c_uint]
a.snd_ctl_elem_list_get_numid.argtypes = [P, C.c_uint]
a.snd_ctl_elem_info_get_item_name.argtypes = [P]
a.snd_pcm_writei.argtypes = [P, C.c_char_p, C.c_ulong]
a.snd_pcm_set_params.argtypes = [P, C.c_int, C.c_int, C.c_uint, C.c_uint, C.c_int, C.c_uint]
a.snd_pcm_recover.argtypes = [P, C.c_int, C.c_int]
a.snd_pcm_readi.argtypes = [P, C.c_char_p, C.c_ulong]
for fn in ["snd_ctl_elem_list", "snd_ctl_elem_list_get_count", "snd_ctl_elem_info", "snd_ctl_elem_info_get_type",
           "snd_ctl_elem_info_get_count", "snd_ctl_elem_info_get_items", "snd_ctl_elem_info_get_min",
           "snd_ctl_elem_info_get_max", "snd_ctl_elem_read", "snd_ctl_elem_write", "snd_pcm_drain",
           "snd_pcm_close"]:
    getattr(a, fn).argtypes = None

TYPES = {1: "bool", 2: "int", 3: "enum", 4: "bytes", 6: "int64"}


def check(r, what):
    if r < 0:
        sys.exit(f"{what}: {a.snd_strerror(r).decode()}")
    return r


def ctl_open():
    h = P()
    check(a.snd_ctl_open(C.byref(h), b"hw:0", 0), "snd_ctl_open")
    return h


def elements(h):
    lst = P()
    a.snd_ctl_elem_list_malloc(C.byref(lst))
    check(a.snd_ctl_elem_list(h, lst), "list")
    n = a.snd_ctl_elem_list_get_count(lst)
    a.snd_ctl_elem_list_alloc_space(lst, n)
    check(a.snd_ctl_elem_list(h, lst), "list")
    return [(a.snd_ctl_elem_list_get_numid(lst, i), a.snd_ctl_elem_list_get_name(lst, i).decode()) for i in range(n)]


def info_value(h, numid):
    info, eid, val = P(), P(), P()
    a.snd_ctl_elem_info_malloc(C.byref(info)); a.snd_ctl_elem_id_malloc(C.byref(eid))
    a.snd_ctl_elem_value_malloc(C.byref(val))
    a.snd_ctl_elem_id_set_numid(eid, numid)
    a.snd_ctl_elem_info_set_id(info, eid)
    check(a.snd_ctl_elem_info(h, info), "info")
    a.snd_ctl_elem_value_set_id(val, eid)
    return info, val


def describe(h, numid):
    info, val = info_value(h, numid)
    t = a.snd_ctl_elem_info_get_type(info); cnt = a.snd_ctl_elem_info_get_count(info)
    if a.snd_ctl_elem_read(h, val) < 0:
        return f"{TYPES.get(t, t)} (unreadable)"
    if t == 1:
        return "bool " + ",".join("on" if a.snd_ctl_elem_value_get_boolean(val, i) else "off" for i in range(cnt))
    if t == 2:
        return (f"int {a.snd_ctl_elem_info_get_min(info)}..{a.snd_ctl_elem_info_get_max(info)} = " +
                ",".join(str(a.snd_ctl_elem_value_get_integer(val, i)) for i in range(cnt)))
    if t == 3:
        items = []
        for k in range(a.snd_ctl_elem_info_get_items(info)):
            a.snd_ctl_elem_info_set_item(info, k); a.snd_ctl_elem_info(h, info)
            items.append(a.snd_ctl_elem_info_get_item_name(info).decode())
        return "enum [" + "|".join(items) + "] = " + ",".join(items[a.snd_ctl_elem_value_get_enumerated(val, i)] for i in range(cnt))
    return TYPES.get(t, str(t))


def set_ctl(h, name, values):
    found = [n for n, nm in elements(h) if nm == name]
    if not found:
        sys.exit(f"no control {name!r}")
    info, val = info_value(h, found[0])
    t = a.snd_ctl_elem_info_get_type(info); cnt = a.snd_ctl_elem_info_get_count(info)
    vs = values.split(",")
    vs = (vs * cnt)[:cnt] if len(vs) == 1 else vs
    items = []
    if t == 3:
        for k in range(a.snd_ctl_elem_info_get_items(info)):
            a.snd_ctl_elem_info_set_item(info, k); a.snd_ctl_elem_info(h, info)
            items.append(a.snd_ctl_elem_info_get_item_name(info).decode())
    for i, v in enumerate(vs):
        if t == 1:
            a.snd_ctl_elem_value_set_boolean(val, i, 1 if v.lower() in ("on", "1", "true", "yes") else 0)
        elif t == 2:
            a.snd_ctl_elem_value_set_integer(val, i, C.c_long(int(v)))
        elif t == 3:
            a.snd_ctl_elem_value_set_enumerated(val, i, items.index(v))
    check(a.snd_ctl_elem_write(h, val), f"write {name}")
    print(f"{name}: {describe(h, found[0])}")


# SND_PCM_FORMAT_*: ALSA's number, struct code, scale of full scale relative to 16 bit
FORMATS = {"S16_LE": (2, "h", 1), "S24_LE": (6, "i", 256), "S32_LE": (10, "i", 65536)}


def sine(seconds, freq=440.0, dev=b"hw:0,0", fmt="S16_LE"):
    pcm = P()
    num, code, scale = FORMATS[fmt]
    check(a.snd_pcm_open(C.byref(pcm), dev, 0, 0), "snd_pcm_open")
    # SND_PCM_ACCESS_RW_INTERLEAVED = 3
    check(a.snd_pcm_set_params(pcm, num, 3, 2, 48000, 1, 200000), "snd_pcm_set_params")
    rate, frames = 48000, 4800
    n = 0
    for _ in range(int(seconds * rate / frames)):
        buf = b"".join(struct.pack("<" + code * 2, s, s) for s in
                       (int(8000 * scale * math.sin(2 * math.pi * freq * (n + i) / rate)) for i in range(frames)))
        n += frames
        r = a.snd_pcm_writei(pcm, buf, frames)
        if r < 0:
            check(a.snd_pcm_recover(pcm, r, 0), "writei")
    a.snd_pcm_drain(pcm); a.snd_pcm_close(pcm)
    print(f"played {seconds} s of {freq} Hz on {dev.decode()} as {fmt}")


def record(seconds, path=None, dev=b"hw:0,0"):
    pcm = P()
    check(a.snd_pcm_open(C.byref(pcm), dev, 1, 0), "snd_pcm_open (capture)")   # SND_PCM_STREAM_CAPTURE
    check(a.snd_pcm_set_params(pcm, 2, 3, 2, 48000, 1, 200000), "snd_pcm_set_params")
    frames = 24000
    buf = C.create_string_buffer(frames * 4)
    data = []
    for _ in range(int(seconds * 2)):
        r = a.snd_pcm_readi(pcm, buf, frames)
        if r < 0:
            check(a.snd_pcm_recover(pcm, r, 0), "readi"); continue
        raw = buf.raw[:r * 4]; data.append(raw)
        smp = struct.unpack("<%dh" % (r * 2), raw)
        out = []
        for ch in (0, 1):
            v = smp[ch::2]
            peak = max(abs(x) for x in v) or 1
            rms = math.sqrt(sum(x * x for x in v) / len(v)) or 1
            out.append(f"ch{ch} peak {20 * math.log10(peak / 32768):6.1f} rms {20 * math.log10(rms / 32768):6.1f} dBFS")
        print("  ".join(out), flush=True)
    a.snd_pcm_close(pcm)
    if path:
        pcmdata = b"".join(data)
        hdr = struct.pack("<4sI4s4sIHHIIHH4sI", b"RIFF", 36 + len(pcmdata), b"WAVE", b"fmt ", 16, 1, 2, 48000,
                          48000 * 4, 4, 16, b"data", len(pcmdata))
        open(path, "wb").write(hdr + pcmdata)
        print(f"wrote {path}")


if __name__ == "__main__":
    cmd = sys.argv[1] if len(sys.argv) > 1 else "list"
    if cmd == "list":
        h = ctl_open(); flt = sys.argv[2].lower() if len(sys.argv) > 2 else ""
        for numid, name in elements(h):
            if flt in name.lower():
                print(f"{name}: {describe(h, numid)}")
    elif cmd == "set":
        set_ctl(ctl_open(), sys.argv[2], sys.argv[3])
    elif cmd == "record":
        record(float(sys.argv[2]), sys.argv[3] if len(sys.argv) > 3 else None,
               (sys.argv[4] if len(sys.argv) > 4 else "hw:0,0").encode())
    elif cmd == "sine":
        sine(float(sys.argv[2]), float(sys.argv[3]) if len(sys.argv) > 3 else 440.0,
             (sys.argv[4] if len(sys.argv) > 4 else "hw:0,0").encode(),
             sys.argv[5] if len(sys.argv) > 5 else "S16_LE")
