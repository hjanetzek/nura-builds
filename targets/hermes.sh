# Target: Xiaomi Redmi Note 2 (xiaomi-hermes, MediaTek MT6795T, aarch64), see docs/xiaomi-hermes.md.
# The mainline kernel (linux-postmarketos-mediatek-mt6795: kernel.org + the patch series of the
# kernel fork's branch linux-xiaomi-hermes-7.3.6, tools/kernel-fork-patches.py) and the device package,
# plus the downstream kernel (3.10) in a stage of its own, from overlays/hermes. Sourced by
# scripts/*.sh with NURA_ARCH=aarch64; built by .github/workflows/xiaomi-hermes.yml on pushes to
# hermes* branches. Images are built locally (tools/s3ve3g-builder.sh TARGET=hermes).
# No source repositories of our own
REPOS=""
# Overlays: recipe directories below overlays/hermes/, copied over the same path in pmaports
# (scripts/setup.sh, before pmbootstrap init); pin-binary.sh leaves them alone
OVERLAY=overlays/hermes
STAGES="kernel downstream"
STAGE_kernel="linux-postmarketos-mediatek-mt6795 device-xiaomi-hermes"
INPUTS_kernel="overlays/hermes/device/testing/linux-postmarketos-mediatek-mt6795 overlays/hermes/device/testing/device-xiaomi-hermes"
# The downstream kernel (ibilux' LineageOS 3.10): the recovery's kernel and the fallback
STAGE_downstream="linux-xiaomi-hermes"
INPUTS_downstream="overlays/hermes/device/testing/linux-xiaomi-hermes"
# Packages published as their own artifact (the .apk files), per stage
PUBLISH_kernel="linux-postmarketos-mediatek-mt6795 device-xiaomi-hermes"
PUBLISH_downstream="linux-xiaomi-hermes"
# Images (locally): a minimal one, no UI
UI=none
# The device package has two kernel subpackages: pmbootstrap init picks this one (no prompt)
KERNEL=mainline
DEVICES="xiaomi-hermes"
