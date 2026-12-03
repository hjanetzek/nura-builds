#!/bin/sh
# Samsung Galaxy S5 mini (mainline kernel): choose the audio output through the ALSA UCM profile
# "HiFi" of the card "Galaxy S5 mini" (WM1811), for sessions whose PipeWire runs the card's
# Pro Audio profile (wireplumber.conf.d/50-kminilte.conf: no ACP probing, no mixer handling), and
# remember it for the next boot.
# Usage: kminilte-audio speaker|headphones   switch (run as root)
#        kminilte-audio restore              the saved output, speaker by default
#        kminilte-audio follow               follow the headphone jack: headphones while a plug is
#                                            in, the speaker otherwise (the boot service)
#        kminilte-audio                      show the current output
# The WM1811's DAPM powers a newly routed output up while a stream runs: no stream restart needed.
state=/var/lib/kminilte/audio-output
card=hw:CARD=mini

ucm_device() {	# speaker -> Speaker, headphones -> Headphones
	case $1 in
	speaker) echo Speaker ;;
	headphones) echo Headphones ;;
	*) return 1 ;;
	esac
}

switch() {
	new=$(ucm_device "$1") || { echo "unknown output: $1" >&2; exit 1; }
	case $new in Speaker) old=Headphones ;; *) old=Speaker ;; esac
	# alsaucm forgets its state between runs: the other device is enabled and disabled again so
	# that its disable sequence runs (mixer controls only)
	alsaucm -c "$card" set _verb HiFi set _enadev "$old" set _disdev "$old" \
		set _enadev "$new" >/dev/null || exit 1
	mkdir -p "${state%/*}" && echo "$1" > "$state"
	echo "$1"
}

wait_card() {
	i=0
	until [ -e /proc/asound/mini ]; do
		i=$((i + 1)); [ $i -gt 60 ] && { echo "kminilte-audio: no sound card" >&2; exit 1; }
		sleep 1
	done
}

jack_plugged() {	# the machine driver's ALSA jack control
	amixer -c mini cget iface=CARD,name='Headphone Jack' 2>/dev/null | grep -q ': values=on'
}

jack_input() {	# the jack's input device (EV_SW, SW_HEADPHONE_INSERT)
	for d in /sys/class/input/input*; do
		case $(cat "$d/name" 2>/dev/null) in
		*" Headset") echo "/dev/input/$(basename "$d"/event*)"; return 0 ;;
		esac
	done
	return 1
}

case ${1:-} in
speaker|headphones) switch "$1" ;;
restore)
	wait_card
	out=$(cat "$state" 2>/dev/null)
	switch "${out:-speaker}"
	;;
follow)
	wait_card
	ev=$(jack_input) || { echo "kminilte-audio: no headset jack input" >&2; exit 1; }
	if jack_plugged; then switch headphones; else switch speaker; fi
	# struct input_event on armv7: 8 bytes time, u16 type, u16 code, s32 value;
	# EV_SW 5, SW_HEADPHONE_INSERT 2
	exec 3< "$ev"
	while :; do
		set -- $(dd bs=16 count=1 <&3 2>/dev/null | od -An -tu2 -w16)
		[ $# -ge 7 ] || continue
		[ "$5" = 5 ] && [ "$6" = 2 ] || continue
		if [ "$7" = 1 ]; then switch headphones; else switch speaker; fi
	done
	;;
"")
	if amixer -c mini cget name='SPKL DAC1 Switch' 2>/dev/null | grep -q ': values=on'; then
		echo speaker
	elif amixer -c mini cget name='Left Headphone Mux' 2>/dev/null | grep -q ': values=1'; then
		echo headphones
	else
		echo none
	fi
	;;
*) echo "usage: kminilte-audio [speaker|headphones|restore|follow]" >&2; exit 1 ;;
esac
