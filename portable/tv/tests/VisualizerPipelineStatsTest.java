package org.micro23.micropandora.tv32;

public class VisualizerPipelineStatsTest {
  public static void main(String[] args) {
    VisualizerPipelineStats profile = new VisualizerPipelineStats();
    long began = 12_000_000_000L;
    VisualizerPipelineStats.Window w = null;
    for (int i = 0; i <= 60; i++) {
      long end = began + 50_000_000L * i;
      w = profile.record(i * 3, i, i/2, end - 53_000_000L, end - 42_000_000L,
          end - 33_000_000L, end);
      if (i < 60 && w != null) throw new AssertionError("incomplete window");
    }
    if (w == null || w.producerHz != 60 || w.textureHz != 20 || w.delivery95 != 11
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
