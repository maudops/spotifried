// Two effects of the sound's place between the ears.
//
// Vocals: a singer is nearly always in the middle, the same in both ears. Each slice of the sound is taken apart into its
// pitches, and what is alike in both ears is lowered, pitch by pitch, over a voice's range alone: the bass and the air over
// it stay, and so does what is played to one side. It is no voice recogniser: what else sits in the middle (a snare, a
// lead) goes down with the voice, and a voice's echoes at the sides stay.
//
// Balance: the far ear turned down, the near one left as it was.
#import "SGDSPEffects.h"
#import <Accelerate/Accelerate.h>
#import <math.h>
#import <pthread.h>
#import <stdlib.h>
#import <string.h>

enum { kOrder = 11, kSize = 1 << kOrder, kHop = kSize / 4, kHalf = kSize / 2 };

static FFTSetup sg_setup;
static float sg_window[kSize];   // sqrt of a Hann, on the way in and out

static void prepare(void) {
    sg_setup = vDSP_create_fftsetup(kOrder, kFFTRadix2);
    for (int i = 0; i < kSize; i++) sg_window[i] = sinf((float)M_PI * (i + 0.5f) / kSize);
}

struct SGDSPVocals {
    float amount;                        // 0 as it is ... 1 gone
    float range[kHalf];                  // how much of a pitch a voice can be
    float mask[kHalf];                   // last slice's, so it does not flutter
    float in[2][kSize], out[2][kSize];
    uint32_t fill;
    float work[kSize], real[2][kHalf], imaginary[2][kHalf];
};

static float ramp(double f, double from, double to) {
    double t = (f - from) / (to - from);
    return (float)fmax(0, fmin(1, t));
}

SGDSPVocals *SGDSPVocalsCreate(double rate, double percent) {
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    pthread_once(&once, prepare);
    SGDSPVocals *vocals = sg_setup ? calloc(1, sizeof *vocals) : NULL;
    if (!vocals) return NULL;
    for (int k = 1; k < kHalf; k++) {
        double f = k * rate / kSize;
        vocals->range[k] = ramp(f, 110, 220) * (1 - ramp(f, 9000, 14000));
    }
    SGDSPVocalsSet(vocals, percent);
    return vocals;
}

void SGDSPVocalsSet(SGDSPVocals *vocals, double percent) {
    vocals->amount = (float)(fmax(0, fmin(100, percent)) / 100);
}

static void slice(SGDSPVocals *v) {
    DSPSplitComplex bins[2];
    for (int c = 0; c < 2; c++) {
        bins[c] = (DSPSplitComplex){v->real[c], v->imaginary[c]};
        vDSP_vmul(v->in[c], 1, sg_window, 1, v->work, 1, kSize);
        vDSP_ctoz((const DSPComplex *)v->work, 2, &bins[c], 1, kHalf);
        vDSP_fft_zrip(sg_setup, &bins[c], 1, kOrder, kFFTDirection_Forward);
    }
    for (int k = 1; k < kHalf; k++) {
        float lr = v->real[0][k], li = v->imaginary[0][k], rr = v->real[1][k], ri = v->imaginary[1][k];
        float both = lr * lr + li * li + rr * rr + ri * ri;
        // 1 the same in both ears, 0 in one ear or out of step; its cube leaves what is only near the middle
        float alike = both > 1e-12f ? 2 * (lr * rr + li * ri) / both : 0;
        alike = alike > 0 ? alike * alike * alike : 0;
        float mask = v->mask[k] + (alike - v->mask[k]) * (alike > v->mask[k] ? 0.7f : 0.35f);
        v->mask[k] = mask;
        float down = mask * v->range[k] * v->amount, mr = 0.5f * (lr + rr) * down, mi = 0.5f * (li + ri) * down;
        v->real[0][k] = lr - mr, v->imaginary[0][k] = li - mi;
        v->real[1][k] = rr - mr, v->imaginary[1][k] = ri - mi;
    }
    // forward and back are 2 * kSize between them, the overlapping windows add up to 2
    const float level = 1.0f / (4 * kSize);
    for (int c = 0; c < 2; c++) {
        vDSP_fft_zrip(sg_setup, &bins[c], 1, kOrder, kFFTDirection_Inverse);
        vDSP_ztoc(&bins[c], 1, (DSPComplex *)v->work, 2, kHalf);
        vDSP_vmul(v->work, 1, sg_window, 1, v->work, 1, kSize);
        vDSP_vsma(v->work, 1, &level, v->out[c], 1, v->out[c], 1, kSize);
    }
}

void SGDSPVocalsRun(void *state, float *left, float *right, uint32_t frames) {
    SGDSPVocals *v = state;
    float *lanes[2] = {left, right};
    for (uint32_t at = 0; at < frames;) {
        uint32_t take = kHop - v->fill;
        if (take > frames - at) take = frames - at;
        for (int c = 0; c < 2; c++) {
            memcpy(v->in[c] + kSize - kHop + v->fill, lanes[c] + at, take * sizeof(float));
            memcpy(lanes[c] + at, v->out[c] + v->fill, take * sizeof(float));
        }
        v->fill += take;
        at += take;
        if (v->fill < kHop) continue;
        v->fill = 0;
        for (int c = 0; c < 2; c++) {   // what has been handed out goes, and the next slice is laid over the rest
            memmove(v->out[c], v->out[c] + kHop, (kSize - kHop) * sizeof(float));
            memset(v->out[c] + kSize - kHop, 0, kHop * sizeof(float));
        }
        slice(v);
        for (int c = 0; c < 2; c++) memmove(v->in[c], v->in[c] + kHop, (kSize - kHop) * sizeof(float));
    }
}

#pragma mark - balance

struct SGDSPBalance {
    float gain[2], now[2];
};

SGDSPBalance *SGDSPBalanceCreate(double percent) {
    SGDSPBalance *balance = calloc(1, sizeof *balance);
    if (!balance) return NULL;
    SGDSPBalanceSet(balance, percent);
    memcpy(balance->now, balance->gain, sizeof balance->now);
    return balance;
}

void SGDSPBalanceSet(SGDSPBalance *balance, double percent) {
    double side = fmax(-1, fmin(1, percent / 100));
    balance->gain[0] = (float)(side > 0 ? 1 - side : 1);
    balance->gain[1] = (float)(side < 0 ? 1 + side : 1);
}

void SGDSPBalanceRun(void *state, float *left, float *right, uint32_t frames) {
    SGDSPBalance *balance = state;
    float *lanes[2] = {left, right};
    for (int c = 0; c < 2; c++) {
        float from = balance->now[c], step = (balance->gain[c] - from) / frames;
        for (uint32_t i = 0; i < frames; i++) lanes[c][i] *= from + step * (i + 1);
        balance->now[c] = balance->gain[c];
    }
}
