# Target: Samsung Galaxy S5 mini (samsung-kminilte, Exynos 3470, armv7), see docs/samsung-kminilte.md.
# The mainline kernel (linux-postmarketos-exynos3470: kernel.org + the patch series of the kernel
# fork's branch linux-samsung-kminilte-<version>, docs/kernel-fork.md) and the device package, from
# overlays/kminilte, on top of the published armv7 repository. Sourced by scripts/*.sh with
# NURA_ARCH=armv7; built by .github/workflows/samsung-kminilte.yml (build-target.yml), started by
# kernel-fork.yml after a fork push, or by hand. Images are built locally. The downstream kernel
# (linux-samsung-kminilte, 3.4) is built locally only.
# No source repositories of our own
REPOS=""
# Overlays: recipe directories below overlays/kminilte/, copied over the same path in pmaports
# (scripts/setup.sh, before pmbootstrap init); pin-binary.sh leaves them alone
OVERLAY=overlays/kminilte
STAGES="kernel"
STAGE_kernel="linux-postmarketos-exynos3470 device-samsung-kminilte"
INPUTS_kernel="overlays/kminilte/device/testing/linux-postmarketos-exynos3470 overlays/kminilte/device/testing/device-samsung-kminilte"
# Images (locally): a minimal one, no UI
UI=none
# The device package has two kernel subpackages: pmbootstrap init picks this one (no prompt)
KERNEL=mainline
DEVICES="samsung-kminilte"
