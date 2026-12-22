package org.micro23.micropandora.tv32;

/** UI-thread watchdog for the private secure SurfaceView handoff. */
final class DirectPresentDeadline {
  static final long WARMUP_MS = 5000, STALL_MS = 3000;
  static final int OK = 0, NO_READY_FRAME = 1, FRAMES_STALLED = 2;

  private DirectPresentDeadline() {}

  static int check(long now, long transition, long expected, long heartbeat, boolean active) {
    if (!active) return now - transition >= WARMUP_MS ? NO_READY_FRAME : OK;
    // No frames are expected during an intentional pause. Restart the grace
    // period when playback resumes rather than judging its old heartbeat.
    if (expected < 0) return OK;
    return now - Math.max(expected, heartbeat) >= STALL_MS ? FRAMES_STALLED : OK;
  }

  static boolean resolvedSize(int surfaceWidth, int surfaceHeight, int bitmapWidth, int bitmapHeight) {
    return surfaceWidth > 0 && surfaceHeight > 0
        && surfaceWidth == bitmapWidth && surfaceHeight == bitmapHeight;
  }
}
