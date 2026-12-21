package org.micro23.micropandora.tv32;

import static java.lang.Math.*;

import android.graphics.*;
import android.text.*;
import org.json.JSONArray;

/** Native-resolution type over the visualizer. All coordinates use the player's 960x540 stage. */
final class FullScreen {
  final Paint paint =
      new Paint(Paint.ANTI_ALIAS_FLAG | Paint.DITHER_FLAG | Paint.FILTER_BITMAP_FLAG);
  final TextPaint words = new TextPaint(Paint.ANTI_ALIAS_FLAG | Paint.SUBPIXEL_TEXT_FLAG);
  final Path highlight = new Path(), sleeve = new Path();
  final RectF jacket = new RectF(38, 459, 83, 504);
  int[] palette;
  int theme = -1, primary, secondary, tint;
  Shader plain, singing;
  JSONArray source;
  int index = -2;
  StaticLayout line;
  String preview = "";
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
    singing = new LinearGradient(0, 254, 0, 540, stops, positions, Shader.TileMode.CLAMP);
    words.setTypeface(d.sans);
    words.setFakeBoldText(true);
  }

  // Find the last line that has started, including after seek or track change.
  static int current(JSONArray rows, int ms) {
    int lo = 0, hi = rows.length();
    while (lo < hi) {
      int mid = (lo + hi) >>> 1;
      if (rows.optJSONArray(mid).optInt(0) <= ms) lo = mid + 1;
      else hi = mid;
    }
    return lo - 1;
  }

  void lyrics(Deck d, Field.Frame frame) {
    JSONArray rows = d.p.lrc;
    int next = current(rows, d.pos);
    JSONArray row = rows.optJSONArray(next);
    if (source != rows || index != next) {
      source = rows;
      index = next;
      String text = row == null ? "" : row.optString(1);
      JSONArray after = rows.optJSONArray(index + 1);
      preview = after == null ? "" : after.optString(1);
      line = null;
      if (!text.isEmpty()) {
        words.setTextSize(29);
        float width = words.measureText(text);
        if (width > 826) words.setTextSize(max(21, 29 * 826 / width));
        line =
            StaticLayout.Builder.obtain(text, 0, text.length(), words, 832)
                .setAlignment(Layout.Alignment.ALIGN_CENTER)
                .setIncludePad(false)
                .setMaxLines(2)
                .setEllipsize(TextUtils.TruncateAt.END)
                .setBreakStrategy(Layout.BREAK_STRATEGY_BALANCED)
                .build();
      }
    }
    Canvas c = d.c;
    if (line != null) {
      int age = max(0, d.pos - row.optInt(0));
      float enter = min(1, age / 260f), lift = (1 - enter) * (1 - enter);
      frame.voice = max(0, 1 - age / 400f);
      float y = preview.isEmpty() ? 391 : 378;
      c.save();
      c.translate(64, y - line.getHeight() * .5f + lift * 7);
      words.setColor(primary);
      words.setAlpha((int) (255 - 80 * lift));
      if (theme != 2) words.setShadowLayer(4, 0, 1.5f, 0xc0000000);
      line.draw(c);
      words.clearShadowLayer();
      // Enhanced LRC supplies UTF-16 offsets. Preserve Android's shaping and
      // bidirectional layout when emphasizing a word, even across a line break.
      JSONArray spans = row.optJSONArray(2);
      if (spans != null) {
        JSONArray seg = spans.optJSONArray(current(spans, d.pos));
        if (seg != null) {
          int from = seg.optInt(1), to = seg.optInt(2);
          if (from >= 0 && from < to && to <= line.getText().length()) {
            highlight.rewind();
            line.getSelectionPath(from, to, highlight);
            c.clipPath(highlight);
            words.setColor(Deck.mix(d.accent, primary, theme == 2 ? .55f : .08f));
            line.draw(c);
          }
        }
      }
      c.restore();
    }
    if (!preview.isEmpty()) {
      if (theme != 2) d.brush.setShadowLayer(3, 0, 1, 0xaa000000);
      d.center(
          preview,
          480,
          line == null ? 390 : 427,
          line == null ? 20 : 16,
          d.alpha(secondary, 220),
          790);
      d.brush.clearShadowLayer();
    }
  }

  void draw(Deck d, Field.Frame frame, boolean synced) {
    theme(d);
    Canvas c = d.c;
    paint.setShader(synced ? singing : plain);
    c.drawRect(0, synced ? 254 : 377, 960, 540, paint);
    paint.setShader(null);
    if (synced) lyrics(d, frame);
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
