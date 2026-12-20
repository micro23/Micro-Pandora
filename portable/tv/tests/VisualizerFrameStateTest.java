package org.micro23.micropandora.tv32;

import java.util.function.Consumer;

public final class VisualizerFrameStateTest {
  private static void check(boolean ok, String reason) {
    if (!ok) throw new AssertionError(reason);
  }

  private static void redrawAfter(String label, Consumer<VisualizerFrameState> change) {
    VisualizerFrameState prior = new VisualizerFrameState();
    VisualizerFrameState current = new VisualizerFrameState();
    prior.mode = current.mode = 2;
    change.accept(current);
    check(current.needsRedraw(prior, false), label);
  }

  public static void main(String[] args) {
    VisualizerFrameState current = new VisualizerFrameState(), prior = new VisualizerFrameState();
    prior.mode = current.mode = 2;
    check(current.needsRedraw(null, false), "draw first frame");
    check(!current.needsRedraw(prior, false), "no redraw when paused and unchanged");
    check(current.needsRedraw(prior, true), "complete in-progress buffer resize while paused");
    redrawAfter("fullscreen can change with otherwise identical geometry", f -> f.full = true);
    redrawAfter("top changed", f -> f.top = 18);
    redrawAfter("right changed", f -> f.right = 960);
    redrawAfter("center changed", f -> f.center = 480);
    redrawAfter("protected content width changed", f -> f.safe = 240);
    redrawAfter("new playing frame", f -> f.playing = true);
    prior.playing = true;
    check(current.needsRedraw(prior, false), "draw first paused frame");
    current.mode = 7;
    check(current.needsRedraw(prior, false), "clear stale GLES scene when turned off");
    prior.mode = 7;
    check(!current.needsRedraw(prior, true), "no redundant swaps in Canvas-only mode");
    System.out.println("TV visualizer redraws correctly for paused layout and buffer changes");
  }
}
