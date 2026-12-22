package org.micro23.micropandora.tv32;

import java.util.*;

public class AudioTest {
  public static void main(String[] args) {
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
