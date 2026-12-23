package org.micro23.micropandora.tv32;

/** Stable, visually ordered header actions, shared by touch and D-pad. */
enum HeaderControls {
  STATIONS(""), FULL_SCREEN("Select for full-screen visualizers"), VISUALIZER(""), LYRICS(""),
  SETTINGS("Settings"), HELP("Remote controls");

  final String hint;
  HeaderControls(String hint) { this.hint = hint; }

  static HeaderControls move(int column, int direction) {
    return values()[Math.max(0, Math.min(values().length - 1, column + direction))];
  }
}
