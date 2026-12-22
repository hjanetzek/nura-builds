# zynthian on Nura in QEMU (amd64 image)

The QEMU image is Nura (postmarketOS edge, systemd) for pmaports' `qemu-amd64` device with the
zynthian kiosk (`postmarketos-ui-zynthian`), for running and testing zynthian's Qt UI on a desktop.
zynthian-ui's `tools/run_qemu.sh` downloads and starts it; `tools/vm_base.sh` builds its base VM
from it.

**Since 2026-12-17 (the user's decision) this image is only for the builder VMs** (zynthian-ui's
`vm_base.sh --distro nura`, zynthian-host): it is built weekly, as `.img.zst` only: no image after
each zynthian-ui release and no `.qcow2` any more. The public image to try zynthian in QEMU is
arch-builds' `zynthian-arch-amd64.qcow2` (arch-builds docs/qemu-image.md), and zynthian-ui's tools
default to Arch. The Raspberry Pi kit images and the kukui image aren't built any more either
(`IMAGE_DEVICES_aarch64="none"` in targets/zynthian.sh). The sections below describe the image as
it is; what they say about the qcow2 and the builds after releases is history.

## Files

Release [`zynthian-latest`](https://github.com/hjanetzek/nura-builds/releases/tag/zynthian-latest)
(shared with the Pi kit images, whose guide is the release's notes):

| File | |
|---|---|
| `zynthian-qemu-amd64.img.zst` | raw disk image, zstd (`zstd -d`); about 1.05 GB (1 054 667 760 bytes, the build of 2026-11-08) |
| `zynthian-qemu-amd64.qcow2` | the same disk as compressed qcow2 (zstd clusters, QEMU 5.1 or newer), virtual size 8 GB: boots in place, no unpacking. Since 2026-12-13; left out if 2 GiB or more (GitHub's limit per file) or if `qemu-img` failed |
| `build-manifest-x86_64.json` | what the image was built from: the components' commits, the published packages, the images' sizes, sha256 and package lists ([release-manifest.md](release-manifest.md)); since 2026-12-13 |

URL: `https://github.com/hjanetzek/nura-builds/releases/download/zynthian-latest/<file>`.
Replaced in place by each build (`scripts/publish.sh`): the new file is uploaded under a temporary
name (`uploading-<run>-<file>`), then the old one deleted and the new one renamed, so the release
has no file of that name only for a second (a download running then breaks). The release itself is
never deleted.

## When it is built

From the packages of the same run (the published x86_64 repository plus what the run built,
the same set the run then publishes), so a fresh image is current and needs no large
`apk upgrade`:

- weekly, with the x86_64 packages: `zynthian.yml`'s Sunday 05:00 UTC run (GitHub may start
  scheduled runs late) builds the image too;
- (until 2026-12-17 also after every zynthian-ui release: no longer);
- by hand: Actions > zynthian > Run workflow, architecture `x86_64`, `images` checked, or
  `gh workflow run zynthian.yml -R hjanetzek/nura-builds -f arch=x86_64 -f images=true`.

The image job takes about 7 minutes after the package build (measured 2026-11-08), the qcow2 a bit
more. For x86_64 a failed image doesn't fail the run (`images-optional` in `build-target.yml`): the
packages are still published, the release keeps the previous image, and the publish job shows a
warning ("images were asked for, none was built"). The runs are serialized as before: one
`zynthian.yml` run per architecture (group `zynthian-<ref>-x86_64`; a newer one cancels a running
one), the publications per architecture (`publish-x86_64`, never cancelled).

## Logging in

- User `user`, password `raspberry` (ZynthianOS' password, `IMAGE_PASSWORD` in
  `targets/zynthian.sh`, since a473d33 on 2026-11-17; the secret `NURA_IMAGE_PASSWORD` would
  override it and is not set). Images built before (the one of 2026-11-08): `147147`, the default
  of `scripts/image.sh`. `sudo` with that password. Hostname `nura-zynthian`
  (`scripts/setup.sh`).
- SSH: sshd runs (pmbootstrap enables it unless `--no-sshd`; `scripts/image.sh` doesn't pass it),
  login with the password. No TCP forwarding (`ssh -L`) in the image's sshd (zynthian-ui
  `tools/run_qemu.sh`).
- The console: serial `ttyS0` (115200) and `tty1` (pmaports `device-qemu-amd64`'s
  `kernel-cmdline.conf`); `run_qemu.sh` puts the serial console in its terminal.

## Services and ports

| Port | Service | From the host |
|---|---|---|
| 22 | sshd | open in the firewall |
| 8080 | zynthian-webconf (systemd user service in `user`'s session), login with the user's password | open: zynthian-webconf installs `/etc/nftables.d/50_zynthian-webconf.nft` |
| 8370 | zynthian-ui's websocket (CUIAs, `screen_state` feedback) | listens on 127.0.0.1 only (`ZYNTHIAN_UI_WS_BIND` unset): reach it through webconf's bridge `ws://localhost:8080/zynws`, or set `export ZYNTHIAN_UI_WS_BIND=0.0.0.0` in `~/.config/zynthian/zynthian_custom_config.sh` and open the port (zynthian-ui's `tools/qemu_setup.sh` does both, turning the firewall off) |

The firewall is postmarketOS' nftables: incoming connections are dropped except SSH and the ports
of `/etc/nftables.d/`. QEMU's user-network forwards arrive at the guest's address (10.0.2.15), so
they pass through it. webconf is on 8080, not 80 (Nura's webconf runs as the user).
No rule opens multi-zynthian's UDP ports or mDNS (5353) yet, on images or devices (the Pi kit
masks nftables instead): a later recipe item.

## Session

The kiosk starts at boot: tinydm logs `user` in to cage with `/etc/cage-ui/zynthian.sh`, which
starts the **Qt UI** (`ZYNTHIAN_UI=qt` in `/etc/default/zynthian`; `kiosk-session` switches to the
Tk UI). In QEMU (DMI vendor `QEMU`) the output scale is 1 and the screen mode the one
`run_qemu.sh -R WxH` passes as SMBIOS SKU `nura-screen=WxH` (`zynthian-session.sh`; default
800x480, the V5 kit's display). cage gets a software cursor in QEMU (`WLR_NO_HARDWARE_CURSORS=1`,
since postmarketos-ui-zynthian r35): with virtio-gpu's hardware cursor plane the pointer showed upside
down or not at all in QEMU's GTK window (gl=on) on some hosts. Audio: PipeWire with pipewire-jack, quantum 256. The image has
`nura-qemu-guest` (the ALSA sequencer's queues on the 1 ms timer: an idle VM's vCPU at about 3 %
instead of 99 %) and `nura-builds-repo` (this repository's apk repository: `sudo apk upgrade`).

### cage's environment: /etc/default/zynthian-cage

`/etc/default/zynthian` is read inside cage, too late for cage itself. For cage's environment
tinydm sources `/usr/share/tinydm/env-wayland.d/61-zynthian-cage-env.sh` before it starts the
session: under QEMU (`/sys/class/dmi/id/sys_vendor` starts with `QEMU`) it exports
`WLR_NO_HARDWARE_CURSORS=1`, then it sources `/etc/default/zynthian-cage` if it exists (absent by
default; shell `VAR=value` lines, all exported; skipped with a message in `~/.local/state/tinydm.log`
if `sh -n` finds a syntax error). Precedence: the drop-in wins over the QEMU default
(`WLR_NO_HARDWARE_CURSORS=0` there brings the hardware cursor back), and files in
`/etc/tinydm.d/env-wayland.d/` win over both. Tools like zynthian-ui's `run_qemu.sh` can write it,
e.g. `WLR_RENDERER=pixman` or `WLR_NO_HARDWARE_CURSORS=0`, then `sudo systemctl restart tinydm`.

## Host requirements

- UEFI firmware: the image boots with systemd-boot (OVMF: Arch `edk2-ovmf`, Debian/Ubuntu `ovmf`).
- KVM (`/dev/kvm` writable) for usable speed.
- Display: `run_qemu.sh` uses `virtio-vga-gl` with `-display gtk,gl=on` (virgl: the guest's Mesa
  renders on the host's GPU; needs a DRM render node `/dev/dri/renderD*`), headless
  `egl-headless`. Without host OpenGL, `run_qemu.sh -n` uses plain `virtio-vga` and the guest
  renders with Mesa's llvmpipe (software): works, slowly, for functional tests. `run_qemu.sh`
  never falls back to that by itself.
- Audio: `virtio-sound-pci` (QEMU 8.2 or newer) on the host's PipeWire (`-audiodev pipewire`, else
  `pa`); `run_qemu.sh -A hda` uses an emulated Intel HDA (`intel-hda` + `hda-duplex`), for older
  QEMU (Debian 12 has 7.2, which also lacks `-audiodev pipewire`: `pa` there, through
  pipewire-pulse; `run_qemu.sh` detects both); `-A silent` an HDA without host output.

Packages:

- Arch: `qemu-system-x86 qemu-ui-gtk qemu-ui-opengl qemu-hw-display-virtio-gpu
  qemu-hw-display-virtio-gpu-gl qemu-hw-display-virtio-gpu-pci qemu-hw-display-virtio-gpu-pci-gl
  qemu-hw-display-virtio-vga qemu-hw-display-virtio-vga-gl qemu-audio-pipewire edk2-ovmf zstd`
  (`qemu-img` for qcow2, `qemu-ui-egl-headless` for headless; or `qemu-desktop` for most of it).
  Firmware `/usr/share/edk2/x64/OVMF.4m.fd`.
- Debian/Ubuntu: `qemu-system-x86 qemu-system-gui qemu-system-modules-opengl qemu-utils ovmf zstd`
  (Ubuntu 24.04: QEMU 8.2, virtio-sound works). Firmware `/usr/share/ovmf/OVMF.fd`.

## Running it

Easiest: zynthian-ui's `tools/run_qemu.sh` (downloads, unpacks, forwards SSH 2222 and webconf 8080,
checks the host's QEMU modules and OpenGL; it prints webconf's websocket bridge
`ws://localhost:8080/zynws`: a direct 8370 works only after zynthian-ui's `tools/qemu_setup.sh`). By hand:

```sh
curl -LO https://github.com/hjanetzek/nura-builds/releases/download/zynthian-latest/zynthian-qemu-amd64.qcow2
# or the raw image: zstd -d zynthian-qemu-amd64.img.zst && truncate -s 8G zynthian-qemu-amd64.img
#   (then file=zynthian-qemu-amd64.img,format=raw below)

OVMF=/usr/share/ovmf/OVMF.fd            # Arch: /usr/share/edk2/x64/OVMF.4m.fd
qemu-system-x86_64 -nodefaults -machine q35 -enable-kvm -cpu host -smp 4 -m 4G \
  -drive if=pflash,format=raw,readonly=on,file=$OVMF \
  -drive file=zynthian-qemu-amd64.qcow2,format=qcow2,if=none,id=disk,discard=unmap \
  -device virtio-blk-pci,drive=disk,bootindex=0 \
  -device virtio-tablet-pci -device virtio-keyboard-pci \
  -netdev user,id=net,hostfwd=tcp:127.0.0.1:2222-:22,hostfwd=tcp:127.0.0.1:8080-:8080 \
  -device virtio-net-pci,netdev=net,romfile= \
  -smbios type=1,sku=nura-screen=1280x800 \
  -device virtio-vga-gl,xres=1280,yres=800 -display gtk,gl=on,show-cursor=on \
  -audiodev pipewire,id=snd -device virtio-sound-pci,audiodev=snd \
  -serial mon:stdio
```

- No host OpenGL: `-device virtio-vga,xres=1280,yres=800 -display gtk,show-cursor=on` (llvmpipe).
- QEMU older than 8.2 (Debian 12: 7.2, no `-audiodev pipewire` either) or no PipeWire:
  `-audiodev pa,id=snd -device intel-hda -device hda-duplex,audiodev=snd`.
- Then `ssh -p 2222 user@localhost`, webconf at `http://localhost:8080`, the UI's websocket
  through webconf's bridge `ws://localhost:8080/zynws` (8370 itself listens on 127.0.0.1 in the
  guest and the firewall drops it).
- The qcow2 is the disk itself: copy it first to keep a pristine one, or start from an overlay
  (`qemu-img create -f qcow2 -b zynthian-qemu-amd64.qcow2 -F qcow2 vm.qcow2`).

- Screenshots: QEMU's monitor `screendump` fails with "no surface" when virgl is on; `grim` in the
  guest works (part of the kiosk package since postmarketos-ui-zynthian r31).

Checked on the 2026-12-13 images (qt6-port's boot tests, run_qemu.sh and the plain command line
above): the qcow2 (1.78 GB) boots in place and from an overlay; login `user`/`raspberry` and SSH
(up ~15 s after start); the kiosk's Qt UI at 1280x800, with virgl (OpenGL ES 3.2) and without
(virtio-vga, llvmpipe); webconf on 8080 and its `/zynws` bridge (a direct 8370 times out, as
expected); audio on virtio-sound (PipeWire sink "Virtio 1.0 sound (QEMU)", 48 kHz, quantum 256);
with r31 the first boot without webconf restarts and with jalv's plugin cache written.
