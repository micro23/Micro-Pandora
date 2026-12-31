package org.micro23.micropandora.tv32;

import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.os.Build;
import java.util.Arrays;

/** Exercise the actual fallback offline on an Android device without opening an activity. */
public final class CanvasBench {
  public static void main(String[] args) {
    TvCompatibility.Graphics graphics = new TvCompatibility.Graphics();
    graphics.contextFailed();
    if (!graphics.fallback(6) || graphics.fallback(3) || graphics.fallback(7))
      throw new AssertionError("Unexpected fallback selection");
    Bitmap bitmap = Bitmap.createBitmap(960, 540, Bitmap.Config.ARGB_8888);
    Canvas canvas = new Canvas(bitmap);
    Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
    float[] bands = new float[32];
    int[] pixels = new int[960 * 540];
    for (int ink : new int[]{Color.WHITE, Color.BLACK}) {
      for (int top : new int[]{84, 350}) {
        int last = 0;
        for (float level : new float[]{0, .42f, 1}) {
          bitmap.eraseColor(Color.TRANSPARENT);
          Arrays.fill(bands, level);
          Deck.canvasSpectrum(canvas, paint, bands, AlbumPalette.DEFAULT, ink, 48, top, 864, 420 - top);
          bitmap.getPixels(pixels, 0, 960, 0, 0, 960, 540);
          int count = 0;
          for (int i = 0; i < pixels.length; i++) {
            if (pixels[i] == 0) continue;
            if (i / 960 < top || i / 960 >= 420 || i % 960 < 48 || i % 960 >= 912)
              throw new AssertionError("Bar escaped stage");
            count++;
          }
          if (count <= last) throw new AssertionError("Blank or static spectrum");
          last = count;
        }
      }
    }
    bitmap.recycle();
    System.out.println("Canvas spectrum passed on " + Build.MODEL + " API " + Build.VERSION.SDK_INT);
  }
}
