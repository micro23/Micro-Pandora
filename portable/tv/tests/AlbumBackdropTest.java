package org.micro23.micropandora.tv32;

import java.util.Arrays;

final class AlbumBackdropTest {
  private static void need(boolean ok, String message) {
    if (!ok) throw new AssertionError(message);
  }

  private static void checkShading(int pigment, boolean effects) {
    int[] stops = AlbumBackdrop.shading(pigment, effects);
    if (!effects) need((stops[2] >>> 24) < 90, "Off keeps the vivid artwork");
    need((stops[1] >>> 24) < 150 && (stops[8] >>> 24) < 120, "artwork remains visible");
    for (int y = 0; y < 540; y++) {
      double at = y * (stops.length - 1) / 540.;
      int i = (int)at;
      double alpha = (stops[i] >>> 24) * (1 - (at-i)) + (stops[i+1] >>> 24) * (at-i);
      // An all-white patch is the brightest possible pixel beneath a label.
      int background = TransportPalette.mix(0xffffffff, stops[i], alpha / 255.);
      if (y <= 33 || (y >= (effects ? 120 : 202) && y <= 352))
        need(TransportPalette.contrast(background, 0xfffcfaff) >= 4.5, "header and track text");
      if (y >= (effects ? 174 : 255) && y <= 365)
        need(TransportPalette.contrast(background, 0xffd6d4d8) >= 4.5, "muted credits");
    }
  }

  public static void main(String[] args) {
    need(AlbumBackdrop.saved(-1) == AlbumBackdrop.COVER && AlbumBackdrop.saved(5) == AlbumBackdrop.COVER,
        "unrecognized selections reset to album cover");
    need(AlbumBackdrop.saved(0) == AlbumBackdrop.COVER && AlbumBackdrop.saved(1) == AlbumBackdrop.DARK
        && AlbumBackdrop.saved(2) == AlbumBackdrop.LIGHT, "saved themes retain their IDs");
    int selection = AlbumBackdrop.COVER;
    for (int current : new int[]{0, 3, 1, 2, 4}) {
      need(AlbumBackdrop.saved(selection) == current, "remember selection across restarts");
      need(!AlbumBackdrop.original(selection, false), "no artwork uses fallback");
      need(AlbumBackdrop.original(selection, true) == (current == 0),
          "album background is independent of effect");
      need(AlbumBackdrop.usesPalette(selection) == (current == 0 || current == 3),
          "both album backgrounds track colors");
      selection = AlbumBackdrop.next(selection);
    }
    need(selection == AlbumBackdrop.COVER, "remote cycle returns to cover");
    need(AlbumBackdrop.textureWidth(3840, 1536) == 960, "bounded 4K composition");
    need(AlbumBackdrop.textureWidth(1920, 640) == 640, "preserve the original pixels");
    need(AlbumBackdrop.textureWidth(640, 1024) == 640, "limit to available pixels");
    need(AlbumBackdrop.textureWidth(3840, 0) == AlbumBackdrop.WIDTH, "inexpensive wash");
    int size = AlbumBackdrop.WIDTH;
    int[] samples = new int[size * size];
    for (int c : new int[] {0xff000000, 0xffffffff, 0xffff0000, 0xff00ff00, 0xff0000ff}) {
      checkShading(c, false);
      checkShading(c, true);
      Arrays.fill(samples, c);
      int[] wash = AlbumBackdrop.from(samples);
      need(wash.length == size * AlbumBackdrop.HEIGHT && size * 9 == 16 * AlbumBackdrop.HEIGHT,
          "wide television backing texture");
      for (int pixel : wash) {
        need(pixel >>> 24 == 255, "opaque direct and standard paths");
        need(TransportPalette.contrast(pixel, 0xffcfcadd) > 7, "secondary text remains readable");
      }
      need(samples[0] == c, "palette samples were mutated");
    }
    // Lots of sharp white-on-black lettering should dissolve into the wash.
    for (int i = 0; i < samples.length; i++) samples[i] = (i & 1) == 0 ? -1 : 0xff000000;
    int[] wash = AlbumBackdrop.from(samples);
    int mid = AlbumBackdrop.HEIGHT / 2 * size + size / 2;
    need(Math.abs((wash[mid] & 255) - (wash[mid+1] & 255)) <= 1, "high-frequency art suppressed");
    Arrays.fill(samples, 0xffff0000);
    int red = AlbumBackdrop.from(samples)[mid];
    Arrays.fill(samples, 0xff0000ff);
    int blue = AlbumBackdrop.from(samples)[mid];
    need((red >> 16 & 255) > (blue >> 16 & 255) && (red & 255) < (blue & 255),
        "directional album tint retained");
    System.out.println("Original cover mode, shading, wash geometry, contrast, diffusion and tint passed");
  }
}
