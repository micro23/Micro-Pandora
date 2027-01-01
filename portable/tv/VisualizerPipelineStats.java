package org.micro23.micropandora.tv32;

import java.util.Arrays;

/** Fixed-size render diagnostics. Contains timing/cadence only, never playback data. */
final class VisualizerPipelineStats {
  // SurfaceView has no TextureView callbacks. Count draw intervals only
  // while the same presentation is playing on the same surface.
  static final class DirectRate {
    private long start;
    private int intervals = -1, mode;
    private boolean lyrics;

    void clear() { intervals = -1; }

    double record(long now, boolean playing, int effect, boolean withLyrics) {
      if (!playing) {
        clear();
        return 0;
      }
      if (intervals < 0 || mode != effect || lyrics != withLyrics) {
        start = now;
        mode = effect;
        lyrics = withLyrics;
        intervals = 0;
        return 0;
      }
      intervals++;
      if (now - start < 3_000_000_000L) return 0;
      double hz = intervals * 1e9 / (now - start);
      intervals = 0;
      start = now;
      return hz;
    }
  }

  // Keep the same label object across frames. The per-frame path only
  // selects static strings, including when Prism falls back to one pass.
  static final class Layout {
    private String effect = "", area = "", renderer = "", swap = "", label = "";

    String describe(VisualizerFrameState f, boolean fallback, boolean immediate) {
      String nextEffect = f.mode == 2 ? OrbitComparison.label(f.orbitVariant)
          : f.mode == 6 ? "Prism" : "Nebula";
      String nextArea = f.full ? (f.bottom < 400 ? "full-lyrics" : "full")
          : f.left > 30 ? (f.bottom < 450 ? "drawer-lyrics" : "drawer")
          : (f.bottom < 450 ? "panel-lyrics" : "panel");
      String nextRenderer = !fallback ? "" : f.mode == 6 ? " (single pass)" : " (fallback)";
      String nextSwap = immediate ? " (immediate swap)" : f.immediate ? " (immediate unsupported)" : "";
      if (!effect.equals(nextEffect) || !area.equals(nextArea)
          || !renderer.equals(nextRenderer) || !swap.equals(nextSwap)) {
        effect = nextEffect;
        area = nextArea;
        renderer = nextRenderer;
        swap = nextSwap;
        label = effect + " " + area + renderer + swap;
      }
      return label;
    }
  }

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
    final double renderHz, producerHz, textureHz, distinctTextureHz, delivery95, drawCpu95, swapCpu95;
    Window(double renderHz, double producerHz, double textureHz, double distinctTextureHz, double delivery95,
        double drawCpu95, double swapCpu95) {
      this.renderHz = renderHz;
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
    Window result = new Window(intervals / seconds, (produced - firstProduced) / seconds,
        (consumed - firstConsumed) / seconds, (distinct - firstDistinct) / seconds,
        percentile95(submitToPaint), percentile95(draw),
        percentile95(swap));
    clear();
    return result;
  }
}
