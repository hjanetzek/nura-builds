# zynthian from upstream on Nura

For those who want zynthian's Tk UI, not the Qt UI port: nura-builds builds zynthian-ui's Tk UI
as the packages

| Package | Source | Recipe |
|---|---|---|
| `zynthian-ui-vangelis` | upstream `vangelis` (stable) with a small series of port patches | `aports/zynthian-upstream/zynthian-ui-vangelis` |
| `zynthian-ui-tomita` | hjanetzek/zynthian-ui `strand/port`: upstream `tomita` (development) with what we propose upstream | `aports/zynthian-upstream/zynthian-ui-tomita` |

in the same package repository as everything else (release `aarch64`). Everything around
zynthian-ui is shared with the Qt build: zyncoder (upstream's tomita and vangelis are identical;
our fork adds the port's two commits), zynthian-data, zynthian's jalv, the engines, LV2 plugins and
Pure Data externals, the kiosk package.

## Install

Each of them provides `zynthian-ui` (versioned, so apk installs only one of them) and installs where
zynthian-ui does. On a Nura zynthian install (or an image), where the kiosk package
(postmarketos-ui-zynthian) depends on zynthian-ui, switch with

```sh
sudo apk del zynthian-ui              # only drops it from the world file: the kiosk still needs it
sudo apk add zynthian-ui-tomita       # replaces it (or zynthian-ui-vangelis)
sudo systemctl restart tinydm
```

and back the same way (`apk del zynthian-ui-tomita`, `apk add zynthian-ui`). Not
`apk add zynthian-ui-tomita '!zynthian-ui'`: the `!` excludes the providers of the name too. From a
host, zynthian-ui's `tools/switch_ui.sh qt|vangelis|tomita` does it (checked on the Duet:
Qt -> tomita -> vangelis -> Qt). The kiosk session starts the Tk UI when the installed zynthian-ui
has no Qt UI (postmarketos-ui-zynthian r16; the patched launcher falls back as well).

## zynthian-ui-tomita: strand/port

Since 2026-12-17 zynthian-ui-tomita is built from the branch `strand/port` of
[hjanetzek/zynthian-ui](https://github.com/hjanetzek/zynthian-ui/tree/strand/port), no patches:
upstream tomita plus the strands `devtools` (tools/, tests), `upstream` (our fixes of upstream
code, proposed upstream) and `port` (desktop mode, directories, PipeWire, `desktop/install.sh`,
the launcher and the first-run script). Not the strands above it (tkabs, loadopt, the Qt UI,
ctrldev, ...). So what we propose upstream is built and tested continuously, and the Qt/Tk
comparisons run against it. zynthian-ui's qt6-port session maintains the strands
(`tools/push-strands.sh` there); strand/port is force-pushed when they are placed (rebased onto
a newer tomita, commits added to devtools/upstream/port).

Compared with the former tomita series (0001-0032, upstream 606ecf3b, 0_git20261213): everything
is in strand/port except the ctrldev user driver folders (strand `ctrldev`, deliberately: not
needed for the Tk UI) and the three touch-keypad LED patches (0026-0028, still to be placed).

The build: a checkout of the zynthian target (`targets/zynthian.sh` REPOS: `zynthian-ui-tomita`,
hjanetzek/zynthian-ui `strand/port`; `ZYNTHIAN_UI_TOMITA_REF` overrides it), built with
`--src=@zynthian-ui-tomita` in the `upstream` stage with every zynthian target build (zynthian.yml)
on aarch64 and x86_64 (armv7 has no upstream stage). Nura has no branch tracker (like arch-builds'
track.yml, which follows strand/port every three hours there): the --src checkout takes the branch's
head whenever the target builds, as uniwidgets. The version is pmbootstrap's `0_p<build time>`
(above the series builds' `0_git20261213-r*`), so a force push to an older commit never makes it go
back. `scripts/src-skip.sh` leaves the build out when the published package is from the checkout's
commit or the commits since change only documentation (`scripts/docs-only.conf`: the key
`hjanetzek/zynthian-ui@strand/port`, so zynthian-ui's main checkout isn't affected; a force-pushed
head isn't a descendant and builds). The bundled Python packages are zynthian-ui's (seeded into the
distfiles cache by `aports/zynthian/seed-distfiles.sh`).

## The patches (zynthian-ui-vangelis)

The port's essentials from the main branch (formerly nura) of hjanetzek/zynthian-ui (written with
`git format-patch`, one file per commit, each with its own description):

- desktop mode (`ZYNTHIAN_DESKTOP=1`): no Raspberry Pi hardware, no update_zynthian_sys.sh, no
  RBPi audio device, engines whose program isn't installed hidden;
- directories from the environment instead of `/zynthian/...` (`zynconf/zynthian_paths.py`),
  native libraries from `ZYNTHIAN_LIB_DIR`, user controller drivers without a link in the code
  tree, ZynthianOS paths in snapshots and Organelle patches mapped to this system's;
- content packs (zynthian-packages) beside a read-only zynthian-data (`ZYNTHIAN_PACKS_DATA_DIR`,
  `/var/lib/zynthian/zynthian-data`): the engines' system banks, LV2_PATH and the factory
  snapshots' soundfont paths find them (tomita only for now: the port's 3ef07fd2);
- `desktop/`: the install script the recipe uses (`install.sh ui`), the launcher
  (`/usr/bin/zynthian`, zynthian's jalv on the PATH), the environment, the UI scale;
- PipeWire: port aliases kept locally when pipewire-jack refuses them, the main output on the
  first two hardware outputs (`ZYNTHIAN_AUDIO_MAIN_OUTPUT`; the admin menu entry is in the Qt
  port's shared modules only);
- fixes needed to run: jack_capture from PATH, engine shells with `TERM=dumb`, the audio player at
  exit, zynclippy on 64 bit, the ALSA mixer's start-up time, the help viewer without tkinterweb,
  libzynseq results read with the right C types (unsigned bytes, bools: garbage tempo values and
  a pattern-editor crash otherwise);
- the touch keypad's LEDs drawn only when they change, image buttons (record, play) cached, and
  updated right after a screen change (otherwise the keys flicker at every LED cycle).
- tomita only: the audio to MIDI converter (upstream's native replacement for aubionotes, since
  tomita 2026-11) loads libzynaudio2midi through `ZYNTHIAN_LIB_DIR` and is installed with the other
  zynlibs (the port's c4aa2949); the recipe builds zynlibs/zynaudio2midi.

The vangelis series is the former tomita series with three patches adapted (context
conflicts only: autoconnect, the directories, jalv's RBPi check). The series
shrinks as these changes go upstream (the nura branch's PR #1 and its upstream log,
`docs/upstream-candidates.md` there).

## Updating

`tools/update-zynthian-upstream.sh vangelis [COMMIT]` moves the vangelis recipe to upstream's
newest commit (or COMMIT): it applies the patches there with `git am -3`, writes them back, and sets `_commit`,
`pkgver` and the checksums. On a conflict it stops in its work tree; resolve, `git am --continue`,
then run it again with `-k`. Run with the current commit, it reproduces the recipe unchanged.

## Build

The `upstream` stage of the zynthian target (after the `zynthian` stage, which builds zyncoder from
its checkout): zynthian-ui-vangelis from its recipe, then zynthian-ui-tomita from its checkout. Not
in images. A failed upstream stage doesn't stop the publishing of the other packages.

To check on a device: the Tk UI in the kiosk (XWayland), LV2 chains with zynthian's jalv, audio on
the main output, snapshots.
