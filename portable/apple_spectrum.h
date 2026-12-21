// Shared analysis only. No filters or conversions touch the playback stream.
#pragma once
#include <Accelerate/Accelerate.h>
#include <math.h>
#include <stdint.h>
#include <stdbool.h>

enum { MPLogWindow = 11, MPWindow = 1 << MPLogWindow, MPSpectrumBands = 56 };

typedef struct {
    FFTSetup fft;
    float hann[MPWindow];
    int first[MPSpectrumBands], end[MPSpectrumBands];
} MPSpectrumPlan;

// Keep the 30 Hz–14 kHz ranges in sync with helpers/spectrum-feed. Allocate
// once per decoder format, including when a phone track changes sample rate.
static inline bool MPCreateSpectrumPlan(MPSpectrumPlan *plan, double rate) {
    if (!isfinite(rate) || rate < 1) return false;
    plan->fft = vDSP_create_fftsetup(MPLogWindow, kFFTRadix2);
    if (!plan->fft) return false;
    vDSP_hann_window(plan->hann, MPWindow, vDSP_HANN_DENORM);
    double low = 30;
    for (int band = 0; band < MPSpectrumBands; ++band) {
        double high = 30 * pow(14000.0 / 30, (band + 1.0) / MPSpectrumBands);
        int first = (int)ceil(low * MPWindow / rate);
        int end = (int)ceil(high * MPWindow / rate);
        if (first == end) {
            first = (int)round(sqrt(low * high) * MPWindow / rate);
            end = first + 1;
        }
        plan->first[band] = first < 1 ? 1 : first;
        plan->end[band] = end > MPWindow / 2 ? MPWindow / 2 : end;
        low = high;
    }
    return true;
}

static inline void MPDestroySpectrumPlan(MPSpectrumPlan *plan) {
    if (plan->fft) vDSP_destroy_fftsetup(plan->fft);
    plan->fft = NULL;
}

static inline void MPAnalyzeSpectrum(const MPSpectrumPlan *plan, const float *samples,
                                     int channels, uint8_t *bars) {
    // Left and right as a single complex FFT. Reading both frequency
    // directions preserves anti-phase stereo that a mono mix would cancel.
    float real[MPWindow], imag[MPWindow], power[MPWindow];
    DSPSplitComplex split = {real, imag};
    vDSP_vmul(samples, channels, plan->hann, 1, real, 1, MPWindow);
    vDSP_vmul(samples + channels - 1, channels, plan->hann, 1, imag, 1, MPWindow);
    vDSP_fft_zip(plan->fft, &split, 1, MPLogWindow, FFT_FORWARD);
    vDSP_zvmags(&split, 1, power, 1, MPWindow);
    for (int band = 0; band < MPSpectrumBands; ++band) {
        float peak = 0;
        for (int k = plan->first[band]; k < plan->end[band]; ++k)
            peak = fmaxf(peak, fmaxf(power[k], power[MPWindow - k]));
        bars[band] = (uint8_t)lroundf(100 * fminf(1, cbrtf(sqrtf(peak) * (4.0 / (MPWindow * M_SQRT2)))));
    }
}
