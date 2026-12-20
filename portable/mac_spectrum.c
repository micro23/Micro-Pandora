#include "apple_spectrum.h"
#include <stdlib.h>
#include <string.h>

typedef struct {
    MPSpectrumPlan plan;
    float samples[MPWindow * 2];
} MacSpectrum;

// Match the QAudioBufferOutput stereo Int16 tap. Refuse mismatched buffer
// sizes at creation so an older native bridge falls back to Python safely.
MacSpectrum *createMacSpectrum(int rate, int window, int bands) {
    if (window != MPWindow || bands != MPSpectrumBands) return NULL;
    MacSpectrum *analyzer = calloc(1, sizeof(*analyzer));
    if (analyzer && !MPCreateSpectrumPlan(&analyzer->plan, rate)) {
        free(analyzer);
        return NULL;
    }
    return analyzer;
}

void analyzeMacSpectrum(MacSpectrum *analyzer, const int16_t *hop, uint8_t *bars) {
    // Each half-window contains MPWindow interleaved samples.
    float *next = analyzer->samples + MPWindow;
    memcpy(analyzer->samples, next, sizeof(float) * MPWindow);
    vDSP_vflt16(hop, 1, next, 1, MPWindow);
    const float scale = 1.0f / 32768;
    vDSP_vsmul(next, 1, &scale, next, 1, MPWindow);
    MPAnalyzeSpectrum(&analyzer->plan, analyzer->samples, 2, bars);
}

void destroyMacSpectrum(MacSpectrum *analyzer) {
    MPDestroySpectrumPlan(&analyzer->plan);
    free(analyzer);
}
