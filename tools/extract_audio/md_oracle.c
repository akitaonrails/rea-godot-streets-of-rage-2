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
    }

    free(title_state);
    free(rdata);
    p_retro_deinit();
    dlclose(dl);
    return 0;
}
