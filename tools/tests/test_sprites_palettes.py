#!/usr/bin/env python3
"""Unit tests for extracted VDP sprites, CRAM palettes, and UI assets (Milestone 2)."""

import json
import pathlib
import unittest
from PIL import Image

ROOT = pathlib.Path(__file__).resolve().parents[2]
ASSETS = ROOT / "assets"


class TestSpritesAndPalettes(unittest.TestCase):
    def test_all_four_heroes_have_frames_sheets_and_manifests(self) -> None:
        for slug in ["max", "axel", "blaze", "skate"]:
            cdir = ASSETS / "sprites" / "characters" / slug
            manifest = json.loads((cdir / "manifest.json").read_text())
            self.assertGreaterEqual(manifest["animation_count"], 45)
            self.assertGreaterEqual(manifest["unique_frame_pngs"], 80)
            sheet = Image.open(cdir / "sheet.png")
            self.assertEqual(sheet.mode, "RGBA")
            self.assertGreater(sheet.width, 100)
            # Check first frame PNG exists and has valid pivot
            f0 = manifest["animations"][0]["frames"][0]
            im = Image.open(cdir / f0["file"])
            self.assertEqual(im.mode, "RGBA")
            self.assertEqual((im.width, im.height), (f0["width"], f0["height"]))
            self.assertGreater(f0["pivot_y"], 20)

    def test_key_enemies_and_bosses_extracted(self) -> None:
        for slug in ["galsia", "donovan", "signal", "electra", "big_ben", "barbon", "jet", "zamza", "abadede", "r_bear", "shiva", "mr_x"]:
            edir = ASSETS / "sprites" / "enemies" / slug
            manifest = json.loads((edir / "manifest.json").read_text())
            self.assertGreaterEqual(manifest["unique_frame_pngs"], 15, f"{slug} missing frames")
            self.assertTrue((edir / "sheet.png").exists())

    def test_weapons_items_and_ui_present(self) -> None:
        for rel in [
            "sprites/weapons/knife.png",
            "sprites/weapons/pipe.png",
            "sprites/weapons/katana.png",
            "sprites/weapons/kunai.png",
            "sprites/items/apple.png",
            "sprites/items/chicken.png",
            "sprites/items/money_bag.png",
            "sprites/items/gold_bar.png",
            "sprites/items/extra_life_1up.png",
            "ui/fonts/hud_font_8x8.png",
            "ui/hud/hud_portraits_and_bars.png",
            "ui/menus/char_select_portraits_atlas.png",
            "ui/menus/title_screen_tiles_atlas.png",
        ]:
            with Image.open(ASSETS / rel) as im:
                self.assertEqual(im.mode, "RGBA")
                self.assertGreater(im.width, 0)
                self.assertGreater(im.height, 0)
                self.assertIsNotNone(im.getbbox(), f"Blank transparent sprite: {rel}")

    def test_palette_luts_are_16x1_with_transparent_index0(self) -> None:
        pals = json.loads((ASSETS / "palettes" / "palettes.json").read_text())
        self.assertIn("axel_p1", pals["characters"])
        self.assertIn("galsia", pals["enemies"])
        lut = Image.open(ASSETS / "palettes" / "characters" / "axel_p1.png")
        self.assertEqual(lut.size, (16, 1))
        self.assertEqual(lut.getpixel((0, 0))[3], 0)
        self.assertEqual(lut.getpixel((1, 0))[3], 255)


if __name__ == "__main__":
    unittest.main()
