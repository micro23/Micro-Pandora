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

  private static int mirror(Contours c) {
    c.n = 0;
    c.mirror();
    int hash = verify(c, 0);
    if (c.n / 6 > 12600) throw new AssertionError("Mirror exceeded its vertex budget");
    // Two degenerate vertices connect the symmetrical strips.
    float twice = 2 * c.f.bottom - c.f.space, reach = 0;
    int half = (c.n - 12) / 2;
    for (int i = 0; i < half; i += 6) {
      int j = half + 12 + i;
      if (c.vertices[i] != c.vertices[j]
          || Math.abs(c.vertices[i+1] + c.vertices[j+1] - twice) > .0001f)
        throw new AssertionError("Mirror geometry split");
      for (int k = 2; k < 6; k++)
        if (c.vertices[i+k] != c.vertices[j+k]) throw new AssertionError("Mirror tint split");
      if (c.vertices[i+5] > .5f)
        reach = Math.max(reach, Math.abs(c.vertices[i+1] - c.vertices[j+1]));
    }
    if (reach < .12f * c.f.space || reach > c.f.space)
      throw new AssertionError("Crest collapsed or escaped its lane");
    return hash;
  }

  private static void mirrorChecks() {
    Field.Frame f = fixture();
    f.mode = 1;
    Contours c = new Contours();
    c.f = f;
    c.h = f.bottom - f.top;
    for (float space : new float[] {37, 89, 125, c.h}) {
      f.full = space == c.h;
      f.space = space;
      f.left = space == 89 ? 347 : 14;
      c.w = f.right - f.left;
      for (int i = 0; i < 32; i++) {
        f.phase = i * .43f;
        Arrays.fill(f.latest, 0);
        f.bass = f.mid = f.high = f.vocal = f.energy = 0;
        int quiet = mirror(c);
        f.bass = 1;
        int bass = mirror(c);
        f.mid = f.vocal = 1;
        int mid = mirror(c);
        f.high = 1;
        int high = mirror(c);
        Arrays.fill(f.latest, 1);
        if (quiet == bass || bass == mid || mid == high || high == mirror(c))
          throw new AssertionError("Mirror stopped reacting to a band");
      }
    }
    System.out.println("Mirror geometry, color, band response and lyric clearance passed");
  }

  // Exercise every full-screen ornament, including all 32 detached caps,
  // at several travel phases. An underestimated vertex pool will fail here.
  private static void fullScreen() {
    Field.Frame f = fixture();
    f.full = true;
    f.left = f.top = 2;
    f.right = 958;
    f.bottom = 454;
    f.space = 452;
    f.safe = 0;
    f.mid = f.high = f.flash = f.air = f.vocal = f.voice = 1;
    Arrays.fill(f.peaks, 1);
    for (float[] row : f.history) Arrays.fill(row, 1);
    Contours c = new Contours();
    c.f = f;
    c.w = f.right - f.left;
    c.h = f.bottom - f.top;
    int largest = 0;
    for (float level : new float[] {0, .86f, 1, -1}) {
      for (int k = 0; k < f.values.length; k++)
        f.values[k] = level >= 0 ? level : (k % 2 == 0 ? .3f : .86f);
      for (int i = 0; i < 95; i++) {
        f.position = i;
        f.phase = i * .09f;
        f.age = i / 95f;
        f.beat = 1;
        for (int mode : new int[] {0, 1, 4}) {
          c.n = 0;
          f.mode = mode;
          if (mode == 0) c.spectrum();
          else if (mode == 1) c.mirror();
          else c.echo();
          verify(c, 0);
          largest = Math.max(largest, c.n / 6);
        }
      }
    }
    System.out.println("Full-screen contour checks passed, up to " + largest + " vertices");
  }

  public static void main(String[] args) {
    mirrorChecks();
    fullScreen();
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
