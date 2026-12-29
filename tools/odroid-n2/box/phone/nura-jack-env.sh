# nura box (tools/odroid-n2/box/phone): the JACK server comes from the mode's unit
# (nura-jackd-net@, nura-jackd-alsa); a client in the session never starts one of its own (during a
# mode switch one did: jackd -T -d alsa, which then held the name "default" against the slave).
# Sourced by tinydm-run-session (/etc/tinydm.d/env-wayland.d/, Nura) or zynthian-kiosk
# (/usr/lib/zynthian-kiosk/device.d/, Arch).
export JACK_NO_START_SERVER=1
