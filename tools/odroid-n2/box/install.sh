#!/bin/sh
# Installs the nura box master services on the ODROID N2 or a Raspberry Pi 4 (zynthian kit)
# (docs/odroid-n2-netjack2.md). Run on it from this directory with sudo rights: sh install.sh
# [JACKVENV] (a venv with JACK-Client to copy jack.py/_jack.py from, default ~/jackvenv; without
# one they must be in /usr/lib/nura-box already). Another card than the N2's CS42448: its
# NURA_BOX_PLAYBACK/CAPTURE/OUTCH/INCH in /etc/default/nura-box (nura-jackd.service).
set -eu
venv=${1:-$HOME/jackvenv}
# packages: Nura (apk) or Arch (pacman; the raspberrypi-4 image of arch-builds has them already)
if command -v apk >/dev/null; then
	sudo apk add -q jack a2jmidid py3-cffi alsa-utils
else
	# without Landlock in the kernel pacman's download sandbox fails: its filesystem part off
	opt=; grep -qw landlock /sys/kernel/security/lsm 2>/dev/null || opt=--disable-sandbox-filesystem
	pacman -Q jack2 a2jmidid python-cffi alsa-utils >/dev/null || sudo pacman -S --needed --noconfirm $opt jack2 a2jmidid python-cffi alsa-utils
fi
sudo install -d /usr/lib/nura-box
if [ -d "$venv" ]; then
	site=$(ls -d "$venv"/lib/python3*/site-packages)
	sudo install -m644 "$site/jack.py" "$site/_jack.py" /usr/lib/nura-box/
fi
[ -f /usr/lib/nura-box/jack.py ] || { echo "no jack.py: give a JACKVENV or copy it to /usr/lib/nura-box" >&2; exit 1; }
sudo install -m755 nura-netjack-autoconnect phone/nura-jack-wait-port /usr/bin/
sudo install -m644 nura-jackd.service nura-a2jmidid.service nura-netjack-autoconnect.service nura-zynthian-fb.service /etc/systemd/system/
# (nura-zynthian-fb: zynthian on a framebuffer panel at boot, e.g. the Pi 4's ZynScreen; not enabled
# here: systemctl enable --now nura-zynthian-fb on such a master)
sudo install -m644 90-nura-cdc-ncm.rules /etc/udev/rules.d/
sudo install -Dm644 90-nura-phone.link /etc/systemd/network/90-nura-phone.link
# NetworkManager (Nura): the phone's USB network and the Ethernet profile below. Arch's Pi image
# uses systemd-networkd instead, with the same wired settings in its image (10-box-wired.network)
if command -v nmcli >/dev/null; then
	sudo install -m600 90-nura-cdc-ncm.nmconnection /etc/NetworkManager/system-connections/
	sudo nmcli connection reload 2>/dev/null || true
	# Ethernet: DHCP from the router when there is one, else (a direct cable to a NetJACK2 slave such as
	# the Duet) only the IPv4 link-local address, which stays up beside DHCP; the profile never gives up
	# waiting for DHCP; on the cable also 172.16.46.1/24 (the slave .2). NetJACK2 over that link: UDP from
	# 169.254.0.0/16 and 172.16.46.0/24 on end0 (wired only).
	nmcli -t -f NAME connection show | grep -qx nura-wired ||
		sudo nmcli connection add type ethernet con-name nura-wired ifname end0 ipv4.method auto \
			ipv4.dhcp-timeout infinity ipv4.link-local enabled ipv4.addresses 172.16.46.1/24 \
			ipv6.may-fail yes >/dev/null
fi
# the firewall rule, where there's postmarketOS' nftables (Arch's image has no firewall)
if [ -d /etc/nftables.d ]; then
	sudo install -Dm644 60_nura_netjack_wired.nft /etc/nftables.d/60_nura_netjack_wired.nft
	sudo systemctl restart nftables
fi
# the mixer, on the N2 only: the CS42448 on TDM-B both ways (alsa-restore loads it at boot)
if amixer -c ODROIDN2 info >/dev/null 2>&1; then
	for a in "TDMOUT_B SRC SEL:IN 0" "TDMIN_B SRC SEL:IN 1" "TODDR_A SRC SEL:IN 1"; do
		amixer -q -c ODROIDN2 sset "${a%%:*}" "${a#*:}"
	done
fi
sudo alsactl store
sudo loginctl enable-linger "$(id -un)"	# else logind deletes jackd's /dev/shm files at logout
sudo systemctl daemon-reload
sudo udevadm control --reload
sudo systemctl enable nura-jackd.service nura-a2jmidid.service nura-netjack-autoconnect.service
echo "installed; start: sudo systemctl start nura-jackd (or reboot)"
