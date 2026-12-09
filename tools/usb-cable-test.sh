#!/bin/sh
# usb-cable-test.sh: how good is a USB cable (and the port behind it), measured by the Xiaomi
# Redmi Note 2 (hermes, mainline: mt6332-charger + mt6332-auxadc) at its end.
#
#   tools/usb-cable-test.sh [STEPS_MA]      default steps: 200 450 1000 1500
#
# - data: the phone on this PC's USB bus (found by its serial, xiaomi-hermes): link speed
#   (480 = high speed; 12 = full speed only, poor data pairs) and the port. A cable that only
#   charges shows no phone at all, and then there's nothing to measure over SSH either.
# - power: the phone's charge current (constant_charge_current) stepped through STEPS_MA; for
#   each, after 4 s: the battery current (ISENSE - BATSNS over the 68 mOhm sense resistor,
#   average of 30 readings, about +-25 mA), the battery voltage and VBUS (VCHRIN). The charger
#   throttles itself when VBUS sags to ~4.5 V: a good cable and port keep VBUS near 5 V and the
#   battery current rising with the setting; a poor one sags and caps it. ICH limits the
#   charger's whole output: the phone's own load (a few 100 mA with the screen on) comes first,
#   so the battery current is negative at low settings.
# - at the end the charge current the driver chose for the charger type is set again.
#
# Environment: HERMES_HOST (default 172.16.45.1), KH (known_hosts), PASSWORD_FILE (the phone
# user's sudo password).
set -eu

HERMES_HOST=${HERMES_HOST:-172.16.45.1}
here=$(cd "$(dirname "$0")" && pwd)
KH=${KH:-$here/../out/hermes/hermes_known_hosts}
PASSWORD_FILE=${PASSWORD_FILE:-$here/../out/hermes/user-password.txt}
[ -f "$PASSWORD_FILE" ] || PASSWORD_FILE=$HOME/bastel/github/nura-builds-hermes/out/hermes/user-password.txt
STEPS=${*:-200 450 1000 1500}

# the data side, on this PC
dev=
for s in /sys/bus/usb/devices/*/serial; do
	[ "$(cat "$s" 2>/dev/null)" = xiaomi-hermes ] && dev=$(dirname "$s")
done
if [ -z "$dev" ]; then
	echo "data: the phone isn't on this PC's USB bus (a charge-only cable, a bad contact, or the" >&2
	echo "      phone is off / not on mainline): nothing to measure" >&2
	exit 1
fi
echo "data: $(basename "$dev"), $(cat "$dev/speed") Mbit/s ($(cat "$dev/version" | tr -d ' ')), $(cat "$dev/product")"
[ "$(cat "$dev/speed")" -ge 480 ] || echo "      not high speed: the cable's data pairs (or the port) are poor"

ssh -o BatchMode=yes -o ConnectTimeout=5 -o UserKnownHostsFile="$KH" user@"$HERMES_HOST" true ||
	{ echo "no SSH to user@$HERMES_HOST" >&2; exit 1; }

# the power side, on the phone (sudo reads the password, sh the rest of stdin)
{ cat "$PASSWORD_FILE"; cat <<EOF
S=/sys/class/power_supply/mt6332-charger
C=\$S/constant_charge_current
d=
for x in /sys/bus/iio/devices/iio:device*; do [ "\$(cat \$x/name)" = mt6332-auxadc ] && d=\$x; done
[ -n "\$d" ] && [ -w \$C ] || { echo "no mt6332-charger / mt6332-auxadc (mainline kernel?)"; exit 1; }
orig=\$(cat \$C)
echo "charger: \$(sed 's/.*\[\(.*\)\].*/\1/' \$S/usb_type), online \$(cat \$S/online), \$(cat \$S/status), set \$((orig / 1000)) mA by the driver"
printf '%8s %10s %8s %8s\n' set battery vbat vbus
for ma in $STEPS; do
	echo \$((ma * 1000)) > \$C
	sleep 4
	t=0
	for i in \$(seq 30); do
		t=\$((t + \$(cat \$d/in_voltage1_isense_raw) - \$(cat \$d/in_voltage0_batsns_raw)))
	done
	printf '%5s mA %7s mA %5s mV %5s mV\n' \$ma \$((t * 15625 / 30 / 68 / 10)) \
		\$((\$(cat \$d/in_voltage0_batsns_raw) * 15625 / 10000)) \
		\$((\$(cat \$d/in_voltage5_vchrin_raw) * 78125 / 10000))
done
echo \$orig > \$C
echo "charge current back to \$((orig / 1000)) mA"
EOF
} | ssh -o BatchMode=yes -o UserKnownHostsFile="$KH" user@"$HERMES_HOST" "sudo -S -p '' sh -s"
