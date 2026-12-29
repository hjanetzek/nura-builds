#!/bin/sh
# Installs the box/zynthian mode switch on the phone (Pixel 3) or the Lenovo Duet, JACK only: jack2 instead of
# PipeWire. Nura: postmarketos-ui-zynthian >= r30 (only recommends pipewire-jack), its session
# through tinydm. Arch: zynthian-kiosk >= 1-4 (takes either JACK), its session through greetd (the
# units' tinydm.service becomes greetd.service at install). Run on the device from this directory:
# sh install.sh [box|zynthian]  (the boot mode, default box).
# Per device in /etc/default/nura-box: NURA_BOX_MASTER (the N2: 172.16.42.2 over the Pixel's USB,
# 172.16.46.1 over the Duet's Ethernet cable), NURA_UCM_DEVICE (Speaker1 Pixel, Speaker Duet),
# MDT_BIN (an mdt build with the jack-late fix, until the package has it).
set -eu
mode=${1:-box}
if command -v apk >/dev/null; then
	sudo apk add -q jack '!pipewire-jack' alsa-utils py3-cffi
else
	# jack2 replaces pipewire-jack (they conflict; --ask 4: yes to removing it). Without Landlock in
	# the kernel (the Duet's, 2026-12) pacman's download sandbox fails: its filesystem part off
	opt=; grep -qw landlock /sys/kernel/security/lsm 2>/dev/null || opt=--disable-sandbox-filesystem
	sudo pacman -S --needed --noconfirm --ask 4 $opt jack2 alsa-utils python-cffi
fi
# the zynthian session's unit: tinydm (Nura) or greetd (Arch, zynthian-kiosk; it names tinydm.service
# as an alias of greetd, so the unit name doesn't tell: tinydm's own program does)
if command -v tinydm-run-session >/dev/null; then session=tinydm.service; else session=greetd.service; fi
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
for f in nura-jackd-net@.service nura-mdt-box.service nura-jackd-alsa.service nura-box-quiet.service \
	nura-box-performance.service nura-zynthian-user.service nura-mdt-keep.service nura-box.target \
	nura-box-zynthian.target nura-zynthian.target nura-mode; do
	sed "s/tinydm\.service/$session/g" "$f" > "$stage/$f"
done
# JACK only: PipeWire and WirePlumber off for every user (else WirePlumber takes the sound card
# in zynthian mode); undo with systemctl --global unmask ...
sudo systemctl --global mask pipewire.socket pipewire.service pipewire-pulse.socket \
	pipewire-pulse.service wireplumber.service
# the installing user's running PipeWire too (masking only stops future starts; it holds the card)
systemctl --user stop pipewire.socket pipewire.service pipewire-pulse.socket pipewire-pulse.service \
	wireplumber.service 2>/dev/null || true
# JACK-Client's jack.py/_jack.py: from a venv with it (JACKVENV, default ~/jackvenv), or already in
# /usr/lib/nura-box (e.g. copied from the N2)
venv=${JACKVENV:-$HOME/jackvenv}
sudo install -d /usr/lib/nura-box
if [ -d "$venv" ]; then
	site=$(ls -d "$venv"/lib/python3*/site-packages)
	sudo install -m644 "$site/jack.py" "$site/_jack.py" /usr/lib/nura-box/
fi
[ -f /usr/lib/nura-box/jack.py ] || { echo "no jack.py: set JACKVENV or copy it to /usr/lib/nura-box" >&2; exit 1; }
(cd "$stage" && sudo install -m644 nura-jackd-net@.service nura-mdt-box.service nura-jackd-alsa.service \
	nura-box-quiet.service nura-box-performance.service nura-zynthian-user.service nura-mdt-keep.service nura-box.target nura-box-zynthian.target nura-zynthian.target \
	/etc/systemd/system/)
sudo install -Dm644 nura-jackd-net@mdt.service.d/50-mdt.conf /etc/systemd/system/nura-jackd-net@mdt.service.d/50-mdt.conf
sudo install -m755 "$stage/nura-mode" /usr/bin/
sudo install -m755 nura-jack-wait-port nura-jack-keep /usr/bin/
# the session's environment (JACK_NO_START_SERVER): tinydm's env directory, or zynthian-kiosk's
# device.d (sourced by the kiosk before /etc/default/zynthian)
if [ "$session" = tinydm.service ]; then
	sudo install -Dm644 nura-jack-env.sh /etc/tinydm.d/env-wayland.d/50-nura-jack.sh
else
	sudo install -Dm644 nura-jack-env.sh /usr/lib/zynthian-kiosk/device.d/90-nura-box.conf
fi
sudo loginctl enable-linger "$(id -un)"	# else logind deletes jackd's /dev/shm files at logout
sudo systemctl daemon-reload
sudo systemctl disable "$session"	# the nura targets start it now
sudo systemctl set-default "nura-$mode.target"
echo "installed; boot mode $mode; switch now: nura-mode box|zynthian"
