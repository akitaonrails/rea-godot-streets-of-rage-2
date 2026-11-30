/* Fast 4-Operator YM2612 FM + SN76489 PSG + PCM DAC Synthesizer for Mucom-MD tracks.
 * Reads a compact binary event stream on stdin/file and outputs 44100 Hz stereo 16-bit WAV.
 * Compiled with: gcc -O3 -lm fm_synth.c -o fm_synth
 */
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define SAMPLE_RATE 44100
#define PI 3.14159265358979323846
#define MAX_CHANNELS 10

typedef struct {
    double phase[4];
    double freq;
    double env[4];
    int key_on;
    int alg;
    double fb;
    double prev_out;
    double mul[4];
    double tl[4];   /* linear amplitude 0..1 */
    double ar[4];   /* attack rate per sample */
    double dr[4];   /* decay rate per sample */
    double rr[4];   /* release rate per sample */
    double sl[4];   /* sustain level 0..1 */
    int is_psg;
    double psg_vol;
    uint32_t lfsr;
    double pan_l, pan_r;
} Channel;

typedef struct {
    uint32_t sample_pos;
    uint8_t ch;
    uint8_t type; /* 0=note_on, 1=note_off, 2=patch, 3=psg_vol */
    uint8_t p1;
    uint8_t p2;
    float freq;
    uint8_t patch[25];
} Event;

static double mul_table(int m) { return m == 0 ? 0.5 : (double)m; }

static void apply_patch(Channel *c, const uint8_t p[25]) {
    /* Standard Mucom-MD / YM2612 25-byte patch:
     * 0..3: DT/MUL, 4..7: TL, 8..11: KS/AR, 12..15: AM/D1R,
     * 16..19: D2R, 20..23: SL/RR, 24: FB/ALG
     */
    static const int op_map[4] = {0, 2, 1, 3}; /* S1, S3, S2, S4 */
    for (int i = 0; i < 4; i++) {
        int o = op_map[i];
        int mul = p[i] & 0x0F;
        int tl = p[4 + i] & 0x7F;
        int ar = p[8 + i] & 0x1F;
        int dr = p[12 + i] & 0x1F;
        int sl = (p[20 + i] >> 4) & 0x0F;
        int rr = p[20 + i] & 0x0F;
        c->mul[o] = mul_table(mul);
        c->tl[o] = pow(10.0, -(tl * 0.75) / 20.0);
        c->ar[o] = 0.0005 + (ar / 31.0) * 0.08;
        c->dr[o] = 0.00003 + (dr / 31.0) * 0.003;
        c->rr[o] = 0.0002 + (rr / 15.0) * 0.015;
        c->sl[o] = pow(10.0, -(sl * 3.0) / 20.0);
    }
    c->alg = p[24] & 0x07;
    c->fb = ((p[24] >> 3) & 0x07) * 0.35;
}

static double step_fm(Channel *c, int ch_idx, uint32_t sample_idx) {
    double out[4];
    double lfo = (ch_idx < 3) ? (1.0 + 0.0022 * sin(2.0 * PI * 5.5 * (double)sample_idx / SAMPLE_RATE)) : 1.0;
    for (int o = 0; o < 4; o++) {
        if (c->key_on) {
            if (c->env[o] < 0.999 && c->env[o] >= 0.0) {
                /* Simple AR -> DR to SL */
                if (c->env[o] < 1.0) {
                    c->env[o] += c->ar[o];
                    if (c->env[o] >= 1.0) c->env[o] = 1.001; /* decay marker */
                }
            } else if (c->env[o] > 1.0) {
                /* Already hit peak, decay toward sustain */
                double lvl = c->env[o] - 1.0;
                if (lvl > c->sl[o]) {
                    lvl -= c->dr[o];
                    if (lvl < c->sl[o]) lvl = c->sl[o];
                }
                c->env[o] = 1.0 + lvl;
            }
        } else {
            double lvl = (c->env[o] > 1.0) ? (c->env[o] - 1.0) : c->env[o];
            lvl -= c->rr[o];
            if (lvl < 0.0) lvl = 0.0;
            c->env[o] = lvl;
        }
        c->phase[o] += (2.0 * PI * c->freq * lfo * c->mul[o]) / SAMPLE_RATE;
        if (c->phase[o] > 2.0 * PI) c->phase[o] -= 2.0 * PI;
    }

    double a[4];
    for (int o = 0; o < 4; o++) {
        double e = (c->env[o] > 1.0) ? (c->env[o] - 1.0) : c->env[o];
        a[o] = e * c->tl[o];
    }

    out[0] = sin(c->phase[0] + c->fb * c->prev_out) * a[0];
    c->prev_out = out[0];

    double sig = 0.0;
    switch (c->alg) {
        case 0:
            out[1] = sin(c->phase[1] + out[0] * 3.0) * a[1];
            out[2] = sin(c->phase[2] + out[1] * 3.0) * a[2];
            out[3] = sin(c->phase[3] + out[2] * 3.0) * a[3];
            sig = out[3];
            break;
        case 1:
            out[1] = sin(c->phase[1]) * a[1];
            out[2] = sin(c->phase[2] + (out[0] + out[1]) * 2.5) * a[2];
            out[3] = sin(c->phase[3] + out[2] * 3.0) * a[3];
            sig = out[3];
            break;
        case 2:
            out[1] = sin(c->phase[1]) * a[1];
            out[2] = sin(c->phase[2] + out[1] * 3.0) * a[2];
            out[3] = sin(c->phase[3] + (out[0] + out[2]) * 2.5) * a[3];
            sig = out[3];
            break;
        case 3:
            out[1] = sin(c->phase[1] + out[0] * 3.0) * a[1];
            out[2] = sin(c->phase[2]) * a[2];
            out[3] = sin(c->phase[3] + (out[1] + out[2]) * 2.5) * a[3];
            sig = out[3];
            break;
        case 4:
            out[1] = sin(c->phase[1] + out[0] * 3.0) * a[1];
            out[2] = sin(c->phase[2]) * a[2];
            out[3] = sin(c->phase[3] + out[2] * 3.0) * a[3];
            sig = 0.5 * (out[1] + out[3]);
            break;
        case 5:
            out[1] = sin(c->phase[1] + out[0] * 3.0) * a[1];
            out[2] = sin(c->phase[2] + out[0] * 3.0) * a[2];
            out[3] = sin(c->phase[3] + out[0] * 3.0) * a[3];
            sig = (out[1] + out[2] + out[3]) / 3.0;
            break;
        case 6:
            out[1] = sin(c->phase[1] + out[0] * 3.0) * a[1];
            out[2] = sin(c->phase[2]) * a[2];
            out[3] = sin(c->phase[3]) * a[3];
            sig = (out[1] + out[2] + out[3]) / 3.0;
            break;
        default:
            out[1] = sin(c->phase[1]) * a[1];
            out[2] = sin(c->phase[2]) * a[2];
            out[3] = sin(c->phase[3]) * a[3];
            sig = (out[0] + out[1] + out[2] + out[3]) * 0.25;
            break;
    }
    return sig;
}

static double step_psg(Channel *c) {
    if (!c->key_on || c->freq < 20.0) return 0.0;
    c->phase[0] += c->freq / SAMPLE_RATE;
    if (c->phase[0] >= 1.0) c->phase[0] -= 1.0;
    double sq = (c->phase[0] < 0.5) ? 1.0 : -1.0;
    c->psg_vol *= 0.99992;
    return sq * c->psg_vol * 0.28;
}

static void write_wav_header(FILE *f, uint32_t num_frames) {
    uint32_t data_bytes = num_frames * 4;
    uint32_t riff_size = 36 + data_bytes;
    uint16_t audio_fmt = 1, channels = 2, block_align = 4, bits = 16;
    uint32_t sr = SAMPLE_RATE, byte_rate = SAMPLE_RATE * 4, fmt_len = 16;
    fwrite("RIFF", 1, 4, f); fwrite(&riff_size, 4, 1, f); fwrite("WAVE", 1, 4, f);
    fwrite("fmt ", 1, 4, f); fwrite(&fmt_len, 4, 1, f); fwrite(&audio_fmt, 2, 1, f);
    fwrite(&channels, 2, 1, f); fwrite(&sr, 4, 1, f); fwrite(&byte_rate, 4, 1, f);
    fwrite(&block_align, 2, 1, f); fwrite(&bits, 2, 1, f);
    fwrite("data", 1, 4, f); fwrite(&data_bytes, 4, 1, f);
}

int main(int argc, char **argv) {
    if (argc < 3) {
        fprintf(stderr, "Usage: %s events.bin out.wav\n", argv[0]);
        return 1;
    }
    FILE *in = fopen(argv[1], "rb");
    if (!in) return 2;
    uint32_t total_samples = 0, num_events = 0;
    if (fread(&total_samples, 4, 1, in) != 1) return 3;
    if (fread(&num_events, 4, 1, in) != 1) return 4;
    Event *evs = (Event *)calloc(num_events + 1, sizeof(Event));
    if (num_events > 0) {
        if (fread(evs, sizeof(Event), num_events, in) != num_events) return 5;
    }
    fclose(in);

    Channel ch[MAX_CHANNELS];
    memset(ch, 0, sizeof(ch));
    static const uint8_t default_patch[25] = {
        0x31,0x01,0x32,0x01, 0x18,0x00,0x14,0x00, 0x1F,0x1F,0x1F,0x1F,
        0x0C,0x0A,0x0C,0x08, 0x04,0x04,0x04,0x04, 0x26,0x26,0x26,0x26, 0x24
    };
    for (int i = 0; i < MAX_CHANNELS; i++) {
        apply_patch(&ch[i], default_patch);
        ch[i].is_psg = (i >= 6);
        ch[i].pan_l = (i % 2 == 0) ? 0.92 : 0.78;
        ch[i].pan_r = (i % 2 == 0) ? 0.78 : 0.92;
        ch[i].lfsr = 0x8000;
    }

    FILE *out = fopen(argv[2], "wb");
    if (!out) return 6;
    write_wav_header(out, total_samples);

    int16_t *buf = (int16_t *)malloc(4096 * 2 * sizeof(int16_t));
    uint32_t ev_idx = 0;
    uint32_t s = 0;
    while (s < total_samples) {
        uint32_t block = total_samples - s;
        if (block > 4096) block = 4096;
        for (uint32_t b = 0; b < block; b++, s++) {
            while (ev_idx < num_events && evs[ev_idx].sample_pos <= s) {
                Event *e = &evs[ev_idx++];
                if (e->ch < MAX_CHANNELS) {
                    Channel *c = &ch[e->ch];
                    if (e->type == 0) {
                        c->freq = e->freq;
                        c->key_on = 1;
                        for (int o = 0; o < 4; o++) c->env[o] = 0.001;
                        c->psg_vol = 0.85;
                    } else if (e->type == 1) {
                        c->key_on = 0;
                    } else if (e->type == 2) {
                        apply_patch(c, e->patch);
                    }
                }
            }
            double l = 0.0, r = 0.0;
            for (int i = 0; i < MAX_CHANNELS; i++) {
                double v = ch[i].is_psg ? step_psg(&ch[i]) : step_fm(&ch[i], i, s);
                l += v * ch[i].pan_l;
                r += v * ch[i].pan_r;
            }
            l = tanh(l * 0.55) * 28000.0;
            r = tanh(r * 0.55) * 28000.0;
            buf[b * 2] = (int16_t)l;
            buf[b * 2 + 1] = (int16_t)r;
        }
        fwrite(buf, sizeof(int16_t), block * 2, out);
    }
    free(buf);
    free(evs);
    fclose(out);
    return 0;
}
