#!/bin/sh
# s2test: s2idle's device suspend/resume without sleeping (pm_test=devices, back after 5 s), with
# FIMD's frame rate before and after (the display pipeline must run again)
rate() { a=$(grep drm_fimd /proc/interrupts | awk '{print $2}'); sleep 1; b=$(grep drm_fimd /proc/interrupts | awk '{print $2}'); echo $((b - a)); }
echo 0 > /sys/class/graphics/fb0/blank; echo 0 > /sys/class/backlight/panel/bl_power
echo "before: fimd $(rate)/s, bl_power $(cat /sys/class/backlight/panel/bl_power)"
dmesg -C
echo devices > /sys/power/pm_test
echo freeze > /sys/power/state
echo none > /sys/power/pm_test
sleep 1
echo "after:  fimd $(rate)/s"
echo "*** after s2idle test $(date +%T) ***" > /dev/tty1
dmesg | grep -iE "exynos-drm|fimd|11c00000|11c80000|ea8061|panel|dsi|drm" | grep -vE "returned 0" | cut -c1-150 | head -20
