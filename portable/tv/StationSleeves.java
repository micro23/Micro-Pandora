package org.micro23.micropandora.tv32;

import android.graphics.*;

/** Locally drawn record sleeves. Cache by design so even 500 stations use at most 1.2 MiB. */
final class StationSleeves {
  private static final int[][] COLORS = {
    {0xff281444, 0xffef5479, 0xffffda88}, {0xff072c41, 0xff10aeab, 0xffffefa7},
    {0xff281d63, 0xff8868fc, 0xffffbdde}, {0xff501837, 0xffed6437, 0xffffe7a3},
    {0xff12295d, 0xff2284df, 0xffa4fbeb}, {0xff301342, 0xffbf4293, 0xffffb79c}
  };
  private final Bitmap[] cache = new Bitmap[COLORS.length * 5];

  Bitmap get(String id) {
    int h = id.hashCode() * 0x9e3779b9;
    int k = ((h ^ (h >>> 16)) & 0x7fffffff) % cache.length;
    if (cache[k] == null) cache[k] = draw(COLORS[k % COLORS.length], k / COLORS.length);
    return cache[k];
  }

  private Bitmap draw(int[] colors, int design) {
    Bitmap b = Bitmap.createBitmap(96, 96, Bitmap.Config.ARGB_8888);
    Canvas canvas = new Canvas(b);
    Paint pen = new Paint(Paint.ANTI_ALIAS_FLAG);
    int dark = colors[0], mid = colors[1], light = colors[2];
    pen.setShader(new LinearGradient(0, 0, 65, 96, colors, null, Shader.TileMode.CLAMP));
    canvas.drawRect(0, 0, 96, 96, pen);
    pen.setShader(null);
    pen.setColor(light);
    switch (design) {
      case 0: // Sun over rolling hills
        canvas.drawCircle(61, 34, 19, pen);
        for (int i = 0; i < 3; i++) {
          pen.setColor(i == 0 ? mid : dark);
          pen.setAlpha(i == 1 ? 155 : 255);
          canvas.drawCircle(i % 2 == 0 ? 17 : 81, 141 + i * 14, 100, pen);
        }
        break;
      case 1: // Pressed vinyl
        for (int i = 0; i < 9; i++) {
          pen.setColor(i % 2 == 0 ? dark : mid);
          canvas.drawCircle(59, 55, 46 - i * 3, pen);
        }
        pen.setColor(light);
        canvas.drawCircle(59, 55, 16, pen);
        pen.setColor(dark);
        canvas.drawCircle(59, 55, 4, pen);
        break;
      case 2: // Offset stripes
        canvas.rotate(-38, 48, 48);
        for (int i = 0; i < 8; i++) {
          pen.setColor(i < 4 ? light : dark);
          canvas.drawRoundRect(-20, 7 + i * 11, 44 + i * 4, 14 + i * 11, 4, 4, pen);
        }
        break;
      case 3: // Eclipse
        canvas.drawCircle(44, 49, 34, pen);
        pen.setColor(dark);
        canvas.drawCircle(58, 39, 32, pen);
        pen.setColor(light);
        canvas.drawCircle(71, 30, 5, pen);
        break;
      default: // Sound wave
        for (int i = 0; i < 7; i++) {
          int h = 9 + (i * 17) % 26;
          canvas.drawRoundRect(9 + i * 12, 48 - h, 15 + i * 12, 48 + h, 3, 3, pen);
        }
    }
    return b;
  }
}
