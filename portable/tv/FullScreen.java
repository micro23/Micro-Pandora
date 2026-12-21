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
  int theme = -1, primary, secondary, tint;
  Shader plain;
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
    int base = Deck.mix(light ? 0xfffaf9ff : 0xff070713, palette[0], light ? .08f : .12f);
    primary = light ? 0xff131325 : 0xfffefcff;
    secondary = Deck.mix(primary, base, .21f);
    tint = Deck.mix(d.accent, primary, light ? .68f : .30f);
    int[] stops = {d.alpha(base, 0), d.alpha(base, 145), d.alpha(base, 223), d.alpha(base, 248)};
    float[] positions = {0, .47f, .78f, 1};
    plain = new LinearGradient(0, 377, 0, 540, stops, positions, Shader.TileMode.CLAMP);
  }

  void draw(Deck d, Field.Frame frame, boolean synced) {
    theme(d);
    Canvas c = d.c;
    paint.setShader(plain);
    c.drawRect(0, 377, 960, 540, paint);
    paint.setShader(null);
    if (synced) d.lyricStrip.draw(d, frame, 480, 452, primary, secondary);
    String title = d.val("name"), artist = d.val("artist"), album = d.val("album");
    float left = 38;
    if (d.cover != null) {
      c.save();
      c.clipPath(sleeve);
      c.drawBitmap(d.cover, null, jacket, paint);
      c.restore();
      d.outline(38, 459, 45, 45, 5, false);
      left = 96;
    }
    float width = 736 - left;
    d.target(9, 0, 880, 456, 56, 54);
    d.round(886, 464, 36, 36, 18, d.alpha(tint, d.lyrics ? 65 : 22));
    d.icon("󰎈", 904, 482, 20, d.lyrics ? tint : secondary);
    boolean details = !artist.isEmpty() || !album.isEmpty();
    d.text(title, left, details ? 470 : 481, 20, primary, width, false, true, false);
    if (details) {
      if (artist.isEmpty() || album.isEmpty()) {
        d.label(artist.isEmpty() ? album : artist, left, 494, 14, secondary, width);
      } else {
        d.brush.setTypeface(d.sans);
        d.brush.setTextSize(14);
        float aw = min(width * .55f, d.brush.measureText(artist));
        d.label(artist, left, 494, 14, tint, aw + 1);
        d.round(left + aw + 9, 492.5f, 3, 3, 1.5f, d.alpha(tint, 160));
        d.label(album, left + aw + 21, 494, 14, secondary, width - aw - 21);
      }
    }
    if (d.duration > 0) {
      if (second != d.pos / 1000 || length != d.duration) {
        second = d.pos / 1000;
        length = d.duration;
        clock = d.p.stamp(d.pos) + "   /   " + d.p.stamp(length);
      }
      d.center(clock, 810, 484, 13, secondary, 132);
      float progress = min(1, d.pos / (float) d.duration);
      d.round(38, 514, 884, 1.6f, .8f, d.alpha(primary, 53));
      d.round(38, 514, 884 * progress, 1.6f, .8f, tint);
    }
  }
}
