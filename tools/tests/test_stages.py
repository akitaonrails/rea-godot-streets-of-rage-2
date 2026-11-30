#!/usr/bin/env python3
"""Unit tests for extracted Rounds 1-8 stage layers, metadata, and wave spawns (Milestone 3)."""

import json
import pathlib
import unittest
from PIL import Image

ROOT = pathlib.Path(__file__).resolve().parents[2]
STAGES_DIR = ROOT / "assets" / "stages"


class TestStages(unittest.TestCase):
    def test_all_eight_stages_present_with_valid_areas(self) -> None:
        manifest = json.loads((STAGES_DIR / "stages_manifest.json").read_text())
        self.assertEqual(len(manifest["stages"]), 8)
        total_enemies = 0
        for stg in manifest["stages"]:
            self.assertGreaterEqual(stg["area_count"], 2, f"Stage {stg['stage']} too few areas")
            for a in stg["areas"]:
                meta = json.loads((ROOT / a["meta_file"]).read_text())
                self.assertGreaterEqual(meta["width_px"], 320)
                self.assertGreaterEqual(meta["height_px"], 224)
                self.assertLess(meta["walkable_z"]["min"], meta["walkable_z"]["max"])
                total_enemies += len(meta["enemies"])
                for key in ["plane_b", "plane_a_low", "plane_a_high", "preview"]:
                    with Image.open(ROOT / meta["files"][key]) as im:
                        self.assertEqual(im.mode, "RGBA")
                        self.assertGreaterEqual(im.height, 224)
                        self.assertGreaterEqual(im.width, 256)
        self.assertGreaterEqual(total_enemies, 500)


if __name__ == "__main__":
    unittest.main()
