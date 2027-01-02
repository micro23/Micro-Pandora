package org.micro23.micropandora.tv32;

/** Footer-only colors derived from the already-decoded artwork palette. */
final class TransportPalette {
  final int base, surface, top, border, icon, time, focus, focusIcon, active, focusActive;
  final int playStart, playEnd, playGlyph, track, progress;
  final int worstSurface;

  static int mix(int a, int b, double f) {
    int rgb = 0xff000000;
    for (int shift : new int[]{16, 8, 0})
      rgb |= (int) Math.round(((a >> shift) & 255) * (1 - f) + ((b >> shift) & 255) * f) << shift;
    return rgb;
  }

  static int alpha(int a, int opacity) { return (a & 0xffffff) | (opacity << 24); }

  static double luminance(int value) {
    double total = 0;
    double[] weights = {.2126, .7152, .0722};
    for (int i = 0; i < 3; i++) {
      double v = ((value >> (16 - i * 8)) & 255) / 255.;
      total += weights[i] * (v <= .04045 ? v / 12.92 : Math.pow((v + .055) / 1.055, 2.4));
    }
    return total;
  }

  static double contrast(int a, int b) {
    double x = luminance(a), y = luminance(b);
    return (Math.max(x, y) + .05) / (Math.min(x, y) + .05);
  }

  static int readable(int color, int background, int fallback) {
    for (int i = 0; i <= 20; i++) {
      int candidate = mix(color, fallback, i / 20.);
      if (contrast(candidate, background) >= 4.5) return candidate;
    }
    return fallback;
  }

  // Match the LCD and timeline to the selected skin, including light displays.
  TransportPalette(int display, int text, int trim, int button, int buttonText,
                   int selection, int selectedText) {
    base = surface = top = worstSurface = display;
    icon = time = readable(text, display, luminance(display) > .179 ? 0xff000000 : 0xffffffff);
    border = playStart = playEnd = button;
    playGlyph = buttonText;
    focus = selection;
    focusIcon = focusActive = selectedText;
    track = mix(display, time, .24);
    active = progress = readable(trim,display,time);
  }

  TransportPalette(int theme, boolean artwork, int primary, int secondary, int accent) {
    if (theme == AlbumBackdrop.WINAMP) {
      base = surface = top = worstSurface = 0xff000000;
      border = 0xffbdced6;
      icon = time = progress = 0xff00ff00;
      focus = 0xff0000c6;
      focusIcon = 0xffffffff;
      active = focusActive = 0xffffd54a;
      playStart = playEnd = 0xffbdced6;
      playGlyph = 0xff393942;
      track = 0xff47475b;
      return;
    }
    boolean light = theme == AlbumBackdrop.LIGHT, album = AlbumBackdrop.usesPalette(theme) && artwork;
    final int white = 0xfffafaff, dark = 0xff171923, offWhite = 0xfff5f6f8;
    final int text = light ? 0xff161922 : white;
    int neutral = light ? offWhite : dark;
    base = album ? mix(neutral, primary, .22) : neutral;
    int topBase = album ? mix(base, secondary, .08) : base;
    surface = alpha(base, 239);
    top = alpha(topBase, 239);
    // High-alpha material: contrast must hold even over white/dark artwork.
    int extreme = light ? 0xff000000 : 0xffffffff;
    int lower = mix(base, extreme, 16 / 255.), upper = mix(topBase, extreme, 16 / 255.);
    worstSurface = light == (luminance(lower) < luminance(upper)) ? lower : upper;
    int tone = album ? secondary : (light ? 0xff545965 : 0xffbfc3cc);
    icon = readable(mix(tone, text, .56), worstSurface, text);
    time = readable(mix(tone, text, .42), worstSurface, text);
    border = alpha(mix(album ? primary : tone, text, .28), 132);
    int focusTone = album ? primary : (light ? 0xffb2b7c0 : 0xff606775);
    // Restrained focus wash keeps white text readable even on a white cover.
    focus = mix(base, focusTone, .16);
    focusIcon = readable(icon, focus, text);
    int coral = light ? 0xffab3026 : 0xffff9282;
    active = readable(coral, worstSurface, text);
    focusActive = readable(coral, focus, text);
    int primaryAction = album ? primary : (AlbumBackdrop.usesPalette(theme) ? 0xffa5afbf : accent);
    int secondaryAction = album ? secondary : primaryAction;
    playGlyph = 0xff14121e;
    playStart = readable(mix(primaryAction, white, .55), playGlyph, white);
    playEnd = readable(mix(secondaryAction, white, .68), playGlyph, white);
    progress = readable(mix(secondaryAction, text, .48), worstSurface, text);
    // Keep the progress line distinguishable from the empty track even
    // after compositing the latter onto the compact translucent local bed.
    int trackColor = base;
    for (int i = 46; i >= 0; i--) {
      int candidate = mix(base, time, i / 100.);
      if (contrast(progress, mix(worstSurface, candidate, 220 / 255.)) >= 3.2) {
        trackColor = candidate;
        break;
      }
    }
    track = alpha(trackColor, 220);
  }
}
