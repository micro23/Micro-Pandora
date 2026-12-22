package org.micro23.micropandora.tv32;

import java.util.Random;

final class Shuffle {
  static final int RANDOM_SELECTION = 8;
  private final Random source = new Random();
  private final int[] bag = new int[7];
  private int size, current;
  private long last, elapsed;
  boolean random;

  int choose(int id) {
    random = id == RANDOM_SELECTION;
    size = 0;
    elapsed = last = 0;
    if (random) advance();
    else current = id;
    return current;
  }

  // Random is a selection, independent of which effect it currently displays.
  // Leave Off in the menu so cycling never blanks the full-screen player.
  int nextSelection() {
    if (random || current >= bag.length) return 0;
    return current == bag.length - 1 ? RANDOM_SELECTION : current + 1;
  }

  void advance() {
    if (size == 0) {
      for (int i = 0; i < 7; i++) bag[i] = i;
      size = 7;
    }
    int k = source.nextInt(size);
    if (size > 1 && bag[k] == current) k = (k + 1 + source.nextInt(size - 1)) % size;
    current = bag[k];
    bag[k] = bag[--size];
  }

  int tick(long now, boolean playing) {
    if (random && playing) {
      if (last != 0) elapsed += Math.max(0, Math.min(500, now - last));
      last = now;
      if (elapsed >= 30000) {
        advance();
        elapsed -= 30000;
      }
    } else last = 0;
    return current;
  }
}
