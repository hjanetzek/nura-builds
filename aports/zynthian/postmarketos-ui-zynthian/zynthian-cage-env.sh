# Sourced by tinydm before it starts the session (cage): cage's own environment, which
# /etc/default/zynthian (read inside cage) comes too late for.
# - In QEMU (DMI vendor QEMU, as zynthian-session.sh's screen size): a software cursor
#   (WLR_NO_HARDWARE_CURSORS=1). cage puts the pointer on virtio-gpu's cursor plane, and QEMU's
#   hand-over of it to the host window (GTK, gl=on) is fragile: upside down or invisible on some
#   hosts.
# - Then /etc/default/zynthian-cage (absent by default): shell VAR=value lines, exported, for cage's
#   environment without editing this package (e.g. zynthian-ui's run_qemu.sh); its values win over
#   the QEMU default (WLR_NO_HARDWARE_CURSORS=0 there: the hardware cursor). Checked with sh -n
#   first: a syntax error would end tinydm's shell (no session at all). Files in
#   /etc/tinydm.d/env-wayland.d/ (sourced later) override both.
case "$(cat /sys/class/dmi/id/sys_vendor 2>/dev/null)" in
	QEMU*) export WLR_NO_HARDWARE_CURSORS=1 ;;
esac
if [ -f /etc/default/zynthian-cage ]; then
	if sh -n /etc/default/zynthian-cage; then
		set -a
		. /etc/default/zynthian-cage
		set +a
	else
		echo "zynthian: syntax error in /etc/default/zynthian-cage, not sourced"
	fi
fi
