package org.micro23.micropandora.tv32;

/** Horizontal focus rules for the playback drawer, not the startup station grid. */
final class StationDrawerNav {
  static final int SEARCH=-2, ADD=-1, UNHANDLED=-3, CLOSE=-4, PLAYER=-5;

  static boolean showLaunchGrid(boolean hasTrack, boolean changing, String destination) {
    return !hasTrack && !(changing && !destination.isEmpty());
  }

  static int horizontal(int selected, boolean right, boolean playing) {
    // Reach Add station or Add music even when Right from a row closes the drawer.
    if(right && selected==SEARCH) return ADD;
    if(!right && selected==ADD) return SEARCH;
    if(right && playing) return CLOSE;
    if(right) return PLAYER;
    return UNHANDLED;
  }
}
