#!/bin/sh
# Samsung Galaxy S5 mini: burn-in protection for the AMOLED panel (device-samsung-kminilte,
# mainline kernel). The power key switches the screen off and on; the screen goes off by itself
# TIMEOUT seconds (default 300) after it went on, whoever switched it on (this service, the
# session's start): a press off and on again keeps it on for another TIMEOUT. Held for LONG_PRESS seconds (default 3) the
# key suspends the phone (s2idle: the screen off, processes frozen, devices suspended; USB
# networking and audio stop), a press wakes it with the screen on; held for POWEROFF_PRESS
# seconds (default 8) it powers the phone off (the screen switched on first as feedback). Key
# actions happen at the release: the press's length comes from the events' times.
# The kernel keeps the display pipeline over s2idle (kernel r17: restoring it after s2idle was
# unreliable on this phone); the panel goes dark through the backlight (bl_power: DCS display
# off) before, and back on after.
# The panel through its backlight device: bl_power 4 = DCS display off (the EA8061V driver;
# brightness 0 alone still glows), also while an application owns the display (DRM master).
# The touchscreen and the touch keys are inhibited while dark, the key LEDs off. Run as root (OpenRC service kminilte-powerkey);
# logind ignores the key (logind.conf.d/50-kminilte-powerkey.conf).
find_input() {	# input device directory by name
	for d in /sys/class/input/input*; do
		[ "$(cat "$d/name" 2>/dev/null)" = "$1" ] && { echo "$d"; return 0; }
	done
	return 1
}
# at boot the service may start before udev made the event device: wait for it (30 s)
i=0
until key=$(find_input gpio-keys) && ev=/dev/input/$(basename "$key"/event*) && [ -c "$ev" ]; do
	i=$((i + 1))
	[ $i -le 60 ] || { echo "no gpio-keys event device"; exit 1; }
	sleep 0.5
done
bl=$(ls -d /sys/class/backlight/* | head -n 1)
timeout=${TIMEOUT:-300}
long=${LONG_PRESS:-3}
poweroff_press=${POWEROFF_PRESS:-8}
resumed=0	# events from before this time (ms) were the wake press: ignored

screen() {	# on|off
	# the touchscreen may come later (a probe retry): look it up each time
	touch=$(find_input cyttsp5)
	keys=$(find_input tm2-touchkey)
	if [ "$1" = off ]; then
		[ -n "$touch" ] && echo 1 > "$touch/inhibited"
		# the touch keys too, and their LEDs off
		[ -n "$keys" ] && echo 1 > "$keys/inhibited"
		echo 0 > /sys/class/leds/tm2-touchkey/brightness 2>/dev/null
		echo 4 > "$bl/bl_power"
	else
		# the framebuffer unblanked too: a console blank leaves the backlight blanked (the
		# backlight core's fb blank state), which bl_power doesn't clear
		echo 0 > /sys/class/graphics/fb0/blank 2>/dev/null
		echo 0 > "$bl/bl_power"
		[ -n "$touch" ] && echo 0 > "$touch/inhibited"
		[ -n "$keys" ] && echo 0 > "$keys/inhibited"
		echo 255 > /sys/class/leds/tm2-touchkey/brightness 2>/dev/null
	fi
	logger -t kminilte-powerkey "screen $1"
}


# The timeout: a watcher switches the screen off TIMEOUT seconds after it went on, whoever switched it
# on (this service, the session's start, a script): the time it went on is in $stamp; a key press
# on restarts it. Checked every 10 s.
stamp=/run/kminilte-powerkey.on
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
				logger -t kminilte-powerkey "timeout ${timeout} s"
			fi
		else
			rm -f "$stamp"
		fi
	done
}

suspend() {	# s2idle until a wakeup source (the power key) fires, then the screen back on
	timer_stop
	screen off
	logger -t kminilte-powerkey "suspend (s2idle)"
	sync
	echo freeze > /sys/power/state
	logger -t kminilte-powerkey "resumed"
	screen on
	timer_start
	resumed=$(( $(date +%s) * 1000 + 999 ))	# busybox date: seconds only
}

watch_screen &
watcher=$!
trap 'kill $watcher 2>/dev/null; timer_stop; exit 0' TERM INT

# the console's own blanking off (300 s here): this service does it, and a console
# blank would keep the panel dark against bl_power (see screen())
printf '\033[9;0]' > /dev/tty1 2>/dev/null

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
	# the press that woke the phone (and anything queued before the resume finished)
	[ "$t" -lt "$resumed" ] && { pressed=; continue; }
	case $7 in
	1) pressed=$t ;;
	0)
		[ -n "$pressed" ] || continue
		held=$(( t - pressed )); pressed=
		logger -t kminilte-powerkey "released after ${held} ms"
		if [ $held -ge $(( poweroff_press * 1000 )) ]; then
			timer_stop
			screen on
			logger -t kminilte-powerkey "held ${held} ms: power off"
			poweroff
		elif [ $held -ge $(( long * 1000 )) ]; then
			logger -t kminilte-powerkey "held ${held} ms: suspend"
			suspend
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
