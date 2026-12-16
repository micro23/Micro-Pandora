package org.micro23.micropandora.tv32;

/** Playback row in display order. Stations is one step left of the first button. */
enum PlaybackControls {
  DOWN("Thumbs down", "rate", "DOWN"),
  TIRED("Tired of this song", "snooze", ""),
  PLAY("", "", ""),
  SKIP("Skip", "", ""),
  UP("Thumbs up", "rate", "UP"),
  FULL_SCREEN("Select for full-screen visualizers", "", "");

  final String label, command, rating;

  PlaybackControls(String label, String command, String rating) {
    this.label = label;
    this.command = command;
    this.rating = rating;
  }

  static PlaybackControls move(int column, int direction) {
    int next = column + direction;
    return next < 0 ? null : values()[Math.min(next, FULL_SCREEN.ordinal())];
  }
}
