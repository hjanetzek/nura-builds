#!/usr/bin/env python3
"""MicroDexed-touch's recipe for a ref of github.com/hjanetzek/mdt (testing builds, mdt-testing.yml).

Rewrites aports/engines/microdexed-touch/APKBUILD in place (the CI checkout, not committed):
- _mdt: the ref's commit; _teensy, _amidi, _circle: the submodule commits it records (circle via
  circle-stdlib's libs/circle)
- depends, makedepends, subpackages, build() and package(): from mdt's own
  port/packaging/alpine/APKBUILD at that commit (a testing branch may change the build); source=,
  builddir and prepare() stay nura-builds' (the archives where the submodules are)
- pkgver: mdt's pkgver with its _git date replaced by the commit's time (_gitYYYYMMDDhhmmss),
  pkgrel 0: newer than the main repository's builds of the same base version, and each testing
  commit its own version
- sha512sums: of the downloaded archives

Usage: mdt-recipe.py REF [RECIPE]   (gh with a token for the API; prints KEY=VALUE lines for
$GITHUB_OUTPUT: sha, version)
"""
import hashlib, json, re, subprocess, sys, urllib.request

REPO = "hjanetzek/mdt"


def gh(path):
    return json.loads(subprocess.run(["gh", "api", path], check=True, capture_output=True,
                                     text=True).stdout)


def raw(repo, sha, path):
    d = gh(f"repos/{repo}/contents/{path}?ref={sha}")
    import base64
    return base64.b64decode(d["content"]).decode()


def sha512_url(url):
    h = hashlib.sha512()
    with urllib.request.urlopen(url, timeout=600) as r:
        while True:
            b = r.read(1 << 20)
            if not b:
                break
            h.update(b)
    return h.hexdigest()


def var(text, name):
    """a shell assignment name="..." (possibly multi-line) or name=word"""
    m = re.search(rf'^{name}="(.*?)"', text, re.M | re.S) or re.search(rf"^{name}=(\S*)", text, re.M)
    return m.group(1) if m else None


def func(text, name):
    m = re.search(rf"^{name}\(\) \{{\n.*?^\}}\n", text, re.M | re.S)
    if not m:
        sys.exit(f"{name}() missing in mdt's APKBUILD")
    return m.group(0)


def main():
    ref = sys.argv[1]
    recipe = sys.argv[2] if len(sys.argv) > 2 else "aports/engines/microdexed-touch/APKBUILD"
    c = gh(f"repos/{REPO}/commits/{ref}")
    sha = c["sha"]
    stamp = re.sub(r"\D", "", c["commit"]["committer"]["date"])[:14]  # YYYYMMDDhhmmss
    sub = {}
    for name in ("teensy-audio", "arduino_midi_library", "circle-stdlib"):
        sub[name] = gh(f"repos/{REPO}/contents/{name}?ref={sha}")["sha"]
    circle = gh(f"repos/hjanetzek/circle-stdlib/contents/libs/circle?ref={sub['circle-stdlib']}")["sha"]
    up = raw(REPO, sha, "port/packaging/alpine/APKBUILD")

    s = open(recipe).read()
    pkgver = var(up, "pkgver")
    if not pkgver:
        sys.exit("no pkgver in mdt's APKBUILD")
    version = re.sub(r"_git\d+", "", pkgver) + f"_git{stamp}"
    s = re.sub(r"^pkgver=.*$", f"pkgver={version}", s, count=1, flags=re.M)
    s = re.sub(r"^pkgrel=.*$", "pkgrel=0", s, count=1, flags=re.M)
    for name, val in (("_mdt", sha), ("_teensy", sub["teensy-audio"]),
                      ("_amidi", sub["arduino_midi_library"]), ("_circle", circle)):
        s, n = re.subn(rf"^{name}=.*$", f"{name}={val}", s, count=1, flags=re.M)
        assert n == 1, name
    for name in ("depends", "makedepends", "subpackages"):
        v = var(up, name)
        if v is not None:
            s, n = re.subn(rf'^{name}=".*?"', f'{name}="{v}"', s, count=1, flags=re.M | re.S)
            assert n == 1, name
    for name in ("build", "package"):
        s = s.replace(func(s, name), func(up, name), 1)

    urls = [
        (f"mdt-{sha}.tar.gz", f"https://github.com/{REPO}/archive/{sha}.tar.gz"),
        (f"teensy-audio-{sub['teensy-audio']}.tar.gz",
         f"https://github.com/hjanetzek/teensy-audio/archive/{sub['teensy-audio']}.tar.gz"),
        (f"arduino_midi_library-{sub['arduino_midi_library']}.tar.gz",
         "https://github.com/FortySevenEffects/arduino_midi_library/archive/"
         f"{sub['arduino_midi_library']}.tar.gz"),
        (f"circle-{circle}.tar.gz", f"https://github.com/hjanetzek/circle/archive/{circle}.tar.gz"),
    ]
    sums = "\n".join(f"{sha512_url(u)}  {f}" for f, u in urls)
    s, n = re.subn(r'^sha512sums="\n.*?\n"', f'sha512sums="\n{sums}\n"', s, count=1, flags=re.M | re.S)
    assert n == 1, "sha512sums"
    open(recipe, "w").write(s)
    print(f"sha={sha}")
    print(f"version={version}-r0")


if __name__ == "__main__":
    main()
