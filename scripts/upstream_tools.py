#!/usr/bin/env python3
"""Prints the Rust and Zig versions an upstream checkout releases with.

    upstream_tools.py <checkout>   ->   rust=1.96.1
                                        zig=0.16.0

Read from the checkout's rust-toolchain.toml and release workflow, so each
build uses the toolchain upstream used for the same tag. The output is in
GitHub's step-output format.
"""
import pathlib
import re
import sys

VERSION = re.compile(r"^[0-9]+(\.[0-9]+){1,2}$")

root = pathlib.Path(sys.argv[1])
workflow = (root / ".github/workflows/release.yml").read_text(encoding="utf-8")

rust = None
toolchain = root / "rust-toolchain.toml"
if toolchain.is_file():
    match = re.search(r'^channel\s*=\s*"([^"]+)"', toolchain.read_text(encoding="utf-8"), re.M)
    rust = match and match.group(1)
if not rust:
    match = re.search(r'^\s*RUST_TOOLCHAIN(?:_VERSION)?:\s*"?([0-9][0-9.]*)"?\s*$', workflow, re.M)
    rust = match and match.group(1)

match = re.search(r'^\s*ZIG_VERSION:\s*"?([0-9][0-9.]*)"?\s*$', workflow, re.M)
zig = match and match.group(1)
if not zig:
    # A literal `version:` in the setup-zig step's `with:` block.
    match = re.search(r"setup-zig@[^\n]*\n(?:[^\n]*\n){0,3}?\s*version:\s*\"?([0-9][0-9.]*)\"?", workflow)
    zig = match and match.group(1)

if not (rust and VERSION.match(rust) and zig and VERSION.match(zig)):
    sys.exit(f"upstream_tools: cannot read the toolchain from {root} (rust={rust!r}, zig={zig!r})")
print(f"rust={rust}")
print(f"zig={zig}")
