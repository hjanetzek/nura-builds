#!/bin/sh
# Samsung Galaxy S III Neo: burn-in protection for the AMOLED panel (device-samsung-s3ve3g). The
# power key switches the screen off and on; the screen goes off by itself TIMEOUT seconds (default
# 300) after it went on, whoever switched it on (this service, the session's start): a press off
# and on again keeps it on for another TIMEOUT (as the S5 mini's kminilte-powerkey). Held for
# LONG_PRESS seconds (default 3) the key powers the phone off (the screen switched on first as
# feedback). Key actions happen at the release: the press's length comes from the events' times.
# The panel through its backlight device (bl_power: display off and sleep in, without DRM master,
# so also while a Qt eglfs application owns the display); the touchscreen inhibited while dark.
# Run as root (OpenRC service / systemd unit s3ve3g-powerkey); logind ignores the key
# (logind.conf.d/50-s3ve3g-powerkey.conf).
find_input() {	# input device directory by name
	for d in /sys/class/input/input*; do
		[ "$(cat "$d/name" 2>/dev/null)" = "$1" ] && { echo "$d"; return 0; }
	done
	return 1
}
key=$(find_input pm8941_pwrkey) || { echo "no pm8941_pwrkey"; exit 1; }
touch=$(find_input "MELFAS MMS114 Touchscreen")
ev=/dev/input/$(basename "$key"/event*)
bl=$(ls -d /sys/class/backlight/* | head -n 1)

screen() {	# on|off
	if [ "$1" = off ]; then
		[ -n "$touch" ] && echo 1 > "$touch/inhibited"
		echo 4 > "$bl/bl_power"
		timer_stop
	else
		# the framebuffer unblanked too: a console blank keeps the backlight blanked
		echo 0 > /sys/class/graphics/fb0/blank 2>/dev/null
		echo 0 > "$bl/bl_power"
		[ -n "$touch" ] && echo 0 > "$touch/inhibited"
		timer_start
	fi
	logger -t s3ve3g-powerkey "screen $1"
}

timeout=${TIMEOUT:-300}
long=${LONG_PRESS:-3}

# The timeout: a watcher switches the screen off TIMEOUT seconds after it went on, whoever switched it
# on (this service, the session's start, a script): the time it went on is in $stamp; a key press
# on restarts it. Checked every 10 s.
stamp=/run/s3ve3g-powerkey.on
timer_start() { date +%s > "$stamp"; }
timer_stop() { rm -f "$stamp"; }
watch_screen() {
	local now since
	while :; do
		sleep 10
		if [ "$(cat "$bl/bl_power")" = 0 ]; then
			now=$(date +%s)
			[ -f "$stamp" ] || echo "$now" > "$stamp"
			since=$(cat "$stamp" 2>/dev/null || echo "$now")
			if [ $(( now - since )) -ge "$timeout" ]; then
				screen off
				logger -t s3ve3g-powerkey "timeout ${timeout} s"
			fi
		else
			rm -f "$stamp"
		fi
	done
}

watch_screen &
watcher=$!
trap 'kill $watcher 2>/dev/null; timer_stop; exit 0' TERM INT
# the console's own blanking off: this service does it
printf '\033[9;0]' > /dev/tty1 2>/dev/null

# struct input_event on armv7: 8 bytes time (32-bit seconds and microseconds), u16 type, u16 code,
# s32 value; EV_KEY 1, KEY_POWER 116 (value 1 press, 0 release, 2 autorepeat)
exec 3< "$ev"
pressed=
while :; do
	set -- $(dd bs=16 count=1 <&3 2>/dev/null | od -An -tu2 -w16)
	[ $# -ge 8 ] || continue
	# fields (u16): seconds 1-2, microseconds 3-4, type 5, code 6, value 7 (low half)
	[ "$5" = 1 ] && [ "$6" = 116 ] || continue
	t=$(( ($1 + $2 * 65536) * 1000 + ($3 + $4 * 65536) / 1000 ))	# ms
	case $7 in
	1) pressed=$t ;;
	0)
		[ -n "$pressed" ] || continue
		held=$(( t - pressed )); pressed=
		if [ $held -ge $(( long * 1000 )) ]; then
			screen on
			logger -t s3ve3g-powerkey "held ${held} ms: power off"
			poweroff
		elif [ "$(cat "$bl/bl_power")" = 0 ]; then
			screen off
		else
			screen on
		fi
		;;
	esac
done
