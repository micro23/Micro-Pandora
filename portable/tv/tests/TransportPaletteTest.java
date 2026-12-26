package org.micro23.micropandora.tv32;

public final class TransportPaletteTest {
  static void check(boolean condition) { if (!condition) throw new AssertionError(); }

  public static void main(String[] args) {
    int[] fixtures = {0xff000000, 0xffffffff, 0xffff0000, 0xff00ff00, 0xff0000ff, 0xffffec86, 0xff102542, 0xff777777};
    for (int theme = 0; theme < AlbumBackdrop.NAMES.length; theme++) for (boolean art : new boolean[]{false, true})
      for (int a : fixtures) for (int b : fixtures) {
        TransportPalette p = new TransportPalette(theme, art, a, b, 0xff8384c8);
        check(TransportPalette.contrast(p.icon,p.worstSurface) >= 4.5);
        check(TransportPalette.contrast(p.time,p.worstSurface) >= 4.5);
        check(TransportPalette.contrast(p.progress,p.worstSurface) >= 4.5);
        check(TransportPalette.contrast(p.active,p.worstSurface) >= 4.5);
        check(TransportPalette.contrast(p.focusIcon,p.focus) >= 4.5);
        check(TransportPalette.contrast(p.focusActive,p.focus) >= 4.5);
        check(TransportPalette.contrast(p.playGlyph,p.playStart) >= 4.5);
        check(TransportPalette.contrast(p.playGlyph,p.playEnd) >= 4.5);
        // The footer no longer uses a shared plate. Under each glyph/time
        // there is the same high-alpha local surface. Test its actual
        // composited color across contrasting artwork/visualizer frames.
        for (int backdrop : fixtures) {
          int underGlyph = TransportPalette.mix(backdrop, p.surface, (p.surface >>> 24) / 255.);
          check(TransportPalette.contrast(p.icon, underGlyph) >= 4.5);
          check(TransportPalette.contrast(p.active, underGlyph) >= 4.5);
          check(TransportPalette.contrast(p.time, underGlyph) >= 4.5);
          check(TransportPalette.contrast(p.progress, underGlyph) >= 4.5);
          int underProgress = TransportPalette.mix(underGlyph, p.track, (p.track >>> 24) / 255.);
          check(TransportPalette.contrast(p.progress, underProgress) >= 3);
        }
        if (!art || !AlbumBackdrop.usesPalette(theme)) {
          TransportPalette neutral = new TransportPalette(theme,art,0xff000000,0xffffffff,0xff8384c8);
          check(p.base == neutral.base && p.icon == neutral.icon);
        }
        if (AlbumBackdrop.usesPalette(theme)) check(TransportPalette.luminance(p.base) < .15);
      }
    TransportPalette red = new TransportPalette(0,true,0xffff0000,0xffff6060,0xffffaaaa);
    TransportPalette blue = new TransportPalette(0,true,0xff0000ff,0xff6060ff,0xffaaaaff);
    check(red.base != blue.base && red.icon != blue.icon && red.playStart != blue.playStart);
    System.out.println("Album transport palette: 512 cases, readable text/progress/active/focus and neutral mode checked");
  }
}
