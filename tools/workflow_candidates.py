#!/usr/bin/env python3
"""Descobre comandos repetidos nos logs locais sem enviar conteudo a um modelo."""

from __future__ import annotations

import argparse
import json
import re
import shlex
import time
from collections import Counter, defaultdict
from pathlib import Path

CMD_RE = re.compile(r'["\']cmd["\']\s*:\s*"((?:\\.|[^"\\])*)"')


def signature(command: str) -> str | None:
    first = command.splitlines()[0].strip()
    try:
        words = shlex.split(first)
    except ValueError:
        return None
    if not words:
        return None
    if words[0] in {"sed", "rg", "find", "head", "tail", "wc", "ls", "pwd"}:
        return None
    if words[0] == "git" and len(words) > 1 and words[1] in {"status", "diff", "log", "show", "branch"}:
        return None
    if words[0] in {"git", "python3", "node", "open", "qlmanage", "osascript", "ssh"}:
        return " ".join(words[:2])
    return " ".join(words[: min(3, len(words))])


def commands(path: Path):
    for line in path.read_text(encoding="utf-8", errors="ignore").splitlines():
        try:
            obj = json.loads(line)
        except json.JSONDecodeError:
            continue
        payload = obj.get("payload", {})
        raw = payload.get("input")
        if isinstance(raw, str):
            for match in CMD_RE.finditer(raw):
                try:
                    yield json.loads('"' + match.group(1) + '"')
                except json.JSONDecodeError:
                    pass
        content = payload.get("message", {}).get("content", []) if isinstance(payload.get("message"), dict) else []
        for item in content:
            if isinstance(item, dict) and item.get("type") == "tool_use":
                value = item.get("input", {}).get("command")
                if isinstance(value, str):
                    yield value


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("roots", nargs="+")
    parser.add_argument("--days", type=int, default=14)
    parser.add_argument("--min-count", type=int, default=5)
    parser.add_argument("--json", action="store_true")
    args = parser.parse_args()
    cutoff = time.time() - args.days * 86400
    files = []
    for root in map(Path, args.roots):
        if root.exists():
            files.extend(p for p in root.rglob("*.jsonl") if p.stat().st_mtime >= cutoff)
    counts = Counter()
    sessions = defaultdict(set)
    for path in files:
        for command in commands(path):
            sig = signature(command)
            if sig:
                counts[sig] += 1
                sessions[sig].add(path.name)
    rows = [{"signature": sig, "count": count, "sessions": len(sessions[sig])}
            for sig, count in counts.most_common()
            if count >= args.min_count and len(sessions[sig]) >= 2]
    if args.json:
        print(json.dumps({"days": args.days, "logs": len(files), "candidates": rows}, ensure_ascii=False, indent=2))
    else:
        print(f"logs={len(files)} janela={args.days} dias")
        for row in rows:
            print(f"{row['count']:4d} chamadas em {row['sessions']:3d} sessoes  {row['signature']}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
