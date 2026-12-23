package org.micro23.micropandora.tv32;

/** Logical 960x540 geometry for compact header and fullscreen-only metadata. */
final class TvControlLayout {
  static final float FULLSCREEN_WIDTH = 84, BADGE_RIGHT = 736, TEXT_PADDING = 6;
  static final float DETAIL_SEPARATOR = 16, CLOCK_RIGHT = 876, CLOCK_TEXT_LIMIT = 124;

  static float fullScreenX(float stationsX) { return stationsX + 78; }

  static float textLimit(float textLeft) { return BADGE_RIGHT - textLeft - TEXT_PADDING; }

  static float textPlateLeft(float textLeft) { return textLeft - TEXT_PADDING; }

  static float textPlateWidth(float renderedExtent) { return renderedExtent + 2 * TEXT_PADDING; }

  static float clockLeft(float renderedExtent) { return CLOCK_RIGHT - textPlateWidth(renderedExtent); }
}
