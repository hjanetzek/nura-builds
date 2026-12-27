# Pillow with Raqm text layout (aports/py3-pillow: Alpine's recipe plus libraqm-dev), before the
# plugins: fm1player-lv2 builds its firmwares' fonts with it. All three architectures: the
# packages that use Pillow get the same one everywhere. Drop with the recipe once Alpine's
# py3-pillow has Raqm.
# Also on the stable channel (docs/ci-plan.md "Channels: edge and v26.12")
CHANNELS="edge stable"
ARCHES="aarch64 x86_64 armv7"
# py3-pam (aports/py3-pam): zynthian-webconf's; v3.25 lacks it, and edge's from Alpine testing still
# needed Python 3.14 on 2026-12-27
PACKAGES="py3-pillow py3-pam"
