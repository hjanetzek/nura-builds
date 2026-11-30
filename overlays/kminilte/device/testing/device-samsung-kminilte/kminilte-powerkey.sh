#!/bin/sh
# Samsung Galaxy S5 mini: burn-in protection for the AMOLED panel (device-samsung-kminilte,
# mainline kernel). The power key switches the screen off and on; the screen goes off by itself
# TIMEOUT seconds (default 300) after it was switched on (or the service started): a press
# off and on again keeps it on for another TIMEOUT. Held for LONG_PRESS seconds (default 3) the
# key powers the phone off (the screen switched on first as feedback). Key actions happen at
# the release: the press's length comes from the events' times.
# The panel through its backlight device: bl_power 4 = DCS display off (the EA8061V driver;
# brightness 0 alone still glows), also while an application owns the display (DRM master).
# The touchscreen is inhibited while dark. Run as root (OpenRC service kminilte-powerkey);
# logind ignores the key (logind.conf.d/50-kminilte-powerkey.conf).
find_input() {	# input device directory by name
	for d in /sys/class/input/input*; do
		[ "$(cat "$d/name" 2>/dev/null)" = "$1" ] && { echo "$d"; return 0; }
	done
	return 1
}
key=$(find_input gpio-keys) || { echo "no gpio-keys"; exit 1; }
ev=/dev/input/$(basename "$key"/event*)
bl=$(ls -d /sys/class/backlight/* | head -n 1)
timeout=${TIMEOUT:-300}
long=${LONG_PRESS:-3}
timer=

screen() {	# on|off
	# the touchscreen may come later (a probe retry): look it up each time
	touch=$(find_input cyttsp5)
	if [ "$1" = off ]; then
		[ -n "$touch" ] && echo 1 > "$touch/inhibited"
		echo 4 > "$bl/bl_power"
	else
		echo 0 > "$bl/bl_power"
		[ -n "$touch" ] && echo 0 > "$touch/inhibited"
	fi
	logger -t kminilte-powerkey "screen $1"
}

timer_stop() {
	[ -n "$timer" ] && kill "$timer" 2>/dev/null
	timer=
}

timer_start() {	# the screen off after $timeout seconds
	timer_stop
	( sleep "$timeout" && screen off && logger -t kminilte-powerkey "timeout ${timeout} s" ) &
	timer=$!
}

trap 'timer_stop; exit 0' TERM INT

screen on
timer_start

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
			timer_stop
			screen on
			logger -t kminilte-powerkey "held ${held} ms: power off"
			poweroff
		elif [ "$(cat "$bl/bl_power")" = 0 ]; then
			timer_stop
			screen off
		else
			screen on
			timer_start
		fi
		;;
	esac
done
