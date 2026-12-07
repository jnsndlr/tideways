"""Prove the fleet gate rejects stale sources, replaced outputs and partial rebuilds."""
from pathlib import Path
from tempfile import TemporaryDirectory
import json
import unittest

from tools.fleet_provenance import ARTIFACTS, check, record


class FleetProvenanceTest(unittest.TestCase):
    def setUp(self):
        temp = TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.output = self.root / "bin"
        (self.root / "fleet.cpp").write_text('#include "rules.hpp"')
        (self.root / "rules.hpp").write_text("int capacity = 1;")
        for group, targets in ARTIFACTS.items():
            for artifact in targets.values():
                path = self.output / artifact
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_bytes(artifact.encode())
            self.stamp(group)

    def stamp(self, group):
        manifest = record(group, self.root, self.output)
        (self.output / f"provenance-{group}.json").write_text(json.dumps(manifest))

    def test_changed_header_requires_both_groups(self):
        self.assertEqual(check(self.root), [])
        (self.root / "rules.hpp").write_text("int capacity = 2;")
        errors = "\n".join(check(self.root))
        for label in ["macOS", "iOS device", "iOS simulator", "Linux", "Windows"]:
            self.assertIn(label, errors)
        self.stamp("apple")
        self.assertEqual(check(self.root), ["Linux, Windows: stale fleet sources"])
        self.stamp("desktop")
        self.assertEqual(check(self.root), [])

    def test_replaced_or_missing_artifact_fails(self):
        (self.output / "harbor.dll").write_bytes(b"other binary")
        self.assertEqual(check(self.root), ["Windows: changed fleet artifact harbor.dll"])
        (self.output / "provenance-desktop.json").unlink()
        self.assertIn("invalid fleet package", check(self.root)[0])
