package org.micro23.micropandora.tv32;

/** Logical 960x540 geometry for compact header and fullscreen-only metadata. */
final class TvControlLayout {
  static final float FULLSCREEN_WIDTH = 84, BADGE_LEFT = 28, BADGE_RIGHT = 736;

  static float fullScreenX(float stationsX) { return stationsX + 78; }

  static float songBadgeHeight(boolean details, boolean cover) { return details || cover ? 57 : 36; }

  static float songBadgeWidth(float textLeft, float titleExtent, float detailsExtent) {
    return Math.max(textLeft + 10 - BADGE_LEFT,
        Math.min(BADGE_RIGHT - BADGE_LEFT,
            textLeft + Math.max(titleExtent, detailsExtent) + 10 - BADGE_LEFT));
  }
}
