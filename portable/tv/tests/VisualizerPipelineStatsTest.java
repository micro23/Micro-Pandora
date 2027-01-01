package org.micro23.micropandora.tv32;

public class VisualizerPipelineStatsTest {
  private static void directWindows() {
    VisualizerPipelineStats.DirectRate rate = new VisualizerPipelineStats.DirectRate();
    long second = 1_000_000_000L;
    if (rate.record(0, true, 2, false) != 0
        || rate.record(second, true, 2, false) != 0
        || rate.record(2 * second, false, 2, false) != 0
        || rate.record(90 * second, true, 2, false) != 0)
      throw new AssertionError("pause time entered a direct-surface window");
    for (int i = 1; i <= 90; i++) {
      double hz = rate.record(90 * second + i * second / 30, true, 2, false);
      if (hz != (i == 90 ? 30 : 0)) throw new AssertionError("incorrect resumed cadence");
    }
    if (rate.record(97 * second, true, 5, false) != 0
        || rate.record(101 * second, true, 5, true) != 0)
      throw new AssertionError("effect or lyric layout changed mid-window");
    rate.clear();
    if (rate.record(110 * second, true, 5, true) != 0)
      throw new AssertionError("surface change did not reset measurements");
  }

  private static void labels() {
    VisualizerFrameState frame = new VisualizerFrameState();
    VisualizerPipelineStats.Layout label = new VisualizerPipelineStats.Layout();
    frame.mode = 6;
    frame.full = true;
    frame.bottom = 500;
    String name = label.describe(frame, false, false);
    if (!"Prism full".equals(name) || name != label.describe(frame, false, false)
        || !"Prism full (single pass)".equals(label.describe(frame, true, false)))
      throw new AssertionError("Prism renderer labels or label reuse");
    frame.full = false;
    frame.mode = 2;
    frame.left = 31;
    frame.bottom = 449;
    if (!"Orbit drawer-lyrics (fallback)".equals(label.describe(frame, true, false)))
      throw new AssertionError("Orbit fallback");
    frame.mode = 5;
    frame.left = 30;
    frame.bottom = 450;
    frame.immediate = true;
    if (!"Nebula panel (immediate swap)".equals(label.describe(frame, false, true))
        || !"Nebula panel (immediate unsupported)".equals(label.describe(frame, false, false)))
      throw new AssertionError("swap mode");
  }

  public static void main(String[] args) {
    directWindows();
    labels();
    VisualizerPipelineStats profile = new VisualizerPipelineStats();
    long began = 12_000_000_000L;
    VisualizerPipelineStats.Window w = null;
    for (int i = 0; i <= 60; i++) {
      long end = began + 50_000_000L * i;
      w = profile.record(i * 3, i, i/2, end - 53_000_000L, end - 42_000_000L,
          end - 33_000_000L, end);
      if (i < 60 && w != null) throw new AssertionError("incomplete window");
    }
    if (w == null || w.renderHz != 20 || w.producerHz != 60 || w.textureHz != 20 || w.delivery95 != 11
        || w.distinctTextureHz != 10 || w.drawCpu95 != 9 || w.swapCpu95 != 33)
      throw new AssertionError("60 Hz input and 20 Hz output with 33 ms swap");
    if (profile.record(600, 400, 300, began, began, began, began) != null)
      throw new AssertionError("new windows start empty");
    profile.clear();
    if (profile.record(700, 700, 400, began, began, began, began + 50_000_000_000L) != null)
      throw new AssertionError("pausing discards a partial window");
    System.out.println("Visualizer pipeline split validates cadence, phase percentiles and pause reset");
  }
}
