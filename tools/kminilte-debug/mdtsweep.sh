#!/bin/sh
# mdtsweep: MicroDexed-touch under PipeWire at several quanta; per quantum: PipeWire restarted with
# that fixed quantum, MDT restarted on the display, its sequencer started (control port, S1),
# 10 s settling, 30 s measured: MDT's xruns and the sink's ERR count (pw-top)
export XDG_RUNTIME_DIR=/tmp/xdg-$(id -u)
mkdir -p ~/.config/pipewire/pipewire.conf.d
level() {	# the speaker sink's output level (dBFS, integer) over 2 s
	timeout 2 pw-record -P "{ stream.capture.sink=true }" --target alsa_output.platform-sound.HiFi__Speaker__sink --rate 48000 --channels 2 --format s16 /tmp/mon.wav 2>/dev/null
	python3 -c "
import struct,math
d=open('/tmp/mon.wav','rb').read(); i=d.find(b'data')+8; s=struct.unpack('<%dh'%((len(d)-i)//2), d[i:i+(len(d)-i)//2*2])
print(int(20*math.log10((math.sqrt(sum(x*x for x in s)/max(1,len(s))) or 1)/32768)))"
}
stopall() { pkill -9 -x mdt; pkill -x wireplumber; pkill -x pipewire-pulse; pkill -x pipewire; sleep 1; }
for q in ${QUANTA:-512 960 1024 1536 2048}; do
	stopall
	printf 'context.properties = {\n default.clock.rate = 48000\n default.clock.allowed-rates = [ 48000 ]\n default.clock.quantum = %s\n default.clock.min-quantum = %s\n default.clock.max-quantum = %s\n}\n' $q $q $q > ~/.config/pipewire/pipewire.conf.d/50-kminilte.conf
	setsid sh /tmp/pwsession.sh </dev/null >/dev/null 2>&1
	sleep 6
	. $XDG_RUNTIME_DIR/env
	pw-metadata -n settings 0 clock.force-quantum $q >/dev/null
	(SDL_VIDEODRIVER=kmsdrm setsid pw-jack microdexed-touch --audio --rotate 90 </dev/null > /tmp/mdt-$q.log 2>&1 &)
	sleep 14
	[ -n "$THREADS" ] && printf "audiothreads %s\n" "$THREADS" | nc -u -w1 127.0.0.1 5000 >/dev/null
	# the pattern started (CC 115) and checked on the sink's monitor: pressed again until it sounds
	tries=0
	while :; do
		# CC 115 through a virtual MIDI device: the transport toggle, independent of the page
		python3 /tmp/mdtplay.py >> /tmp/mdtplay.log 2>&1
		sleep 3
		[ "$(level)" -gt -60 ] && break
		tries=$((tries + 1)); [ $tries -ge 6 ] && { echo "quantum $q: pattern didn't start"; break; }
	done
	sleep 10
	e0=$(pw-top -b -n 2 2>/dev/null | awk '/microdexed/ {e=$9} END {print e+0}')
	n0=$(wc -l < /tmp/mdt-$q.log)
	sleep ${WINDOW:-30}
	top=$(pw-top -b -n 2 2>/dev/null | grep microdexed | tail -1)
	e1=$(echo "$top" | awk '{print $9+0}')
	x=$(tail -n +$n0 /tmp/mdt-$q.log | awk '/xruns/ {s+=$4} END {print s+0}')
	rt=$(ps -o pid,rtprio,comm 2>/dev/null | grep -E "mdt|pipewire" | tr -s ' ' | tr '\n' ';')
	lvl=$(level)
	echo "${GOV:-} quantum $q: level $lvl dBFS, xruns(${WINDOW:-30}s) $x, ERR +$((e1 - e0)), busy $(echo "$top" | awk '{print $5, "B/Q", $8}'), quant $(echo "$top" | awk '{print $3}')"
done
