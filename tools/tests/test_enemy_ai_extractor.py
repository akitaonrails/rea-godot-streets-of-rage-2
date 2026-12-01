import json
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
AI_JSON = ROOT / "assets" / "data" / "enemy_ai_tables.json"


class TestEnemyAiExtractor(unittest.TestCase):
    def test_all_18_modules_and_21_classes_extracted(self) -> None:
        self.assertTrue(AI_JSON.exists(), "assets/data/enemy_ai_tables.json must exist")
        data = json.loads(AI_JSON.read_text(encoding="utf-8"))
        self.assertEqual(len(data["modules"]), 18)
        self.assertEqual(len(data["classes"]), 21)
        self.assertEqual(len(data["dir8_dz_dx_table"]["vectors"]), 8)

        # Verify Galsia/Donovan 11 personality rows scale speed from 6/16 (Very Easy) to 32/16 (Mania)
        gd = data["modules"]["galsia_donovan"]
        self.assertEqual(len(gd["personality_rows"]), 11)
        self.assertEqual(gd["personality_rows"][0]["direct_spd_base_q4"], 6)
        self.assertEqual(gd["personality_rows"][10]["direct_spd_base_q4"], 32)

        # Verify Barbon & Jack have non-zero reach ROM attacks only
        for eid in ("0x0C", "0x0E"):
            atks = data["classes"][eid]["verified_attacks"]
            self.assertGreaterEqual(len(atks), 3)
            for mv in atks.values():
                self.assertNotEqual(mv["hitboxes"][0]["reach_x"], 0)


if __name__ == "__main__":
    unittest.main()
