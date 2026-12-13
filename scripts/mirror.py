#!/usr/bin/env python3
"""Adds one released ARM64 build to the update mirror (a gh-pages checkout).

    mirror.py <site> <product> <version> <dist> <download-base> <mirror-url>

product is herdr, herdr-core or herdr-app; <dist> holds the build's package
and its patched installer; <download-base> is the GitHub release's download
URL. The mirror copies the layout of upstream's release service:

    herdr/latest.json           herdr.dev/latest.json plus a windows-aarch64 asset
    herdr/install.ps1           installers/herdr.ps1 (the one-line install)
    herdr/upstream-install.ps1  herdr's installer, patched for ARM64
    core/latest.json            core/<version>/manifest.json   core/install.ps1
    app/latest.json             app/<version>/manifest.json    app/install.ps1
                                app/<version>/changelog.md

Manifests keep upstream's fields (version, notes, generation, core_min) and
list only the windows-aarch64 target. latest.json never moves backwards, so a
rebuild of an older version only adds its versioned files.
"""
import hashlib
import json
import os
import pathlib
import shutil
import sys
import urllib.error
import urllib.request

REPO = pathlib.Path(__file__).resolve().parent.parent
REPO_SLUG = os.environ.get("GITHUB_REPOSITORY", "johnnyjack123/herdr-windows-arm64")
PACKAGES = {
    "herdr": "herdr-windows-aarch64.zip",
    "herdr-core": "herdr-core-windows-aarch64.zip",
    "herdr-app": "herdr-app-windows-aarch64.tar.gz",
}


def fetch_json(url: str) -> dict:
    request = urllib.request.Request(url, headers={"User-Agent": "herdr-windows-arm64-mirror"})
    with urllib.request.urlopen(request, timeout=60) as response:
        return json.load(response)


def parse_version(version: str) -> tuple[int, ...]:
    return tuple(int(part) for part in version.split("."))


def sha256(path: pathlib.Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def is_newest(latest: pathlib.Path, version: str) -> bool:
    try:
        current = json.loads(latest.read_text(encoding="utf-8"))["version"]
    except (FileNotFoundError, KeyError, ValueError):
        return True
    return parse_version(version) >= parse_version(current)


def write_json(path: pathlib.Path, doc: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(doc, indent=2) + "\n", encoding="utf-8")
    print(f"wrote {path}")


def copy(source: pathlib.Path, destination: pathlib.Path) -> None:
    destination.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(source, destination)
    print(f"wrote {destination}")


def mirror_herdr(site, version, dist, target, mirror):
    upstream = fetch_json("https://herdr.dev/latest.json")
    if upstream.get("version") != version:
        print(f"::warning::herdr.dev/latest.json is at {upstream.get('version')}, not {version}; herdr/latest.json is unchanged")
        return
    latest = site / "herdr/latest.json"
    if not is_newest(latest, version):
        print(f"herdr {version} is older than the mirror's latest; herdr/latest.json is unchanged")
        return
    assets = upstream.setdefault("assets", {})
    # herdr reads an asset as a plain URL or as {url, sha256}: match upstream's shape.
    if isinstance(assets.get("windows-x86_64"), dict):
        assets["windows-aarch64"] = target
    else:
        assets["windows-aarch64"] = target["url"]
    upstream.setdefault("sha256", {})["windows-aarch64"] = target["sha256"]
    write_json(latest, upstream)
    copy(dist / "install.ps1", site / "herdr/upstream-install.ps1")
    wrapper = (REPO / "installers/herdr.ps1").read_text(encoding="utf-8").replace("__MIRROR__", mirror)
    (site / "herdr/install.ps1").write_text(wrapper, encoding="utf-8")
    print(f"wrote {site / 'herdr/install.ps1'}")


def mirror_release_service(site, kind, version, dist, target):
    """core/ and app/: the same layout as releases.herdr.dev."""
    try:
        doc = fetch_json(f"https://releases.herdr.dev/{kind}/{version}/manifest.json")
    except urllib.error.HTTPError as error:
        if error.code != 404:
            raise
        doc = fetch_json(f"https://releases.herdr.dev/{kind}/latest.json")
        if doc.get("version") != version:
            sys.exit(f"mirror: releases.herdr.dev has no {kind} manifest for {version}")
    doc["targets"] = {"windows-aarch64": target}
    write_json(site / f"{kind}/{version}/manifest.json", doc)
    if kind == "app":
        copy(dist / "changelog.md", site / f"app/{version}/changelog.md")
    latest = site / f"{kind}/latest.json"
    if is_newest(latest, version):
        write_json(latest, doc)
        copy(dist / "install.ps1", site / f"{kind}/install.ps1")
    else:
        print(f"{kind} {version} is older than the mirror's latest; {kind}/latest.json is unchanged")


def write_index(site: pathlib.Path, mirror: str) -> None:
    def latest(path):
        try:
            return json.loads((site / path).read_text(encoding="utf-8"))["version"]
        except (FileNotFoundError, KeyError, ValueError):
            return "not built yet"

    page = f"""<!DOCTYPE html>
<html lang="en">
<head><meta charset="utf-8"><title>herdr for Windows ARM64 (unofficial)</title>
<style>body{{font:16px/1.5 system-ui,sans-serif;max-width:46rem;margin:3rem auto;padding:0 1rem}}code,pre{{background:#f2f2f2;padding:.15rem .3rem;border-radius:4px}}pre{{padding:.8rem;overflow-x:auto}}</style>
</head>
<body>
<h1>herdr for Windows ARM64</h1>
<p>Unofficial native ARM64 builds of <a href="https://github.com/herdrdev">herdr</a>, made from upstream's release tags.
Not affiliated with the herdr project. Source and build logs: <a href="https://github.com/{REPO_SLUG}">github.com/{REPO_SLUG}</a>.</p>
<ul>
<li>herdr (terminal): {latest("herdr/latest.json")}</li>
<li>herdr app (GUI): {latest("app/latest.json")}</li>
<li>herdr-core: {latest("core/latest.json")}</li>
</ul>
<h2>Install</h2>
<p>Terminal version:</p>
<pre>irm {mirror}/herdr/install.ps1 | iex</pre>
<p>Desktop app (installs herdr-core too):</p>
<pre>irm {mirror}/app/install.ps1 | iex</pre>
</body>
</html>
"""
    (site / "index.html").write_text(page, encoding="utf-8")
    (site / ".nojekyll").write_text("", encoding="utf-8")


def main() -> None:
    site, product, version, dist, base, mirror = sys.argv[1:7]
    site, dist = pathlib.Path(site), pathlib.Path(dist)
    mirror = mirror.rstrip("/")
    package = dist / PACKAGES[product]
    target = {"url": f"{base.rstrip('/')}/{package.name}", "sha256": sha256(package)}
    if product == "herdr":
        mirror_herdr(site, version, dist, target, mirror)
    else:
        mirror_release_service(site, product.removeprefix("herdr-"), version, dist, target)
    write_index(site, mirror)


if __name__ == "__main__":
    main()
