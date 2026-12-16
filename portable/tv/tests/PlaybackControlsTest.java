package org.micro23.micropandora.tv32;

public final class PlaybackControlsTest {
  static void check(boolean condition) {
    if (!condition) throw new AssertionError();
  }

  public static void main(String[] args) {
    PlaybackControls button = PlaybackControls.move(2, -1);
    check(button == PlaybackControls.TIRED && button.command.equals("snooze"));
    button = PlaybackControls.move(button.ordinal(), -1);
    check(button == PlaybackControls.DOWN && button.command.equals("rate") && button.rating.equals("DOWN"));
    check(PlaybackControls.move(button.ordinal(), -1) == null);
    button = PlaybackControls.move(2, 1);
    check(button == PlaybackControls.SKIP);
    button = PlaybackControls.move(button.ordinal(), 1);
    check(button == PlaybackControls.UP && button.command.equals("rate") && button.rating.equals("UP"));
    check(PlaybackControls.move(5, 1) == PlaybackControls.FULL_SCREEN);
  }
}
