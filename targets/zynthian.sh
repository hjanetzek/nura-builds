# Target: zynthian (Qt Quick UI) for Nura (aarch64, x86_64, armv7). Sourced by scripts/*.sh.

# Source repositories: name, URL, branch (override with <NAME>_REF in the environment, e.g.
# ZYNTHIAN_UI_REF=my-branch), recipe directory linked into pmaports ("-": none, sources only)
REPOS="
zynthian-ui https://github.com/hjanetzek/zynthian-ui main -
zyncoder    https://github.com/hjanetzek/zyncoder    ease -
zynthian-packages https://github.com/hjanetzek/zynthian-packages ease nura
zynthian-webconf https://github.com/hjanetzek/zynthian-webconf ease nura
uniwidgets  https://github.com/hjanetzek/uniwidgets  master -
ease-mpe    https://github.com/hjanetzek/ease-mpe    main   -
zynthian-ui-tomita https://github.com/hjanetzek/zynthian-ui strand/port -
"

# Overlay: recipes that replace Nura's pmaports recipe of the same name (scripts/setup.sh copies
# them over that path in pmaports and removes other copies): linux-nura-mediatek-mt81, the Lenovo
# Duet's kernel from the kernel fork (docs/kernel-fork.md), keeps Nura's package name.
OVERLAY=overlays/nura

# The recipes of zynthian-ui, zyncoder(-hw), zynthian-data, zynthian-sys-config, zynthian-hw and the
# kiosk package (postmarketos-ui-zynthian) are nura-builds' own (aports/zynthian/, from zynthian-ui's
# nura/ with its history, 2026-11-19); zynthian-ui, zyncoder, uniwidgets and ease-mpe are still built
# from their checkouts (--src).

# Stages, built in this order; each one a list of pmbootstrap build arguments, separated by ";".
# @<repo> stands for the checkout of a repository (for --src builds). Only the target's own
# packages: Qt, PySide, the plugins and engines, zynthian-jalv, drivenbymoss and Mesa are package sets (sets/,
# workflow sets.yml), published to the package repository, which every target build starts from
# (scripts/fetch-released.sh, docs/ci-plan.md). The kiosk package depends on the plugin meta
# packages (zynthian-lv2-plugins, zynthian-puredata) from there. The instruments with large data
# (FluidPlug's SoundFonts, the AVL drumkits, the FluidR3 SoundFonts), gearmulator and plugdata are
# in the repository but not in the meta packages; zynthian-factory-content (zynthian-packages)
# installs what ZynthianOS' image has of them.
STAGES="zynthian upstream"
# zynthian-ui and zyncoder are built from their checkouts (--src skips $source and doesn't build
# missing dependencies, hence the order); seed-distfiles.sh puts the bundled Python packages into
# the distfiles cache first. DrivenByMoss (its zynthian controller drivers, the NI Maschine Mk2/JAM
# support in zynthian's process included) from its checkout too, first (no dependency on the others;
# the Rust build fails early); its recipe fetches the Rust crates itself. The kiosk package depends on it.
# uniwidgets (widget declarations for zynthian's Tk and Qt UIs, noarch) from its checkout too
# (master's head, or the commit a release names; since 2026-12-15, before: the v<version> tag's
# archive), so that every zynthian build takes what was pushed to it, untagged: version
# <pkgver>_p<build time> like the other --src builds. Before zynthian-ui and its variants, which
# depend on it. Not rebuilt when the published package is from the same commit or the commits
# since change only documentation (scripts/src-skip.sh, scripts/docs-only.conf; docs/ci-plan.md).
# ease-mpe (the touchscreen MPE instrument, its QML module and the native library libeasempe;
# zynthian-ui's Qt6 port is to depend on it) from its checkout too, main's head, as uniwidgets (same version scheme,
# same documentation-only skip), before zynthian-ui. On armv7 too: py3-pyside6 is Alpine edge's there.
# py3-pillow (nura-builds' recipe with Raqm, the pillow set) before zynthian-ui too, which depends
# on it: reported up to date once the set published it; between a recipe change and the set's
# publication pmbootstrap would want the newer one built first and refuse the --src build.
STAGE_zynthian="--src=@zyncoder zyncoder; zynthian-data; zynthian-sys-config; --src=@uniwidgets uniwidgets; --src=@ease-mpe ease-mpe; py3-pillow; --src=@zynthian-ui zynthian-ui; --src=@zynthian-packages zynthian-packages; --src=@zynthian-webconf zynthian-webconf; postmarketos-ui-zynthian"
SEED_zynthian="aports/zynthian/seed-distfiles.sh"
# aarch64: also the zynthian kits' hardware (Raspberry Pi 4, docs/zynthian-rpi.md): zyncoder-hw (the
# kits' builds of zyncore, from the zyncoder checkout) and zynthian-hw (zynthian-kit, the kit setup)
STAGE_zynthian_aarch64="$STAGE_zynthian; --src=@zyncoder zyncoder-hw; zynthian-hw"
# The Tk UI (aports/zynthian-upstream, docs/zynthian-upstream.md): zynthian-ui-vangelis, upstream's
# vangelis with the port patches (a pinned recipe), and zynthian-ui-tomita from the checkout
# zynthian-ui-tomita: hjanetzek/zynthian-ui's strand/port (upstream tomita with what we propose
# upstream, since 2026-12-17; force-pushed when its strands are placed: the --src version is the
# build time, never back), with every zynthian build; not rebuilt when the published package is
# from the same commit or the commits since change only documentation (scripts/src-skip.sh, the
# key hjanetzek/zynthian-ui@strand/port in scripts/docs-only.conf). After the zynthian stage: they
# need zyncoder, which is only built from its checkout there (and --src doesn't build missing
# dependencies). Not in images; they provide zynthian-ui, so the kiosk package works with either.
STAGE_upstream="zynthian-ui-vangelis; --src=@zynthian-ui-tomita zynthian-ui-tomita"
# zynthian-ui-tomita's bundled Python packages (zynthian-ui's) for its --src build: seeded already
# when the zynthian stage ran before, for a build of this stage alone
SEED_upstream="aports/zynthian/seed-distfiles.sh"

# Images: pmbootstrap UI and the devices (pmaports device names)
UI=zynthian
# zynthian-rpi4 (below) is no longer built (2026-12-30): the Raspberry Pi kits run Arch now
# (arch-builds' device-zynthian-rpi4 and raspberrypi-4 image); its settings stay for reference
DEVICES="google-kukui"
# zynthian-rpi4: a Raspberry Pi 4 with a zynthian kit (devices/device-zynthian-rpi4,
# docs/zynthian-rpi.md, docs/rpi-plan.md). Extra packages of a device's image:
# EXTRA_PACKAGES_<device, "-" as "_">
EXTRA_PACKAGES_zynthian_rpi4="zynthian-hw"
# the QEMU VM: its guest settings (aports/base/nura-qemu-guest: the ALSA sequencer's timer)
EXTRA_PACKAGES_qemu_amd64="nura-qemu-guest"
# Since 2026-12-17 (the user's decision) Nura's only image is the x86_64 QEMU one, for the builder
# VMs (zynthian-ui's vm_base.sh, zynthian-host): the weekly x86_64 run, as .img.zst only (no public
# .qcow2: the public "try it" image is arch-builds' zynthian-arch-amd64.qcow2). The Raspberry Pi kit
# images and the kukui image aren't built any more (the Pi and the ODROID move to Arch); their
# settings below stay for building one by hand (zynthian.yml, input devices).
# IMAGE_DEVICES_<arch> (default DEVICES; "none": no images)
IMAGE_DEVICES_aarch64="none"
IMAGE_KITS_zynthian_rpi4="V4 V5"
# The Pi's kernel (device-zynthian-rpi4-kernel-*): Alpine's linux-rpi for now; rpi-rt is ours with
# PREEMPT_RT (aports/kernel/linux-rpi-rt), not the default until tested on the kits
IMAGE_KERNEL_zynthian_rpi4="rpi"
# The user's password in the images: ZynthianOS' ("raspberry"), so zynthian owners can log in as they
# are used to (the secret NURA_IMAGE_PASSWORD overrides it)
IMAGE_PASSWORD="raspberry"
# amd64: the QEMU virtual machine (zynthian-ui's tools/run_qemu.sh), for testing on a desktop
DEVICES_x86_64="qemu-amd64"
# raspberry-pi4 is in pmaports' "downstream" category; add it here once tested

# armv7: the Samsung Galaxy S III Neo (samsung-s3ve3g, MSM8226) and other MSM8226 phones. Only
# part of the plugins are built for armv7 (sets/plugins.sh), not the meta packages, so the kiosk
# package (postmarketos-ui-zynthian) isn't built: the image is a plain one (UI "none") with
# zynthian-ui installed, for bringing up the device.
# Overrides: <VAR>_<arch> (common.sh: STAGES, UI, IMAGE_PACKAGES; STAGE_<stage>_<arch>).
STAGES_armv7="zynthian"
STAGE_zynthian_armv7="--src=@zyncoder zyncoder; zynthian-data; zynthian-sys-config; --src=@uniwidgets uniwidgets; --src=@ease-mpe ease-mpe; py3-pillow; --src=@zynthian-ui zynthian-ui; --src=@zynthian-packages zynthian-packages; --src=@zynthian-webconf zynthian-webconf"
UI_armv7=none
# OpenRC (channel edge), as on the S III Neo: in systemd-edge the armv7 build chroot fails to install
# systemd 262 ("failed to commit usr/sbin/init", 2026-11-21; zynthian-arm7's CI and main's qt-base)
SERVICE_MANAGER_armv7=openrc
IMAGE_PACKAGES_armv7="zynthian-ui"
# Device: the generic mainline MSM8226 port (pmaports device/testing, linux-postmarketos-qcom-msm8226
# with the s3ve3g's device tree; booted by lk2nd, flashed once with heimdall). The S III Neo's own
# device package (samsung-s3ve3g) is archived, with the downstream 3.4 kernel: too old for systemd.
DEVICES_armv7="qcom-msm8226"
