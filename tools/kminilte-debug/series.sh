#!/bin/sh
# series QUANTUM: the S3's clean comparison on the S5 mini (sequencer stopped, K instruments)
q=$1
export XDG_RUNTIME_DIR=/tmp/xdg-$(id -u); . $XDG_RUNTIME_DIR/env
c() { python3 /tmp/measure/ctl.py 5000 "$@"; }
pw-metadata -n settings 0 clock.force-quantum $q >/dev/null; sleep 3
c seq | grep -q running=1 && python3 /tmp/mdtplay.py 5 >/dev/null
c seq
for m in idle k1 k4 k8 k15; do sh /tmp/mdt-run.sh "q$q-$m" $m 25 2>&1; sleep 3; done
