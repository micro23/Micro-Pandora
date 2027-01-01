package org.micro23.micropandora.tv32;

import static java.lang.Math.*;

/**
 * Same logarithmic spacing, Hann window, complex stereo packing and cube-root response as
 * helpers/spectrum-feed. Sample at the decoder's native rate.
 */
final class Stereo {
  static final int N = 2048, BINS = 56, FPS = 40;
  // The decoder can outrun playback by minutes. Retain only a short window.
  // Frames are immutable after publication: Envelope can keep the last one.
  static final class Window {
    static final int STEP = 1000 / FPS;
    static final int AHEAD = 8 * FPS, CAPACITY = AHEAD + 2 * FPS;
    private final float[][] rows = new float[CAPACITY][];
    private volatile int end;
    private int size;
    private volatile int cursor;

    Window(int positionMs) { advance(positionMs); }
    void advance(int positionMs) { cursor = Math.max(0, positionMs / STEP); }
    boolean full() { return end >= cursor + AHEAD; } // decoder thread only
    synchronized void start(long timestampUs) {
      end = (int)Math.max(0, timestampUs / (STEP * 1000L));
      size = 0;
    }
    synchronized void append(float[] row) {
      rows[end++ % CAPACITY] = row;
      if (size < CAPACITY) size++;
    }
    synchronized float[] get(int positionMs) {
      int frame = positionMs / STEP;
      return frame < end - size || frame >= end ? null : rows[frame % CAPACITY];
    }
  }
  final float[] left = new float[N], right = new float[N];
  final double[] re = new double[N], im = new double[N];
  // All decoders use the same window, bit reversal and twiddle factors.
  // Build the read-only tables once on the audio analysis thread.
  private static final int[] reversed = new int[N];
  private static final double[] window = new double[N],
      cosine = new double[N / 2],
      sine = new double[N / 2];
  final int[] start = new int[BINS], end = new int[BINS];
  int cursor, sampleRate;

  static {
    for (int i = 0; i < N; i++) {
      reversed[i] = Integer.reverse(i) >>> Integer.numberOfLeadingZeros(N - 1);
      window[i] = .5 - .5 * cos(2 * PI * i / N);
    }
    for (int i = 0; i < N / 2; i++) {
      cosine[i] = cos(2 * PI * i / N);
      sine[i] = -sin(2 * PI * i / N);
    }
  }

  void add(float l, float r) {
    left[cursor] = l;
    right[cursor] = r;
    cursor = (cursor + 1) & (N - 1);
  }

  float[] transform(int rate) {
    if (sampleRate != rate) {
      sampleRate = rate;
      for (int i = 0; i < BINS; i++) {
        double lo = 30 * pow(14000. / 30, i / 56.) * N / rate,
            hi = 30 * pow(14000. / 30, (i + 1) / 56.) * N / rate;
        int a = (int) ceil(lo), b = (int) ceil(hi);
        if (b == a) {
          a = (int) round(sqrt(lo * hi));
          b = a + 1;
        }
        start[i] = max(1, a);
        end[i] = min(N / 2, b);
      }
    }
    // Skip the transform on exact silence. Each published frame still owns its array.
    int sample = 0;
    while (sample < N && left[sample] == 0 && right[sample] == 0) sample++;
    if (sample == N) return new float[BINS];

    // Bit reversal pairs samples half a window apart. The
    // first FFT stage uses twiddle 1, so combine each pair as we load it.
    for (int j = 0; j < N; j += 2) {
      int i = reversed[j], k = (i + cursor) & (N - 1);
      int other = k ^ (N / 2); // Advance half a ring, wrapping at N.
      double l = window[i] * left[k], r = window[i] * right[k];
      double l2 = window[i + N / 2] * left[other], r2 = window[i + N / 2] * right[other];
      re[j] = l + l2;
      im[j] = r + r2;
      re[j + 1] = l - l2;
      im[j + 1] = r - r2;
    }
    for (int h = 2; h < N; h *= 2) {
      int step = N / (2 * h);
      for (int first = 0; first < N; first += 2 * h) {
        for (int i = first, t = 0; i < first + h; i++, t += step) {
          int j = i + h;
          double x = cosine[t], y = sine[t], a = x * re[j] - y * im[j], b = y * re[j] + x * im[j];
          re[j] = re[i] - a;
          im[j] = im[i] - b;
          re[i] += a;
          im[i] += b;
        }
      }
    }
    float[] values = new float[BINS];
    for (int i = 0; i < BINS; i++) {
      double peak = 0;
      for (int k = start[i]; k < end[i]; k++) {
        int j = N - k;
        peak = max(peak, max(re[k] * re[k] + im[k] * im[k], re[j] * re[j] + im[j] * im[j]));
      }
      double raw = cbrt(sqrt(peak / 524288.0)),
          tilt = 1.25 + .45 * i / 55,
          u = min(1, max(0, (raw - .02) / .98));
      values[i] = (float) (u * tilt / (1 + (tilt - 1) * u));
    }
    return values;
  }

  static float group(float[] x, int i, int n) {
    int a = i * x.length / n, b = (i + 1) * x.length / n;
    float sum = 0, peak = 0;
    for (int k = a; k < b; k++) {
      sum += x[k];
      peak = max(peak, x[k]);
    }
    return .35f * sum / (b - a) + .65f * peak;
  }
}
