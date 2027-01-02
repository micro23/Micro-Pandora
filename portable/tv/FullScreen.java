package org.micro23.micropandora.tv32;

import static java.lang.Math.*;

import android.graphics.*;

/** Native-resolution type over the visualizer. All coordinates use the player's 960x540 stage. */
final class FullScreen {
  final Paint paint =
      new Paint(Paint.ANTI_ALIAS_FLAG | Paint.DITHER_FLAG | Paint.FILTER_BITMAP_FLAG);
  final Path sleeve = new Path();
  final RectF jacket = new RectF(38, 459, 83, 504);
  int[] palette;
  int theme = -1, primary, secondary, tint, base;
  int second = -1, length;
  String clock = "";

  FullScreen() {
    sleeve.addRoundRect(jacket, 5, 5, Path.Direction.CW);
  }

  void theme(Deck d) {
    if (palette == d.palette && theme == d.theme) return;
    theme = d.theme;
    palette = d.palette;
    boolean light = theme == 2;
    base = d.transport.base;
    primary = d.classic() ? d.ink : light ? 0xff131325 : 0xfffefcff;
    secondary = d.transport.time;
    tint = d.transport.progress;
  }

  void linePlate(Deck d, float textLeft, float centerY, float extent, float height) {
    if (extent <= 0) return;
    float x = TvControlLayout.textPlateLeft(textLeft);
    float w = TvControlLayout.textPlateWidth(extent);
    d.round(x, centerY - height / 2, w, height, 6, d.transport.surface);
    d.outline(x, centerY - height / 2, w, height, 6, false);
  }

  private void action(Deck d, boolean live) {
    d.target(9, 0, 880, 456, 56, 54);
    d.round(886, 464, 36, 36, 18, live || d.lyrics ? d.transport.playStart : d.transport.surface);
    if (live) {
      d.liveBadge(821, 473);
      d.icon(d.running || d.connectingLive() ? "󰏤" : "󰐊", 904, 482, 20, d.transport.playGlyph);
    } else d.icon("󰎈", 904, 482, 20, d.lyrics ? d.transport.playGlyph : secondary);
  }

  void draw(Deck d, Field.Frame frame, boolean synced) {
    theme(d);
    Canvas c = d.c;
    // Keep fullscreen artwork and effects visible; only contrast the content
    // actually drawn rather than laying a curtain across the entire width.
    if (d.classic() && frame.mode == 7 && !synced && d.skins.draw(480,231,932,442)) {
      action(d, d.p.liveRadio());
      return;
    }
    if (d.classic()) {
      d.bevel(26, 456, 908, 70, d.panel);
      d.bevel(31, 456, 898, 54, 0xff000000);
    }
    if (synced) d.lyricStrip.draw(d, frame, 480, 452, primary, secondary);
    String title = d.val("name"), artist = d.val("artist"), album = d.val("album");
    boolean live = d.p.liveRadio();
    boolean large = frame.mode == 7 && !synced;
    float left = !large && (live || d.cover != null) ? 96 : 38;
    float width = TvControlLayout.textLimit(left);
    boolean details = !artist.isEmpty() || !album.isEmpty();
    float titleY = details ? 470 : 481;
    float titleWidth = d.fittedTextWidth(title, 20, true, width);
    float artistLimit = TvControlLayout.artistLimit(width,
        d.fittedTextWidth(artist, 14, false, Float.MAX_VALUE),
        d.fittedTextWidth(album, 14, false, Float.MAX_VALUE));
    float artistWidth = d.fittedTextWidth(artist, 14, false, artistLimit);
    float albumLeft = left + artistWidth + TvControlLayout.DETAIL_SEPARATOR;
    float albumLimit = max(1, TvControlLayout.textLimit(albumLeft));
    float detailExtent = artist.isEmpty() || album.isEmpty()
        ? d.fittedTextWidth(artist.isEmpty() ? album : artist, 14, false, width)
        : artistWidth + TvControlLayout.DETAIL_SEPARATOR + d.fittedTextWidth(album, 14, false, albumLimit);
    // Independent text-height plates avoid the big empty rectangle above a
    // long album/artist line when the title happens to be short.
    linePlate(d, left, titleY, titleWidth, 26);
    if (details) linePlate(d, left, 494, detailExtent, 20);
    if (live) {
      if (large) d.radioImage(d.cover, 314, 59, 332);
      else d.radioImage(d.cover, 38, 459, 45);
      d.liveState(480, 425);
    } else if (large && d.cover != null) d.image(d.cover, 304, 80, 352);
    else if (d.cover != null) {
      d.round(34, 455, 53, 53, 7, d.transport.surface);
      c.save();
      c.clipPath(sleeve);
      c.drawBitmap(d.cover, null, jacket, paint);
      c.restore();
      d.outline(38, 459, 45, 45, 5, false);
    }
    action(d, live);
    d.text(title, left, titleY, 20, primary, width, false, true, false);
    if (details) {
      if (artist.isEmpty() || album.isEmpty()) {
        d.label(artist.isEmpty() ? album : artist, left, 494, 14, secondary, width);
      } else {
        d.label(artist, left, 494, 14, tint, artistLimit);
        d.round(left + artistWidth + 6, 492.5f, 3, 3, 1.5f, d.alpha(tint, 160));
        d.label(album, albumLeft, 494, 14, secondary, albumLimit);
      }
    }
    if (!live && d.duration > 0) {
      if (second != d.pos / 1000 || length != d.duration) {
        second = d.pos / 1000;
        length = d.duration;
        clock = d.p.stamp(d.pos) + "   /   " + d.p.stamp(length);
      }
      float clockExtent = d.fittedTextWidth(clock, 13, false, TvControlLayout.CLOCK_TEXT_LIMIT);
      float clockWidth = TvControlLayout.textPlateWidth(clockExtent);
      float clockLeft = TvControlLayout.clockLeft(clockExtent);
      d.round(clockLeft, 473, clockWidth, 22, 6, d.transport.surface);
      d.center(clock, clockLeft + clockWidth / 2, 484, 13, secondary, TvControlLayout.CLOCK_TEXT_LIMIT);
      d.round(30, 510, 900, 9, 4, d.transport.surface);
      float progress = min(1, d.pos / (float) d.duration);
      d.round(38, 514, 884, 1.6f, .8f, d.alpha(primary, 53));
      d.round(38, 514, 884 * progress, 1.6f, .8f, tint);
    }
  }
}
