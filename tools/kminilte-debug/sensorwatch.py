#!/usr/bin/env python3
# sensorwatch: acceleration (mount matrix applied), proximity and light every 0.5 s for SECONDS
import glob, sys, time
def dev(n):
    for d in glob.glob("/sys/bus/iio/devices/iio:device*"):
        if open(d + "/name").read().strip() == n:
            return d
def rd(p):
    return float(open(p).read())
m, v = dev("mpu6515"), dev("vcnl4000")
mm = [[float(c) for c in row.split(",")] for row in open(m + "/in_accel_mount_matrix").read().split(";")]
sc = rd(m + "/in_accel_scale")
end = time.time() + (float(sys.argv[1]) if len(sys.argv) > 1 else 20)
while time.time() < end:
    raw = [rd(f"{m}/in_accel_{a}_raw") * sc for a in "xyz"]
    X, Y, Z = (sum(mm[r][c] * raw[c] for c in range(3)) for r in range(3))
    prox = rd(v + "/in_proximity_raw")
    lux = rd(v + "/in_illuminance_raw") * rd(v + "/in_illuminance_scale")
    print(f"accel x {X:6.1f} y {Y:6.1f} z {Z:6.1f}   prox {prox:7.1f}   lux {lux:7.1f}", flush=True)
    time.sleep(0.5)
