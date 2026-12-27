# Kernels: PREEMPT_RT variants for zynthian hardware (aarch64). Each is its own build; one failing
# doesn't stop the other. Long builds, but only when their recipe changes.
# - linux-rpi-rt: Alpine's linux-rpi with PREEMPT_RT and 1000 Hz (Raspberry Pi 4 kits)
# - linux-postmarketos-amlogic-rt: pmaports' linux-postmarketos-amlogic with PREEMPT_RT and 1000 Hz
#   (ODROID N2/N2+, docs/odroid-n2.md)
# - linux-nura-mediatek-mt81: Nura's kernel for the MediaTek Chromebooks (the Lenovo Duet,
#   google-kukui), its series on the kernel fork (docs/kernel-fork.md); not RT
# Both channels (docs/ci-plan.md "Channels: edge and v26.12"): the same recipes and versions, built
# per channel into its releases. v26.12 also builds its overlay's recipes (DIRS: on edge there are
# none): linux-postmarketos-mediatek-mt81, v26.12's kernel name for google-kukui, an empty package
# depending on linux-nura-mediatek-mt81.
CHANNELS="edge stable"
ARCHES="aarch64"
PACKAGES="linux-rpi-rt linux-postmarketos-amlogic-rt linux-nura-mediatek-mt81"
DIRS="overlays/nura-v26.12"
KEEPGOING=1
