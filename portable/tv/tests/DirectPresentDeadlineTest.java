package org.micro23.micropandora.tv32;

final class DirectPresentDeadlineTest {
  static void need(boolean condition, String message) {
    if (!condition) throw new AssertionError(message);
  }

  public static void main(String[] args) {
    need(DirectPresentDeadline.check(5999, 1000, 1000, 0, false) == DirectPresentDeadline.OK,
        "shader compile gets the full warmup window while the standard path remains visible");
    need(DirectPresentDeadline.check(6000, 1000, 1000, 0, false) == DirectPresentDeadline.NO_READY_FRAME,
        "new surface that never presents falls back");
    need(DirectPresentDeadline.check(9000, 1000, 1000, 6000, true) == DirectPresentDeadline.FRAMES_STALLED,
        "already-visible layer falls back if its render heartbeat stops");
    need(DirectPresentDeadline.check(20_000, 1000, -1, 6000, true) == DirectPresentDeadline.OK,
        "intentional pause cannot trigger a stall");
    need(DirectPresentDeadline.check(22_999, 1000, 20_000, 6000, true) == DirectPresentDeadline.OK,
        "resume gives its own grace period");
    need(DirectPresentDeadline.check(26_000, 1000, 20_000, 24_000, true) == DirectPresentDeadline.OK,
        "render heartbeat extends the deadline");
    need(DirectPresentDeadline.check(19_999, 15_000, 1000, 6000, false) == DirectPresentDeadline.OK,
        "size or EGL context handoff creates a fresh warmup window");
    need(DirectPresentDeadline.resolvedSize(1920,1080,1920,1080)
        && !DirectPresentDeadline.resolvedSize(1920,1080,1280,720)
        && !DirectPresentDeadline.resolvedSize(0,0,0,0),
        "ready handoff requires valid backdrop dimensions of the current SurfaceView");
    System.out.println("Direct presentation watchdog passed: startup, live stall, pause/resume, resize and exact artwork geometry");
  }
}
