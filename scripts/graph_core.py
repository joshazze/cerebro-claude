#!/usr/bin/env python3
"""Parser unico e path aware para o grafo de um vault Obsidian."""

from __future__ import annotations

import os
import re
from collections import Counter, defaultdict
from dataclasses import dataclass
from pathlib import Path, PurePosixPath

EXCLUDED = {".git", ".obsidian", ".trash", "_backup", "arquivo", "gastos", "recibos"}
LINK_RE = re.compile(r"\[\[([^\]\n]+)\]\]")
FENCE_RE = re.compile(r"^\s*(```|~~~).*?^\s*\1\s*$", re.MULTILINE | re.DOTALL)
INLINE_RE = re.compile(r"`[^`\n]*`")
COMMENT_RE = re.compile(r"<!--.*?-->", re.DOTALL)
VIZ_RE = re.compile(r"^##\s+Vizinhos\s*$", re.MULTILINE)


@dataclass(frozen=True)
class Link:
    source: str
    raw: str
    target: str | None
    alias: str | None
    fragment: str | None
    status: str


def _norm(value: str) -> str:
    value = value.strip().replace("\\|", "|").replace("\\", "/")
    if value.endswith(".md"):
        value = value[:-3]
    return str(PurePosixPath(value)).lstrip("./")


def markdown_files(vault: Path, excluded: set[str] | None = None) -> dict[str, Path]:
    excluded = excluded or EXCLUDED
    notes: dict[str, Path] = {}
    for root, dirs, files in os.walk(vault):
        dirs[:] = sorted(d for d in dirs if d not in excluded)
        for name in sorted(files):
            if not name.endswith(".md"):
                continue
            path = Path(root, name)
            rel = path.relative_to(vault).as_posix()
            if set(PurePosixPath(rel).parts) & excluded:
                continue
            notes[rel[:-3]] = path
    return notes


def _split_link(raw: str) -> tuple[str, str | None, str | None]:
    head, sep, alias = raw.partition("|")
    head = head.rstrip("\\").strip()
    alias = alias.strip() if sep else None
    target, hashmark, fragment = head.partition("#")
    return _norm(target), alias or None, fragment.strip() if hashmark else None


def _distance(source: str, candidate: str) -> tuple[int, int, str]:
    src = PurePosixPath(source).parent.parts
    dst = PurePosixPath(candidate).parent.parts
    common = 0
    for a, b in zip(src, dst):
        if a != b:
            break
        common += 1
    return (len(src) + len(dst) - 2 * common, len(dst), candidate.casefold())


def resolve(source: str, requested: str, notes: dict[str, Path]) -> tuple[str | None, str]:
    if not requested:
        return None, "empty"
    if requested in notes:
        return requested, "resolved"
    sibling = str(PurePosixPath(source).parent / requested)
    if sibling in notes:
        return sibling, "resolved"
    if "/" in requested:
        suffix = [key for key in notes if key == requested or key.endswith("/" + requested)]
        if len(suffix) == 1:
            return suffix[0], "resolved"
        return None, "ambiguous" if suffix else "unresolved"
    candidates = [key for key in notes if PurePosixPath(key).name == requested]
    if not candidates:
        return None, "unresolved"
    ranked = sorted((_distance(source, key), key) for key in candidates)
    if len(ranked) > 1 and ranked[0][0][:2] == ranked[1][0][:2]:
        return None, "ambiguous"
    return ranked[0][1], "resolved"


def parse(vault: Path) -> tuple[dict[str, Path], list[Link]]:
    notes = markdown_files(vault)
    links: list[Link] = []
    for source, path in sorted(notes.items()):
        text = path.read_text(encoding="utf-8", errors="replace")
        text = VIZ_RE.split(text, maxsplit=1)[0]
        text = FENCE_RE.sub("", text)
        text = COMMENT_RE.sub("", text)
        text = INLINE_RE.sub("", text)
        for match in LINK_RE.finditer(text):
            requested, alias, fragment = _split_link(match.group(1))
            target, status = resolve(source, requested, notes)
            if target == source:
                status = "self"
            links.append(Link(source, match.group(1), target, alias, fragment, status))
    return notes, links


def graph(vault: Path):
    notes, links = parse(vault)
    edges = {(link.source, link.target) for link in links if link.status == "resolved" and link.target and link.source != "hubs"}
    incoming: dict[str, set[str]] = defaultdict(set)
    for source, target in edges:
        incoming[target].add(source)
    unresolved = Counter(link.raw for link in links if link.status == "unresolved")
    ambiguous = Counter(link.raw for link in links if link.status == "ambiguous")
    return notes, edges, incoming, unresolved, ambiguous


def display_link(note: str, notes: dict[str, Path]) -> str:
    base = PurePosixPath(note).name
    duplicates = sum(1 for key in notes if PurePosixPath(key).name == base) > 1
    return f"[[{note}|{base}]]" if duplicates or "/" in note else f"[[{base}]]"
