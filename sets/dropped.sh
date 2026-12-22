# Packages that must no longer come from nura-builds' package repository on an architecture
# (origins: subpackages go with them), because the distribution has them now or their recipe was
# renamed (RENAMED): fetch-released.sh leaves them out of a build's repository, publish.sh removes
# them from the release's index and manifest (and their files) on its next publication. The
# recipes may stay for other architectures (sets/*.sh: ARCHES).
#
# Qt 6.12 and PySide6 6.12 are in Alpine edge for aarch64 and x86_64 since 2026-11, for armv7 too
# since 2026-11-2x (6.12.0 everywhere; our recipes were Alpine's MR !107047, the same patches): ours
# would shadow Alpine's or mix with it. Qt bug-fix releases (6.12.1, ...) come with Alpine's.
QT_ALPINE="qt6-qtbase qt6-qtshadertools qt6-qtsvg qt6-qtlanguageserver qt6-qtdeclarative qt6-qtwayland qt6-qttools pyside6"
# Zrythm (targets/zrythm.sh): no more builds or packages from nura-builds, the user's decision on
# 2026-11-30: Zrythm's author doesn't want modified builds published under its name. Its packages
# and the libraries only it used (the deps stage; nlohmann-json is Alpine's again, which ours
# shadowed as 3.12.0_git20250510) leave the releases (aarch64, x86_64; never built for armv7).
ZRYTHM="zrythm postmarketos-ui-zrythm zrythm-quirks-google-kukui debug-assert type-safe"
ZRYTHM="$ZRYTHM nlohmann-json nlohmann-json-schema-validator au gsl-lite magic-enum mpmcqueue scnlib"
# Renamed recipes: the old origin's packages leave the releases (the new ones provide and replace
# their names, so installed systems switch at their next apk upgrade). 2026-12-20: amyboard-usbif
# (with amyboard-usbif-dev and amyboard-dsp-lv2) -> amyx-usbif (amyx-usbif-dev, amyx-dsp-lv2).
RENAMED="amyboard-usbif"
DROPPED_aarch64="$QT_ALPINE $ZRYTHM $RENAMED"
DROPPED_x86_64="$QT_ALPINE $ZRYTHM $RENAMED"
DROPPED_armv7="$QT_ALPINE $RENAMED"
