# NetJACK2 between the ODROID N2 and a Pixel 3 over USB (CDC-NCM)

The box idea (the user's test plan, maintained by the pico-sd-expander session): the ODROID N2
with the CS42448 (docs/odroid-n2-cs42448.md) is the only audio hardware and the NetJACK2 master;
a phone (Pixel 3, sdm845, postmarketOS) plugged into the N2's USB 3 port runs MicroDexed-touch
(MDT) with its UI and sends its audio to the N2 as a NetJACK2 slave, in the N2's clock domain
(no resampling). In use the phone only sends audio (phone -> CS42448 outputs); the return path is
only used for measuring.

State 2026-12-12: the link runs at 128 frames (2.67 ms) with network latency 1: 30 min without a
gap or an xrun, round trip phone -> N2 -> phone 8.0 ms (digital); phone -> CS42448 output about
9.6 ms (8.3 to 10.9 ms, see below).

## As services (the box boots by itself)

`tools/odroid-n2/box/` (2026-12-12/14; install.sh on each device):
- **N2**: `nura-jackd` (jack2 on the CS42448, 64 frames, `-I netmanager`, TimeoutStopSec=5:
  with a slave connected it took over 90 s on SIGTERM), `nura-a2jmidid` (RT; TimeoutStopSec=3,
  it took 68 s to stop), `nura-netjack-autoconnect` (an inactive JACK client, once a second: every
  slave's `from_slave_K` -> `system:playback_K`, `system:capture_J` -> `to_slave_J`, hardware
  keyboards -> `midi_to_slave_1`; so a slave or keyboard coming back is wired again); a2jmidid and
  the auto-connect BindsTo and PartOf nura-jackd; a udev rule for cdc_ncm's tx timer; the mixer via
  `alsactl store`; linger. The kernel r9 has the first-start capture fix.
- **Pixel 3**, JACK only: jack2 from apk instead of pipewire-jack (postmarketos-ui-zynthian r30
  and r34 only recommend pipewire-jack and pipewire-tools), PipeWire and WirePlumber masked for
  all users. Two modes, `nura-mode box|zynthian [--boot]` (isolate, `--boot`: the default):
  `nura-box.target` (`nura-box-quiet`: zynthian-webconf off, its audioplayer was a non-RT client
  in the slave's 64-frame graph and the N2 lost the slave over and over; `nura-jackd-net`;
  `nura-mdt-box`: MDT with `MDT_BIN` from /etc/default/nura-box; `nura-mdt-keep`: keeps MDT's
  outputs on playback_1/2) and `nura-zynthian.target` (`nura-jackd-alsa` on the phone's audio,
  UCM HiFi/Speaker1, then tinydm's zynthian session and webconf; not tested by ear yet). The
  targets Want their units (Requires stopped the mode when MDT restarted) and conflict.
- **When the master goes away and comes back** (the N2 rebooted), the slave registers its ports
  anew and their connections are gone: MDT's MIDI reconnected, its audio didn't (MDT connected
  once, at start). mdt branch `jack-late` (355bc68a, the multicore-plugins session): `--jack-connect
  auto` watches port registrations for MDT's whole run; tested with the N2's jackd restarted and
  no keeper: "Physical playback ports appeared", out_l/out_r connected again. The keeper stays as a
  safety net until a release has it.

## PipeWire's NetJACK2 driver as slave (the Duet over Wi-Fi, 2026-12-15)

The Duet (kick-duet, mt8183, PipeWire 1.6.12, zynthian) as a second slave of the N2 (period 256),
over the home network (Wi-Fi; the N2 on Ethernet): `pw-cli -m load-module
libpipewire-module-netjack2-driver "{ net.ip = <N2> source.port = 19000 netjack2.client-name =
kick-duet netjack2.latency = N driver.mode = duplex audio.ports = 2 midi.ports = 1 }"` (a transient
user unit). What it took:
- both firewalls (postmarketOS' nftables, policy drop): on the N2 UDP from the LAN
  (`tools/odroid-n2/box/60_nura_netjack_lan.nft`), on the Duet UDP from the N2 only
  (`60_nura_netjack_from_n2.nft`): the master answers from another port, which "established"
  doesn't cover
- `source.port = 19000`: the driver binds a random local port by default, jack2's master
  answers to the slave's port 19000 (tcpdump)
- jack2's netmanager keeps a slave's first address under its name: after the port change it
  still sent to the old random port until the N2's jackd restarted
Then it connects: "NETJACK2 to/from odroid-n2" nodes, `netjack2_driver_receive` drives the Duet's
graph (quantum 256), zynthian's MIDI router takes `capture_midi0` by itself, its mixer moved by
hand to `netjack2_driver_send:playback_AUX0/1`; pw-top on the Duet: no errors.

But the N2 suffers: thousands of "kick-duet was not finished" in a few minutes (with network
latency 2 and 6 alike), reconnects, and the N2's whole graph (the Pixel and the CS42448 too) held
up. The cause: PipeWire's driver always announces sync mode (`follower_sync_mode = 1`, fixed in
module-netjack2-driver.c), so jack2's master waits for its packet every cycle; Wi-Fi's jitter (ping
N2 -> Duet 2.8 / 7.1 / 33.9 ms min/avg/max, USB to the Pixel 0.37 / 0.67 / 0.91) stalls it.
jack2's own slave runs async (the master doesn't wait; a late packet only shifts by a period).
So: PipeWire as NetJACK2 slave needs a link with jitter well under a period (USB, Ethernet), not
Wi-Fi, and a stalling sync slave holds up all of the master's slaves. Not tried: PipeWire's driver
over USB (the Pixel), PipeWire as master (`module-netjack2-manager`). The Duet's driver is stopped
again (zynthian back on its speaker). Decision (the user): no NetJACK2 over Wi-Fi; both firewall
rules removed again (kept in tools/odroid-n2/box/ for a wired LAN slave, e.g. over Ethernet).
PipeWire's driver over USB on the Pixel (for its per-client quantum and relinking to the internal
audio without restarting clients) was dropped before measuring (the user: not if PipeWire needs a
higher latency): in sync mode the N2 needs the slave's packet back in the same cycle, so the
network-latency buffer that keeps jack2's async slave stable at 64 frames doesn't apply. The
Pixel stays JACK only.

## A Raspberry Pi 4 (zynthian V4 kit) as box master (2026-12-29)

The box master is no longer N2-only: nura-jackd.service takes the card and channels from
/etc/default/nura-box (NURA_BOX_PLAYBACK, NURA_BOX_CAPTURE, NURA_BOX_OUTCH, NURA_BOX_INCH; the
defaults are the N2's CS42448), install.sh works on Arch too (pacman; NetworkManager, nftables and
the CS42448 mixer routing only where they exist; jack.py from a venv or already in
/usr/lib/nura-box). The Pi 4 with the V4 kit runs arch-builds' raspberrypi-4 image (Arch Linux ARM,
linux-rpi; docs/devices/raspberrypi-4.md there) with the HifiBerry DAC+ ADC Pro
(hw:sndrpihifiberry, 2 in, 2 out) at 64 frames; the netmanager listens, no xrun in a minute
without a slave. It takes the N2's place on the Duet's cable (172.16.46.1); only one box master per
network, both have that address. Plan: the Pi as the controller for zynthian on the Duet, then
netbooted from the Duet.

The Duet on Arch (2026-12-29): zynthian-kiosk (greetd, cage) takes either JACK since 1-4; phone/install.sh
installs jack2 there (it replaces pipewire-jack), masks and stops PipeWire, points the units at
greetd.service instead of tinydm.service (detected by tinydm-run-session, as the kiosk names
tinydm.service an alias of greetd), puts JACK_NO_START_SERVER into the kiosk's
/usr/lib/zynthian-kiosk/device.d/90-nura-box.conf, and stops/starts zynthian-webconf as the system
service it is there. Without Landlock in the Duet's kernel pacman's download sandbox fails: the
installers then pass --disable-sandbox-filesystem. Measured: zynthian mode (jackd on the Duet's
speaker, 256) ready 6 s after the switch; box-zynthian against the Pi: the Pi went to 256 frames,
zynthian's output on the HifiBerry, no master xrun in a minute. Found on the way:
nura-netjack-autoconnect's port patterns used \d, which musl's regex (Alpine, the N2) takes and
glibc's (Arch) doesn't: on the Pi nothing matched; now [0-9].

zynthian on the Pi itself (2026-12-29): zynthian-hw (zyncoder-hw), zynthian-kit V4, zynthian-ui-testing,
the ZynScreen through fbtft; started at boot by nura-zynthian-fb.service (Qt linuxfb on /dev/fb0 as
jeff, after nura-jackd; enabled by hand on the Pi). For fm1player's remote surface (zynthian-ui branch
remote-surface): the Pi's ZYNTHIAN_REMOTE_HOST=172.16.46.2 and S1 = REMOTE_TOGGLE in its
zynthian_envars.sh, the Duet's ZYNTHIAN_UI_WS_BIND=0.0.0.0 in the kiosk's device.d/90-nura-box.conf.

A master restart stalls the slave's running zynthian (2026-12-29): its JACK clients stay "not
finished", and zynthian hangs at shutdown in zynmod_end (closing its JACK client) until it's
killed; a new zynthian runs fine. Seen twice on the Duet with the Pi as master. The second time the
master's restart came from nura-netjack-autoconnect's hang watchdog: while the netmanager took the
Duet's slave in (the kiosk restarted), jackd didn't answer for over 5 s. The watchdog's limit is
20 s now (--hang 20). Still open: the slave side recovering by itself (restarting zynthian when the
master comes back).

## The Duet over Ethernet (direct cable, 2026-12-15)

The Duet has no USB gadget path (its only USB port sits behind an onboard USB 2.0 hub, see
docs/kernel-fork.md's device table and the kukui device tree: `dr_mode = "host"`, hub `05e3:0610`),
so its wired link to the N2 is a USB Ethernet adapter: RTL8153 (`0bda:8153`, driver r8152, firmware
from linux-firmware-rtl_nic) behind a VIA USB 2.0 hub, a direct cable to the N2's end0.
- No DHCP on that cable. NetworkManager's automatic profiles gave up after the DHCP timeout and took
  the link down (on the Duet with a new random MAC), so the link lasted about a minute. Both ends
  now have a profile `nura-wired`: on the N2 (install.sh) DHCP without a timeout plus the IPv4
  link-local address beside it (169.254.x, also on the router); on the Duet (by hand) the same
  since 2026-12-27 (before: link-local and the fixed address only, so a LAN cable got no address):
  `nmcli c add type ethernet con-name nura-wired ifname "*" match.driver r8152
  ethernet.cloned-mac-address permanent ipv4.method auto ipv4.dhcp-timeout infinity
  ipv4.link-local enabled ipv4.addresses 172.16.46.2/24 ipv6.method auto ipv6.may-fail yes
  ethtool.coalesce-rx-usecs 0` (on the N2 cable DHCP never answers and the link stays up with
  link-local and 172.16.46.2; on a LAN port it gets a DHCP address and the default route, metric
  100 before Wi-Fi's 600). The automatic "Wired connection 1" is set to autoconnect no.
- Firewalls: UDP from 169.254.0.0/16 only, on the N2 on end0 (`60_nura_netjack_wired.nft`), on the
  Duet on enu* (`60_nura_netjack_wired_slave.nft`). The LAN rule of the Wi-Fi test stays unused.
- SSH to the N2 over the Duet: `ssh -J jeff@kick-duet.local jeff@<N2's fe80 or 169.254 address>%<if>`;
  the Duet's sshd allows local forwarding for jeff (`/etc/ssh/sshd_config.d/60-nura-jump.conf`,
  Alpine's default is AllowTcpForwarding no). The Duet has no ssh client.
- Fixed addresses on the cable beside link-local: N2 172.16.46.1/24 (in its nura-wired profile,
  next to DHCP), Duet 172.16.46.2/24 (one /24 per device, like the phones' USB networks).
- Ping (Duet -> N2, 3000 pings, 1 ms interval, 1200 bytes; USB 2.0 High Speed, gigabit link,
  autosuspend already off): 0.66 / 0.96 / 1.85 ms (min/avg/max) with the r8152's receive
  coalescing (250 µs; ethtool shows it as "rx-usecs: 250000", the driver counts ns), 0.50 / 0.72 /
  2.24 with `ethtool.coalesce-rx-usecs 0` in the Duet's nura-wired profile (as fast as the Pixel's
  USB link, 0.61 avg). The N2 side has its defaults (no ethtool there; no internet on the cable).
- Box mode on the Duet: phone/install.sh as on the Pixel (jack2 instead of pipewire-jack;
  pipewire-jack-dev, which held it, swapped for jack-dev), /etc/default/nura-box with
  NURA_BOX_MASTER=172.16.46.1, NURA_UCM_DEVICE=Speaker, MDT_BIN (the N2's jack-late build, copied).
  Slave kick-duet-mdt at 64 frames, sound on the CS42448. With the governor schedutil MDT (57-69 %
  of a core) was "not finished" about 130 times a minute (the user: 128 frames seemed the
  minimum); with performance 1-2 a minute: nura-box-performance.service (both box targets).
- MDT's panel rotation is 270 (90 was upside down, on the Pixel too): NURA_MDT_ROTATE.
- Mode switch with zynthian running (2026-12-21): zynthian lost its JACK server under it
  (nura-jackd-alsa stopped while tinydm stayed), hung printing "Server is not running" until its
  launcher killed it after 30 s, and the next session's launcher waited for that (the "zynthian
  takes ages to start"); a client of the hanging zynthian also started a JACK server of its own
  (jackd -T -d alsa), which kept the NetJACK2 slave from starting ("default server already
  active"). Now nura-mode stops tinydm first (with its server still there it stops in about 1 s),
  the JACK units count as started only once their ports are there (ExecStartPost
  nura-jack-wait-port, at most 20 s), the isolate starts tinydm after them, and the session has
  JACK_NO_START_SERVER=1 (/etc/tinydm.d/env-wayland.d/50-nura-jack.sh). Measured on the Duet:
  box-zynthian -> zynthian 5 s until zynthian's output is connected; zynthian -> box-zynthian 38 s,
  most of it the N2 restarting jackd for 256 frames (the Pixel's MDT had held it at 64).

## The link: CDC-NCM

- The Pixel 3 already offers CDC-NCM as its pmOS USB network (configfs gadget `g1`, function
  `ncm.usb0`, 172.16.42.1/16; its unudhcpd gives the host 172.16.42.2). On the N2: `cdc_ncm`,
  interface `usb1`, behind the N2's GenesysLogic USB 3.1 hub. Speed: SuperSpeed
  (`/sys/class/udc/a600000.usb/current_speed` on the phone). The phone charges from the N2 (CDP,
  about 1.4 A).
- **Ping RTT** (1000 pings, 1 ms interval, N2 -> phone): 1.48 / 2.12 / 3.02 ms (min/avg/max)
  with cdc_ncm's defaults. The host driver aggregates up to `tx_timer_usecs` (400 µs) before
  sending: with `echo 0 > /sys/class/net/usb1/cdc_ncm/tx_timer_usecs` on the N2: 0.48 / 0.61 /
  0.96 ms. The rest is mostly the gadget's own aggregation timer (fixed in f_ncm). Runtime
  setting only so far (to make permanent: a udev rule on the N2).

## JACK on both ends

N2 (master), jack2 1.9.22 from Alpine (`jack`; it has jackd and the internal clients, no
example tools):

```
sudo systemd-run --unit=nura-jackd --collect --uid=jeff --gid=jeff -p SupplementaryGroups=audio \
  -p LimitRTPRIO=95 -p LimitMEMLOCK=infinity -E HOME=/home/jeff -E JACK_NO_AUDIO_RESERVATION=1 \
  jackd -R -P 80 -t 2000 -I netmanager -d alsa --playback=hw:ODROIDN2,0 --capture=hw:ODROIDN2,3 \
  --rate=48000 --period=128 --nperiods=2 --outchannels=8 --inchannels=6
```

Pixel 3 (slave): its `pipewire-jack` provides libjack, and `postmarketos-ui-zynthian` depends
on it by name, so jack2 can't be installed next to it. Instead `apk fetch jack` unpacked into
`~/jack2` (jackd and libjack from there, `LD_LIBRARY_PATH=~/jack2/usr/lib`,
`JACK_DRIVER_DIR=~/jack2/usr/lib/jack`); PipeWire (`pipewire.socket`, `pipewire-pulse.socket`,
`wireplumber`, the services) and the UI (`tinydm`, i.e. cage and zynthian; the user service
`zynthian-webconf`) stopped for the tests, nothing uninstalled or disabled (a reboot brings them
back):

```
sudo systemd-run --unit=nura-jackd-net --collect --uid=jeff --gid=jeff -p SupplementaryGroups=audio \
  -p LimitRTPRIO=95 -p LimitMEMLOCK=infinity -E HOME=/home/jeff -E JACK_NO_AUDIO_RESERVATION=1 \
  -E LD_LIBRARY_PATH=/home/jeff/jack2/usr/lib -E JACK_DRIVER_DIR=/home/jeff/jack2/usr/lib/jack \
  /home/jeff/jack2/usr/bin/jackd -R -P 80 -t 2000 -d net --multicast-ip=172.16.42.2 \
  --client-name=pixel3 --latency=1
```

The master's IP as `--multicast-ip` (no multicast route needed). The N2 then has a client
`pixel3` with `to_slave_1..6` (to the phone) and `from_slave_1..8` (from it); nothing is
connected automatically. Both jackds run SCHED_FIFO (N2: 80 for the ALSA driver, 75 for the
netmanager's threads; Pixel: 80). The Pixel's kernel is `PREEMPT` (not RT), 1000 Hz.

Pitfalls (each cost a round):
- **jackd's ALSA and net drivers misparse short options with values** in this build (`-r 48000
  -p 128` came out as rate, period and channels all 48000; `-P hw:...` as no device): use the long
  forms with `=`.
- **systemd-logind deletes a user's `/dev/shm` files when their last session ends**
  (`RemoveIPC=yes`): with jackd started from an SSH session or as a unit, the next SSH logout
  removed its socket and shm files while it kept running, and clients couldn't connect any more.
  `loginctl enable-linger jeff` on both devices (set 2026-12-12).
- **A JACK client that finds no server starts its own** and on the way removes the running
  server's files: clients always with `JACK_NO_START_SERVER=1` / `no_start_server=True`.
- **A client started from SSH gets no RT priority** (`ulimit -r` is 0 for jeff; "Cannot use
  real-time scheduling (RR/75)"): test clients also as units with `LimitRTPRIO=95`
  (`systemd-run --pipe --wait`).
- jackd needs `JACK_NO_AUDIO_RESERVATION=1` (no D-Bus session).
- Restarting the slave without stopping the master: the master logs some hundred "Process error"
  for 2 s until it notices; harmless, but restart master and slave in that order when changing the
  period.

## Measurements

Tools: `tools/odroid-n2/netjack-counter.py` on the slave (a sample counter as float through the
link and back; round trip per block, gaps = lost or late packets), `tools/odroid-n2/netjack-master-loop.py`
on the N2 (loops `from_slave_1` back to `to_slave_1` and to `system:playback_7`, by connections
only), `tools/odroid-n2/jack-impulse-delay.py` (clicks through an analog loop). Python
`JACK-Client` in a venv (`~/jackvenv`) on both.

Digital round trip phone -> N2 -> phone, no gaps and no xruns in any of these runs:

| period | network latency | round trip | duration |
|---|---|---|---|
| 256 (5.33 ms) | 5 (default) | 1792 frames, 37.3 ms (7 periods) | 3 min |
| 256 | 2 | 1024 frames, 21.3 ms (4 periods) | 60 s |
| 256 | 1 | 768 frames, 16.0 ms (3 periods) | 60 s |
| 128 (2.67 ms) | 1 | 384 frames, 8.0 ms (3 periods) | 60 s |

**30 min at 128 frames, network latency 1** (counter client and the N2's loop as above, the
N2 also writing the counter to the unconnected OUT7): 675 000 blocks, no gap, no client xrun, no
xrun, lost-packet or error line in either jackd's log; the round trip 384 frames throughout.

Analog (the loop cable OUT1/2 -> IN1/2, `jack-impulse-delay.py`, 19 clicks each, all alike):

| path | round trip |
|---|---|
| on the N2: OUT1 -> cable -> IN1 | 408 frames, 8.50 ms (3 periods + 24 frames of DAC and ADC filters) |
| phone -> N2 -> OUT1 -> cable -> IN1 -> N2 -> phone | 664 frames, 13.83 ms |
| phone -> N2 -> phone, digital (above) | 384 frames, 8.00 ms |

The analog leg adds 280 frames to the digital loop: 2 periods of the N2's playback buffer and the
converters. **Phone -> CS42448 output** (the path used, one way; not measurable directly without a
common clock): the network's forward share of the 384-frame round trip plus the N2's playback
side (256 frames and about 12 of the DAC filter): about 460 frames, 9.6 ms, if the network splits
evenly; 8.3 to 10.9 ms for a forward share of 1 to 2 of its 3 periods.

**MDT on the phone, output through the N2** (2026-12-12): `microdexed-touch` r121 from the
release, as a unit (`-p "SupplementaryGroups=audio video input"`, `LimitRTPRIO=95`,
`LimitMEMLOCK=infinity`, `LD_LIBRARY_PATH=~/jack2/usr/lib`, `JACK_NO_START_SERVER=1`):
`microdexed-touch --display drm --rotate 90 --touch auto --audio-driver jack --jack-connect auto`
(DRM dumb buffer, no SDL or GPU; the panel 1080x2160 portrait, MDT 720x360 at scale 3; touch
stmfts). MDT's out_l/out_r -> the slave's system:playback_1/2 -> on the N2 `pixel3:from_slave_1/2`
-> `system:playback_1/2` (CS42448 OUT1/2). The user played and edited performances: works well.
`/dev/cpu_dma_latency` is denied to MDT (no PM QoS request: the phone's deep idle states stay
allowed). A live performance with a modal resonator: JACK DSP load (the graph's time per period)
median 6.0 %, max 6.5 % (MDT's own display: 6 %); per thread over 20 s of playing, in % of one
core: mdt-audio1 4.7, mdt-audio2 4.7, mdt (the JACK callback) 4.2 (all SCHED_FIFO 75),
mdt-sketch 3.1, the main thread 1.4, mdt-timer 0.8, jackd 0.9: 19.8 % of one core in all (of 8).

**Stress test as on the S5 mini** (2026-12-12, 128 frames, network latency 1): MDT's
`port/tools/dexed_poly.py` (held Dexed notes through the control port, 12-s windows, 1 thread /
3 threads never split / 3 threads automatic), xruns from `tools/odroid-n2/jack-xrun-log.py` on
the phone (JACK's xrun callback, DSP load per second) and both jackds' logs, per window:

| notes | 1 thread | 3 never | 3 auto | with the sequencer: 1 | 3 auto |
|---|---|---|---|---|---|
| 1 | 131 | 94 | 93 | 168 | 120 |
| 16 | 180 | 130 | 114 | 205 | 137 |
| 32 | 233 | 142 | 142 | 254 | 161 |
| 64 | 296 (max 409) | 178 (max 269) | 179 (max 262) | 353 | 205 |

(block µs, mean, of a 2667-µs period; "with the sequencer": a performance with the modal
resonator on channel 14 and OB-Xd on 15, its sequencer running at 99 bpm). No xrun in any window,
nothing in either jackd's log; DSP load (JACK) mean 6.6 %, max 12.1 % (sweep), 8.0 / 14.5 %
(sweep with the sequencer). **5-min soak**: 64 Dexed notes, 3 threads, the sequencer running:
block 201 / 340 µs, 0 xruns, DSP load mean 8.5 %, max 9.3 %. For comparison the S5 mini (Exynos
3470) runs 64 notes at about 0.5 of the period. MDT's "1 blocks silent (audio lock held)" during
the sweeps: the script's own configuration switches and counter reads.

**64 frames** (2026-12-12): MDT built with `-DMDT_AUDIO_BLOCK_SAMPLES=64` (a test package
`microdexed-touch-2.0.13_git20261211053942-r900` from the multicore-plugins session, mdt main
79fccf5f, `apk add --allow-untrusted`), both jackds at 64 frames (1.33 ms), network latency 1:
- the counter: 2 min, no gap, no xrun; round trip 192 frames, 4.0 ms
- the Dexed sweep (no sequencer), block µs mean, of 1333: 1 note 68 / 35 / 35 (1 thread / 3
  never / 3 auto), 16 notes 90 / 57 / 49, 64 notes 174 / 88 / 89; no xrun, DSP load mean 7.1 %,
  max 15.1 %
- analog, one pass phone -> OUT3 -> cable -> IN1 -> phone: 344 frames, 7.17 ms

**All channels at once, a chain through the phone** (64 frames; the user's loop cables OUT3/4 ->
IN1/2, OUT5/6 -> IN3/4, OUT7/8 -> IN5/6): on the N2 every `from_slave_k -> system:playback_k`
and `system:capture_j -> to_slave_j`; on the phone MDT -> playback_3/4, capture_1/2 ->
playback_5/6, capture_3/4 -> playback_7/8, capture_5/6 -> playback_1/2 (OUT1/2 to listen): 8
outputs and 6 inputs in use, three passes through the phone and the link. The user played MDT
through it ("still feels like acceptable latency"). Clicks from playback_3 to capture_5 (the end
of the third pass): 899 frames, 18.73 ms, all alike; with the last way out to OUT1/2 about 24 ms
from MDT to the ear. (A first run, while the N2's eMMC was failing, below, had left and right
swapped on every pass; after the reboot the same cables give OUT3 -> IN1 and OUT4 -> IN2, on the
N2 alone and through the phone, and the same 344 / 899 frames: not reproducible, not explained.)

**The N2's eMMC hung** after 3.6 h (`mmc1: cache flush error -110`, `tried to HW reset card,
got error -110`, `recovery failed`; the root file system remounted read-only, /boot's superblock
write failed): the eMMC module was loose (the user). Reboot: the root journal recovered, /boot
(ext2) checked clean with `e2fsck -f`. The dmesg: out/odroid-n2/emmc-hang-2026-12-12.txt.

**The first jackd start after a boot got no capture** ("Cannot open PCM device alsa_pcm for
capture. Falling back to playback-only mode"; the slave's to_slave ports then carried digital
zeros); a second start opened both. strace: `openat("/dev/snd/pcmC1D3c") = -1 EINVAL`, with the
playback PCM open and not configured yet (jackd opens both before configuring either). The cause
is in `axg_tdm_iface_startup` (sound/soc/meson/axg-tdm-interface.c, also in mainline): with the
other direction active it applies rate symmetry with `iface->rate`, which is 0 until the first
hw_params since boot, and `snd_pcm_hw_constraint_single(rate, 0)` fails. Later starts worked with
the previous stream's rate still set (which would also pin a new duplex stream to a stale rate).
Fix: kernel commit d0e1057b2af5 on the fork's `linux-hardkernel-odroid-n2-7.2.14` (symmetry only
once a rate is set), tested as a module (`/lib/modules/7.2.14/updates/meson/`, built in the
builder VM's tree): the first start after boot has capture and real data. Package: r9 (its first
CI run failed in setup, Alpine had removed the pinned apk-tools-static 3.0.11; rebuilt after the
pin was dropped).

**MIDI inside NetJACK2** (instead of aseqnet): the slave with `--midi-in-ports=1
--midi-out-ports=0`; on the N2 `a2jmidid -e` as a unit with the RT limits (without them it ran
non-RT in the master's 64-frame graph, the slave lost the master again and again, and the master
piled up netmaster clients) and the keyboard's a2j port -> `pixel3:midi_to_slave_1` (that
connection was once found gone without the port being recreated: an auto-connect is needed).
On the phone first `a2jmidid` (MDT's ALSA input mirrored as a JACK port,
`system:midi_capture_1` -> it); then **JACK MIDI in MDT itself** (mdt branch `jack-midi`,
9528c637, by the multicore-plugins session): `microdexed-touch:midi_in`/`midi_out`, a MIDI
device "JACK MIDI" in a midi_usb slot, `--jack-midi-connect auto` (finds the slave's
`system:midi_capture_1`, which the net driver marks physical). No a2jmidid on the phone; the
user played, `echo midi | nc -u 127.0.0.1 5000`: "in=23 in_dropped=0". Events apply before the
next period renders (at most a period late).

**Dev loop for MDT without the builder VM**: the branch to the N2 with `git archive` (plus the
submodules teensy-audio and arduino_midi_library; since mdt 848ac000 the host build needs no
Circle), built on the N2 (`apk add cmake samurai build-base python3 ctags
sdl2-dev alsa-lib-dev jack-dev libdrm-dev zlib-dev linux-headers`; `cmake -S port/host -B
port/host/build -G Ninja -DCMAKE_BUILD_TYPE=Release -DMDT_AUDIO_BLOCK_SAMPLES=64`, 307 s from
scratch), the binary to `~/mdt-dev/mdt` on the phone and started through the package's wrapper
with `MDT_BIN=/home/jeff/mdt-dev/mdt` (the packaged binary stays).

**The N2's MIDI keyboard to MDT on the phone**: `aseqnet` (alsa-utils) as server on the N2
(the keyboard, a Komplete Kontrol M32, 20:0 -> its port), as client on the phone
(`aseqnet 172.16.42.2`), its port -> MDT's input (MDT takes it as a device "connected by hand").
TCP over the NCM link, beside JACK (not sample accurate). Works; the clean way later: MIDI inside
NetJACK2 (jackd's MIDI on the N2, a2jmidid on the phone).

At 128 frames it first broke down (the slave losing the master, "Recv connection lost", the
master piling up stale netmaster clients): the NCM timer, a non-RT test client and the deleted
shm files together; with those fixed it held.

Open:
- The same under UI load (playing and editing during a sweep), the case for or against an RT
  kernel on the phone (first: pinning jackd and the dwc3 interrupt to a big core, the cpuidle
  states / MDT's PM QoS, network latency 2).
- 64 frames (MDT built with -DMDT_AUDIO_BLOCK_SAMPLES=64), later with local packages.
