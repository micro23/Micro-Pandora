package org.micro23.micropandora.tv32;

import java.lang.management.ManagementFactory;
import java.lang.management.ThreadMXBean;
import java.util.Random;

/** Host benchmark of the spectrum transform. No Android runtime, playback or microphone. */
public final class AudioBench {
  // Measure analysis CPU cost independently of scheduling stalls on a busy build host.
  private static final ThreadMXBean CPU = ManagementFactory.getThreadMXBean();
  private static final int BATCH = 96;
  private static volatile float[] sink;

  private static void silence(float[] bins) {
    for (float value : bins)
      if (value != 0) throw new AssertionError("Nonzero or nonfinite silent band");
  }

  private static void checkLevel(float[] bands, int band, double peak) {
    double scaled = (Math.cbrt(peak / Math.sqrt(524288.0)) - .02) / .98;
    double tilt = 1.25 + .45 * band / (Stereo.BINS - 1);
    double expected = scaled * tilt / (1 + (tilt - 1) * scaled);
    if (!(Math.abs(bands[band] - expected) < 1e-6))
      throw new AssertionError("Unexpected amplitude at band " + band);
  }

  private static void verify() {
    Stereo fft = new Stereo();
    silence(fft.transform(44100));
    // A right-only impulse at the last physical slot must survive the
    // silence check. Centre it in the Hann window for unit FFT magnitude.
    for (int n = 0; n < Stereo.N - 1; n++) fft.add(0, 0);
    fft.add(0, 1);
    for (int n = 0; n < Stereo.N / 2 - 1; n++) fft.add(0, 0);
    float[] impulse = fft.transform(44100);
    for (int i = 0; i < impulse.length; i++) checkLevel(impulse, i, 1);

    // A bin-centred quadrature tone falls entirely on one side of the packed
    // spectrum. Reverse the right channel to exercise the other side. The
    // Hann gain is 1/2 and the input magnitude is 1/2, so the peak is N/4.
    for (int rate : new int[] {32000, 44100, 48000, 96000}) {
      for (int sign : new int[] {-1, 1}) {
        int bin = 37;
        for (int n = 0; n < Stereo.N + 137; n++) {
          double phase = 2 * Math.PI * bin * n / Stereo.N;
          fft.add((float) (.5 * Math.cos(phase)), (float) (sign * .5 * Math.sin(phase)));
        }
        float[] bands = fft.transform(rate);
        int band = (int) Math.floor(Stereo.BINS * Math.log(bin * rate / (30.0 * Stereo.N))
            / Math.log(14000.0 / 30));
        checkLevel(bands, band, Stereo.N / 4.0);
        for (float value : bands)
          if (!(value >= 0 && value <= 1)) throw new AssertionError("Invalid band");
        for (int n = 0; n < Stereo.N; n++) fft.add(0, 0);
        silence(fft.transform(rate));
      }
    }
  }

  private static void measure(String name, int rate, boolean silent) {
    // Prepare eight different decoder ring offsets. Keep PCM generation,
    // rate table initialization and progress output outside the timed loop.
    Stereo[] inputs = new Stereo[8];
    Random noise = new Random(4517);
    for (int i = 0; i < inputs.length; i++) {
      Stereo fft = inputs[i] = new Stereo();
      for (int n = 0; n < Stereo.N + (i * rate / Stereo.FPS) % Stereo.N; n++) {
        double t = 2 * Math.PI * n / rate;
        float l = (float) (.48 * Math.sin(110 * t) + .17 * Math.cos(3400 * t));
        float r = (float) (.35 * Math.cos(870 * t) + .11 * Math.sin(8100 * t));
        fft.add(silent ? 0 : l + .03f * (noise.nextFloat() - .5f),
            silent ? 0 : r + .03f * (noise.nextFloat() - .5f));
      }
      sink = fft.transform(rate);
    }
    for (int batch = -16; batch < 21; batch++) {
      long start = CPU.getCurrentThreadCpuTime();
      for (int n = 0; n < BATCH; n++) sink = inputs[n % inputs.length].transform(rate);
      long elapsed = CPU.getCurrentThreadCpuTime() - start;
      if (elapsed < BATCH) throw new AssertionError("CPU timing unavailable");
      if (batch >= 0) System.out.println("sample audio " + name + " " + elapsed / BATCH);
    }
  }

  public static void main(String[] args) {
    if (!CPU.isCurrentThreadCpuTimeSupported())
      throw new UnsupportedOperationException("Requires current-thread CPU time");
    if (!CPU.isThreadCpuTimeEnabled()) CPU.setThreadCpuTimeEnabled(true);
    verify();
    measure("fft44100", 44100, false);
    measure("fft48000", 48000, false);
    measure("silence48000", 48000, true);
  }
}
