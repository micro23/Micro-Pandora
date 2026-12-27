package org.micro23.micropandora.tv32;

import java.util.*;

public class AudioTest {
  public static void main(String[] args) {
    Stereo.Window buffer = new Stereo.Window(0);
    for (int i = 0; i < Stereo.FPS * 60 * 60; i++) {
      buffer.advance(i * Stereo.Window.STEP);
      if (buffer.full()) throw new AssertionError("decoder blocked at " + i);
      float[] row = {(float) i};
      buffer.append(row);
      if (buffer.get(i * Stereo.Window.STEP) != row
          || buffer.get((i+1) * Stereo.Window.STEP) != null
          || i >= Stereo.Window.CAPACITY && buffer.get((i - Stereo.Window.CAPACITY) * Stereo.Window.STEP) != null)
        throw new AssertionError("analysis window mismatch at " + i);
    }
    int resume = 32 * 60 * 1000;
    buffer.advance(resume);
    buffer.start(resume * 1000L);
    if (buffer.get(resume) != null) throw new AssertionError("old analysis after seeking");
    for (int i = 0; i < Stereo.Window.AHEAD; i++) buffer.append(new float[]{i});
    if (!buffer.full() || buffer.get(resume)[0] != 0 || buffer.get(resume-25) != null)
      throw new AssertionError("pause must bound the lookahead");
    buffer.advance(resume + 25);
    if (buffer.full()) throw new AssertionError("resume should allow more frames");
    Stereo fft = new Stereo();
    for (float x : fft.transform(44100)) if (x != 0) throw new AssertionError("Silence");
    for (int rate : new int[] {32000, 44100, 48000})
      for (int hz : new int[] {80, 440, 8800}) {
        for (int i = 0; i < 2048; i++) {
          float v = (float) (.95 * Math.sin(2 * Math.PI * i * hz / rate));
          fft.add(v, -v);
        }
        float[] bins = fft.transform(rate);
        int max = 0;
        for (int i = 1; i < bins.length; i++) if (bins[i] > bins[max]) max = i;
        double expected = 56 * Math.log(hz / 30.) / Math.log(14000. / 30.);
        if (bins[max] < .8 || Math.abs(max - expected) > 3)
          throw new AssertionError("Stereo peak " + hz);
      }
    Shuffle shuffle = new Shuffle();
    int freshEffect = shuffle.choose(Shuffle.RANDOM_SELECTION);
    if (!shuffle.random || freshEffect < 0 || freshEffect >= 7)
      throw new AssertionError("A fresh player must start in Random with a visible effect");
    for (int saved : new int[] {0, 2, 7}) {
      if (shuffle.choose(saved) != saved || shuffle.random)
        throw new AssertionError("A stored effect, including Off, must remain selected");
    }
    shuffle.choose(0);
    for (int expected : new int[] {1, 2, 3, 4, 5, 6, 8, 0}) {
      int next = shuffle.nextSelection();
      if (next != expected) throw new AssertionError("Right should select " + expected);
      int visible = shuffle.choose(next);
      if (visible < 0 || visible >= 7 || shuffle.random != (expected == 8))
        throw new AssertionError("Invalid full-screen effect");
    }
    long now = 1;
    shuffle.choose(8);
    int prev = -1;
    for (int i = 0; i < 10; i++) {
      Set<Integer> used = new HashSet<>();
      for (int k = 0; k < 7; k++) {
        int mode = shuffle.tick(now, true);
        if (shuffle.nextSelection() != 0)
          throw new AssertionError("Right should leave Random for Spectrum");
        if (mode == prev || mode >= 7 || !used.add(mode)) throw new AssertionError("Rotation");
        prev = mode;
        for (int j = 0; j < 60; j++) {
          now += 500;
          shuffle.tick(now, true);
        }
      }
    }
    System.out.println("Stereo peaks, silence and ten shuffle cycles passed");
  }
}
