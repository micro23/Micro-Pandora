package org.micro23.micropandora.tv32;

import java.util.Arrays;

/** Fixed-size render diagnostics. Contains timing/cadence only, never playback data. */
final class VisualizerPipelineStats {
  private long startNs, firstProduced, firstConsumed, firstDistinct;
  private int intervals;
  private final int[] submitToPaint = new int[201], draw = new int[201], swap = new int[201];

  void clear() {
    if (intervals != 0) {
      Arrays.fill(submitToPaint, 0);
      Arrays.fill(draw, 0);
      Arrays.fill(swap, 0);
    }
    startNs = 0;
    intervals = 0;
  }

  private static int bucket(long ns) {
    return (int)Math.min(200L, Math.max(0L, ns / 1_000_000L));
  }

  private double percentile95(int[] buckets) {
    int target = (intervals * 95 + 99) / 100;
    for (int i = 0; i < buckets.length; i++) {
      target -= buckets[i];
      if (target <= 0) return i;
    }
    return 200;
  }

  static final class Window {
    final double producerHz, textureHz, distinctTextureHz, delivery95, drawCpu95, swapCpu95;
    Window(double producerHz, double textureHz, double distinctTextureHz, double delivery95,
        double drawCpu95, double swapCpu95) {
      this.producerHz = producerHz;
      this.textureHz = textureHz;
      this.distinctTextureHz = distinctTextureHz;
      this.delivery95 = delivery95;
      this.drawCpu95 = drawCpu95;
      this.swapCpu95 = swapCpu95;
    }
  }

  Window record(long produced, long consumed, long distinct, long submitted, long paintStart,
      long paintEnd, long swapEnd) {
    if (startNs == 0) {
      startNs = swapEnd;
      firstProduced = produced;
      firstConsumed = consumed;
      firstDistinct = distinct;
      return null;
    }
    intervals++;
    submitToPaint[bucket(paintStart - submitted)]++;
    draw[bucket(paintEnd - paintStart)]++;
    swap[bucket(swapEnd - paintEnd)]++;
    long nanos = swapEnd - startNs;
    if (nanos < 3_000_000_000L) return null;
    double seconds = nanos * 1e-9;
    Window result = new Window((produced - firstProduced) / seconds,
        (consumed - firstConsumed) / seconds, (distinct - firstDistinct) / seconds,
        percentile95(submitToPaint), percentile95(draw),
        percentile95(swap));
    clear();
    return result;
  }
}
