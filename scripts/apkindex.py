#!/usr/bin/env python3
"""APKINDEX.tar.gz without apk-tools: read, merge and sign package indexes, for publishing on
runners without apk/abuild (scripts/publish.sh).

An APKINDEX.tar.gz is a signature (a gzip stream holding a tar member .SIGN.RSA.<key>.pub, cut
before the tar end marker) followed by a gzip stream with the tar members DESCRIPTION and
APKINDEX. The signature is RSA with SHA-1 over the second gzip stream, as abuild-sign makes it
(openssl dgst -sha1 -sign). APKINDEX is blocks of "X:value" lines separated by an empty line,
one block per package (P: name, V: version, A: arch, o: origin, ...).

Usage:
  apkindex.py list INDEX                       name version file per package
  apkindex.py merge OUT BASE NEW [--drop NAME...] [--key KEY --key-name NAME] [--description TEXT]
      the packages of BASE (the published index), minus those NEW has (by name) and minus the
      names given with --drop, plus all of NEW (NEW may be "-": none); signed with KEY (PEM) as KEY-NAME
      (e.g. pmos@local-6ae1d406.rsa) when given. BASE may be "-" (none).
  apkindex.py sign IN OUT --key KEY --key-name NAME   (re)sign an index
  apkindex.py origins INDEX                    origin file per package (file: <name>-<version>.apk)
  merge also takes --drop-origins "A B": the packages built from these origins (subpackages too)
  apkindex.py filter IN OUT FILE...            unsigned index of only the packages whose file
      (<name>-<version>.apk) is among FILE (paths or names), e.g. the packages a build added
"""
import gzip
import io
import subprocess
import sys
import tarfile
import time
import zlib


def gzip_members(data):
    """The separate gzip streams of a file"""
    streams = []
    while data:
        d = zlib.decompressobj(16 + zlib.MAX_WBITS)
        d.decompress(data)
        used = len(data) - len(d.unused_data)
        streams.append(data[:used])
        data = d.unused_data
    return streams


def read_index(path):
    """(description, [blocks]) of an APKINDEX.tar.gz; a block is a list of "X:value" lines"""
    with open(path, "rb") as f:
        data = f.read()
    streams = gzip_members(data)
    # the last stream holds DESCRIPTION and APKINDEX (an unsigned index has only that one)
    with tarfile.open(fileobj=io.BytesIO(gzip.decompress(streams[-1]))) as t:
        text = t.extractfile("APKINDEX").read().decode()  # type: ignore[union-attr]
        try:
            descr = t.extractfile("DESCRIPTION").read().decode()  # type: ignore[union-attr]
        except KeyError:
            descr = ""
    blocks = [b.split("\n") for b in text.strip("\n").split("\n\n") if b.strip()]
    return descr, blocks


def version_key(v):
    """Sort key of an apk version (1.2.3_git20261108-r2): the version's numbers and letters, then
    the release; good enough to find the newest of a package's entries"""
    import re
    ver, _, rel = v.rpartition("-r")
    if not ver:
        ver, rel = v, "0"
    parts = [(0, int(p), "") if p.isdigit() else (1, 0, p) for p in re.findall(r"\d+|[a-z]+", ver.lower())]
    return parts, int(rel) if rel.isdigit() else 0


# apk's version comparison (apk-tools src/version.c): a version is tokens - numbers separated by
# ".", one letter, suffixes "_alpha", "_beta", "_pre", "_rc" (before the plain version) and
# "_cvs", "_svn", "_git", "_hg", "_p" (after it), each with an optional number, then "-r<N>".
# After a ".", leading zeros make a component compare as a fraction (1.05 < 1.5). With fuzzy
# ("~" in a dependency) a version matches when it starts with the constraint's tokens
# (3.14.11-r0 ~ 3.14, not 3.15.3-r0 and not 3.140).
_T_DIGIT_OR_ZERO, _T_DIGIT, _T_LETTER, _T_SUFFIX, _T_SUFFIX_NO, _T_REVISION_NO, _T_END = range(7)
_T_INVALID = -1
_PRE = ("alpha", "beta", "pre", "rc")
_POST = ("cvs", "svn", "git", "hg", "p")
LESS, EQUAL, GREATER = -1, 0, 1


def _token(t, s, i):
    """(value, next token type, next index) of the token of type t at s[i:]"""
    v, n = 0, len(s)
    if t == _T_DIGIT_OR_ZERO and i < n and s[i] == "0":
        j = i
        while i < n and s[i] == "0":
            i += 1
        return j - i, _T_DIGIT, i  # -(number of zeros), then the rest as a number
    if t in (_T_DIGIT_OR_ZERO, _T_DIGIT, _T_SUFFIX_NO, _T_REVISION_NO):
        j = i
        while i < n and s[i].isdigit():
            i += 1
        v = int(s[j:i] or 0)
    elif t == _T_LETTER:
        v = ord(s[i])
        i += 1
    elif t == _T_SUFFIX:
        for k, suf in enumerate(_PRE):
            if s.startswith(suf, i):
                v, i = k - len(_PRE), i + len(suf)
                break
        else:
            for k, suf in enumerate(_POST):
                if s.startswith(suf, i):
                    v, i = k + 1, i + len(suf)
                    break
            else:
                return 0, _T_INVALID, i
    nt, i = _next_type(t, s, i)
    return v, nt, i


def _next_type(t, s, i):
    """The type of the token after one of type t ending at s[i]"""
    if i >= len(s) or s[i] == "~":  # "~<hash>" ends the version
        return _T_END, i
    c = s[i]
    if c.isdigit() and t == _T_SUFFIX:
        return _T_SUFFIX_NO, i
    if c == ".":
        return _T_DIGIT_OR_ZERO, i + 1
    if c.isalpha() and c.islower() and t in (_T_DIGIT_OR_ZERO, _T_DIGIT):
        return _T_LETTER, i
    if c == "_":
        return _T_SUFFIX, i + 1
    if c == "-" and s.startswith("-r", i):
        return _T_REVISION_NO, i + 2
    return _T_INVALID, i


def version_compare(a, b, fuzzy=False):
    """LESS, EQUAL or GREATER: apk version a compared with b; fuzzy: b is a "~" prefix"""
    at = bt = _T_DIGIT
    ai = bi = 0
    while at == bt and at not in (_T_END, _T_INVALID):
        av, at, ai = _token(at, a, ai)
        bv, bt, bi = _token(bt, b, bi)
        if av < bv:
            return LESS
        if av > bv:
            return GREATER
    if fuzzy and bt == _T_END:
        return EQUAL
    if at == bt:
        return EQUAL
    # the leading tokens are equal: the longer version is greater, unless it goes on with a
    # pre-release suffix
    if at == _T_SUFFIX and _token(at, a, ai)[0] < 0:
        return LESS
    if bt == _T_SUFFIX and _token(bt, b, bi)[0] < 0:
        return GREATER
    return LESS if at > bt else GREATER


def parse_dep(dep):
    """(conflict, name, operator, version) of a dependency such as "!foo<1.2", "python3~3.14",
    "so:libz.so.1", "pc:glib-2.0>=2.80"; operator and version are "" without a constraint"""
    import re
    m = re.match(r"^(!?)([^<>=~]+)([<>=~]*)(.*)$", dep)
    if m is None:  # empty or starting with an operator: the whole string as the name
        return False, dep, "", ""
    return m.group(1) == "!", m.group(2), m.group(3), m.group(4)


def version_satisfies(version, op, want):
    """Does version satisfy the constraint op want ("=", "<", ">", "<=", ">=", "~", "=~", ...)"""
    if not op or op == "><":
        return True
    r = version_compare(version, want, fuzzy="~" in op)
    return (r == LESS and "<" in op) or (r == GREATER and ">" in op) or \
        (r == EQUAL and ("=" in op or "~" in op))


def field(block, key):
    for line in block:
        if line.startswith(key + ":"):
            return line[len(key) + 1:]
    return None


def index_stream(descr, blocks):
    """The gzip stream with DESCRIPTION and APKINDEX, as apk index writes it"""
    text = "".join("\n".join(b) + "\n\n" for b in blocks).encode()
    buf = io.BytesIO()
    now = int(time.time())
    with tarfile.open(fileobj=buf, mode="w", format=tarfile.USTAR_FORMAT) as t:
        for name, content in (("DESCRIPTION", descr.encode()), ("APKINDEX", text)):
            info = tarfile.TarInfo(name)
            info.size = len(content)
            info.mtime = now
            info.mode = 0o644
            t.addfile(info, io.BytesIO(content))
    return gzip.compress(buf.getvalue(), 9, mtime=now)


def signature_stream(payload, key, key_name):
    """abuild-sign's signature: a tar member .SIGN.RSA.<key_name>.pub with the RSA-SHA1
    signature of the payload, without the tar end marker (abuild-tar --cut), gzipped"""
    sig = subprocess.run(["openssl", "dgst", "-sha1", "-sign", key], input=payload,
                         stdout=subprocess.PIPE, check=True).stdout
    info = tarfile.TarInfo(f".SIGN.RSA.{key_name}.pub")
    info.size = len(sig)
    info.mtime = int(time.time())
    info.mode = 0o644
    info.uname = info.gname = "root"
    member = info.tobuf(format=tarfile.USTAR_FORMAT) + sig
    member += b"\0" * (-len(sig) % 512)
    return gzip.compress(member, 9)


def write_index(path, descr, blocks, key=None, key_name=None):
    payload = index_stream(descr, blocks)
    sig = signature_stream(payload, key, key_name) if key else b""
    with open(path, "wb") as f:
        f.write(sig + payload)


def main(argv):
    def opt(name, default=None):
        if name in argv:
            i = argv.index(name)
            value = argv[i + 1]
            del argv[i:i + 2]
            return value
        return default

    drop_origins = set((opt("--drop-origins") or "").split())
    key = opt("--key")
    key_name = opt("--key-name")
    descr_opt = opt("--description")
    drop = []
    if "--drop" in argv:
        i = argv.index("--drop")
        drop = argv[i + 1:]
        del argv[i:]
    if key and not key_name:
        sys.exit("--key needs --key-name")

    cmd = argv[1] if len(argv) > 1 else ""
    if cmd == "list":
        _, blocks = read_index(argv[2])
        for b in blocks:
            print(field(b, "P"), f'{field(b, "V")}', f'{field(b, "P")}-{field(b, "V")}.apk')
    elif cmd == "merge":
        out, base, new = argv[2:5]
        descr_new, new_blocks = read_index(new) if new != "-" else ("", [])
        base_blocks = read_index(base)[1] if base != "-" else []
        names = {field(b, "P") for b in new_blocks} | set(drop)
        blocks = [b for b in base_blocks if field(b, "P") not in names
                  and (field(b, "o") or field(b, "P")) not in drop_origins] + new_blocks
        blocks.sort(key=lambda b: field(b, "P") or "")
        write_index(out, descr_opt if descr_opt is not None else descr_new, blocks, key, key_name)
        print(f"{out}: {len(blocks)} packages ({len(new_blocks)} new or updated, "
              f"{len(base_blocks) - (len(blocks) - len(new_blocks))} replaced or dropped)")
    elif cmd == "origins":
        _, blocks = read_index(argv[2])
        for b in blocks:
            print(field(b, "o") or field(b, "P"), f'{field(b, "P")}-{field(b, "V")}.apk')
    elif cmd == "filter":
        import os
        descr, blocks = read_index(argv[2])
        files = {os.path.basename(f) for f in argv[4:]}
        keep = [b for b in blocks if f'{field(b, "P")}-{field(b, "V")}.apk' in files]
        write_index(argv[3], descr, keep)
        print(f"{argv[3]}: {len(keep)} of {len(blocks)} packages")
    elif cmd == "sign":
        descr, blocks = read_index(argv[2])
        write_index(argv[3], descr, blocks, key, key_name)
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main(sys.argv)
