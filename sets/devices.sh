# Device packages of our own (devices/, linked into pmaports' device/testing by setup.sh) and their
# boot loaders (aarch64): the Raspberry Pi 4 with a zynthian kit (docs/zynthian-rpi.md), the plain
# ODROID N2 with its U-Boot (docs/odroid-n2.md). After the kernels: device-odroid-n2's kernel
# choice -kernel-amlogic-rt depends on ours.
# nura-builds-repo (aports/base, all architectures): the package repository as an apk source,
# installed into every image (scripts/image.sh). nura-powerkey (aports/base): the power key
# switches the screen on phones and tablets (Duet, Pixel 3). nura-qemu-guest (aports/base, x86_64):
# settings for the QEMU VM image (EXTRA_PACKAGES_qemu_amd64 in targets/zynthian.sh).
# Both channels (docs/ci-plan.md "Channels: edge and v26.12"), the same recipes; nura-builds-repo's
# URL is the build's channel's (its APKBUILD).
CHANNELS="edge stable"
ARCHES="aarch64 x86_64 armv7"
# device-zynthian-rpi4 no longer built (2026-12-30): the Raspberry Pi kits run Arch (arch-builds'
# device-zynthian-rpi4); the recipe stays in devices/ for reference
PACKAGES="nura-builds-repo nura-powerkey u-boot-odroid-n2 device-odroid-n2"
PACKAGES_x86_64="nura-builds-repo nura-powerkey nura-qemu-guest"
PACKAGES_armv7="nura-builds-repo nura-powerkey"
KEEPGOING=1
