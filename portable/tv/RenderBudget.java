package org.micro23.micropandora.tv32;

/** Per-effect render budget. Never reduce the Android UI or album art resolution. */
final class RenderBudget {
  private final int[] widths = {
    640, 640, 640, 640, 640, 640, 960, 640,
    640, 640, 640, 640, 448, 640, 960, 640
  };
  private int active = -1, swaps;
  private long start, last;

  int width(int mode, boolean full, boolean playing, long ms) {
    int key = mode + (full ? 8 : 0);
    // Ignore startup, pauses, shader compilation and transitions. Keep the result
    // for this effect until the surface is recreated to avoid repeated resizing.
    if (!playing || active != key || ms - last > 1000) {
      active = key;
      start = ms + 650;
      swaps = 0;
    } else if (ms >= start) {
      swaps++;
      if (ms - start >= 1800) {
        if (1000L * swaps < 24 * (ms - start) && widths[key] > 384) {
          widths[key] = widths[key] > 640 ? 640 : widths[key] > 480 ? 480 : 384;
        }
        swaps = 0;
        start = ms;
      }
    }
    last = ms;
    return widths[key];
  }
}
