package org.micro23.micropandora.tv32;

import static java.lang.Math.*;
import android.graphics.Bitmap;
import android.graphics.Color;

/** Sample once on the decoding worker. No pixel readback or HSV scan in the UI callback. */
final class TrackArtwork {
  final Bitmap cover, backdrop;
  final AlbumPalette colors;
  final int[] controls;

  TrackArtwork(Bitmap image) {
    cover = image;
    image.prepareToDraw();
    Bitmap tiny = Bitmap.createScaledBitmap(image, AlbumBackdrop.WIDTH, AlbumBackdrop.WIDTH, false);
    int[] pixels = new int[AlbumBackdrop.WIDTH * AlbumBackdrop.WIDTH];
    tiny.getPixels(pixels, 0, AlbumBackdrop.WIDTH, 0, 0, AlbumBackdrop.WIDTH, AlbumBackdrop.WIDTH);
    if (tiny != image) tiny.recycle();
    colors = AlbumPalette.sample(pixels);
    controls = controls(pixels);
    backdrop = Bitmap.createBitmap(AlbumBackdrop.from(pixels), AlbumBackdrop.WIDTH,
        AlbumBackdrop.HEIGHT, Bitmap.Config.ARGB_8888);
    backdrop.setHasAlpha(false);
    backdrop.prepareToDraw();
  }

  private static int[] controls(int[] pix) {
    int[] sw = new int[5];
    float[] hsv = new float[3];
    int[] bins = new int[24], tones = new int[24];
    float[] best = new float[24];
    for (int i = 0; i < pix.length; i++) {
      Color.colorToHSV(pix[i], hsv);
      if (hsv[1] < .10f || hsv[2] < .12f) continue;
      int group = (int) hsv[0] / 15 % 24;
      bins[group]++;
      float score = hsv[1] * .55f + .45f * (1 - abs(hsv[2] - .82f));
      if (score > best[group]) {
        best[group] = score;
        hsv[2] = max(.64f, hsv[2]);
        hsv[1] = min(.78f, hsv[1]);
        tones[group] = Color.HSVToColor(hsv);
      }
    }
    for (int j = 0; j < 5; j++) {
      int chosen = -1;
      float high = 0;
      for (int k = 0; k < 24; k++) {
        float v = best[k] * (float) sqrt(bins[k]);
        if (v > high) {
          high = v;
          chosen = k;
        }
      }
      if (chosen < 0) {
        sw[j] = j == 0 ? 0xff6354ca : Deck.mix(sw[0], Deck.WHITE, j * .09f);
        continue;
      }
      sw[j] = tones[chosen];
      for (int k = -1; k <= 1; k++) bins[(chosen + k + 24) % 24] = 0;
    }
    return new int[] {sw[0], Deck.mix(sw[0], sw[1], .62f), Deck.mix(sw[2], Deck.WHITE, .16f), sw[1], sw[0]};
  }
}
