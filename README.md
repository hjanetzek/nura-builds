# nura-builds

Builds Nura (postmarketOS) packages and images for apps whose recipes live in their own
repositories, on GitHub Actions (native arm64 runners, free for public repositories) or locally.

Targets:

| Target | What | Built by |
|---|---|---|
| `zynthian` | zynthian with the Qt Quick UI: zyncoder, zynthian-ui, zynthian-data, zynthian-sys-config (the configuration templates with nura's engine defaults and zynseq keymaps), zynthian-packages (the content pack catalogue), zynthian-webconf, DrivenByMoss, the kiosk package (cage, or niri: `postmarketos-ui-zynthian-niri`); stage `upstream`: the Tk UI (`zynthian-ui-vangelis`: upstream vangelis with the port patches; `zynthian-ui-tomita`: zynthian-ui's `strand/port`, upstream tomita with our proposals), packages only, [docs/zynthian-upstream.md](docs/zynthian-upstream.md)) | `zynthian.yml`: aarch64 on pushes, aarch64 and x86_64 weekly, any architecture by hand (armv7 only by hand: [docs/ci-plan.md](docs/ci-plan.md#armv7-manual-by-default)) |
| `zynthian-testing` | `zynthian-ui-testing`: the Qt UI from zynthian-ui's `testing` branch as its own package next to zynthian-ui (`provides=zynthian-ui`; a device has one of them, zynthian-ui's `tools/switch_ui.sh`), with `zyncoder-testing` (zyncoder's `testing` branch, `provides=zyncoder`; zynthian-ui-testing depends on it) and on aarch64 `zyncoder-hw-testing` (`provides=zyncoder-hw`) | `zynthian-testing.yml` |
| `s3ve3g` | the Samsung Galaxy S III Neo's mainline kernel and device package (overlays of pmaports' recipes) | `galaxy-s3-neo.yml` (pushes to `galaxy-s3-neo*`), `s3ve3g-kernel-watch.yml` (weekly: does the kernel build on newer kernel.org releases?) |
| `zrythm` | Zrythm (the DAW) in a labwc kiosk session, recipes in Zrythm's `tools/nura/` | **no CI builds since 2026-11-30**: Zrythm's author doesn't want modified builds published under its name; its packages were dropped from the releases (`sets/dropped.sh`). `targets/zrythm.sh` stays for local builds |

Devices:

| Device | Architecture | State | Docs |
|---|---|---|---|
| Lenovo IdeaPad Duet (`google-kukui`) | aarch64 | zynthian image from CI (kiosk: cage or niri), postmarketOS' kernel | |
| Raspberry Pi 4 with a zynthian kit (`zynthian-rpi4`) | aarch64 | PREEMPT_RT kernel (`linux-rpi-rt`), `zynthian-hw` (`zynthian-kit`: kit setup; the V4 ZynScreen at 83.3 MHz SPI) | [zynthian-rpi.md](docs/zynthian-rpi.md), [rpi-plan.md](docs/rpi-plan.md) |
| Hardkernel ODROID N2 (`odroid-n2`) | aarch64 | packages build (PREEMPT_RT kernel, U-Boot, device package), not run on an N2 yet | [odroid-n2.md](docs/odroid-n2.md) |
| QEMU (`qemu-amd64`) | x86_64 | zynthian image from CI (`nura-qemu-guest`); also the builder VM of `tools/vm-deploy.sh` | |
| Samsung Galaxy S III Neo (`samsung-s3ve3g`, MSM8226) | armv7 | mainline 7.3.6 with our patch stack (`overlays/s3ve3g`): display and GPU (freedreno, with our Mesa), audio (WCD9306 through the ADSP, JACK at 960 frames), touch, Wi-Fi, charger and battery thermal protection; OpenRC; two sessions, zynthian (eglfs) or MicroDexed-touch (`s3ve3g-session`); images built locally | [samsung-s3ve3g.md](docs/samsung-s3ve3g.md), [audio](docs/samsung-s3ve3g-audio.md), [GPU](docs/samsung-s3ve3g-gpu.md), [porting guide](docs/samsung-s3ve3g-porting-guide.md) |
| Samsung Galaxy S5 mini (`samsung-kminilte`, Exynos 3470) | armv7 | mainline 7.3.6 (`linux-postmarketos-exynos3470`, `overlays/kminilte`) boots Nura from the eMMC: display (EA8061V) and GPU (lima), touch, audio (WM1811), Wi-Fi, charger, sensors, standby; the MicroDexed-touch session; built and imaged locally only (`TARGET=kminilte tools/s3ve3g-builder.sh`, `tools/kminilte-image.sh`), not in CI | [samsung-kminilte.md](docs/samsung-kminilte.md) |
| Google Pixel 3 (`google-blueline`) | aarch64 | zynthian runs; SDM845 kernel with backported USB OTG (USB MIDI and audio through a hub), on `pixel3-*` branches | [google-blueline.md](docs/google-blueline.md) |

## How it works

- `targets/<target>.sh` names the source repositories (cloned into `$NURA_SRC`, recipe directories
  linked into pmbootstrap's pmaports), the build stages and the devices.
- `aports/` holds recipes shared by several apps: Qt 6.12 (`aports/qt6/`, from before Alpine had
  6.12; only Qt TaskTree and Canvas Painter are still built, see `aports/qt6/README.md`), PySide6 (`aports/pyside6`, not built),
  LV2 plugins (`aports/lv2`, with the meta package `zynthian-lv2-plugins`; also MicroDexed-touch's
  engines eDrumSynth and mTrio/mAnalog, the AMYboard USB expander's host side and DSP plugins
  `amyx-usbif`, `amyx-bazzline-lv2`), Pure Data and its externals (`aports/pd`), engines
  (`aports/engines`: ZynAddSubFX, setBfree, SooperLooper, LinuxSampler, Aeolus, DrivenByMoss,
  rt-tests), zynthian's jalv (`aports/zynthian-jalv`), PREEMPT_RT kernels (`aports/kernel`), Mesa for
  armv7 (`aports/mesa`, with a freedreno a3xx fix) and base packages (`aports/base`:
  `nura-builds-repo`, `nura-powerkey`, `nura-qemu-guest`). These came from zynthian-ui's `nura/` with their
  history (2026-11-06); zynthian's own recipes (zynthian-ui, zyncoder, zyncoder-hw, zynthian-data,
  zynthian-hw, the kiosk package postmarketos-ui-zynthian) and deploy.sh followed on 2026-11-19
  (`aports/zynthian`, [its README](aports/zynthian/README.md)). How to package more: [docs/packaging-guide.md](docs/packaging-guide.md);
  zynthian's plugins on Nura: [docs/lv2-plugins.md](docs/lv2-plugins.md); upstream updates:
  `scripts/check-updates.py` (weekly in `update-check.yml`).
- `scripts/setup.sh` installs pmbootstrap, writes its config (edge, the service manager per
  architecture: systemd, OpenRC on armv7; PipeWire), initialises the work dir, links the recipes,
  installs the signing key (locally: a key of the work dir's own) and restores built packages.
- **CPU baseline** (`scripts/abuild-cpu.conf`, written into abuild.conf by `scripts/abuild-cpu.sh`):
  armv7 builds for Cortex-A7 with NEON and VFPv4 (Alpine's baseline has no NEON); a set can add
  flags per architecture (`CFLAGS_<arch>`: the plugins set builds armv7 with
  `-funsafe-math-optimizations -O3`, which lets GCC vectorise float code with NEON). Both are part of
  the package hashes, so a change rebuilds what it affects.
- `scripts/pin-binary.sh` (run by setup.sh) pins the devices' packages (device package, kernel,
  SoC and firmware packages) to the versions in postmarketOS's binary repository: when pmaports
  already has a newer recipe than the published package, pmbootstrap would build it (the Duet's
  kernel: a full clang/Rust build); instead the recipe is checked out at the newest pmaports commit
  with the published version.
- **The package repository is the store** ([docs/ci-plan.md](docs/ci-plan.md)): the releases
  `<arch>` (aarch64, x86_64, armv7). Every build starts from the published repository of its
  architecture (`scripts/fetch-released.sh`), builds what is missing or changed, and publishes
  merged (`scripts/publish.sh`: the published index plus the new packages, signed with the CI key;
  serialized per architecture across workflows, concurrency group `publish-<arch>`). The Actions
  cache holds no packages.
- **Package sets** (`sets/`, workflow `sets.yml`): Qt 6.12 and PySide6 come from Alpine on all
  architectures since 2026-11-25 (the sets `qt-base`, `qt-declarative`, `qt-wayland`, `pyside` have no
  architectures left; `sets/dropped.sh` removes our builds from the releases), Qt TaskTree and
  Canvas Painter (`qt-tools`), the plugins (LV2, Pure Data, engines, zynthian's jalv; armv7 a list
  of its own, `PACKAGES_armv7`), Mesa (armv7), PREEMPT_RT kernels
  (`kernels`: linux-rpi-rt, linux-postmarketos-amlogic-rt) and our device packages (`devices/`, set
  `devices`: zynthian-rpi4, the ODROID N2 with its U-Boot, [docs/odroid-n2.md](docs/odroid-n2.md)),
  with their architectures and per-architecture lists. `scripts/plan-packages.py` compares each
  recipe with the published index and `manifest.json` (per package: recipe hash, version, set or
  target, run): it builds what is new, has another version or a changed recipe (with `--force`),
  and a set's dependents when `FORCE_AFTER` says so (Qt Quick after qtbase, ...). On pushes to
  `main` that change `aports/` or `sets/` only the changed packages are built. Each architecture
  is built and published on its own (a failed set holds back only its architecture). Automatic
  runs build aarch64 and x86_64 (repository variable `NURA_AUTO_ARCHES`); armv7 by hand
  (`gh workflow run sets.yml -f arch=armv7`), except MicroDexed-touch's builds
  ([docs/ci-plan.md](docs/ci-plan.md#armv7-manual-by-default)).
- **Targets** (`targets/<target>.sh`, workflows `zynthian.yml`, `zynthian-testing.yml` on
  `build-target.yml`): the target's own packages from the checkouts of its repositories, on top of
  the published repository, then optionally the images (`scripts/image.sh DEVICE` writes
  `$NURA_OUT/<target>-<device>.img.zst`). By hand, weekly (aarch64, x86_64), and on pushes that
  change the target.
- **zynthian-ease releases** ([docs/release-manifest.md](docs/release-manifest.md)): cut in
  hjanetzek/zynthian-ease (`releases/release.yml`) and built here by `ease-release.yml` from the
  exact commits it sends; the build manifest (commits, packages, images) goes to the release
  `ease-manifests` and back to zynthian-ease, which tags `ease-YYYY-MM-DD[-N]`. zynthian-ui `main`
  pushes (`zynthian-release.yml`) are built and published, but aren't releases. Release channels:
  [docs/release-channels.md](docs/release-channels.md) (a design, not decided).
- **Builds dispatched by the sources' CI**: after their tests pass on a push, anton-ctrl
  (`anton-ctrl-release.yml`, `anton-ctrl-testing.yml`), mdt (`mdt-release.yml`, `mdt-testing.yml`)
  and drivenbymoss-rust (`drivenbymoss-release.yml`: main's commit moves
  `aports/engines/drivenbymoss` by `scripts/recipe-move.py`, then `sets.yml` builds and publishes
  it; a commit the recipe is at or past builds nothing) and norns-ease (`norns-release.yml`, the
  same for `aports/engines/norns`) and ease-mpe (`ease-mpe-release.yml`: a checkout of the
  zynthian target, so `zynthian.yml` builds that commit per channel and architecture that hasn't
  published it, `pkgver` set from `native/meson.build`) send `repository_dispatch` with the commit
  (`{"ref": "<SHA>"}`) and watch the run here by its title (`<event> <SHA>`). Their token (a
  fine-grained PAT on hjanetzek/nura-builds: Contents read/write, Actions read) lives in the
  source repository (drivenbymoss-rust: `NURA_DISPATCH_TOKEN`). By hand: `gh workflow run <file>
  -f ref=<SHA>`.
- **Checks** (`update-check.yml`, Mondays): newer upstream versions of the recipes
  (`scripts/check-updates.py`, settings in `updates.conf`) as one issue per recipe (label
  `update`, with the steps for an agent), and published packages whose shared libraries
  Alpine/postmarketOS dropped (`scripts/check-abi.py`), rebuilt through `sets.yml`. Instead of a
  blind weekly rebuild of Qt.
- `.github/workflows/packages.yml` builds single packages by name on the published repository
  (see below), also several components from branches or commits in one run (`recipe-refs`,
  `target=zynthian-testing`) as one artifact to install with `apk add ./*.apk`, publishing
  nothing: [docs/packages-workflow.md](docs/packages-workflow.md).

zynthian's stages: `zynthian` (zyncoder, uniwidgets, ease-mpe, zynthian-ui, zynthian-packages and
zynthian-webconf from their checkouts (uniwidgets: master's head, ease-mpe: main's head, no tag needed), zynthian-data, postmarketos-ui-zynthian; always rebuilt)
and `upstream` (the Tk UI: upstream's vangelis with the port patches, zynthian-ui's strand/port).
The checkouts' branches are in `targets/zynthian.sh` (`REPOS`): zynthian-ui `main`, zyncoder, zynthian-packages
and zynthian-webconf `ease`, uniwidgets `master`, ease-mpe `main`. The forks' branch `nura` was renamed `ease` on 2026-12-19 (also
jalv's and zrythm's): ease names the audio distribution work on Nura and Arch, not only zynthian.

## Downloads

Builds on `main` are published as releases of this repository (`scripts/publish.sh`):

- **Channels**: everything below is Nura **edge** (postmarketOS edge, Alpine edge). A second,
  stable channel, postmarketOS **v26.12** (Alpine v3.25), has the zynthian userland (zynthian-ui,
  zyncoder, the plugins) in the releases `v26.12/<arch>`, apk repository
  `https://github.com/hjanetzek/nura-builds/releases/download/v26.12`; no kernels or images yet.
  [docs/ci-plan.md](docs/ci-plan.md#channels-edge-and-v2612): the repositories for a device,
  `NURA_CHANNELS`, building by hand.

- **Images**: release [`zynthian-latest`](../../releases/tag/zynthian-latest), replaced by each build
  (e.g. `zynthian-google-kukui.img.zst`; write with `zstd -d < FILE | sudo dd of=/dev/sdX bs=4M`).
- **Package repository**: release [`aarch64`](../../releases/tag/aarch64) is an apk repository at
  `https://github.com/hjanetzek/nura-builds/releases/download` (apk asks for
  `<repository>/aarch64/APKINDEX.tar.gz`, and the release's files are at `.../download/aarch64/`).
  Signed with [`keys/nura-builds-ci.rsa.pub`](keys/nura-builds-ci.rsa.pub); images built here
  trust it already. On another device:

  ```sh
  wget -O /etc/apk/keys/nura-builds-ci.rsa.pub https://raw.githubusercontent.com/hjanetzek/nura-builds/main/keys/nura-builds-ci.rsa.pub
  echo https://github.com/hjanetzek/nura-builds/releases/download >> /etc/apk/repositories
  apk update && apk upgrade
  ```

- **amd64**: the same for x86_64, built weekly (Sunday 05:00 UTC) and when asked for (Actions >
  zynthian > Run workflow, architecture `x86_64`; pushes build aarch64 only): release
  [`x86_64`](../../releases/tag/x86_64) at the same repository URL (apk asks for
  `<repository>/x86_64/APKINDEX.tar.gz`), and the QEMU image `zynthian-qemu-amd64.img.zst` (and
  `.qcow2`) in `zynthian-latest`: built by the weekly run, after each zynthian-ui release and with
  `images` ([docs/zynthian-qemu.md](docs/zynthian-qemu.md): login, ports, QEMU command line). On x86-64 runners; cache keys
  `packages-zynthian_x86_64-<stage>-...` (`NURA_ARCH`, `DEVICES_x86_64` in the target file).

- **armv7**: zynthian for 32-bit ARM phones (the Samsung Galaxy S III Neo and S5 mini):
  `zynthian.yml` with architecture `armv7` (by hand only since 2026-12-26: no weekly run, not in
  the automatic runs, [docs/ci-plan.md](docs/ci-plan.md#armv7-manual-by-default)), release
  [`armv7`](../../releases/tag/armv7), images (by hand) in `zynthian-armv7-latest`. OpenRC (systemd can't be installed in the armv7 build
  chroots). Only part of the plugins (`sets/plugins.sh`: `PACKAGES_armv7`), so no kiosk package; the
  image has UI `none` with zynthian-ui installed, for the generic mainline port `qcom-msm8226`. The
  phones' own kernels and device packages aren't in the release: they're built by `galaxy-s3-neo.yml`
  or locally, and the phones get their sessions from their device packages. Recipes of the
  other repositories that list only `aarch64 x86_64` get `armv7` added in the checkouts
  (`ADD_ARCH_armv7`). On arm64 runners: armv7 natively where the CPU runs 32-bit code, under QEMU
  otherwise.

```sh
gh workflow run packages.yml --ref my-branch -f packages="dexed-lv2 eq10q-lv2"
gh run download <run id> -n packages-<run id>
```

## New plugins on plugin-* branches

`plugin.yml` builds new or changed recipes before they go into the zynthian target: a push to a
`plugin-*` branch builds each recipe directory of `aports/lv2`, `aports/pd` or `aports/engines`
that the branch changes against `main`, one job per package (through `packages.yml`, on the
published package repository), each with its own log and `.apk` artifact. The zynthian
workflow doesn't run for these branches. When a package builds (and runs on a device), add it to
the meta package (`zynthian-lv2-plugins`, `zynthian-puredata`) (for armv7: `PACKAGES_armv7` in
`sets/plugins.sh`) and merge to `main`: `sets.yml` builds and publishes just that package.

```sh
git switch -c plugin-foo-lv2      # add aports/lv2/foo-lv2/APKBUILD
git push -u origin plugin-foo-lv2
gh run list -w plugin -L 1
```

## Secrets

| Secret | Purpose |
|---|---|
| `NURA_ABUILD_KEY` | private key that signs the packages (PEM) |
| `NURA_ABUILD_KEY_NAME` | its file name, e.g. `pmos@local-6ae1d406.rsa` |
| `NURA_IMAGE_PASSWORD` | the user's password in images (default: the target's `IMAGE_PASSWORD`, zynthian `raspberry`, else `147147`) |

Without a key, each run signs with a new one: packages of different runs don't trust each other
and the published repository can't be merged into. Create a key once (`openssl genrsa -out nura-ci.rsa 4096`) and store
it as the secret; a device installed from another image needs its public key in `/etc/apk/keys`
to install packages from these builds (as `aports/zynthian/deploy.sh -k` does for the local work dir).

## Running it locally

On an aarch64 machine, or x86_64 with qemu-user registered for aarch64 (slow for Qt):

```sh
export NURA_WORK=$HOME/nura-work NURA_SRC=$HOME/nura-src
scripts/setup.sh
scripts/fetch-released.sh              # the published packages (Qt, PySide, plugins); needs gh
scripts/build.sh zynthian
scripts/image.sh google-kukui
```

If Zrythm's `tools/nura` is linked into the same pmaports checkout as a whole, its Qt recipes and
these are duplicates: the target zrythm links its recipe directories without `qt6`.

To try a branch on a device without pmbootstrap or sudo on the host, `tools/vm-deploy.sh` builds in
the builder VM (zynthian-ui's `tools/run_qemu.sh`, SSH port 2240) with these same scripts and
installs the result over SSH, then restarts zynthian checked (zynthian-ui's `tools/restart_ui.py`):

```sh
tools/vm-deploy.sh -d duet -U ../zynthian-ui-mybranch            # zynthian-ui from a worktree
tools/vm-deploy.sh -d s3 zynthian-ui zyncoder                   # armv7, both checkouts
tools/vm-deploy.sh -d pi zynthian-data                          # a recipe of aports/
```

Devices `duet`, `pi`, `pixel`, `s3`, `vm` (or `-H HOST -a ARCH`); the first build of an
architecture sets up pmbootstrap in the VM (a work dir per service manager: `nura-work` for systemd,
`nura-work-openrc` for armv7) and downloads the architecture's release as the base. Runs register in
the VM's `/tmp/vm-deploy-users`, and the run that started the VM powers it off when no other run is
registered.

The phones' kernels and device packages: `tools/s3ve3g-builder.sh build` builds them in the same VM
(`TARGET=kminilte` for the S5 mini, its own work dir; `CFLAGS_EXTRA`, `DBG=1` for local profiling
builds), `tools/s3ve3g-deploy.sh` installs them on the phone over SSH and flashes its boot partition
from the phone itself (the previous one saved first).

## Adding a target

Write `targets/<name>.sh` (repositories with their recipe directories, stages, UI, devices) and a
workflow like `zynthian-testing.yml` (build-target.yml, then publish); dependencies shared with other
targets go to `aports/` and a package set (`sets/`).

## Status

As of 2026-12-03:

- **zynthian** builds on GitHub for aarch64, x86_64 and armv7, on Alpine's Qt 6.12 and PySide6, and
  publishes the package repositories and images. Set runs build only what changed (recipe hashes in
  `manifest.json`); a green set run can still contain failed packages (`KEEPGOING`), so check the
  releases or "failed on" in the log.
- **zynthian-testing**: zynthian-ui's `testing` branch as `zynthian-ui-testing`, published like
  zynthian-ui; zyncoder's `testing` branch as `zyncoder-testing` with it (since 2026-12-21; built
  with every zynthian-testing run, zyncoder has no dispatch of its own).
- **Zrythm**: no CI builds since 2026-11-30, its packages dropped from the releases.
- **Samsung Galaxy S III Neo**: the test device for zynthian and MicroDexed-touch on armv7.
  Mainline 7.3.6 (the msm8226-mainline stack rebased, plus our patches up to 0044), CPU throttling
  from 75 °C and a battery thermal zone; built from the kernel fork (`linux-samsung-s3ve3g-7.3.6`,
  `docs/kernel-fork.md`), whose weekly `rebase-check.yml` tries new kernel releases.
- **Samsung Galaxy S5 mini**: merged into main on 2026-12-03 (branch `kminilte`): mainline 7.3.6 with
  most of the hardware working, the MicroDexed-touch session at 128 frames; local builds only.
- **Raspberry Pi 4** (V4 kit): runs from these packages; **ODROID N2**: packages only.
- **Pixel 3**: work on `pixel3-*` branches: zynthian runs, USB host mode with the backported OTG
  series (MIDI and audio through a powered USB-C hub). Not tested: bus-powered devices without a
  hub, device mode with this kernel.
- Of the Qt 6.12 recipes in `aports/qt6/` only Qt TaskTree and Canvas Painter are still built
  (`qt-tools`, aarch64 and x86_64, against Alpine's Qt 6.12, which has neither).
