package org.micro23.micropandora.tv32;

/** Per-effect render budget. Never reduce the Android UI or album art resolution. */
final class RenderBudget {
  private final int[] widths = {
    1920, 1920, 1280, 0, 1920, 1280, 1920, 0,
    1920, 1920, 1280, 0, 1920, 1024, 1920, 0
  };
  private int active = -1, swaps;
  private long start, last;

  int width(int mode, boolean full, boolean playing, long ms) {
    int key = mode + (full ? 8 : 0);
    // Ignore startup, pauses, shader compilation and transitions. Keep the result
    // for this effect until the surface is recreated to avoid repeated resizing.
    if (mode == 3 || mode == 7) return 0;
    if (!playing || active != key || ms - last > 1000) {
      active = key;
      start = ms + 650;
      swaps = 0;
    } else if (ms >= start) {
      swaps++;
      if (ms - start >= 1800) {
        int minimum = mode == 2 || mode == 5 ? 1024 : 1440;
        if (1000L * swaps < 24 * (ms - start) && widths[key] > minimum) {
          widths[key] = widths[key] > 1440 ? 1440 : widths[key] > 1280 ? 1280 : 1024;
        }
        swaps = 0;
        start = ms;
      }
    }
    last = ms;
    return widths[key];
  }
}
