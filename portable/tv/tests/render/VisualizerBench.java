package org.micro23.micropandora.tv32;

import java.lang.management.ManagementFactory;
import java.lang.management.ThreadMXBean;

/** Host benchmark for tvcheck. Measures geometry and buffer copies, excluding GPU and display. */
public final class VisualizerBench {
  private static final int FRAMES = 96, WARMUP = 10, SAMPLES = 21;
  private static volatile float sink;

  // Prepare a repeatable mix of panel and fullscreen frames outside the timed path.
  private static Field.Frame[] sequence() {
    Field.Frame[] frames = new Field.Frame[FRAMES];
    for (int i = 0; i < FRAMES; i++) {
      Field.Frame f = frames[i] = ContourBench.fixture();
      if (i >= FRAMES / 2) {
        f.full = true;
        f.left = f.top = 2;
        f.right = 958;
        f.bottom = 454;
        f.space = 452;
        f.safe = 0;
      }
      f.position = i * 17;
      f.phase = i * .067f;
      f.age = (i % 32) / 32f;
      f.beat = 1 - f.age;
      f.energy = .25f + .6f * f.beat;
      f.bass = f.beat;
      f.high = .4f + .34f * (float) Math.sin(f.phase * 3);
      for (int j = 0; j < f.values.length; j++) {
        f.values[j] *= f.energy;
        f.peaks[j] = Math.min(1, f.values[j] + .12f * f.age);
      }
      for (float[] row : f.history)
        for (int j = 0; j < row.length; j++) row[j] *= f.energy;
    }
    return frames;
  }

  private static void build(Contours c, Field.Frame f, int mode) {
    c.f = f;
    c.w = f.right - f.left;
    c.h = f.bottom - f.top;
    c.n = 0;
    f.mode = mode;
    if (mode == 0) c.spectrum();
    else if (mode == 1) c.mirror();
    else c.echo();
    c.buffer.clear();
    c.buffer.put(c.vertices, 0, c.n);
  }

  public static void main(String[] args) {
    ThreadMXBean clock = ManagementFactory.getThreadMXBean();
    if (!clock.isCurrentThreadCpuTimeSupported())
      throw new IllegalStateException("Current thread CPU timing unavailable");
    if (!clock.isThreadCpuTimeEnabled()) clock.setThreadCpuTimeEnabled(true);
    Field.Frame[] frames = sequence();
    Contours c = new Contours();
    int[] modes = {0, 1, 4};
    String[] names = {"spectrum", "mirror", "echo"};
    for (int k = 0; k < modes.length; k++) {
      int hash = 0;
      for (Field.Frame f : frames) {
        build(c, f, modes[k]);
        hash = ContourBench.verify(c, hash);
      }
      System.err.printf("%s geometry %08x%n", names[k], hash);
    }
    for (int round = -WARMUP; round < SAMPLES; round++) {
      for (int k = 0; k < modes.length; k++) {
        long start = clock.getCurrentThreadCpuTime();
        for (int i = 0; i < frames.length; i++) {
          build(c, frames[i], modes[k]);
          sink = c.buffer.get(i);
        }
        long ns = (clock.getCurrentThreadCpuTime() - start) / frames.length;
        if (ns <= 0) throw new IllegalStateException("Invalid CPU time");
        if (round >= 0) System.out.println("sample visual " + names[k] + " " + ns);
      }
    }
  }
}
