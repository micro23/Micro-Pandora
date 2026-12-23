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
    check(TvControlLayout.textPlateWidth(110) == 122);
    check(TvControlLayout.textPlateWidth(300) == 312);
    // Short title and long detail line get separate plates, not equal widths.
    check(TvControlLayout.textPlateLeft(96) == 90);
    check(TvControlLayout.textPlateLeft(96) + TvControlLayout.textPlateWidth(TvControlLayout.textLimit(96)) == TvControlLayout.BADGE_RIGHT);
    check(TvControlLayout.textPlateLeft(38) + TvControlLayout.textPlateWidth(TvControlLayout.textLimit(38)) == TvControlLayout.BADGE_RIGHT);
    for (float width : new float[]{42, 68, 90, TvControlLayout.CLOCK_TEXT_LIMIT}) {
      check(TvControlLayout.clockLeft(width) + TvControlLayout.textPlateWidth(width) == TvControlLayout.CLOCK_RIGHT);
      check(TvControlLayout.clockLeft(width) >= TvControlLayout.BADGE_RIGHT + 4);
    }
    System.out.println("Compact TV header, D-pad routing and independent measured fullscreen text/clock plates passed");
  }
}
