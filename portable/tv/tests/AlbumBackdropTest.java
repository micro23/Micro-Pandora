package org.micro23.micropandora.tv32;

import java.util.Arrays;

final class AlbumBackdropTest {
  private static void need(boolean ok, String message) {
    if (!ok) throw new AssertionError(message);
  }

  private static void checkShading(int pigment) {
    int[] stops = AlbumBackdrop.shading(pigment);
    need((stops[2] >>> 24) < 90, "artwork underneath sleeve stays vivid");
    for (int y = 0; y < 540; y++) {
      double at = y * (stops.length - 1) / 540.;
      int i = (int)at;
      double alpha = (stops[i] >>> 24) * (1 - (at-i)) + (stops[i+1] >>> 24) * (at-i);
      // An all-white patch is the brightest possible pixel beneath a label.
      int background = TransportPalette.mix(0xffffffff, stops[i], alpha / 255.);
      if (y <= 33 || (y >= 202 && y <= 352))
        need(TransportPalette.contrast(background, 0xfffcfaff) >= 4.5, "header and track text");
      if (y >= 255 && y <= 365)
        need(TransportPalette.contrast(background, 0xffd6d4d8) >= 4.5, "muted credits");
    }
  }

  public static void main(String[] args) {
    for (int theme = 0; theme < 3; theme++)
      for (int mode = 0; mode <= 8; mode++) {
        need(!AlbumBackdrop.original(theme, mode, false), "no cover available");
        need(AlbumBackdrop.original(theme, mode, true) == (theme == 0 && mode == 7),
            "only Album cover with Off restores the original");
      }
    int size = AlbumBackdrop.WIDTH;
    int[] samples = new int[size * size];
    for (int c : new int[] {0xff000000, 0xffffffff, 0xffff0000, 0xff00ff00, 0xff0000ff}) {
      checkShading(c);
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
