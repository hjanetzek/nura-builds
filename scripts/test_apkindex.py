#!/usr/bin/env python3
"""apkindex.py's apk version comparison: python3 -m unittest discover -s scripts"""
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import apkindex as a  # noqa: E402


class VersionCompare(unittest.TestCase):
    def test_compare(self):
        for x, y, want in [
            ("3.14.11-r0", "3.15.3-r0", a.LESS), ("1.0-r10", "1.0-r9", a.GREATER),
            ("1.0_git20261225-r0", "1.0", a.GREATER), ("1.0_rc1", "1.0", a.LESS),
            ("2.0_beta2", "2.0_alpha9", a.GREATER), ("1.0_p1", "1.0_git2", a.GREATER),
            ("26.1.0_p20261225-r3", "26.1.0_p20261226014728", a.LESS),
            ("0.1.0_git20261225123150", "0.1.0_git20261225123150", a.EQUAL),
            ("1.2a", "1.2b", a.LESS), ("1.05", "1.5", a.LESS), ("2.0", "2.0.1", a.LESS),
            ("1.2.3-r0", "1.2.3", a.GREATER),  # as apk: a revision makes it greater
        ]:
            self.assertEqual(a.version_compare(x, y), want, f"{x} {y}")

    def test_satisfies(self):
        for v, op, w, want in [
            ("3.14.11-r0", "~", "3.14", True), ("3.15.3-r0", "~", "3.14", False),
            ("3.140-r0", "~", "3.14", False), ("3.15.3-r0", ">=", "3.14", True),
            ("3.15.3-r0", "<", "3.15", False), ("1.2-r0", "=", "1.2-r0", True),
            ("1.2-r1", "=", "1.2-r0", False),
            ("0.1.0_git20261225123150-r0", "<", "0.1.0_git20261225123150", False),
        ]:
            self.assertEqual(a.version_satisfies(v, op, w), want, f"{v} {op}{w}")

    def test_parse_dep(self):
        self.assertEqual(a.parse_dep("python3~3.14"), (False, "python3", "~", "3.14"))
        self.assertEqual(a.parse_dep("!anton-ctrl<0.1.0"), (True, "anton-ctrl", "<", "0.1.0"))
        self.assertEqual(a.parse_dep("so:libz.so.1"), (False, "so:libz.so.1", "", ""))
        self.assertEqual(a.parse_dep("pc:glib-2.0>=2.80"), (False, "pc:glib-2.0", ">=", "2.80"))


if __name__ == "__main__":
    unittest.main()
