#!/bin/sh
# Installs the nura box services on the ODROID N2 (docs/odroid-n2-netjack2.md). Run on the N2
# from this directory with sudo rights: sh install.sh [JACKVENV]  (JACKVENV: a venv with
# JACK-Client to copy jack.py/_jack.py from, default ~/jackvenv)
set -eu
venv=${1:-$HOME/jackvenv}
sudo apk add -q jack a2jmidid py3-cffi alsa-utils
site=$(ls -d "$venv"/lib/python3*/site-packages)
sudo install -d /usr/lib/nura-box
sudo install -m644 "$site/jack.py" "$site/_jack.py" /usr/lib/nura-box/
sudo install -m755 nura-netjack-autoconnect /usr/bin/
sudo install -m644 nura-jackd.service nura-a2jmidid.service nura-netjack-autoconnect.service /etc/systemd/system/
sudo install -m644 90-nura-cdc-ncm.rules /etc/udev/rules.d/
sudo install -Dm644 90-nura-phone.link /etc/systemd/network/90-nura-phone.link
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
sudo install -Dm644 60_nura_netjack_wired.nft /etc/nftables.d/60_nura_netjack_wired.nft
sudo systemctl restart nftables
# the mixer: the CS42448 on TDM-B both ways (alsa-restore loads it at boot)
for a in "TDMOUT_B SRC SEL:IN 0" "TDMIN_B SRC SEL:IN 1" "TODDR_A SRC SEL:IN 1"; do
	amixer -q -c ODROIDN2 sset "${a%%:*}" "${a#*:}"
done
sudo alsactl store
sudo loginctl enable-linger "$(id -un)"	# else logind deletes jackd's /dev/shm files at logout
sudo systemctl daemon-reload
sudo udevadm control --reload
sudo systemctl enable nura-jackd.service nura-a2jmidid.service nura-netjack-autoconnect.service
echo "installed; start: sudo systemctl start nura-jackd (or reboot)"
