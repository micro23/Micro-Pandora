package org.micro23.micropandora.tv32;

/** A saved background choice independent of the current visualizer. */
final class AlbumBackdrop {
  // Stable "stage" preference values. Keep existing dark and light installations.
  static final int COVER = 0, DARK = 1, LIGHT = 2, COLORS = 3, WINAMP = 4;
  static final String[] NAMES = {"Album cover", "Dark mode", "Light mode", "Album colors", "Winamp View"};
  static final int WIDTH = 48, HEIGHT = 27;
  private static final int RADIUS = 5;

  static int saved(int theme) {
    return theme >= 0 && theme < NAMES.length ? theme : COVER;
  }

  static int next(int theme) {
    switch (theme) {
      case COVER: return COLORS;
      case COLORS: return DARK;
      case DARK: return LIGHT;
      case LIGHT: return WINAMP;
      default: return COVER;
    }
  }

  static boolean usesPalette(int theme) {
    return theme == COVER || theme == COLORS;
  }

  static boolean original(int theme, boolean hasCover) {
    return hasCover && theme == COVER;
  }

  // On the direct Fire TV surface the backdrop is composited only on a
  // revision or size change. Preserve detail without allocating a 4K copy.
  static int textureWidth(int viewWidth, int coverWidth) {
    return coverWidth > 0 ? Math.min(Math.min(960, viewWidth), coverWidth) : WIDTH;
  }

  // Evenly spaced vertical stops. Keep the upper artwork and bottom edge vivid.
  // Protect the header and the entire range of credit positions as lyrics reflow.
  static int[] shading(int pigment, boolean effects) {
    int tint = TransportPalette.mix(0xff000000, pigment, .06);
    // With an effect the smaller sleeve and two rows of lyrics can move
    // the title up to the top third. Darken the credit band accordingly.
    int[] stops = effects ? new int[] {208, 136, 190, 191, 196, 192, 151, 142, 113}
                          : new int[] {208, 105, 74, 166, 198, 201, 191, 124, 80};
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
