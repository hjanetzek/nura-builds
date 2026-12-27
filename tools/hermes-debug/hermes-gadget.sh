#!/bin/sh
# nura-builds DEBUG (Redmi Note 2 mainline bring-up): reconfigure the initramfs' configfs gadget
# g1 to ECM (instead of NCM) + ACM serial (getty on ttyGS0), to compare against NCM's errors
G=/sys/kernel/config/usb_gadget/g1
[ -d $G ] || exit 0
UDC=$(cat $G/UDC)
echo "" > $G/UDC
for l in $G/configs/c.1/*.usb* $G/configs/c.1/acm.*; do [ -L "$l" ] && rm "$l"; done
mkdir -p $G/functions/ecm.usb1 $G/functions/acm.GS0
ln -s $G/functions/ecm.usb1 $G/configs/c.1/
ln -s $G/functions/acm.GS0 $G/configs/c.1/
echo "$UDC" > $G/UDC
sleep 2
ip addr add 172.16.43.1/24 dev usb1 2>/dev/null; ip link set usb1 up 2>/dev/null
echo "hermes-gadget: ECM (172.16.43.1 on usb1) + ACM ttyGS0, UDC $UDC" > /dev/kmsg
( while :; do /sbin/getty -L 115200 ttyGS0 vt100; sleep 1; done ) >/dev/null 2>&1 &
