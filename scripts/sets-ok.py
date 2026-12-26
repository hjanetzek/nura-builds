#!/usr/bin/env python3
"""Per architecture: did every set this architecture's plan builds succeed so far (sets.yml,
build-set.yml; docs/ci-plan.md "Per architecture")? Each set leg that succeeds uploads the
artifact ok-<set>-<arch> with the file <set>-<arch>.ok; the check downloads those of its
architecture into one directory and asks for one per planned set. A missing marker (the leg
failed, timed out, was cancelled or was itself held back) holds back the later sets and the
publishing of that architecture only, so that a half-built Qt isn't built on or published, while
the other architectures go on.

Usage: sets-ok.py --plan plan.json --ok DIR --arch ARCH [--before SET]
  --before SET: only the sets before SET in sets/order (the gate of SET's leg); else all (publish)
Prints the sets without a marker; writes ok=true|false to $GITHUB_OUTPUT (if set); exits 0.
"""
import argparse
import json
import os
import sys

here = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

p = argparse.ArgumentParser()
p.add_argument("--plan", required=True)
p.add_argument("--ok", required=True)
p.add_argument("--arch", required=True)
p.add_argument("--before", default="")
args = p.parse_args()

order = open(os.path.join(here, "sets", "order")).read().split()
if args.before:
    if args.before not in order:
        raise SystemExit(f"sets-ok.py: {args.before} isn't in sets/order")
    order = order[: order.index(args.before)]
plan = json.load(open(args.plan))
planned = [s for s in order if plan.get("sets", {}).get(s)]
missing = [s for s in planned if not os.path.exists(os.path.join(args.ok, f"{s}-{args.arch}.ok"))]

what = f"before {args.before}" if args.before else "of the plan"
if missing:
    print(f"{args.arch}: the sets {' '.join(missing)} ({what}) didn't succeed")
    if os.environ.get("GITHUB_ACTIONS"):
        held = f"{args.before} isn't built" if args.before else "not published"
        print(f"::warning::{args.arch}: {held}, {' '.join(missing)} didn't succeed", file=sys.stderr)
else:
    print(f"{args.arch}: every set {what} succeeded ({' '.join(planned) or 'none planned'})")
out = os.environ.get("GITHUB_OUTPUT")
if out:
    with open(out, "a") as f:
        f.write(f"ok={'false' if missing else 'true'}\n")
