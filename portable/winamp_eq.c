// Stereo port of peiris/winamp, StreamEqualizer.swift (MIT, winamp/LICENSE.txt).
// The player owns one state per output. Input and output are 48 kHz stereo S16.
#include <math.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#ifdef _WIN32
#define EXPORT __declspec(dllexport)
#else
#define EXPORT __attribute__((visibility("default")))
#endif

typedef struct {
    double b0, b1, b2, a2, z1[2], z2[2];
    int gain;
} Band;

typedef struct {
    Band bands[10];
    double level[2], target[2];
    int16_t meter[3][2];
    unsigned phase;
} WinampEQ;

EXPORT WinampEQ *winampCreate(void) {
    WinampEQ *eq = calloc(1, sizeof(*eq));
    if (eq) eq->level[0] = eq->level[1] = eq->target[0] = eq->target[1] = 1;
    return eq;
}

EXPORT void winampFree(WinampEQ *eq) { free(eq); }

EXPORT void winampSet(WinampEQ *eq, const int *gains, int balance) {
    const int hz[] = {70,180,320,600,1000,3000,6000,12000,14000,16000};
    for (int i=0; i<10; ++i) {
        Band *b = &eq->bands[i];
        int gain = gains[i+1];
        if (b->gain == gain) continue;
        memset(b, 0, sizeof(*b));
        if (!gain) continue;
        b->gain = gain;
        double omega = 6.283185307179586 * hz[i] / 48000;
        double amplitude = pow(10, gain / 40.0);
        double alpha = sin(omega) / (2 * sqrt(2.0));
        double a0 = 1 + alpha / amplitude;
        b->b0 = (1 + alpha * amplitude) / a0;
        b->b1 = -2 * cos(omega) / a0;
        b->b2 = (1 - alpha * amplitude) / a0;
        b->a2 = (1 - alpha / amplitude) / a0;
    }
    double gain = pow(10, gains[0] / 20.0);
    eq->target[0] = gain * (1 - fmax(0, balance / 100.0));
    eq->target[1] = gain * (1 + fmin(0, balance / 100.0));
}

// Three input frames span two analysis frames. Preserve incomplete groups
// across packets and never route the downsampled signal back to the sink.
EXPORT int winampProcess(WinampEQ *eq, const int16_t *input, int frames,
                         int16_t *output, int16_t *analysis) {
    int emitted = 0;
    for (int frame=0; frame<frames; ++frame) {
        for (int c=0; c<2; ++c) {
            eq->level[c] += (eq->target[c]-eq->level[c]) * 0.005;
            double x = *input++ * eq->level[c];
            for (int i=0; i<10; ++i) {
                Band *b = &eq->bands[i];
                if (!b->gain) continue;
                double y = b->b0 * x + b->z1[c];
                b->z1[c] = b->b1 * (x-y) + b->z2[c];
                b->z2[c] = b->b2 * x - b->a2 * y;
                x = y;
            }
            eq->meter[eq->phase][c] = *output++ = (int16_t)lrint(fmin(32767,fmax(-32768,x)));
        }
        if (++eq->phase == 3) {
            for (int side=0; side<=2; side+=2)
                for (int c=0; c<2; ++c)
                    *analysis++ = (int16_t)((2*eq->meter[side][c] + eq->meter[1][c])/3);
            eq->phase = 0;
            emitted += 2;
        }
    }
    return emitted;
}
