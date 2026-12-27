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
    check(current.needsRedraw(prior), label);
  }

  public static void main(String[] args) {
    VisualizerFrameState current = new VisualizerFrameState(), prior = new VisualizerFrameState();
    prior.mode = current.mode = 2;
    check(current.needsRedraw(null), "draw first frame");
    check(!current.needsRedraw(prior), "no redraw when paused and unchanged");
    redrawAfter("new Orbit glow redraws even with a fixed background", f -> f.orbitGlow = 0xffff9933);
    prior.orbitGlow = 0xffff9933;
    check(current.needsRedraw(prior), "clear previous Orbit glow on missing cover");
    current.mode = prior.mode = 5;
    check(!current.needsRedraw(prior), "Orbit glow cannot wake a paused Nebula");
    current.mode = prior.mode = 2;
    prior.orbitGlow = 0;
    redrawAfter("presentation mode toggle redraws while paused", f -> f.immediate = true);
    redrawAfter("top changed", f -> f.top = 18);
    redrawAfter("right changed", f -> f.right = 960);
    redrawAfter("center changed", f -> f.center = 480);
    redrawAfter("protected content width changed", f -> f.safe = 240);
    redrawAfter("playing frames draw at the supplied native cadence", f -> f.playing = true);
    prior.playing = true;
    check(current.needsRedraw(prior), "draw first paused frame");
    current.mode = 7;
    check(current.needsRedraw(prior), "clear stale GLES scene when turned off");
    prior.mode = 7;
    check(!current.needsRedraw(prior), "unchanged Off stays idle");
    check(!VisualizerFrameState.needsClock(true, false, true, 2), "no animation clock on the station grid");
    check(!VisualizerFrameState.needsClock(false, true, true, 7), "no radio clock with Off");
    check(VisualizerFrameState.needsClock(false, false, true, 7), "music retains progress with Off");
    float[] a = new float[56], b = new float[56];
    VisualizerFrameState.ambient(a, 0);
    VisualizerFrameState.ambient(b, 500);
    for (int i = 0; i < 56; i++) check(a[i] >= 0 && a[i] <= 1 && b[i] != a[i], "ambient wave");
    for (int mode = 0; mode < 8; mode++) {
      check(VisualizerFrameState.displayMode(mode, false) == 7, "no track yet");
      for (boolean live : new boolean[]{true, false}) {
        check(!VisualizerFrameState.needsClock(false, live, false, mode), "pause");
        check(!VisualizerFrameState.needsClock(true, live, true, mode), "covered");
        check(VisualizerFrameState.needsClock(false, live, true, mode) == (!live || mode != 7), "visibility");
      }
      check(VisualizerFrameState.displayMode(mode, true) == mode, "restore selected effect " + mode);
      current.mode = mode;
      check(!current.redrawDeck(false, mode, 9000, true), "paused deck redraw " + mode);
      check(current.redrawDeck(false, (mode + 1) % 8, 0, false), "paused mode switch " + mode);
      check(current.redrawDeck(true, mode, 0, false) == (mode == 3),
          "only Starling animates the Canvas every frame");
      check(current.redrawDeck(true, mode, 65, true), "lyrics refresh " + mode);
      check(current.redrawDeck(true, mode, 160, false), "progress refresh " + mode);
    }
    System.out.println("Active TV frames draw without a cadence cap; paused layout and Off behave correctly");
  }
}
