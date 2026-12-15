#!/bin/sh
# Installs the box/zynthian mode switch on the phone (Pixel 3), JACK only: jack2 instead of
# PipeWire (needs postmarketos-ui-zynthian >= r30, which only recommends pipewire-jack). Run on
# the phone from this directory: sh install.sh [box|zynthian]  (the boot mode, default box)
set -eu
mode=${1:-box}
sudo apk add -q jack '!pipewire-jack' alsa-utils py3-cffi
# JACK only: PipeWire and WirePlumber off for every user (else WirePlumber takes the sound card
# in zynthian mode); undo with systemctl --global unmask ...
sudo systemctl --global mask pipewire.socket pipewire.service pipewire-pulse.socket \
	pipewire-pulse.service wireplumber.service
venv=${JACKVENV:-$HOME/jackvenv}	# JACK-Client's jack.py/_jack.py come from a venv with it
site=$(ls -d "$venv"/lib/python3*/site-packages)
sudo install -d /usr/lib/nura-box
sudo install -m644 "$site/jack.py" "$site/_jack.py" /usr/lib/nura-box/
sudo install -m644 nura-jackd-net@.service nura-mdt-box.service nura-jackd-alsa.service \
	nura-box-quiet.service nura-zynthian-user.service nura-mdt-keep.service nura-box.target nura-box-zynthian.target nura-zynthian.target \
	/etc/systemd/system/
sudo install -Dm644 nura-jackd-net@mdt.service.d/50-mdt.conf /etc/systemd/system/nura-jackd-net@mdt.service.d/50-mdt.conf
sudo install -m755 nura-mode nura-jack-wait-port nura-jack-keep /usr/bin/
sudo loginctl enable-linger "$(id -un)"	# else logind deletes jackd's /dev/shm files at logout
sudo systemctl daemon-reload
sudo systemctl disable tinydm.service	# nura-zynthian.target starts it now
sudo systemctl set-default "nura-$mode.target"
echo "installed; boot mode $mode; switch now: nura-mode box|zynthian"
