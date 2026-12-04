#!/usr/bin/env python3
"""Validate the in-repo wiki.

Checks that every relative link and heading anchor resolves, and that every
page is reachable from Home.md. External links are not fetched.

Usage:
    python3 wiki/scripts/check-links.py
"""

from __future__ import annotations

import re
import sys
from pathlib import Path
from urllib.parse import unquote

WIKI = Path(__file__).resolve().parents[1]
HOME = WIKI / "Home.md"

LINK = re.compile(r"\[[^\]]*\]\(([^)]+)\)")
FENCE = re.compile(r"^\s*(```|~~~)")
INLINE_CODE = re.compile(r"`[^`\n]*`")
HEADING = re.compile(r"^(#{1,6})\s+(.*?)\s*$")
SCHEME = re.compile(r"^[a-zA-Z][a-zA-Z0-9+.-]*:")


def prose_lines(text: str) -> list[str]:
    """Return lines outside fenced code blocks, with inline code removed."""
    lines: list[str] = []
    in_fence = False
    for line in text.splitlines():
        if FENCE.match(line):
            in_fence = not in_fence
            continue
        if not in_fence:
            lines.append(INLINE_CODE.sub("", line))
    return lines


def slug(heading: str) -> str:
    """Approximate GitHub's heading anchor slug."""
    text = heading.strip()
    text = re.sub(r"!\[([^\]]*)\]\([^)]*\)", r"\1", text)
    text = re.sub(r"\[([^\]]*)\]\([^)]*\)", r"\1", text)
    text = re.sub(r"<[^>]+>", "", text)
    text = text.replace("`", "").replace("*", "").replace("_", "")
    text = "".join(ch for ch in text.lower() if ch.isalnum() or ch in " -")
    return re.sub(r"\s+", "-", text.strip())


def headings(path: Path) -> set[str]:
    anchors: set[str] = set()
    for line in prose_lines(path.read_text(encoding="utf-8")):
        match = HEADING.match(line)
        if match:
            anchors.add(slug(match.group(2)))
    return anchors


def pages() -> list[Path]:
    return sorted(WIKI.glob("*.md"))


def link_target(raw: str) -> str:
    target = raw.strip()
    if target.startswith("<"):
        end = target.find(">")
        if end != -1:
            return target[1:end]
    if ' "' in target:
        target = target.split(' "', 1)[0]
    return target.strip()


def main() -> int:
    all_pages = pages()
    if HOME not in all_pages:
        print("wiki/Home.md is missing", file=sys.stderr)
        return 1

    known_anchors = {page: headings(page) for page in all_pages}
    errors: list[str] = []
    local_links = 0
    graph: dict[Path, set[Path]] = {page: set() for page in all_pages}

    for page in all_pages:
        text = page.read_text(encoding="utf-8")
        for line in prose_lines(text):
            for raw in LINK.findall(line):
                target = link_target(raw)
                if not target or SCHEME.match(target):
                    continue

                path_part, _, anchor = target.partition("#")
                if not path_part:
                    local_links += 1
                    if anchor and slug(anchor) not in known_anchors[page]:
                        errors.append(
                            f"{page.name}: missing heading #{anchor} in this page"
                        )
                    continue

                resolved = (page.parent / unquote(path_part)).resolve()
                local_links += 1
                if not resolved.exists():
                    errors.append(f"{page.name}: broken link {target}")
                    continue

                if resolved.suffix == ".md":
                    if resolved not in graph:
                        graph[resolved] = set()
                    graph[page].add(resolved)
                    if anchor and resolved in known_anchors:
                        if slug(anchor) not in known_anchors[resolved]:
                            errors.append(
                                f"{page.name}: missing heading #{anchor} in {resolved.name}"
                            )

    reachable = {HOME}
    queue = [HOME]
    while queue:
        current = queue.pop()
        for target in graph.get(current, set()):
            if target in graph and target not in reachable:
                reachable.add(target)
                queue.append(target)

    for page in all_pages:
        if page not in reachable:
            errors.append(f"{page.name}: not reachable from Home.md")

    if errors:
        for error in errors:
            print(error, file=sys.stderr)
        print(f"{len(errors)} wiki problem(s) found.", file=sys.stderr)
        return 1

    print(
        f"Wiki OK: {len(all_pages)} pages, {local_links} local links, "
        f"all reachable from Home.md."
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
