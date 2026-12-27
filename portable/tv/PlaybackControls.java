package org.micro23.micropandora.tv32;

/** Playback row in display order. Stations is one step left of the first button. */
enum PlaybackControls {
  DOWN("Thumbs down", "rate", "DOWN"),
  TIRED("Snooze", "snooze", ""),
  PLAY("", "", ""),
  SKIP("Skip forward", "", ""),
  UP("Thumbs up", "rate", "UP"),
  FULL_SCREEN("Select for full screen", "", "");

  final String label, command, rating;

  PlaybackControls(String label, String command, String rating) {
    this.label = label;
    this.command = command;
    this.rating = rating;
  }

  boolean enabled(boolean active, boolean canRate, boolean canSnooze, boolean canSkip) {
    if (this == FULL_SCREEN) return true;
    if (!active) return false;
    if (this == PLAY) return true;
    if (this == SKIP) return canSkip;
    if (this == TIRED) return canSnooze;
    return canRate;
  }

  static PlaybackControls move(int column, int direction) {
    return move(column, direction, false);
  }

  static PlaybackControls move(int column, int direction, boolean live) {
    // Live streams have no ratings, snooze or skip targets.
    if (live) return direction < 0 ? null : FULL_SCREEN;
    int next = column + direction;
    return next < 0 ? null : values()[Math.min(next, FULL_SCREEN.ordinal())];
  }
}
