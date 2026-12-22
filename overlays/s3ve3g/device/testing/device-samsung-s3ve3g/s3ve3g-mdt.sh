#!/bin/sh
# MicroDexed-touch (package microdexed-touch) as the Samsung Galaxy S III Neo's session instead of
# zynthian, with JACK on the phone's sound card, as the logged-in user. Installed as
# /usr/bin/s3ve3g-mdt by device-samsung-s3ve3g, started by its service s3ve3g-mdt (OpenRC); the
# session is chosen with s3ve3g-session (zynthian or mdt).
#
# - with its display by default: MDT's own DRM backend (--display drm, MicroDexed-touch r121 on):
#   the dirty rectangles rotated and scaled straight into a DRM dumb buffer on the display's DRM
#   device (the one with a connector: card1, msm), no SDL video, no compositor; 480 frames with a
#   performance playing: B/Q 0.23, main thread 7 % (SDL kmsdrm + GL: 0.29, 9 %). An MDT without
#   --display gets SDL's kmsdrm driver on the GPU as before. The landscape UI rotated onto the
#   portrait panel (MDT_ROTATE, default 90: MDT's --rotate), with MDT's on-screen controls (touch);
#   the service switches the screen and the touchscreen on (s3ve3g-powerkey's timeout applies).
#   MDT_ARGS replaces the options ("--headless --audio": no display, the screen stays off). Played
#   also through a controller (Maschine JAM over hidraw), MIDI (ALSA sequencer) or MDT's control
#   port (127.0.0.1:5000); the phone's keys through that port
#   (s3ve3g-mdt-keys: volume = encoder, home = enter/back, back, menu = S1/sequencer start-stop)
# - audio (MDT_AUDIO, /usr/share/s3ve3g/jack.sh): "pipewire" by default: PipeWire and WirePlumber,
#   MDT through PipeWire's JACK (pw-jack; package pipewire-jack), JACK_PERIOD 480 frames (10 ms,
#   q6asm's smallest period; with r121 and 3 audio threads a performance plays without xruns;
#   zynthian's session keeps its own JACK_PERIOD). "jackd": jackd as for zynthian; MDT's SDL JACK output fails on jackd 1.9.22 (it
#   connects its ports before activating), so this is for a later MDT. SDL's ALSA output fails
#   here ("Host is down", as for ALSA's default device)
#   (microdexed-touch's launcher sets SDL_AUDIODRIVER=jack)
# - its SD card image in the user's data directory, made on the first start (microdexed-touch)
# Log: /tmp/mdt.log (/tmp/pipewire.log and /tmp/wireplumber.log or /tmp/jackd.log, keys:
# /tmp/mdt-keys.log)

# The boot splash first (it holds DRM master; MDT may draw later): told to quit, waited for (60 s)
if pgrep -x plymouthd >/dev/null; then
	sudo -n plymouth quit --retain-splash >/dev/null 2>&1 || true
fi
i=0
while pgrep -x plymouthd >/dev/null && [ $i -lt 600 ]; do
	sleep 0.1; i=$((i + 1))
done

# Another MDT and its key relay (a session started before): stopped (MDT ignores SIGTERM)
for p in $(pgrep -x mdt) $(pgrep -x s3ve3g-mdt-keys); do kill -9 "$p"; done

# MDT's period: 480 frames by default (zynthian's session has its own JACK_PERIOD)
export JACK_PERIOD="${JACK_PERIOD:-480}"
. /usr/share/s3ve3g/jack.sh
audio=${MDT_AUDIO:-pipewire}
wrap=
case $audio in
pipewire)
	s3ve3g_pipewire_start || exit 1
	wrap=pw-jack
	;;
jackd)
	s3ve3g_jack_start || exit 1
	;;
*) echo "MDT_AUDIO: pipewire or jackd, not $audio" >&2; exit 1 ;;
esac

# the phone's keys to MDT's control port (stopped by the service's stop, or the next start)
# (python3, not a dependency of the device package: without it, no relay)
if command -v python3 >/dev/null; then
	s3ve3g-mdt-keys > /tmp/mdt-keys.log 2>&1 &
else
	echo "no python3: the phone's keys aren't relayed to MDT" >&2
fi

# the display's DRM device: the card with a connector (card1 here: msm; card0 doesn't exist)
display_card() {
	local c
	for c in /sys/class/drm/card[0-9]; do
		ls -d "$c"-* >/dev/null 2>&1 && { echo "/dev/dri/${c##*/}"; return 0; }
	done
	return 1
}
if [ -z "${MDT_ARGS:-}" ] && microdexed-touch --help 2>&1 | grep -q -- '--display' &&
	card=$(display_card); then
	args="--audio --display drm:$card --rotate ${MDT_ROTATE:-90}"
else
	args=${MDT_ARGS:---audio --rotate ${MDT_ROTATE:-90}}
fi
case " $args " in
*" --display drm"*) ;;
*" --headless "*) ;;
*) export SDL_VIDEODRIVER=${SDL_VIDEODRIVER:-kmsdrm} ;;
esac
# shellcheck disable=SC2086 # several options
exec $wrap microdexed-touch $args > /tmp/mdt.log 2>&1
