/* Headless Sega Mega Drive / Genesis Oracle using Genesis-Plus-GX libretro core.
 * Runs our local roms/streets_of_rage_2.gen to:
 *   1. Capture exact 320x224 VDP reference screenshots (Title, Main Menu, Options, Char Select, Round 1)
 *   2. Record bit-accurate YM2612 + SN76489 + Z80 PCM stereo audio directly from the ROM's Sound Test!
 *
 * Build: gcc -O2 tools/extract_audio/md_oracle.c -ldl -lm -o tools/.cache/md_oracle
 */
#include <dlfcn.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* Minimal libretro definitions */
#define RETRO_DEVICE_JOYPAD 1
#define RETRO_DEVICE_ID_JOYPAD_B      0
#define RETRO_DEVICE_ID_JOYPAD_Y      1
#define RETRO_DEVICE_ID_JOYPAD_SELECT 2
#define RETRO_DEVICE_ID_JOYPAD_START  3
#define RETRO_DEVICE_ID_JOYPAD_UP     4
#define RETRO_DEVICE_ID_JOYPAD_DOWN   5
#define RETRO_DEVICE_ID_JOYPAD_LEFT   6
#define RETRO_DEVICE_ID_JOYPAD_RIGHT  7
#define RETRO_DEVICE_ID_JOYPAD_A      8
#define RETRO_DEVICE_ID_JOYPAD_X      9
#define RETRO_ENVIRONMENT_SET_PIXEL_FORMAT 10
#define RETRO_PIXEL_FORMAT_RGB565 2
#define RETRO_MEMORY_SYSTEM_RAM 2

struct retro_game_info {
    const char *path;
    const void *data;
    size_t size;
    const char *meta;
};

struct retro_system_av_info {
    struct { unsigned base_width, base_height, max_width, max_height; float aspect_ratio; } geometry;
    struct { double fps, sample_rate; } timing;
};

static uint16_t g_fb[320 * 240];
static unsigned g_w = 320, g_h = 224;
static uint16_t g_joy_mask = 0;

static FILE *g_wav_fp = NULL;
static uint32_t g_wav_frames = 0;
static int g_recording = 0;

static bool cb_env(unsigned cmd, void *data) {
    if (cmd == RETRO_ENVIRONMENT_SET_PIXEL_FORMAT) {
        *(unsigned *)data = RETRO_PIXEL_FORMAT_RGB565;
        return true;
    }
    return false;
}

static void cb_video(const void *data, unsigned width, unsigned height, size_t pitch) {
    if (!data || width > 320 || height > 240) return;
    g_w = width;
    g_h = height;
    const uint8_t *src = (const uint8_t *)data;
    for (unsigned y = 0; y < height; y++) {
        memcpy(&g_fb[y * width], src + y * pitch, width * 2);
    }
}

static void cb_audio_sample(int16_t left, int16_t right) {
    if (g_recording && g_wav_fp) {
        int16_t pair[2] = {left, right};
        fwrite(pair, 2, 2, g_wav_fp);
        g_wav_frames++;
    }
}

static size_t cb_audio_batch(const int16_t *data, size_t frames) {
    if (g_recording && g_wav_fp && frames > 0) {
        fwrite(data, 4, frames, g_wav_fp);
        g_wav_frames += (uint32_t)frames;
    }
    return frames;
}

static void cb_input_poll(void) {}

static int16_t cb_input_state(unsigned port, unsigned device, unsigned index, unsigned id) {
    (void)index;
    if (port == 0 && device == RETRO_DEVICE_JOYPAD && id < 16) {
        return (g_joy_mask & (1u << id)) ? 1 : 0;
    }
    return 0;
}

static void save_ppm(const char *path) {
    FILE *f = fopen(path, "wb");
    if (!f) return;
    fprintf(f, "P6\n%u %u\n255\n", g_w, g_h);
    for (unsigned i = 0; i < g_w * g_h; i++) {
        uint16_t p = g_fb[i];
        uint8_t r = ((p >> 11) & 0x1F) * 255 / 31;
        uint8_t g = ((p >> 5) & 0x3F) * 255 / 63;
        uint8_t b = (p & 0x1F) * 255 / 31;
        fputc(r, f); fputc(g, f); fputc(b, f);
    }
    fclose(f);
}

static void write_wav_header(FILE *f, uint32_t sr, uint32_t frames) {
    uint32_t data_bytes = frames * 4;
    uint32_t riff_size = 36 + data_bytes;
    uint16_t fmt = 1, ch = 2, align = 4, bits = 16;
    uint32_t byte_rate = sr * 4, fmt_len = 16;
    fseek(f, 0, SEEK_SET);
    fwrite("RIFF", 1, 4, f); fwrite(&riff_size, 4, 1, f); fwrite("WAVE", 1, 4, f);
    fwrite("fmt ", 1, 4, f); fwrite(&fmt_len, 4, 1, f); fwrite(&fmt, 2, 1, f);
    fwrite(&ch, 2, 1, f); fwrite(&sr, 4, 1, f); fwrite(&byte_rate, 4, 1, f);
    fwrite(&align, 2, 1, f); fwrite(&bits, 2, 1, f);
    fwrite("data", 1, 4, f); fwrite(&data_bytes, 4, 1, f);
}

static void (*p_retro_init)(void);
static void (*p_retro_deinit)(void);
static void (*p_retro_set_env)(bool (*)(unsigned, void *));
static void (*p_retro_set_video)(void (*)(const void *, unsigned, unsigned, size_t));
static void (*p_retro_set_audio)(void (*)(int16_t, int16_t));
static void (*p_retro_set_audio_batch)(size_t (*)(const int16_t *, size_t));
static void (*p_retro_set_input_poll)(void (*)(void));
static void (*p_retro_set_input_state)(int16_t (*)(unsigned, unsigned, unsigned, unsigned));
static bool (*p_retro_load_game)(const struct retro_game_info *);
static void (*p_retro_get_av_info)(struct retro_system_av_info *);
static void (*p_retro_run)(void);
static size_t (*p_retro_serialize_size)(void);
static bool (*p_retro_serialize)(void *, size_t);
static bool (*p_retro_unserialize)(const void *, size_t);
static void *(*p_retro_get_memory_data)(unsigned);
static size_t (*p_retro_get_memory_size)(unsigned);

/* Genesis-Plus-GX on little-endian x86-64 stores 64 KB M68k Work RAM ($FF0000..$FFFFFF)
 * as native uint16_t words (byte-swapped within each 16-bit word relative to big-endian M68k).
 * These helpers read exact big-endian M68k values and export canonical big-endian 64 KB snapshots.
 */
static inline uint16_t md_ram_u16(const uint8_t *wram, uint32_t addr_ff) {
    uint32_t off = addr_ff & 0xFFFFu;
    uint16_t val;
    memcpy(&val, wram + (off & ~1u), sizeof(val));
    return val;
}

static inline void md_ram_set_u16(uint8_t *wram, uint32_t addr_ff, uint16_t val) {
    uint32_t off = addr_ff & 0xFFFFu;
    memcpy(wram + (off & ~1u), &val, sizeof(val));
}

static inline int16_t md_ram_s16(const uint8_t *wram, uint32_t addr_ff) {
    return (int16_t)md_ram_u16(wram, addr_ff);
}

static inline uint8_t md_ram_u8(const uint8_t *wram, uint32_t addr_ff) {
    return wram[(addr_ff & 0xFFFFu) ^ 1u];
}

static inline int32_t md_ram_s32(const uint8_t *wram, uint32_t addr_ff) {
    uint16_t hi = md_ram_u16(wram, addr_ff);
    uint16_t lo = md_ram_u16(wram, addr_ff + 2);
    return (int32_t)(((uint32_t)hi << 16) | (uint32_t)lo);
}

static void save_wram_be(const char *path, const uint8_t *wram) {
    FILE *f = fopen(path, "wb");
    if (!f || !wram) { if (f) fclose(f); return; }
    for (uint32_t a = 0; a < 0x10000u; a++) {
        fputc(md_ram_u8(wram, a), f);
    }
    fclose(f);
}

static void save_file_bytes(const char *path, const void *buf, size_t len) {
    FILE *f = fopen(path, "wb");
    if (!f) return;
    fwrite(buf, 1, len, f);
    fclose(f);
}

static bool load_file_bytes(const char *path, void *buf, size_t len) {
    FILE *f = fopen(path, "rb");
    if (!f) return false;
    size_t got = fread(buf, 1, len, f);
    fclose(f);
    return got == len;
}

static void step_frames(int n, uint16_t mask) {
    g_joy_mask = mask;
    for (int i = 0; i < n; i++) p_retro_run();
}

static void tap_btn(int btn_id, int hold_f, int wait_f) {
    step_frames(hold_f, (uint16_t)(1u << btn_id));
    step_frames(wait_f, 0);
}

int main(int argc, char **argv) {
    if (argc < 5) {
        fprintf(stderr, "Usage: %s <core.so> <rom.gen> <mode:screens|audio> <out_dir> [seconds_per_bgm]\n", argv[0]);
        return 1;
    }
    const char *core_path = argv[1];
    const char *rom_path = argv[2];
    const char *mode = argv[3];
    const char *out_dir = argv[4];
    int bgm_secs = (argc >= 6) ? atoi(argv[5]) : 45;

    void *dl = dlopen(core_path, RTLD_LAZY);
    if (!dl) { fprintf(stderr, "dlopen failed: %s\n", dlerror()); return 2; }

    p_retro_init = dlsym(dl, "retro_init");
    p_retro_deinit = dlsym(dl, "retro_deinit");
    p_retro_set_env = dlsym(dl, "retro_set_environment");
    p_retro_set_video = dlsym(dl, "retro_set_video_refresh");
    p_retro_set_audio = dlsym(dl, "retro_set_audio_sample");
    p_retro_set_audio_batch = dlsym(dl, "retro_set_audio_sample_batch");
    p_retro_set_input_poll = dlsym(dl, "retro_set_input_poll");
    p_retro_set_input_state = dlsym(dl, "retro_set_input_state");
    p_retro_load_game = dlsym(dl, "retro_load_game");
    p_retro_get_av_info = dlsym(dl, "retro_get_system_av_info");
    p_retro_run = dlsym(dl, "retro_run");
    p_retro_serialize_size = dlsym(dl, "retro_serialize_size");
    p_retro_serialize = dlsym(dl, "retro_serialize");
    p_retro_unserialize = dlsym(dl, "retro_unserialize");
    p_retro_get_memory_data = dlsym(dl, "retro_get_memory_data");
    p_retro_get_memory_size = dlsym(dl, "retro_get_memory_size");

    p_retro_set_env(cb_env);
    p_retro_set_video(cb_video);
    p_retro_set_audio(cb_audio_sample);
    p_retro_set_audio_batch(cb_audio_batch);
    p_retro_set_input_poll(cb_input_poll);
    p_retro_set_input_state(cb_input_state);
    p_retro_init();

    FILE *rf = fopen(rom_path, "rb");
    if (!rf) { fprintf(stderr, "Cannot open ROM %s\n", rom_path); return 3; }
    fseek(rf, 0, SEEK_END);
    size_t rsz = (size_t)ftell(rf);
    fseek(rf, 0, SEEK_SET);
    void *rdata = malloc(rsz);
    if (fread(rdata, 1, rsz, rf) != rsz) return 4;
    fclose(rf);

    struct retro_game_info gi = { rom_path, rdata, rsz, NULL };
    if (!p_retro_load_game(&gi)) { fprintf(stderr, "retro_load_game failed\n"); return 5; }

    struct retro_system_av_info av;
    p_retro_get_av_info(&av);
    uint32_t sr = (uint32_t)(av.timing.sample_rate + 0.5);
    printf("Loaded ROM: %ux%u @ %.2f fps, audio %u Hz\n", av.geometry.base_width, av.geometry.base_height, av.timing.fps, sr);

    /* Boot past SEGA logo and story intro to Title Screen */
    step_frames(180, 0);
    tap_btn(RETRO_DEVICE_ID_JOYPAD_START, 6, 45); /* Skip SEGA -> Intro */
    tap_btn(RETRO_DEVICE_ID_JOYPAD_START, 6, 60); /* Skip Intro -> Title */
    tap_btn(RETRO_DEVICE_ID_JOYPAD_START, 6, 70); /* Settle on Title (PRESS START) */

    size_t ssz = p_retro_serialize_size();
    void *title_state = malloc(ssz);
    p_retro_serialize(title_state, ssz);

    char path[512];
    if (strcmp(mode, "screens") == 0) {
        snprintf(path, sizeof(path), "%s/01_title_screen.ppm", out_dir);
        save_ppm(path);

        /* Press START -> Main Menu (1 PLAYER / 2 PLAYERS / DUEL / OPTIONS) */
        tap_btn(RETRO_DEVICE_ID_JOYPAD_START, 6, 90);
        snprintf(path, sizeof(path), "%s/02_main_menu.ppm", out_dir);
        save_ppm(path);

        void *menu_state = malloc(ssz);
        p_retro_serialize(menu_state, ssz);

        /* Press START on 1 PLAYER -> Character Select (starts on Axel, idx 1) */
        tap_btn(RETRO_DEVICE_ID_JOYPAD_START, 6, 90);
        snprintf(path, sizeof(path), "%s/03b_char_axel.ppm", out_dir);
        save_ppm(path);
        tap_btn(RETRO_DEVICE_ID_JOYPAD_LEFT, 5, 15);
        snprintf(path, sizeof(path), "%s/03a_char_max.ppm", out_dir);
        save_ppm(path);
        tap_btn(RETRO_DEVICE_ID_JOYPAD_RIGHT, 5, 15);
        tap_btn(RETRO_DEVICE_ID_JOYPAD_RIGHT, 5, 15);
        snprintf(path, sizeof(path), "%s/03c_char_blaze.ppm", out_dir);
        save_ppm(path);
        tap_btn(RETRO_DEVICE_ID_JOYPAD_RIGHT, 5, 15);
        snprintf(path, sizeof(path), "%s/03d_char_skate.ppm", out_dir);
        save_ppm(path);

        /* Restore Main Menu -> DOWN x3 -> START -> Options */
        p_retro_unserialize(menu_state, ssz);
        tap_btn(RETRO_DEVICE_ID_JOYPAD_DOWN, 5, 12);
        tap_btn(RETRO_DEVICE_ID_JOYPAD_DOWN, 5, 12);
        tap_btn(RETRO_DEVICE_ID_JOYPAD_DOWN, 5, 12);
        tap_btn(RETRO_DEVICE_ID_JOYPAD_START, 6, 120);
        snprintf(path, sizeof(path), "%s/04_options.ppm", out_dir);
        save_ppm(path);

        /* Move to BGM row (DOWN x2) and verify cursor */
        tap_btn(RETRO_DEVICE_ID_JOYPAD_DOWN, 6, 15);
        tap_btn(RETRO_DEVICE_ID_JOYPAD_DOWN, 6, 15);
        snprintf(path, sizeof(path), "%s/05_sound_test.ppm", out_dir);
        save_ppm(path);

        free(menu_state);
        printf("Saved reference PPM screens to %s\n", out_dir);
    } else if (strcmp(mode, "audio") == 0) {
        /* Move to BGM 00 and snapshot clean silent state before recording */
        tap_btn(RETRO_DEVICE_ID_JOYPAD_START, 6, 90);
        tap_btn(RETRO_DEVICE_ID_JOYPAD_DOWN, 5, 12);
        tap_btn(RETRO_DEVICE_ID_JOYPAD_DOWN, 5, 12);
        tap_btn(RETRO_DEVICE_ID_JOYPAD_DOWN, 5, 12);
        tap_btn(RETRO_DEVICE_ID_JOYPAD_START, 6, 145);
        tap_btn(RETRO_DEVICE_ID_JOYPAD_DOWN, 6, 15);
        tap_btn(RETRO_DEVICE_ID_JOYPAD_DOWN, 6, 15);
        snprintf(path, sizeof(path), "%s/sound_test_verify.ppm", out_dir);
        save_ppm(path);

        void *opt_silent = malloc(ssz);
        p_retro_serialize(opt_silent, ssz);

        /* Record BGM 00..26 (27 tracks) via authentic Sound Test! */
        for (int t = 0; t < 27; t++) {
            if (t > 0) {
                tap_btn(RETRO_DEVICE_ID_JOYPAD_RIGHT, 5, 10);
            }
            /* Trigger track playback with Genesis A (JOYPAD_Y) */
            snprintf(path, sizeof(path), "%s/bgm_%02d.wav", out_dir, t);
            g_wav_fp = fopen(path, "wb");
            uint8_t zero_hdr[44] = {0};
            fwrite(zero_hdr, 1, 44, g_wav_fp);
            g_wav_frames = 0;
            g_recording = 1;
            tap_btn(RETRO_DEVICE_ID_JOYPAD_Y, 6, 6);
            int rec_frames = (t == 12 || t == 16) ? (9 * 60) : (bgm_secs * 60);
            step_frames(rec_frames, 0);
            g_recording = 0;
            write_wav_header(g_wav_fp, sr, g_wav_frames);
            fclose(g_wav_fp);
            g_wav_fp = NULL;
            printf("Recorded BGM %02d (%u frames, %.1fs)\n", t, g_wav_frames, (double)g_wav_frames / sr);
            fflush(stdout);
        }

        /* Restore silent Options state, move DOWN 1 row to SE 00, record 22 clean SFX */
        p_retro_unserialize(opt_silent, ssz);
        tap_btn(RETRO_DEVICE_ID_JOYPAD_DOWN, 6, 15);
        for (int s = 0; s < 22; s++) {
            if (s > 0) {
                tap_btn(RETRO_DEVICE_ID_JOYPAD_RIGHT, 5, 10);
            }
            snprintf(path, sizeof(path), "%s/sfx_%02d.wav", out_dir, s);
            g_wav_fp = fopen(path, "wb");
            uint8_t zero_hdr[44] = {0};
            fwrite(zero_hdr, 1, 44, g_wav_fp);
            g_wav_frames = 0;
            g_recording = 1;
            tap_btn(RETRO_DEVICE_ID_JOYPAD_Y, 6, 6);
            step_frames(90, 0); /* 1.5s per SFX */
            g_recording = 0;
            write_wav_header(g_wav_fp, sr, g_wav_frames);
            fclose(g_wav_fp);
            g_wav_fp = NULL;
        }
        free(opt_silent);
        printf("Recorded 22 clean SFX WAVs\n");
    } else if (strcmp(mode, "sfx_voices") == 0) {
        /* Navigate to Options -> SE row, let cursor tick decay completely, then record all 50 SE (0x0420..0x0456)
         * and all 53 VOICE (0x0200..0x0234) with zero cursor bleed via WRAM $FD0A / $FD0C!
         */
        uint8_t *wram_rw = (uint8_t *)p_retro_get_memory_data(RETRO_MEMORY_SYSTEM_RAM);
        tap_btn(RETRO_DEVICE_ID_JOYPAD_START, 6, 90);
        tap_btn(RETRO_DEVICE_ID_JOYPAD_DOWN, 5, 12);
        tap_btn(RETRO_DEVICE_ID_JOYPAD_DOWN, 5, 12);
        tap_btn(RETRO_DEVICE_ID_JOYPAD_DOWN, 5, 12);
        tap_btn(RETRO_DEVICE_ID_JOYPAD_START, 6, 145);
        tap_btn(RETRO_DEVICE_ID_JOYPAD_DOWN, 6, 15);
        tap_btn(RETRO_DEVICE_ID_JOYPAD_DOWN, 6, 15);
        tap_btn(RETRO_DEVICE_ID_JOYPAD_DOWN, 6, 45); /* Cursor on SE row, silent! */

        void *se_silent = malloc(ssz);
        p_retro_serialize(se_silent, ssz);

        for (int s = 0; s <= 0x31; s++) {
            p_retro_unserialize(se_silent, ssz);
            md_ram_set_u16(wram_rw, 0xFD0Au, (uint16_t)s);
            /* Compute exact Mucom-MD command ID per @rom 0x00FAF0..0x00FB06 */
            int d0 = s;
            if (d0 > 0x2B) d0 += 4;
            if (d0 > 0x34) d0 += 1;
            d0 += 0x0420;
            snprintf(path, sizeof(path), "%s/se_%02d_%04x.wav", out_dir, s, d0);
            g_wav_fp = fopen(path, "wb");
            uint8_t zero_hdr[44] = {0};
            fwrite(zero_hdr, 1, 44, g_wav_fp);
            g_wav_frames = 0;
            g_recording = 1;
            tap_btn(RETRO_DEVICE_ID_JOYPAD_Y, 4, 96); /* ~1.67s hardware YM2612+PSG render */
            g_recording = 0;
            write_wav_header(g_wav_fp, sr, g_wav_frames);
            fclose(g_wav_fp);
            g_wav_fp = NULL;
        }
        free(se_silent);

        /* Move DOWN 1 more row to VOICE ($FD0C = 0..0x34 -> 0x0200..0x0234) */
        p_retro_unserialize(title_state, ssz);
        tap_btn(RETRO_DEVICE_ID_JOYPAD_START, 6, 90);
        tap_btn(RETRO_DEVICE_ID_JOYPAD_DOWN, 5, 12);
        tap_btn(RETRO_DEVICE_ID_JOYPAD_DOWN, 5, 12);
        tap_btn(RETRO_DEVICE_ID_JOYPAD_DOWN, 5, 12);
        tap_btn(RETRO_DEVICE_ID_JOYPAD_START, 6, 145);
        tap_btn(RETRO_DEVICE_ID_JOYPAD_DOWN, 6, 15);
        tap_btn(RETRO_DEVICE_ID_JOYPAD_DOWN, 6, 15);
        tap_btn(RETRO_DEVICE_ID_JOYPAD_DOWN, 6, 15);
        tap_btn(RETRO_DEVICE_ID_JOYPAD_DOWN, 6, 45); /* Cursor on VOICE row, silent! */

        void *vc_silent = malloc(ssz);
        p_retro_serialize(vc_silent, ssz);

        for (int v = 0; v <= 0x34; v++) {
            p_retro_unserialize(vc_silent, ssz);
            md_ram_set_u16(wram_rw, 0xFD0Cu, (uint16_t)v);
            int d0 = 0x0200 + v;
            snprintf(path, sizeof(path), "%s/voice_%02d_%04x.wav", out_dir, v, d0);
            g_wav_fp = fopen(path, "wb");
            uint8_t zero_hdr[44] = {0};
            fwrite(zero_hdr, 1, 44, g_wav_fp);
            g_wav_frames = 0;
            g_recording = 1;
            tap_btn(RETRO_DEVICE_ID_JOYPAD_Y, 4, 76); /* ~1.33s hardware Z80 PCM render */
            g_recording = 0;
            write_wav_header(g_wav_fp, sr, g_wav_frames);
            fclose(g_wav_fp);
            g_wav_fp = NULL;
        }
        free(vc_silent);
        printf("Recorded 50 hardware SE WAVs and 53 hardware VOICE WAVs to %s\n", out_dir);
    } else if (strcmp(mode, "probe") == 0) {
        const uint8_t *wram = (const uint8_t *)p_retro_get_memory_data(RETRO_MEMORY_SYSTEM_RAM);
        size_t wram_sz = p_retro_get_memory_size(RETRO_MEMORY_SYSTEM_RAM);
        printf("WRAM ptr=%p size=%zu\n", (const void *)wram, wram_sz);

        /* Title -> START (Main Menu) -> START (1P Char Select on Axel) -> START (Confirm Axel -> Launch Round 1!) */
        tap_btn(RETRO_DEVICE_ID_JOYPAD_START, 6, 90);
        tap_btn(RETRO_DEVICE_ID_JOYPAD_START, 6, 90);
        tap_btn(RETRO_DEVICE_ID_JOYPAD_START, 6, 400); /* Confirm Axel on Char Select + wait for Round 1 fade-in */

        snprintf(path, sizeof(path), "%s/round1_axel_start.state", out_dir);
        void *r1_state = malloc(ssz);
        p_retro_serialize(r1_state, ssz);
        save_file_bytes(path, r1_state, ssz);

        snprintf(path, sizeof(path), "%s/probe_00_idle.ppm", out_dir);
        save_ppm(path);
        snprintf(path, sizeof(path), "%s/wram_00_idle.bin", out_dir);
        save_wram_be(path, wram);

        /* Step 20 frames walking RIGHT */
        step_frames(20, (uint16_t)(1u << RETRO_DEVICE_ID_JOYPAD_RIGHT));
        snprintf(path, sizeof(path), "%s/probe_01_walk20.ppm", out_dir);
        save_ppm(path);
        snprintf(path, sizeof(path), "%s/wram_01_walk20.bin", out_dir);
        save_wram_be(path, wram);

        /* Step 10 frames Jump (C = JOYPAD_A in Genesis-Plus-GX default 3/6-button pad! Let's test both B and A!) */
        p_retro_unserialize(r1_state, ssz);
        step_frames(6, (uint16_t)(1u << RETRO_DEVICE_ID_JOYPAD_B));
        step_frames(10, 0);
        snprintf(path, sizeof(path), "%s/wram_02_btn_b.bin", out_dir);
        save_wram_be(path, wram);

        p_retro_unserialize(r1_state, ssz);
        step_frames(6, (uint16_t)(1u << RETRO_DEVICE_ID_JOYPAD_A));
        step_frames(10, 0);
        snprintf(path, sizeof(path), "%s/wram_03_btn_a.bin", out_dir);
        save_wram_be(path, wram);

        /* Restore Round 1 start & walk RIGHT 180 frames to scroll camera and trigger Wave 1 */
        p_retro_unserialize(r1_state, ssz);
        step_frames(180, (uint16_t)(1u << RETRO_DEVICE_ID_JOYPAD_RIGHT));
        snprintf(path, sizeof(path), "%s/probe_04_scroll180.ppm", out_dir);
        save_ppm(path);
        snprintf(path, sizeof(path), "%s/wram_04_scroll180.bin", out_dir);
        save_wram_be(path, wram);

        free(r1_state);
        printf("Saved Round 1 probe state, PPMs, and 64KB big-endian WRAM snapshots to %s\n", out_dir);
    } else if (strcmp(mode, "trace") == 0) {
        /* Usage: md_oracle <core.so> <rom.gen> trace <inputs_file> <out_prefix> [optional_seed.state] */
        if (argc < 6) {
            fprintf(stderr, "Usage: %s <core.so> <rom.gen> trace <inputs_file> <out_prefix> [seed.state]\n", argv[0]);
            return 1;
        }
        const char *inputs_path = argv[4];
        const char *out_prefix = argv[5];
        const char *seed_state_path = (argc >= 7) ? argv[6] : NULL;
        const uint8_t *wram = (const uint8_t *)p_retro_get_memory_data(RETRO_MEMORY_SYSTEM_RAM);

        if (seed_state_path && seed_state_path[0] != '\0' && strncmp(seed_state_path, "char:", 5) != 0) {
            void *sbuf = malloc(ssz);
            if (!load_file_bytes(seed_state_path, sbuf, ssz) || !p_retro_unserialize(sbuf, ssz)) {
                fprintf(stderr, "Failed to load seed state %s\n", seed_state_path);
                free(sbuf);
                return 6;
            }
            free(sbuf);
        } else {
            /* Deterministic boot into Round 1 Area 0 (axel / blaze / skate / max, post-banner) */
            const char *cslug = (seed_state_path && strncmp(seed_state_path, "char:", 5) == 0) ? (seed_state_path + 5) : "axel";
            tap_btn(RETRO_DEVICE_ID_JOYPAD_START, 6, 90);
            tap_btn(RETRO_DEVICE_ID_JOYPAD_START, 6, 90);
            if (strcmp(cslug, "blaze") == 0) {
                tap_btn(RETRO_DEVICE_ID_JOYPAD_RIGHT, 6, 20);
            } else if (strcmp(cslug, "skate") == 0) {
                tap_btn(RETRO_DEVICE_ID_JOYPAD_RIGHT, 6, 20);
                tap_btn(RETRO_DEVICE_ID_JOYPAD_RIGHT, 6, 20);
            } else if (strcmp(cslug, "max") == 0) {
                tap_btn(RETRO_DEVICE_ID_JOYPAD_LEFT, 6, 20);
            }
            tap_btn(RETRO_DEVICE_ID_JOYPAD_START, 6, 480);
        }

        FILE *inf = fopen(inputs_path, "r");
        if (!inf) { fprintf(stderr, "Cannot open inputs %s\n", inputs_path); return 7; }

        char jsonl_path[512];
        snprintf(jsonl_path, sizeof(jsonl_path), "%s.oracle.jsonl", out_prefix);
        FILE *jf = fopen(jsonl_path, "w");
        if (!jf) { fclose(inf); return 8; }

        char line[256];
        int frame_idx = 0;
        while (fgets(line, sizeof(line), inf)) {
            char *p = line;
            while (*p == ' ' || *p == '\t') p++;
            if (*p == '#' || *p == '\n' || *p == '\r' || *p == '\0') continue;
            int hold_frames = 0;
            unsigned mask_val = 0;
            if (sscanf(p, "%d %i", &hold_frames, &mask_val) != 2) continue;
            for (int f = 0; f < hold_frames; f++) {
                g_joy_mask = (uint16_t)mask_val;
                p_retro_run();

                int16_t cam_x = (int16_t)(-md_ram_s16(wram, 0xFC22));
                int16_t cam_y = md_ram_s16(wram, 0xFC26);
                uint16_t sec_x2 = md_ram_u16(wram, 0xFC44);
                uint16_t bcd_tmr = md_ram_u16(wram, 0xFC3C);
                uint16_t scroll_quota = md_ram_u16(wram, 0xFCD0);

                uint16_t p1_state = md_ram_u16(wram, 0xEF00);
                uint16_t p1_flags = md_ram_u16(wram, 0xEF0E);
                uint16_t p1_anim = p1_flags & 0xFFFEu;
                int32_t p1_x_q16 = md_ram_s32(wram, 0xEF20);
                int32_t p1_z_q16 = md_ram_s32(wram, 0xEF24);
                int32_t p1_vx_q16 = md_ram_s32(wram, 0xEF2A);
                int32_t p1_vy_q16 = md_ram_s32(wram, 0xEF2E);
                int32_t p1_y_q16 = -md_ram_s32(wram, 0xEF5E); /* Upward height >= 0 */
                int16_t p1_hp = md_ram_s16(wram, 0xEF80);
                uint8_t p1_wpn_f = md_ram_u8(wram, 0xEF32);
                uint16_t p1_wpn_t = md_ram_u16(wram, 0xEF38);
                uint8_t p1_hitstop = md_ram_u8(wram, 0xEF4A);

                fprintf(jf,
                    "{\"frame\":%d,\"input\":%u,\"cam_x\":%d,\"cam_y\":%d,\"sec_x2\":%u,\"scroll_quota\":%u,\"bcd_timer\":%u,"
                    "\"p1\":{\"state\":%u,\"facing\":%d,\"anim\":%u,\"x_q16\":%d,\"y_q16\":%d,\"z_q16\":%d,"
                    "\"vx_q16\":%d,\"vy_q16\":%d,\"hp\":%d,\"wpn_flag\":%u,\"wpn_type\":%u,\"hitstop\":%u},\"enemies\":[",
                    frame_idx, mask_val, cam_x, cam_y, sec_x2, scroll_quota, bcd_tmr,
                    p1_state, (p1_flags & 1) ? 1 : -1, p1_anim,
                    p1_x_q16, p1_y_q16, p1_z_q16, p1_vx_q16, p1_vy_q16,
                    p1_hp, p1_wpn_f, p1_wpn_t, p1_hitstop);

                /* 6 Enemy/Boss 0x100-byte slots at $FFF100..$FFF600 (0x00DD8A) */
                int first_slot = 1;
                for (int s = 0; s < 6; s++) {
                    uint32_t sb = 0xF100u + (uint32_t)s * 0x100u;
                    uint16_t st = md_ram_u16(wram, sb + 0x00);
                    if (st == 0) continue;
                    uint16_t tid = md_ram_u16(wram, sb + 0x0C);
                    uint16_t flg = md_ram_u16(wram, sb + 0x0E);
                    uint16_t anm = flg & 0xFFFEu;
                    int32_t sx = md_ram_s32(wram, sb + 0x20);
                    int32_t sz = md_ram_s32(wram, sb + 0x24);
                    int32_t sy = -md_ram_s32(wram, sb + 0x5E);
                    int16_t shp = md_ram_s16(wram, sb + 0x80);
                    if (!first_slot) fputc(',', jf);
                    first_slot = 0;
                    fprintf(jf,
                        "{\"slot\":%d,\"state\":%u,\"type_id\":%u,\"facing\":%d,\"anim\":%u,"
                        "\"x_q16\":%d,\"y_q16\":%d,\"z_q16\":%d,\"hp\":%d}",
                        s, st, tid, (flg & 1) ? 1 : -1, anm, sx, sy, sz, shp);
                }
                fprintf(jf, "],\"objects\":[");
                /* 6 Weapon/Item/Prop 0x80-byte slots at $FFF700..$FFF980 (0x010AF0) */
                first_slot = 1;
                for (int o = 0; o < 6; o++) {
                    uint32_t ob = 0xF700u + (uint32_t)o * 0x80u;
                    uint16_t st = md_ram_u16(wram, ob + 0x00);
                    if (st == 0) continue;
                    uint16_t tid = md_ram_u16(wram, ob + 0x0C);
                    uint16_t flg = md_ram_u16(wram, ob + 0x0E);
                    uint16_t anm = flg & 0xFFFEu;
                    int32_t ox = md_ram_s32(wram, ob + 0x20);
                    int32_t oz = md_ram_s32(wram, ob + 0x24);
                    int32_t oy = -md_ram_s32(wram, ob + 0x5E);
                    uint8_t drop_id = md_ram_u8(wram, ob + 0x33);
                    if (!first_slot) fputc(',', jf);
                    first_slot = 0;
                    fprintf(jf,
                        "{\"slot\":%d,\"state\":%u,\"type_id\":%u,\"facing\":%d,\"anim\":%u,"
                        "\"x_q16\":%d,\"y_q16\":%d,\"z_q16\":%d,\"drop_id\":%u}",
                        o, st, tid, (flg & 1) ? 1 : -1, anm, ox, oy, oz, drop_id);
                }
                fprintf(jf, "]}\n");
                frame_idx++;
            }
        }
        fclose(jf);
        fclose(inf);

        snprintf(path, sizeof(path), "%s.oracle.ppm", out_prefix);
        save_ppm(path);
        printf("Wrote %d trace frames to %s and %s\n", frame_idx, jsonl_path, path);
    }

    free(title_state);
    free(rdata);
    p_retro_deinit();
    dlclose(dl);
    return 0;
}
