#!/usr/bin/env python3
# mdtplay.py: MicroDexed-touch's sequencer started or stopped (a toggle) independent of the page:
# a virtual USB MIDI device on the control port (UDP 127.0.0.1:5000, one socket: the device
# belongs to its sender) sends CC 115 >= 64 (MDT's transport toggle), then "seq" shows running=
# (after multicore-plugins' recipe). Waits until the port answers "page" (MDT ready).
import socket, sys, time
port = ("127.0.0.1", 5000)
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(1)

def cmd(c):
    s.sendto(c.encode(), port)
    end = time.time() + 1.5
    while time.time() < end:
        try:
            r = s.recv(4096).decode(errors="replace")
        except socket.timeout:
            return None
        if not r.startswith("vmidi "):	# the device's own output
            return r
    return None

for _ in range(int(sys.argv[1]) if len(sys.argv) > 1 else 60):
    if cmd("page"):
        break
    time.sleep(1)
else:
    sys.exit("MDT's control port doesn't answer")
print("attach:", cmd("vmidi attach Test Keys"))
time.sleep(1)
print("cc:", cmd("vmidi send 0BB07340"))
time.sleep(0.5)
print(cmd("seq"))
