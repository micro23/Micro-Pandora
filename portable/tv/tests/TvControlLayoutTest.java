package org.micro23.micropandora.tv32;

public final class TvControlLayoutTest {
  static void check(boolean condition) { if (!condition) throw new AssertionError(); }
  public static void main(String[] args) {
    check(TvControlLayout.artistLimit(640, 520, 84) == 520);
    check(TvControlLayout.artistLimit(640, 50, 550) == 50);
    check(TvControlLayout.artistLimit(640, 700, 700) == 312);
    check(TvControlLayout.scrollOffset(0, 5000) == 0);
    check(TvControlLayout.scrollOffset(58, 1800) == 0);
    check(TvControlLayout.scrollOffset(58, 2900) == 29);
    check(TvControlLayout.scrollOffset(58, 3900) == 58);
    check(TvControlLayout.scrollOffset(58, 5700) == 58);
    check(TvControlLayout.scrollOffset(58, 5800) == 0);
    check(TvControlLayout.scrollDelay(58, 0) == 1900);
    check(TvControlLayout.scrollDelay(58, 1899) == 1);
    check(TvControlLayout.scrollDelay(58, 2600) == 32);
    check(TvControlLayout.scrollDelay(58, 3900) == 1900);
    check(TvControlLayout.scrollDelay(58, 5790) == 10);
    check(TvControlLayout.titleBreak("92.7 / 96.9 WRRV", 12) == 11);
    check(TvControlLayout.titleBreak("WPDH", 6) == 0);
    check(TvControlLayout.titleBreak("FM🎶LIVE", 3) == 2);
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
    check(TvControlLayout.protectedWidth(215, 104, 90, 80, 600) == 237);
    check(TvControlLayout.protectedWidth(165, 299, 70, 80, 600) == 311);
    check(TvControlLayout.protectedWidth(165, 104, 540, 80, 600) == 556);
    check(TvControlLayout.protectedWidth(165, 104, 90, 570, 600) == 586);
    check(TvControlLayout.protectedWidth(165, 104, 90, 600, 600) == 600);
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
    for (float t = 0; t <= 44; t++) for (float u = 0; u <= 44; u++) {
      float left = TvControlLayout.footerTimeWidth(t);
      float right = TvControlLayout.footerTimeWidth(u);
      check(left == t + 6 && right == u + 6);
      float start = TvControlLayout.footerTrackStart(left);
      float end = TvControlLayout.footerTrackEnd(right);
      check(start - 3 >= 350 + left / 2 + 3);
      check(end + 3 <= 610 - right / 2 - 3);
      check(end - start >= 198);
    }
    System.out.println("Compact TV header, D-pad routing and independent measured fullscreen text/clock plates passed");
  }
}
