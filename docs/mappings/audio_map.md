# Mucom-MD Sound Driver & Audio Mapping Reference

Extracted directly from `roms/streets_of_rage_2.gen` by [`tools/extract_audio/run_extract_audio.py`](file:///home/akitaonrails/Projects/rea-godot-streets-of-rage-2/tools/extract_audio/run_extract_audio.py) and [`tools/extract_audio/fm_synth.c`](file:///home/akitaonrails/Projects/rea-godot-streets-of-rage-2/tools/extract_audio/fm_synth.c) into [`assets/audio/audio_manifest.json`](file:///home/akitaonrails/Projects/rea-godot-streets-of-rage-2/assets/audio/audio_manifest.json).

---

## 1. Driver Architecture (`0x040000..0x07FFFF`)

- **ROM Signature (`0x040010`)**: `MUSIC DRIVER  Mucom-MD Ver0.85 Programmed by T.Maruyama (M.N.M Software)`
- **M68000 Entry Points**:
  - `0x040000` (`0x040060`): 60 Hz BGM sequencer tick (9 channels at `$FFA014`, stride `$A0`)
  - `0x040004` (`0x040132`): 60 Hz SFX sequencer tick (4 channels at `$FFA5B4`, stride `$A0`)
  - `0x040008` (`0x040192`): Sound command dispatcher (`0x01xx` = Play BGM, `0x02xx` = Play Z80 PCM, `0x03xx` = Play FM/PSG SFX, `0x0000` = Pause, `0x0001` = Stop)
  - `0x04000C` (`0x040C2E`): Driver initialization & Z80 upload (`0x040D80` copies `0x0559C2..0x0579C1` to Z80 RAM `$A00000..$A01FFF`)
- **Master Track Table (`0x0429CE`)**: 83 relative 32-bit offsets (`0x00..0x1A` = 27 BGM tracks; `0x1B..0x52` = 56 FM/PSG SFX). Each track header contains a 16-bit LE pointer to its 25-byte YM2612 4-operator FM patch bank and 9 `(start_offset, loop_offset)` channel pairs.
- **PCM / DPCM Sample Banks**:
  - 4 built-in Z80 RAM 4-bit DPCM drums at `0x055B81` (using delta table `0x0559D7`).
  - 4 × 32 KiB 8-bit PCM voice & drum banks at `0x060000`, `0x068000`, `0x070000`, `0x078000` (5-byte relative headers `[u16_le rel, u16_le len, u8 rate]`).

---

## 2. Output Assets

- `assets/audio/bgm/*.ogg` — 27 stereo 44.1 kHz Ogg Vorbis tracks (`AudioStreamOggVorbis`) with `loop` & `loop_offset` metadata
- `assets/audio/sfx/*.wav` — 22 zero-latency 16-bit PCM FM/PSG sound effects (`AudioStreamWAV`)
- `assets/audio/voices/*.wav` — 50+ raw ROM 4-bit DPCM drums & 8-bit PCM voices/impacts
- `assets/audio/reference/{vgm,midi,patches}/` — Archival VGM v1.50 logs, Standard MIDI `.mid` transcriptions, and 25-byte YM2612 FM patch JSON dumps
