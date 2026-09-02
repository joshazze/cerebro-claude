#!/usr/bin/env python3
"""Diagnostico read only da instalacao pessoal, com saida humana ou JSON."""

from __future__ import annotations

import argparse
import json
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "scripts"))
from graph_core import graph  # noqa: E402


def command(*argv: str) -> subprocess.CompletedProcess[str]:
    return subprocess.run(argv, text=True, capture_output=True)


def derived_only(vault: Path, rel: str) -> bool:
    if rel == "hubs.md":
        return True
    diff = command("git", "-C", str(vault), "diff", "--unified=0", "--", rel).stdout
    changed = [line[1:] for line in diff.splitlines() if line[:1] in "+-" and not line.startswith(("+++", "---"))]
    return bool(changed) and all(line.startswith("_backlinks (auto):_") for line in changed)


def inspect(args) -> dict:
    vault = Path(args.vault).resolve()
    notes, edges, _, unresolved, ambiguous = graph(vault)
    status = command("git", "-C", str(vault), "status", "--porcelain").stdout.splitlines()
    dirty = [line[3:] for line in status if len(line) > 3 and not line[3:].startswith(("gastos/", "recibos/"))]
    derived = [rel for rel in dirty if derived_only(vault, rel)]
    substantive = [rel for rel in dirty if rel not in derived]
    recall = command(args.recall) if args.recall else None
    utf8_errors = []
    for rel, path in notes.items():
        try:
            path.read_text(encoding="utf-8")
        except UnicodeError:
            utf8_errors.append(rel + ".md")
    fsck = command("git", "-C", str(vault), "fsck", "--no-progress")
    result = {
        "ok": not unresolved and not ambiguous and not utf8_errors and fsck.returncode == 0,
        "vault": str(vault),
        "notes": len(notes),
        "edges": len(edges),
        "unresolved_links": dict(unresolved),
        "ambiguous_links": dict(ambiguous),
        "utf8_errors": utf8_errors,
        "git_fsck": "ok" if fsck.returncode == 0 else fsck.stderr.strip(),
        "dirty": {"total": len(dirty), "derived_only": derived, "substantive": substantive},
        "recall_bytes": len(recall.stdout.encode()) if recall and recall.returncode == 0 else None,
        "checkpoint_warning": len(substantive) >= args.checkpoint_files,
        "workflow_candidates": None,
    }
    if args.workflow_report and Path(args.workflow_report).exists():
        try:
            result["workflow_candidates"] = len(json.loads(Path(args.workflow_report).read_text())["candidates"])
        except (OSError, ValueError, KeyError):
            pass
    return result


def human(data: dict) -> None:
    mark = "OK" if data["ok"] else "ATENCAO"
    print(f"Cerebro doctor: {mark}")
    print(f"notas={data['notes']} arestas={data['edges']} recall={data['recall_bytes']} bytes")
    print(f"links nao resolvidos={sum(data['unresolved_links'].values())} ambiguos={sum(data['ambiguous_links'].values())}")
    dirty = data["dirty"]
    print(f"git dirty={dirty['total']} derivados={len(dirty['derived_only'])} substantivos={len(dirty['substantive'])}")
    if data["checkpoint_warning"]:
        print("ALERTA checkpoint: mudancas substantivas acima do limiar")
    if data["workflow_candidates"] is not None:
        print(f"rotinas candidatas a ferramenta={data['workflow_candidates']}")
    for key in ("unresolved_links", "ambiguous_links"):
        for value, count in sorted(data[key].items()):
            print(f"  {key}: {value} ({count}x)")


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--vault", required=True)
    parser.add_argument("--recall")
    parser.add_argument("--checkpoint-files", type=int, default=8)
    parser.add_argument("--json", action="store_true")
    parser.add_argument("--workflow-report")
    args = parser.parse_args()
    data = inspect(args)
    print(json.dumps(data, ensure_ascii=False, indent=2) if args.json else "", end="") if args.json else human(data)
    return 0 if data["ok"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
