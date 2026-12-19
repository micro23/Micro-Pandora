package org.micro23.micropandora.tv32;

/** Horizontal focus rules for the playback drawer, not the startup station grid. */
final class StationDrawerNav {
  static final int SEARCH=-2, ADD=-1, UNHANDLED=-3, CLOSE=-4, PLAYER=-5;

  static int horizontal(int selected, boolean right, boolean playing) {
    return horizontal(selected, right, playing, true);
  }

  static int horizontal(int selected, boolean right, boolean playing, boolean showAdd) {
    // Keep Add music reachable only in personal mode; Pandora has no Add control.
    if(right && selected==SEARCH && showAdd) return ADD;
    if(!right && selected==ADD) return SEARCH;
    if(right && playing) return CLOSE;
    if(right) return PLAYER;
    return UNHANDLED;
  }
}
