#!/usr/bin/env python3
"""Applies the few edits a native ARM64 build needs to an upstream checkout.

    patch_upstream.py herdr|herdr-core|herdr-app <checkout> <mirror-url>

Upstream only publishes x64 Windows builds, so its installers refuse ARM64
(or fall back to x64) and its updaters only know its own download server.
These edits point both at this repository's mirror and change nothing else.

Every edit must match an exact number of times. When upstream rewrites one of
these lines the build stops here, rather than shipping a half-patched tree.
"""
import pathlib
import sys


def edit(path: pathlib.Path, old: str, new: str, count: int = 1) -> None:
    raw = path.read_bytes().decode("utf-8")
    # Checkouts on Windows may use CRLF; match whatever the file uses.
    newline = "\r\n" if "\r\n" in raw else "\n"
    old, new = old.replace("\n", newline), new.replace("\n", newline)
    found = raw.count(old)
    if found != count:
        sys.exit(f"patch_upstream: expected {count} match(es) in {path}, found {found}:\n{old}")
    path.write_bytes(raw.replace(old, new).encode("utf-8"))
    print(f"patched {path}")


def patch_herdr(src: pathlib.Path, mirror: str) -> None:
    manifest = f"{mirror}/herdr/latest.json"
    # `herdr update` and the background version check read this manifest.
    edit(
        src / "src/update.rs",
        'const STABLE_UPDATE_MANIFEST_URL: &str = "https://herdr.dev/latest.json";',
        f'const STABLE_UPDATE_MANIFEST_URL: &str = "{manifest}";',
    )
    installer = src / "distribution/install.ps1"
    # The installer is compiled into herdr.exe and runs on every `herdr update`.
    edit(
        installer,
        '    "Arm64" {\n'
        '        $target = "windows-x86_64"\n'
        '        $targetTriple = "x86_64-pc-windows-msvc"\n'
        '        Write-Step "Windows ARM64 detected; installing the x86_64 build under Windows emulation."\n'
        "    }\n",
        '    "Arm64" {\n'
        '        $target = "windows-aarch64"\n'
        '        $targetTriple = "aarch64-pc-windows-msvc"\n'
        '        Write-Step "Windows ARM64 detected; installing the unofficial native ARM64 build."\n'
        "    }\n",
    )
    edit(installer, '"https://herdr.dev/latest.json"', f'"{manifest}"')


def patch_release_installer(path: pathlib.Path, mirror: str, finished: str) -> None:
    """The app's and the core's installers share these lines."""
    edit(
        path,
        'else { "https://releases.herdr.dev" }',
        f'else {{ "{mirror}" }}',
    )
    edit(
        path,
        'if ($arch -ne "AMD64") { Fail "no build for $arch Windows yet (x64 only)" }',
        'if ($arch -ne "ARM64") { Fail "this mirror only has Windows ARM64 builds; on $arch install from https://releases.herdr.dev" }',
    )
    edit(path, '$target = "windows-x86_64"', '$target = "windows-aarch64"')
    # The app's updater and `hc update` read HERDR_RELEASES_URL; without it
    # they would look for an ARM64 build on releases.herdr.dev and find none.
    edit(
        path,
        f"    {finished}",
        '    [Environment]::SetEnvironmentVariable("HERDR_RELEASES_URL", $releases, "User")\n'
        '    $env:HERDR_RELEASES_URL = $releases\n'
        '    Write-Host "Updates come from $releases (user variable HERDR_RELEASES_URL)."\n'
        f"    {finished}",
    )


def main() -> None:
    product, src, mirror = sys.argv[1], pathlib.Path(sys.argv[2]), sys.argv[3].rstrip("/")
    if product == "herdr":
        patch_herdr(src, mirror)
    elif product == "herdr-core":
        patch_release_installer(src / "distribution/install.ps1", mirror, 'Write-Host "Agents: hc --skill.')
    elif product == "herdr-app":
        patch_release_installer(src / "distribution/install.ps1", mirror, 'Write-Host "Herdr is installed.')
    else:
        sys.exit(f"patch_upstream: unknown product {product}")


if __name__ == "__main__":
    main()
