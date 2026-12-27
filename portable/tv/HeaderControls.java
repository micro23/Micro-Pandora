package org.micro23.micropandora.tv32;

/** Stable, visually ordered header actions, shared by touch and D-pad. */
enum HeaderControls {
  STATIONS(""), FULL_SCREEN("Select for full screen"), VISUALIZER(""), LYRICS(""),
  SETTINGS("Settings"), HELP("Remote controls");

  final String hint;
  HeaderControls(String hint) { this.hint = hint; }

  static HeaderControls move(int column, int direction) {
    return move(column, direction, false);
  }

  static HeaderControls move(int column, int direction, boolean live) {
    if (live && direction > 0 && column >= FULL_SCREEN.ordinal() && column < SETTINGS.ordinal())
      return SETTINGS;
    if (live && direction < 0 && column <= SETTINGS.ordinal() && column > FULL_SCREEN.ordinal())
      return FULL_SCREEN;
    return values()[Math.max(0, Math.min(values().length - 1, column + direction))];
  }

  static int playerFocus(boolean live) {
    return (live ? FULL_SCREEN : VISUALIZER).ordinal();
  }

  // The lyrics and visualizer entries retain their original action numbers
  // for music, while live radio skips them with both touch and the remote.
  static boolean showSetting(int index, boolean live) {
    return !live || (index != 1 && index != 2);
  }

  static int moveSetting(int index, int direction, int count, boolean live) {
    do {
      index = (index + count + direction) % count;
    } while (!showSetting(index, live));
    return index;
  }
}
