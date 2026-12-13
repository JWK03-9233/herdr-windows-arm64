# herdr for Windows ARM64 (unofficial)

Native Windows ARM64 builds of [herdr](https://github.com/herdrdev/herdr), the
[herdr desktop app](https://github.com/herdrdev/herdr-app) and
[herdr-core](https://github.com/herdrdev/herdr-core). They are built
automatically from upstream's release tags.

Upstream publishes only x64 builds for Windows. On an ARM64 machine, such as a
Snapdragon laptop, those run under x64 emulation. These builds run natively.

> Not affiliated with the herdr project. All credit for herdr goes to its
> authors. If something breaks only in these builds, report it here, not
> upstream.

## Install

Run these in PowerShell on Windows ARM64.

**herdr (terminal):**

```powershell
irm https://johnnyjack123.github.io/herdr-windows-arm64/herdr/install.ps1 | iex
```

This installs into the same place as the official installer
(`%USERPROFILE%\.herdr`), so it replaces an x64 install. To switch running
sessions over, detach and run `herdr server stop`.

**herdr desktop app (it installs herdr-core too):**

```powershell
irm https://johnnyjack123.github.io/herdr-windows-arm64/app/install.ps1 | iex
```

**herdr-core only (`hc`):**

```powershell
irm https://johnnyjack123.github.io/herdr-windows-arm64/core/install.ps1 | iex
```

Running the same command again updates that product.

## Updates

The built-in updaters keep working and stay on ARM64:

- `herdr update` and herdr's version check read
  [`herdr/latest.json`](https://johnnyjack123.github.io/herdr-windows-arm64/herdr/latest.json)
  from this mirror. The address is compiled into these builds.
- The desktop app and `hc update` read from this mirror through the user
  environment variable `HERDR_RELEASES_URL`, which the app and core installers set.

A new upstream version shows up here within about six hours, once its ARM64
build has passed.

## How it works

[`.github/workflows/build.yml`](.github/workflows/build.yml) runs every six
hours:

1. **detect** compares upstream's latest stable versions with the releases in
   this repository. For herdr it uses the GitHub release; for the app and core
   it uses `releases.herdr.dev`.
2. **build-herdr / build-core / build-app** check out upstream's `v<version>`
   tag. Each runs on the same runner image with the same Rust and Zig versions
   that upstream's release workflow uses for its x64 Windows build of that tag,
   and cross-compiles with `--target aarch64-pc-windows-msvc`. The result is
   packed the way upstream packs its build. Every binary is checked to be
   ARM64, and every bundled Microsoft ConPTY file is checked for a valid
   Microsoft signature.
3. **verify** runs the builds on a `windows-11-arm` runner. It installs herdr
   and herdr-core with their patched installers, checks the version of every
   executable, and has `hc run` run a command in a terminal.
4. **publish** creates a GitHub release for each build that passed
   (`herdr-v…`, `herdr-app-v…`, `herdr-core-v…`). It then updates the mirror on
   the `gh-pages` branch, which GitHub Pages serves.

The builds run on x64 rather than natively because of the ARM64 runner image.
It ships a newer Visual Studio, and the clang bundled with Zig rejects that
version's C++ library. Its native Zig also crashes while building ghostty.

Upstream code runs only in the build jobs, and those get a read-only token.
The publish job is the only one that can write, and it runs nothing from
upstream.

To build or rebuild something by hand, use **Actions → build → Run workflow**.
You can pick a product and a version, and `force` rebuilds a version that
already has a release.

## Changes from upstream

[`scripts/patch_upstream.py`](scripts/patch_upstream.py) applies all of them,
and each edit must match exactly. If upstream rewrites one of the lines, the
build stops instead of shipping a half-patched tree.

- **herdr:** the update manifest URL in `src/update.rs` points at this
  mirror. In the installer, which is compiled into `herdr.exe`, ARM64 installs
  the `aarch64` build instead of falling back to x64, and the stable manifest
  points at this mirror.
- **herdr-app, herdr-core:** in the installers, the default release server is
  this mirror, ARM64 is accepted instead of refused, the target is
  `windows-aarch64`, and `HERDR_RELEASES_URL` is saved for the updaters.

Packaging differences:

- **herdr** links the C runtime statically, as upstream does on x64. The
  zip is the same as upstream's. On ARM64, herdr uses the ConPTY that ships
  with Windows, because its bundled ConPTY is x64-only by design.
- **herdr-core** ships Microsoft's ARM64 `conpty.dll` and
  `conpty\arm64\OpenConsole.exe` from the ConPTY package upstream pins. An
  x64 DLL cannot load into an ARM64 process.
- **herdr-app** is packed by upstream's own `scripts/package`.

## Known limitations

- The binaries are unsigned, so SmartScreen or Smart App Control may warn
  about them.
- `hc update` replaces `conpty.dll` but not `conpty\arm64\OpenConsole.exe`,
  because upstream's updater only knows the x64 file list. Rerunning the core
  installer replaces both. This only matters if upstream changes its ConPTY
  version.
- The desktop app needs the Microsoft Visual C++ Redistributable for ARM64,
  just as upstream's x64 app needs the x64 one.

## Going back to the official builds

Remove the variable (`[Environment]::SetEnvironmentVariable("HERDR_RELEASES_URL", $null, "User")`)
and run the official installers from [herdr.dev](https://herdr.dev).

## License

herdr, herdr-app and herdr-core are licensed under Apache-2.0 by their
authors. The scripts and workflows in this repository are under
Apache-2.0 too ([LICENSE](LICENSE)).
