package org.micro23.micropandora.tv32;

import android.graphics.*;
import android.os.SystemClock;
import android.util.LruCache;
import java.util.*;
import java.util.concurrent.*;

/** UI-thread cache. Only visible rows request work, with no backlog during fast scrolling. */
final class StationArt {
  private final Deck deck;
  private final ExecutorService workers = Executors.newFixedThreadPool(2);
  private final Set<String> pending = new HashSet<>();
  private final LruCache<String, Long> retry = new LruCache<>(100);
  private final LruCache<String, Bitmap> cache =
      new LruCache<String, Bitmap>(6 * 1024 * 1024) {
        @Override
        protected int sizeOf(String key, Bitmap image) {
          return image.getAllocationByteCount();
        }
      };

  StationArt(Deck deck) {
    this.deck = deck;
  }

  Bitmap get(String url) {
    if (url.isEmpty() || workers.isShutdown()) return null;
    Bitmap hit = cache.get(url);
    if (hit != null || pending.size() >= 2 || pending.contains(url)) return hit;
    Long after = retry.get(url);
    if (after != null && SystemClock.elapsedRealtime() < after) return null;
    pending.add(url);
    workers.execute(
        () -> {
          Bitmap photo = load(url);
          deck.p.ui(
              () -> {
                if (workers.isShutdown()) return;
                pending.remove(url);
                if (photo != null) cache.put(url, photo);
                else retry.put(url, SystemClock.elapsedRealtime() + 60000L);
                if (deck.popup == 5 || (deck.side && !deck.full)) deck.invalidate();
              });
        });
    return null;
  }

  private Bitmap load(String url) {
    try {
      byte[] bytes = deck.p.engine.callAttr("station_art", url).toJava(byte[].class);
      if (bytes.length == 0) return null;
      BitmapFactory.Options options = new BitmapFactory.Options();
      options.inJustDecodeBounds = true;
      BitmapFactory.decodeByteArray(bytes, 0, bytes.length, options);
      int edge = Math.max(options.outWidth, options.outHeight);
      if (edge < 1 || edge > 8192) return null;
      options.inJustDecodeBounds = false;
      options.inSampleSize = 1;
      // Fit 16 visible 288px ARGB cards plus two in-flight images.
      // Cap the cached image so a full page still fits the Fire Stick cache.
      while (edge / (options.inSampleSize * 2) >= 256) options.inSampleSize *= 2;
      Bitmap photo = BitmapFactory.decodeByteArray(bytes, 0, bytes.length, options);
      if (photo != null) {
        int longest = Math.max(photo.getWidth(), photo.getHeight());
        if (longest > 288) {
          float scale = 288f / longest;
          photo = Bitmap.createScaledBitmap(photo, Math.max(1, Math.round(photo.getWidth() * scale)),
              Math.max(1, Math.round(photo.getHeight() * scale)), true);
        }
        photo.prepareToDraw();
      }
      return photo;
    } catch (Exception ignored) {
      return null;
    }
  }

  void close() {
    workers.shutdownNow();
    cache.evictAll();
  }
}
