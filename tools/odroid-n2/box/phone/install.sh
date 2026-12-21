#!/bin/sh
# Installs the box/zynthian mode switch on the phone (Pixel 3) or the Lenovo Duet, JACK only: jack2 instead of
# PipeWire (needs postmarketos-ui-zynthian >= r30, which only recommends pipewire-jack). Run on
# the phone from this directory: sh install.sh [box|zynthian]  (the boot mode, default box).
# Per device in /etc/default/nura-box: NURA_BOX_MASTER (the N2: 172.16.42.2 over the Pixel's USB,
# 172.16.46.1 over the Duet's Ethernet cable), NURA_UCM_DEVICE (Speaker1 Pixel, Speaker Duet),
# MDT_BIN (an mdt build with the jack-late fix, until the package has it).
set -eu
mode=${1:-box}
sudo apk add -q jack '!pipewire-jack' alsa-utils py3-cffi
# JACK only: PipeWire and WirePlumber off for every user (else WirePlumber takes the sound card
# in zynthian mode); undo with systemctl --global unmask ...
sudo systemctl --global mask pipewire.socket pipewire.service pipewire-pulse.socket \
	pipewire-pulse.service wireplumber.service
# JACK-Client's jack.py/_jack.py: from a venv with it (JACKVENV, default ~/jackvenv), or already in
# /usr/lib/nura-box (e.g. copied from the N2)
venv=${JACKVENV:-$HOME/jackvenv}
sudo install -d /usr/lib/nura-box
if [ -d "$venv" ]; then
	site=$(ls -d "$venv"/lib/python3*/site-packages)
	sudo install -m644 "$site/jack.py" "$site/_jack.py" /usr/lib/nura-box/
fi
[ -f /usr/lib/nura-box/jack.py ] || { echo "no jack.py: set JACKVENV or copy it to /usr/lib/nura-box" >&2; exit 1; }
sudo install -m644 nura-jackd-net@.service nura-mdt-box.service nura-jackd-alsa.service \
	nura-box-quiet.service nura-box-performance.service nura-zynthian-user.service nura-mdt-keep.service nura-box.target nura-box-zynthian.target nura-zynthian.target \
	/etc/systemd/system/
sudo install -Dm644 nura-jackd-net@mdt.service.d/50-mdt.conf /etc/systemd/system/nura-jackd-net@mdt.service.d/50-mdt.conf
sudo install -m755 nura-mode nura-jack-wait-port nura-jack-keep /usr/bin/
sudo install -Dm644 nura-jack-env.sh /etc/tinydm.d/env-wayland.d/50-nura-jack.sh
sudo loginctl enable-linger "$(id -un)"	# else logind deletes jackd's /dev/shm files at logout
sudo systemctl daemon-reload
sudo systemctl disable tinydm.service	# nura-zynthian.target starts it now
sudo systemctl set-default "nura-$mode.target"
echo "installed; boot mode $mode; switch now: nura-mode box|zynthian"
