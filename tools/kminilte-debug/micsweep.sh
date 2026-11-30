#!/bin/sh
# micsweep: route one analog input at a time into the capture and measure it (speak continuously)
A="python3 /tmp/alsa.py set"
q() { $A "$1" "$2" >/dev/null; }
off() { for c in "IN2L PGA IN2LN Switch" "IN2L PGA IN2LP Switch" "IN1L PGA IN1LN Switch" "IN1L PGA IN1LP Switch" "IN2R PGA IN2RN Switch" "IN2R PGA IN2RP Switch" "IN1R PGA IN1RN Switch" "IN1R PGA IN1RP Switch" "MIXINL IN2L Switch" "MIXINL IN1L Switch" "MIXINR IN2R Switch" "MIXINR IN1R Switch"; do q "$c" off; done; }
for c in "IN1L Switch" "IN2L Switch" "IN1R Switch" "IN2R Switch"; do q "$c" on; done
for c in "IN1L Volume" "IN2L Volume" "IN1R Volume" "IN2R Volume"; do q "$c" 20; done
for c in "MIXINL IN2L Volume" "MIXINL IN1L Volume" "MIXINR IN2R Volume" "MIXINR IN1R Volume"; do q "$c" 1; done
q "AIF1ADC1 HPF Switch" on
q "MICBIAS2" on 2>/dev/null
echo 0 > /sys/class/graphics/fb0/blank
for t in "IN2L(N+P) MIXINL:IN2LN IN2LP" "IN1L(N+P) MIXINL:IN1LN IN1LP" "IN2R(N+P) MIXINR:IN2RN IN2RP" "IN1R(N+P) MIXINR:IN1RN IN1RP"; do
	name=${t%% *}; rest=${t#* }; mix=${rest%%:*}; pins=${rest#*:}
	off
	for p in $pins; do q "${p%[NP]} PGA $p Switch" on 2>/dev/null; q "$(echo $p | sed 's/\(IN[12][LR]\).*/\1/') PGA $p Switch" on; done
	src=$(echo ${pins%% *} | sed 's/\(IN[12][LR]\).*/\1/'); q "$mix $src Switch" on
	echo "*** speak at the bottom: input $name ***" > /dev/tty1
	sleep 0.5
	python3 /tmp/alsa.py record 3 2>/dev/null | tail -4 | awk -v n="$name" '{print n": "$0}'
done
echo "*** sweep done ***" > /dev/tty1
