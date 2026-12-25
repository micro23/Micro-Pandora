package org.micro23.micropandora.tv32;

import java.util.Arrays;
import java.util.Locale;
import java.util.Random;

/** Headless renderer checks. Android classes are only needed to resolve Field.Frame. */
public final class ContourBench {
  private static volatile float sink;

  static Field.Frame fixture() {
    Field.Frame f = new Field.Frame();
    f.playing = true;
    f.left = 14;
    f.right = 946;
    f.top = 46;
    f.bottom = 467;
    f.center = 480;
    f.space = 125;
    f.safe = 240;
    f.visualColors = AlbumPalette.DEFAULT;
    f.mid = .65f;
    f.high = .35f;
    f.flash = .55f;
    f.air = .17f;
    Random random = new Random(1234);
    f.history = new float[7][16];
    for (float[] h : f.history) for (int i = 0; i < 16; i++) h[i] = random.nextFloat();
    f.values = new float[32];
    f.peaks = new float[32];
    for (int i = 0; i < 32; i++) {
      f.values[i] = random.nextFloat();
      f.peaks[i] = Math.min(1, f.values[i] + .01f);
    }
    f.latest = f.history[0];
    return f;
  }

  static int verify(Contours c, int hash) {
    if (c.n < 18 || c.n % 6 != 0) throw new AssertionError("Incomplete triangle strip");
    for (int k = 0; k < c.n; k++) {
      float value = c.vertices[k];
      if (!Float.isFinite(value)) throw new AssertionError("Nonfinite vertex");
      int slot = k % 6;
      if (slot >= 2 && (value < 0 || value > 1 ||
          (slot < 5 && value > c.vertices[k + 5 - slot] + .00001f)))
        throw new AssertionError("Invalid premultiplied color");
      hash = hash * 31 + Float.floatToIntBits(value);
    }
    return hash;
  }

  public static void main(String[] args) {
    Field.Frame f = fixture();
    Contours c = new Contours();
    c.f = f;
    c.w = f.right - f.left;
    c.h = f.bottom - f.top;
    for (int mode : new int[] {0, 1, 4}) {
      double[] ticks = new double[7];
      int hash = 0;
      for (int j = -3; j < ticks.length; j++) {
        long t = System.nanoTime();
        for (int i = 0; i < 1500; i++) {
          f.position = i * 17;
          f.phase = i * .04f;
          f.age = (i % 64) / 64f;
          f.beat = f.age;
          c.n = 0;
          if (mode == 0) c.spectrum();
          else if (mode == 1) c.mirror();
          else c.echo();
          c.buffer.clear();
          c.buffer.put(c.vertices, 0, c.n);
          sink = c.buffer.get(i % c.n);
          if (j == -3 && i < 100) hash = verify(c, hash);
        }
        if (j >= 0) ticks[j] = (System.nanoTime() - t) / 1500000.;
      }
      // A paused envelope should retain the bar heights that match its peaks.
      int playing = verify(c, 0);
      f.playing = false;
      c.n = 0;
      if (mode == 0) c.spectrum();
      else if (mode == 1) c.mirror();
      else c.echo();
      if (verify(c, 0) != playing) throw new AssertionError("Paused geometry changed");
      f.playing = true;
      Arrays.sort(ticks);
      System.out.printf(Locale.ROOT, "%s %d vertices, hash %08x, median %.1f us/frame%n",
          mode == 0 ? "Spectrum" : mode == 1 ? "Mirror" : "Echo", c.n / 6, hash, ticks[3]);
    }
  }
}
