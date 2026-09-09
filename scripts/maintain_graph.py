#!/usr/bin/env python3
"""Atualiza Vizinhos e hubs usando o parser unico, com lock por arquivo."""

from __future__ import annotations

import argparse
import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path, PurePosixPath

from graph_core import display_link, graph


def replace_neighbors(text: str, line: str) -> str:
    marker = "## Vizinhos"
    if marker not in text:
        return text.rstrip() + f"\n\n{marker}\n{line}\n"
    before, after = text.split(marker, 1)
    lines = after.splitlines()
    replaced = False
    out = []
    for item in lines:
        if item.startswith("_backlinks (auto):_"):
            if not replaced:
                out.append(line)
                replaced = True
            continue
        out.append(item)
    if not replaced:
        pos = 1 if out and out[0] == "" else 0
        out.insert(pos, line)
    return before + marker + "\n".join(out) + ("\n" if text.endswith("\n") else "")


def atomic_write(path: Path, content: str, keep_mtime: bool = False) -> bool:
    current = path.read_text(encoding="utf-8") if path.exists() else ""
    if current == content:
        return False
    stat = path.stat() if path.exists() else None
    fd, name = tempfile.mkstemp(prefix=".cerebro.", dir=path.parent)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            handle.write(content)
        os.replace(name, path)
        if keep_mtime and stat:
            os.utime(path, ns=(stat.st_atime_ns, stat.st_mtime_ns))
    finally:
        if os.path.exists(name):
            os.unlink(name)
    return True


def locked(lockbin: Path, lock: str, argv: list[str]) -> int:
    env = os.environ.copy()
    env["VAULT_LOCK_OWNER"] = f"maint:graph:{os.getpid()}"
    env["VAULT_LOCK_PID"] = str(os.getpid())
    result = subprocess.run([str(lockbin), "run", lock, "--wait", "0", "--", *argv], env=env)
    return result.returncode


def apply_one(args) -> int:
    path = Path(args.vault, args.rel + ".md")
    current = path.read_text(encoding="utf-8")
    changed = atomic_write(path, replace_neighbors(current, args.line), keep_mtime=True)
    return 10 if changed else 0


def apply_hubs(args) -> int:
    path = Path(args.vault, "hubs.md")
    changed = atomic_write(path, Path(args.payload).read_text(encoding="utf-8"))
    return 10 if changed else 0


def maintain(args) -> int:
    vault = Path(args.vault).resolve()
    notes, _, incoming, unresolved, ambiguous = graph(vault)
    changed = skipped = 0
    for target, sources in sorted(incoming.items()):
        rel = target + ".md"
        if rel in {"MASTER.md", "hubs.md"}:
            continue
        backlinks = " · ".join(display_link(source, notes) for source in sorted(sources, key=str.casefold))
        line = f"_backlinks (auto):_ {backlinks}"
        current = notes[target].read_text(encoding="utf-8")
        if replace_neighbors(current, line) == current:
            continue
        code = locked(Path(args.lock), f"vault:{rel}", [sys.executable, __file__, "_apply-one", str(vault), target, line])
        changed += code == 10
        skipped += code not in (0, 10)

    hits = [(len(sources), target) for target, sources in incoming.items() if len(sources) >= args.min_hub and target not in {"MASTER", "hubs"}]
    rows = ["# Hubs emergentes", "", f"_Notas com >= {args.min_hub} citações no corpo das outras notas. Autogerado por `maintain_graph.py`._", ""]
    rows.extend(f"- {display_link(target, notes)} — {count}×" for count, target in sorted(hits, key=lambda x: (-x[0], x[1].casefold())))
    rows.append("")
    with tempfile.NamedTemporaryFile("w", encoding="utf-8", delete=False) as payload:
        payload.write("\n".join(rows))
        payload_name = payload.name
    try:
        code = locked(Path(args.lock), "vault:hubs.md", [sys.executable, __file__, "_apply-hubs", str(vault), payload_name])
        changed += code == 10
        skipped += code not in (0, 10)
    finally:
        os.unlink(payload_name)
    print(json.dumps({"notes": len(notes), "changed": changed, "skipped": skipped, "unresolved": sum(unresolved.values()), "ambiguous": sum(ambiguous.values())}, ensure_ascii=False))
    return 0 if not skipped else 1


def main() -> int:
    parser = argparse.ArgumentParser()
    sub = parser.add_subparsers(dest="cmd", required=True)
    run = sub.add_parser("maintain")
    run.add_argument("vault")
    run.add_argument("--lock", default=str(Path(__file__).resolve().parent / "vault-lock.sh"))
    run.add_argument("--min-hub", type=int, default=5)
    one = sub.add_parser("_apply-one")
    one.add_argument("vault"); one.add_argument("rel"); one.add_argument("line")
    hubs = sub.add_parser("_apply-hubs")
    hubs.add_argument("vault"); hubs.add_argument("payload")
    args = parser.parse_args()
    if args.cmd == "maintain": return maintain(args)
    if args.cmd == "_apply-one": return apply_one(args)
    return apply_hubs(args)


if __name__ == "__main__":
    raise SystemExit(main())
