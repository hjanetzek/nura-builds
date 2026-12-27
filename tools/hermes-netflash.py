#!/usr/bin/env python3
"""Write an image to a partition of a phone in postmarketOS' initramfs debug shell, over USB networking.

  hermes-netflash.py IMAGE PARTITION_DEVICE [--host 172.16.45.1] [--port 5555]

The initramfs' telnet debug shell (172.16.45.1:23, device-xiaomi-hermes r6 on) starts `nc -l -p PORT > DEVICE`, this script sends
IMAGE to it, then compares MD5 sums of the written range (on the phone: dd count= of the image size,
md5sum). For the Redmi Note 2 (docs/xiaomi-hermes.md): its LK can't flash FILL sparse chunks, and
reaching fastboot needs key presses; the debug shell is up whenever the initramfs can't find its root.
Only use it on the partitions Nura owns (boot, userdata).
"""
import argparse, hashlib, os, socket, time

ap = argparse.ArgumentParser()
ap.add_argument('image')
ap.add_argument('device')
ap.add_argument('--host', default='172.16.45.1')
ap.add_argument('--port', type=int, default=5555)
args = ap.parse_args()

size = os.path.getsize(args.image)
t = socket.create_connection((args.host, 23), timeout=10)


def tel(cmd, wait=2.0):
    t.sendall((cmd + '\n').encode())
    time.sleep(wait)
    t.settimeout(1.0)
    out = b''
    try:
        while True:
            d = t.recv(65536)
            if not d:
                break
            out += d
    except socket.timeout:
        pass
    return out.decode(errors='replace')


tel('', 1)
tel(f'nc -l -p {args.port} > {args.device} &', 1.5)
s = socket.create_connection((args.host, args.port), timeout=30)
h = hashlib.md5()
sent, t0 = 0, time.time()
with open(args.image, 'rb') as f:
    while True:
        b = f.read(1 << 20)
        if not b:
            break
        s.sendall(b)
        h.update(b)
        sent += len(b)
s.shutdown(socket.SHUT_WR)
s.close()
dt = time.time() - t0
print(f'sent {sent} bytes in {dt:.0f} s ({sent / dt / 1e6:.1f} MB/s)')
time.sleep(3)
tel('sync', 3)
blocks = size // 512 + (1 if size % 512 else 0)
out = tel(f'dd if={args.device} bs=512 count={blocks} 2>/dev/null | head -c {size} | md5sum', max(5.0, size / 40e6))
remote = next((w for w in out.split() if len(w) == 32 and all(c in '0123456789abcdef' for c in w)), None)
print('local ', h.hexdigest())
print('remote', remote)
print('OK' if remote == h.hexdigest() else 'MISMATCH')
