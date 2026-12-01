#!/bin/sh
# s2real: a real s2idle (woken by the power key), the display reset DELAY s after the resume
d=${1:-3}
echo 0 > /sys/class/graphics/fb0/blank; echo 0 > /sys/class/backlight/panel/bl_power
echo "*** s2idle in 5 s, wake with power ***" > /dev/tty1
sleep 5
sync
echo freeze > /sys/power/state
logger -t s2real "resumed"
sleep $d
echo 1 > /sys/class/graphics/fb0/blank; sleep 0.5; echo 0 > /sys/class/graphics/fb0/blank
echo "*** resumed + $d s + DPMS ***" > /dev/tty1
logger -t s2real "display reset after $d s"
