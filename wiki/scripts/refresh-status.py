#!/usr/bin/env python3
"""Keep the version table in wiki/Home.md in sync with the edition manifests.

Usage:
    python3 wiki/scripts/refresh-status.py          # rewrite the generated block
    python3 wiki/scripts/refresh-status.py --check  # exit 1 if the block is stale
"""

from __future__ import annotations

import json
import plistlib
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
HOME = Path(__file__).resolve().parents[1] / "Home.md"
BEGIN = "<!-- BEGIN GENERATED:status -->"
END = "<!-- END GENERATED:status -->"

STATUS = {
    "macOS": "Released — reference implementation",
    "Windows": "Released (x64, x86)",
    "Linux": "Under development",
    "Web": "Under development",
}


def read(path: Path) -> str:
    return path.read_text(encoding="utf-8")


def mac_version() -> str:
    with open(ROOT / "inkdown-mac/Info.plist", "rb") as handle:
        return plistlib.load(handle)["CFBundleShortVersionString"]


def windows_version() -> str:
    match = re.search(
        r"<Version>\s*([^<\s]+)\s*</Version>",
        read(ROOT / "inkdown-windows/src/Inkdown.Windows/Inkdown.Windows.csproj"),
    )
    if not match:
        raise SystemExit("Could not find <Version> in Inkdown.Windows.csproj")
    return match.group(1)


def linux_version() -> str:
    match = re.search(
        r'(?m)^version\s*=\s*"([^"]+)"',
        read(ROOT / "inkdown-linux/Cargo.toml"),
    )
    if not match:
        raise SystemExit("Could not find version in inkdown-linux/Cargo.toml")
    return match.group(1)


def web_version() -> str:
    return json.loads(read(ROOT / "inkdown-web/package.json"))["version"]


def generated_block() -> str:
    rows = [
        ("macOS", mac_version(), "`inkdown-mac/Info.plist`", "macOS"),
        (
            "Windows",
            windows_version(),
            "`inkdown-windows/src/Inkdown.Windows/Inkdown.Windows.csproj`",
            "Windows",
        ),
        ("Linux", linux_version(), "`inkdown-linux/Cargo.toml`", "Linux"),
        ("Web", web_version(), "`inkdown-web/package.json`", "Web"),
    ]
    lines = [
        BEGIN,
        "",
        "_Generated from each edition’s manifest by `wiki/scripts/refresh-status.py`; do not edit by hand._",
        "",
        "| Edition | Version | Manifest | Status |",
        "| --- | --- | --- | --- |",
    ]
    for name, version, manifest, key in rows:
        lines.append(f"| {name} | {version} | {manifest} | {STATUS[key]} |")
    lines += ["", END]
    return "\n".join(lines)


def main() -> int:
    text = read(HOME)
    pattern = re.compile(re.escape(BEGIN) + r".*?" + re.escape(END), re.DOTALL)
    if not pattern.search(text):
        raise SystemExit("wiki/Home.md is missing the generated status markers")
    updated = pattern.sub(lambda _match: generated_block(), text)

    if "--check" in sys.argv[1:]:
        if updated != text:
            print("wiki/Home.md is stale; run: python3 wiki/scripts/refresh-status.py")
            return 1
        print("wiki/Home.md is up to date.")
        return 0

    if updated == text:
        print("wiki/Home.md is already up to date.")
        return 0
    HOME.write_text(updated, encoding="utf-8")
    print("Updated wiki/Home.md.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
