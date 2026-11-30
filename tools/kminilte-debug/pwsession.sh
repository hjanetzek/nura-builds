#!/bin/sh
# pwsession: PipeWire + WirePlumber + pipewire-pulse for testing over SSH (no UI session)
export XDG_RUNTIME_DIR=/tmp/xdg-$(id -u)
mkdir -p -m700 $XDG_RUNTIME_DIR
eval $(dbus-launch --sh-syntax)
echo "export XDG_RUNTIME_DIR=$XDG_RUNTIME_DIR DBUS_SESSION_BUS_ADDRESS='$DBUS_SESSION_BUS_ADDRESS'" > $XDG_RUNTIME_DIR/env
pipewire > /tmp/pw.log 2>&1 &
sleep 2
wireplumber > /tmp/wp.log 2>&1 &
pipewire-pulse > /tmp/pwp.log 2>&1 &
