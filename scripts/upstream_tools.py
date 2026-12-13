#!/usr/bin/env python3
"""Prints how upstream builds its Windows release, as GitHub step outputs.

    upstream_tools.py <dir>   ->   rust=1.96.1
                                   zig=0.16.0
                                   runner=windows-2022

<dir> holds upstream's .github/workflows/release.yml and, when upstream has
one, rust-toolchain.toml, both from the tag being built. Each ARM64 build
uses the same toolchain and the same runner image as upstream's x64 Windows
build of that tag, and only changes the target.
"""
import pathlib
import re
import sys

VERSION = re.compile(r"^[0-9]+(\.[0-9]+){1,2}$")
RUNNER = re.compile(r"^windows-[0-9a-z.-]+$")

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

# The build matrix's Windows entry: `os: windows-2022` or `runner: windows-2022`.
match = re.search(r"\b(?:os|runner):\s*(windows-[0-9a-z.-]+)", workflow)
runner = match and match.group(1)

if not (rust and VERSION.match(rust) and zig and VERSION.match(zig) and runner and RUNNER.match(runner)):
    sys.exit(f"upstream_tools: cannot read the Windows build from {root} (rust={rust!r}, zig={zig!r}, runner={runner!r})")
print(f"rust={rust}")
print(f"zig={zig}")
print(f"runner={runner}")
