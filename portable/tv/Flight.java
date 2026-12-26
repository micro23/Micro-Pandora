package org.micro23.micropandora.tv32;

import static java.lang.Math.*;

import android.graphics.*;

/** One small European starling silhouette per bird, with one wingspan per stage. */
final class Flight {
  private final Murmuration flock = new Murmuration();
  private final Rect src = new Rect();
  private final RectF dst = new RectF();
  private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG | Paint.FILTER_BITMAP_FLAG);
  // Lift the existing mist and its reflection in one filtered bitmap draw.
  private static final ColorFilter TWILIGHT = new ColorMatrixColorFilter(new float[] {
    1.32f,0,0,0,0,   0,1.49f,0,0,0,   0,0,1.49f,0,0,   0,0,0,1,0
  });
  private final ColorFilter[] tint = new ColorFilter[64];
  private AlbumPalette colors;
  private boolean lightSky;

  // Match the album ramp but keep small silhouettes readable on both themes.
  private static int ink(int c, boolean light) {
    int r = (c >> 16) & 255, g = (c >> 8) & 255, b = c & 255;
    float luma = .2126f * r + .7152f * g + .0722f * b;
    float scale = light ? min(1, 69 / max(1, luma)) : min(1, 104 / max(1, 255 - luma));
    int bias = light ? 0 : round(255 * (1 - scale));
    return 0xff000000 | (bias + round(r * scale)) << 16
        | (bias + round(g * scale)) << 8 | (bias + round(b * scale));
  }

  void draw(
      Canvas c, Bitmap atlas, Bitmap sky, float left, float top, float w, float h, Envelope e,
      AlbumPalette palette, boolean light) {
    if (atlas == null || w <= 0 || h <= 0) return;
    // The horizon is a static layer. The 560 individual, music-driven birds
    // stay above its mountain line even with the lyrics reserve enabled.
    if (sky != null) {
      dst.set(left, top, left + w, top + h);
      paint.setColorFilter(light ? null : TWILIGHT);
      paint.setAlpha(light ? 72 : 224);
      c.drawBitmap(sky, null, dst, paint);
      h *= .88f;
    }
    if (colors != palette || lightSky != light) {
      lightSky = light;
      colors = palette;
      java.util.Map<Integer, ColorFilter> filters = new java.util.HashMap<>();
      for (int i = 0; i < tint.length; i++) {
        int argb = ink(palette.ribbon((i + .5f) / tint.length), light);
        if (!filters.containsKey(argb))
          filters.put(argb, new PorterDuffColorFilter(argb, PorterDuff.Mode.SRC_IN));
        tint[i] = filters.get(argb);
      }
    }
    int count = flock.advance(w, h, e.time, e.flight, e.wing, e.flockBass, e.flockMid, e.flockHigh,
        e.age, e.wave, e.oldAge, e.oldWave);
    float radius = .5f * Murmuration.wingspan(w, h);
    dst.set(-radius, -radius, radius, radius);
    c.save();
    c.clipRect(left, top, left + w, top + h);
    for (int i = 0; i < count; i++) {
      Murmuration.Bird b = flock.birds[i];
      if (b.x <= 0 || b.x >= 1 || b.y <= 0 || b.y >= 1) continue;
      c.save();
      c.translate(left + (float) b.x * w, top + (float) b.y * h);
      c.rotate(b.heading);
      if (b.left) c.scale(1, -1);
      paint.setColorFilter(tint[(int) (b.x * tint.length)]);
      paint.setAlpha(b.alpha);
      // The lower four rows are solid masks. Fine feather highlights on
      // the upper rows would shimmer at this scale and need a second pass.
      int x = b.frame * 96, y = (b.pose + 4) * 96;
      src.set(x, y, x + 96, y + 96);
      c.drawBitmap(atlas, src, dst, paint);
      c.restore();
    }
    c.restore();
  }
}
