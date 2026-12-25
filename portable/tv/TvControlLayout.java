package org.micro23.micropandora.tv32;

import static java.lang.Math.*;

/** Logical 960x540 geometry for compact header and fullscreen-only metadata. */
final class TvControlLayout {
  static final float FULLSCREEN_WIDTH = 84, BADGE_RIGHT = 736, TEXT_PADDING = 6;
  static final float DETAIL_SEPARATOR = 16, CLOCK_RIGHT = 876, CLOCK_TEXT_LIMIT = 124;

  static float protectedWidth(float cover, float station, float title, float credits, float available) {
    return min(available, max(max(cover + 22, station + 12), max(title, credits) + 16));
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
