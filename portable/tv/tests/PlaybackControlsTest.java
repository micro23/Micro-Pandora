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
    check(!PlaybackControls.DOWN.enabled(false, true, true, true));
    check(PlaybackControls.DOWN.enabled(true, true, false, false));
    check(!PlaybackControls.TIRED.enabled(true, true, false, false));
    check(PlaybackControls.TIRED.enabled(true, false, true, false));
    check(!PlaybackControls.UP.enabled(true, false, true, false));
    check(PlaybackControls.PLAY.enabled(true, false, false, false));
    check(!PlaybackControls.SKIP.enabled(true, true, true, false));
    check(PlaybackControls.SKIP.enabled(true, false, false, true));
    check(PlaybackControls.move(5, 1) == PlaybackControls.FULL_SCREEN);
    // The only live transport target is Play. Skip the hidden buttons in
    // both directions, even on the first frame of a station change.
    for (int i = 0; i < 5; i++) {
      check(PlaybackControls.move(i, -1, true) == null);
      check(PlaybackControls.move(i, 1, true) == PlaybackControls.FULL_SCREEN);
      check(PlaybackControls.move(i, -1, false) == PlaybackControls.move(i, -1));
    }
    check(HeaderControls.move(HeaderControls.FULL_SCREEN.ordinal(), 1, true) == HeaderControls.SETTINGS);
    check(HeaderControls.move(HeaderControls.SETTINGS.ordinal(), -1, true) == HeaderControls.FULL_SCREEN);
    check(HeaderControls.move(HeaderControls.VISUALIZER.ordinal(), 1, false) == HeaderControls.LYRICS);
    check(HeaderControls.playerFocus(true) == HeaderControls.FULL_SCREEN.ordinal());
    check(HeaderControls.playerFocus(false) == HeaderControls.VISUALIZER.ordinal());
    for (int direction : new int[]{1, -1}) {
      int choice = 0;
      for (int i = 0; i < 8; i++) {
        choice = HeaderControls.moveSetting(choice, direction, 10, true);
        check(choice != 1 && choice != 2 && HeaderControls.showSetting(choice, true));
        check((choice == 0) == (i == 7));
      }
    }
    check(HeaderControls.moveSetting(0, 1, 10, false) == 1);
    check(HeaderControls.moveSetting(1, 1, 10, false) == 2);
  }
}
