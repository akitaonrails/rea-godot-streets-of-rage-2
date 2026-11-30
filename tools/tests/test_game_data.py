#!/usr/bin/env python3
"""Unit tests for M68000 extracted game data JSON tables (Milestone 1)."""

import json
import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
DATA_DIR = ROOT / "assets" / "data"


class TestGameData(unittest.TestCase):
    def test_all_four_json_files_exist(self) -> None:
        for fname in ["characters.json", "enemies.json", "combat_tables.json", "weapons_items.json"]:
            self.assertTrue((DATA_DIR / fname).exists(), f"Missing {fname}")

    def test_characters_order_and_physics_match_rom(self) -> None:
        data = json.loads((DATA_DIR / "characters.json").read_text())
        chars = data["characters"]
        self.assertEqual([c["slug"] for c in chars], ["max", "axel", "blaze", "skate"])
        by_slug = {c["slug"]: c for c in chars}

        self.assertEqual(by_slug["max"]["physics"]["walk_vx_px"], 1.0)
        self.assertEqual(by_slug["axel"]["physics"]["walk_vx_px"], 1.25)
        self.assertEqual(by_slug["blaze"]["physics"]["walk_vx_px"], 1.5)
        self.assertEqual(by_slug["skate"]["physics"]["walk_vx_px"], 1.625)
        self.assertEqual(by_slug["skate"]["physics"]["dash_vx_px"], 3.25)

        for c in chars:
            self.assertEqual(c["max_hp"], 104)
            self.assertEqual(c["physics"]["gravity_px"], 0.25)
            self.assertGreater(len(c["moves"]), 10)
            self.assertIn("blitz_attack", c["moves"])
            self.assertIn("defensive_special", c["moves"])
            self.assertIn("offensive_special", c["moves"])

        # Verify Axel's iconic Grand Upper & Jab 1 hitboxes extracted from ROM
        axel_jab = by_slug["axel"]["moves"]["combo_1_jab"]["hitboxes"]
        self.assertTrue(any(h["damage"] == 6 and h["reach_x"] == 40 for h in axel_jab))
        axel_blitz = by_slug["axel"]["moves"]["blitz_attack"]["hitboxes"]
        self.assertTrue(any(h["damage"] == 24 for h in axel_blitz))

    def test_enemies_and_official_hud_names(self) -> None:
        data = json.loads((DATA_DIR / "enemies.json").read_text())
        self.assertEqual(data["official_name_count"], 143)
        slugs = {e["slug"] for e in data["enemies"]}
        for required in ["galsia", "donovan", "signal", "electra", "big_ben", "barbon", "jet", "zamza", "abadede", "r_bear", "shiva", "mr_x"]:
            self.assertIn(required, slugs)
        for e in data["enemies"]:
            self.assertIn("NORMAL", e["hp_by_difficulty"])
            self.assertIn("MANIA", e["hp_by_difficulty"])
            self.assertGreater(e["hp_by_difficulty"]["MANIA"]["total_hp"], e["hp_by_difficulty"]["NORMAL"]["total_hp"])

    def test_combat_tables_and_weapons_items(self) -> None:
        combat = json.loads((DATA_DIR / "combat_tables.json").read_text())
        self.assertEqual(combat["tick_rate_hz"], 60)
        self.assertEqual(combat["collision"]["player_vs_enemy_z_tolerance_px"], 10)
        self.assertEqual(len(combat["difficulties"]), 6)

        wi = json.loads((DATA_DIR / "weapons_items.json").read_text())
        self.assertEqual(wi["scoring"]["extra_life_thresholds"][:3], [20000, 50000, 150000])
        items = {i["slug"]: i for i in wi["items"]}
        self.assertEqual(items["apple"]["value"], 32)
        self.assertEqual(items["chicken"]["value"], 104)
        self.assertEqual(items["money_bag"]["value"], 1000)
        self.assertEqual(items["gold_bar"]["value"], 5000)


if __name__ == "__main__":
    unittest.main()
