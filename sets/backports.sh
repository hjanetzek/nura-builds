# Recipes a stable channel's Alpine release lacks and nura-builds' packages need (channels/<channel>/
# backports: Alpine edge's testing recipes, unchanged), built first on that channel only: rtmidi
# (amyx-usbif), faust (granulator-lv2), zita-resampler (guitarix-lv2, infamous-lv2), jalv, sfizz and
# jack_capture (postmarketos-ui-zynthian). py3-pam moved to aports/py3-pam (sets/pillow.sh, both channels). Edge has them from Alpine
# edge's testing repository. docs/ci-plan.md "Channels: edge and v26.12".
CHANNELS="v26.12"
ARCHES="aarch64 x86_64 armv7"
DIRS="channels/v26.12/backports"
KEEPGOING=1
