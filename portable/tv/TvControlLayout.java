package org.micro23.micropandora.tv32;

import static java.lang.Math.*;

/** Logical 960x540 geometry for compact header and fullscreen-only metadata. */
final class TvControlLayout {
  // Fit every player layer into the same centered stage. The sign-in form
  // uses the whole window and its own scroll view.
  static int stageWidth(int width, int height) {
    return min(width, round(height * (16f / 9f)));
  }

  static int stageHeight(int width, int height) {
    return min(height, round(width * (9f / 16f)));
  }

  static final float FULLSCREEN_WIDTH = 84, BADGE_RIGHT = 736, TEXT_PADDING = 6;
  static final float DETAIL_SEPARATOR = 16, CLOCK_RIGHT = 876, CLOCK_TEXT_LIMIT = 124;

  static float protectedWidth(float cover, float station, float title, float credits, float available) {
    return min(available, max(max(cover + 22, station + 12), max(title, credits) + 16));
  }

  // Credit lines share the full row. When both are long neither can
  // squeeze the other down to a few letters.
  static float artistLimit(float width, float artist, float album) {
    float room = width - DETAIL_SEPARATOR;
    return min(artist, max(room * .5f, room - album));
  }

  // Logical stage units, independent of display density. Hold both ends so
  // even unusually long strings remain readable with playback paused.
  static float scrollOffset(float overflow, long elapsedMs) {
    if (overflow <= 0) return 0;
    long travelMs = (long) ceil(overflow * 1000 / 29);
    long phase = elapsedMs % (travelMs + 3800);
    return overflow * min(1f, max(0f, (phase - 1900) / (float) travelMs));
  }

  static long scrollDelay(float overflow, long elapsedMs) {
    long travel = (long) ceil(overflow * 1000 / 29);
    long phase = elapsedMs % (travel + 3800);
    if (phase < 1900) return 1900 - phase;
    if (phase >= travel + 1900) return travel + 3800 - phase;
    return 32;
  }

  static int titleBreak(String title, int fit) {
    if (fit >= title.length() || fit <= 0) return 0;
    if (Character.isLowSurrogate(title.charAt(fit))) fit--;
    int space = title.lastIndexOf(' ', fit);
    return space >= Math.max(1, fit / 2) ? space : fit;
  }

  static float footerTimeWidth(float extent) { return extent + 6; }

  static float footerTrackStart(float elapsedWidth) { return max(367, 350 + elapsedWidth / 2 + 6); }
  static float footerTrackEnd(float totalWidth) { return min(593, 610 - totalWidth / 2 - 6); }

  static float fullScreenX(float stationsX) { return stationsX + 78; }

  static float textLimit(float textLeft) { return BADGE_RIGHT - textLeft - TEXT_PADDING; }

  static float textPlateLeft(float textLeft) { return textLeft - TEXT_PADDING; }

  static float textPlateWidth(float renderedExtent) { return renderedExtent + 2 * TEXT_PADDING; }

  static float clockLeft(float renderedExtent) { return CLOCK_RIGHT - textPlateWidth(renderedExtent); }
}
