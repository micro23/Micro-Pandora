package org.micro23.micropandora.tv32;

public final class TvControlLayoutTest {
  static void check(boolean condition) { if (!condition) throw new AssertionError(); }
  public static void main(String[] args) {
    HeaderControls button = HeaderControls.STATIONS;
    for (HeaderControls expected : new HeaderControls[]{HeaderControls.FULL_SCREEN, HeaderControls.VISUALIZER,
        HeaderControls.LYRICS, HeaderControls.SETTINGS, HeaderControls.HELP}) {
      button = HeaderControls.move(button.ordinal(), 1);
      check(button == expected);
    }
    check(HeaderControls.move(button.ordinal(), 1) == HeaderControls.HELP);
    check(HeaderControls.move(HeaderControls.STATIONS.ordinal(), -1) == HeaderControls.STATIONS);
    check(PlaybackControls.move(PlaybackControls.UP.ordinal(), 1) == PlaybackControls.FULL_SCREEN);
    for (float x : new float[]{8, 240, 352}) {
      check(TvControlLayout.fullScreenX(x) == x + 78);
      check(TvControlLayout.fullScreenX(x) + TvControlLayout.FULLSCREEN_WIDTH + 6 < 737);
    }
    check(TvControlLayout.songBadgeHeight(false, false) == 36);
    check(TvControlLayout.songBadgeHeight(true, false) == 57);
    check(TvControlLayout.songBadgeHeight(false, true) == 57);
    check(TvControlLayout.songBadgeWidth(96, 110, 50) == 188);
    check(TvControlLayout.songBadgeWidth(96, 50, 150) == 228);
    check(TvControlLayout.songBadgeWidth(38, 64, 24) == 84);
    check(TvControlLayout.songBadgeWidth(96, 1200, 1400) == 708);
    System.out.println("Compact TV header, D-pad routing and measured fullscreen badge widths passed");
  }
}
