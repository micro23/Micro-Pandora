package org.micro23.micropandora.tv32;

/** Show the original sleeve when effects are off, a quiet wash behind effects. */
final class AlbumBackdrop {
  static final int WIDTH = 48, HEIGHT = 27;
  private static final int RADIUS = 5;

  static boolean original(int theme, int mode, boolean hasCover) {
    return hasCover && theme == 0 && mode == 7;
  }

  // Evenly spaced vertical stops. Keep the upper artwork and bottom edge vivid.
  // Protect the header and the entire range of credit positions as lyrics reflow.
  static int[] shading(int pigment) {
    int tint = TransportPalette.mix(0xff000000, pigment, .06);
    int[] stops = {208, 105, 74, 166, 198, 201, 191, 124, 80};
    for (int i = 0; i < stops.length; i++)
      stops[i] = TransportPalette.alpha(tint, stops[i]);
    return stops;
  }

  // A separable tent kernel removes cover lettering. Fit the wide center crop once
  // on the artwork worker, so both the TextureView and direct path can reuse it.
  static int[] from(int[] samples) {
    int[] rows = new int[WIDTH * WIDTH], wash = new int[WIDTH * HEIGHT];
    for (int y = 0; y < WIDTH; y++)
      for (int x = 0; x < WIDTH; x++)
        rows[y * WIDTH + x] = filter(samples, y * WIDTH, x, 1);
    for (int y = 0; y < HEIGHT; y++) {
      float dy = (y - 11) / 17f;
      for (int x = 0; x < WIDTH; x++) {
        int c = filter(rows, x, y + (WIDTH - HEIGHT) / 2, WIDTH);
        int r = c >> 16 & 255, g = c >> 8 & 255, b = c & 255;
        float dx = (x - 23.5f) / 28;
        // Compress white records and keep a little chroma on near-black ones.
        float light = (1 - .52f * (dx * dx + dy * dy)) * 26 / (63 + Math.max(r, Math.max(g, b)));
        wash[y * WIDTH + x] = 0xff000000 | (4 + (int)(r * light)) << 16
            | (8 + (int)(g * light)) << 8 | (15 + (int)(b * light));
      }
    }
    return wash;
  }

  private static int filter(int[] source, int start, int pos, int stride) {
    int r = 0, g = 0, b = 0;
    for (int i = -RADIUS; i <= RADIUS; i++) {
      int c = source[start + stride * Math.max(0, Math.min(WIDTH - 1, pos + i))];
      int weight = RADIUS + 1 - Math.abs(i);
      r += (c >> 16 & 255) * weight;
      g += (c >> 8 & 255) * weight;
      b += (c & 255) * weight;
    }
    int divisor = (RADIUS + 1) * (RADIUS + 1);
    return 0xff000000 | r / divisor << 16 | g / divisor << 8 | b / divisor;
  }
}
