#!/usr/bin/env python3

import tempfile
import unittest
from pathlib import Path

import sys
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "scripts"))
from graph_core import graph
from maintain_graph import replace_neighbors


class GraphCoreTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.vault = Path(self.tmp.name)

    def tearDown(self):
        self.tmp.cleanup()

    def note(self, rel, text=""):
        path = self.vault / (rel + ".md")
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding="utf-8")

    def test_path_alias_fragment_and_code(self):
        self.note("a/alvo")
        self.note("b/alvo")
        self.note("a/fonte", "[[alvo]] [[b/alvo\\|B]] [[a/alvo#sec]] `[[fantasma]]`\n```\n[[outro]]\n```\n")
        _, edges, _, unresolved, ambiguous = graph(self.vault)
        self.assertEqual(edges, {("a/fonte", "a/alvo"), ("a/fonte", "b/alvo")})
        self.assertFalse(unresolved)
        self.assertFalse(ambiguous)

    def test_ambiguous_basename_is_not_union(self):
        self.note("a/x")
        self.note("b/x")
        self.note("fonte", "[[x]]")
        _, edges, _, _, ambiguous = graph(self.vault)
        self.assertFalse(edges)
        self.assertEqual(sum(ambiguous.values()), 1)

    def test_unique_path_suffix_resolves(self):
        self.note("projetos/alfa/alfa")
        self.note("projetos/alfa/fonte", "[[alfa/alfa|app]]")
        _, edges, _, unresolved, ambiguous = graph(self.vault)
        self.assertEqual(edges, {("projetos/alfa/fonte", "projetos/alfa/alfa")})
        self.assertFalse(unresolved)
        self.assertFalse(ambiguous)

    def test_neighbors_idempotent(self):
        original = "# Nota\n\n## Vizinhos\n_backlinks (auto):_ [[b]] · [[a]]\n"
        expected = "# Nota\n\n## Vizinhos\n_backlinks (auto):_ [[a]] · [[b]]\n"
        once = replace_neighbors(original, "_backlinks (auto):_ [[a]] · [[b]]")
        self.assertEqual(once, expected)
        self.assertEqual(replace_neighbors(once, "_backlinks (auto):_ [[a]] · [[b]]"), expected)

    def test_generated_hubs_is_not_a_source(self):
        self.note("alvo")
        self.note("fonte", "[[alvo]]")
        self.note("hubs", "[[alvo]]")
        _, edges, incoming, _, _ = graph(self.vault)
        self.assertEqual(edges, {("fonte", "alvo")})
        self.assertEqual(incoming["alvo"], {"fonte"})


if __name__ == "__main__":
    unittest.main()
