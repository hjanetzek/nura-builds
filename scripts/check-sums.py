#!/usr/bin/env python3
"""Check recipes' local sources against their sha512sums the way abuild does: by position.

abuild pairs sha512sums with source= by position, not by name: a sum list in another order fails
with "<file>: FAILED" although every name has its right sum (seen on device-samsung-kminilte,
whose sums had been regenerated in another order). Prints each problem; exit 1 if there is one.

Usage: check-sums.py RECIPE_DIR...
"""
import hashlib, os, re, sys


def block(s, name):
    m = re.search(rf'^{name}="(.*?)"', s, re.M | re.S)
    return [l.strip() for l in (m.group(1) if m else "").splitlines() if l.strip()]


def check(d):
    s = open(os.path.join(d, "APKBUILD")).read()
    raw = block(s, "source")
    # positions are known up to the first entry with a variable in its name ($_config may be
    # several files); after that only the contents are checked, by name
    known = next((i for i, l in enumerate(raw) if "$" in l.split("::")[0]), len(raw))
    src = [os.path.basename(l.split("::")[0] if "::" in l else l) for l in raw[:known]]
    sums = [l.split(None, 1) for l in block(s, "sha512sums")]
    bad = []
    for i, (sum_, name) in enumerate(sums):
        if i < len(src) and src[i] != name:
            bad.append(f"{d}: sha512sums[{i}] is for {name}, source[{i}] is {src[i]} (order)")
            break
        f = os.path.join(d, name)
        if os.path.isfile(f) and hashlib.sha512(open(f, "rb").read()).hexdigest() != sum_:
            bad.append(f"{d}: {name}: sha512 mismatch")
    return bad


def main():
    bad = [b for d in sys.argv[1:] if os.path.isfile(os.path.join(d, "APKBUILD")) for b in check(d)]
    for b in bad:
        print(f"checksums: {b}")
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
