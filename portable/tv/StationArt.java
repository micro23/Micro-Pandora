package org.micro23.micropandora.tv32;

import android.graphics.*;
import android.os.SystemClock;
import android.util.LruCache;
import java.util.concurrent.*;

/** Decode off the UI thread. The grid, drawer and editor share decoded images. */
final class StationArt {
  private final Deck deck;
  private final StationArtQueue queue = new StationArtQueue();
  private final ThreadPoolExecutor workers;
  private final LruCache<String, Long> searchRetry = new LruCache<>(32);
  private final LruCache<String, Long> retry = new LruCache<>(100);
  // Keep the rounded-corner shader with its decoded bitmap. Grids and
  // drawers can be repainted often for playback, focus and scrolling titles.
  private static final class Sleeve {
    final Bitmap image;
    final RectF bounds = new RectF();
    BitmapShader shader;

    Sleeve(Bitmap image) {
      this.image = image;
    }
  }

  private final Matrix transform = new Matrix();
  private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG | Paint.FILTER_BITMAP_FLAG);
  private final LruCache<String, Sleeve> cache =
      new LruCache<String, Sleeve>(6 * 1024 * 1024) {
        @Override
        protected int sizeOf(String key, Sleeve sleeve) {
          return sleeve.image.getAllocationByteCount();
        }
      };

  StationArt(Deck deck) {
    this.deck = deck;
    int limit = 2 * StationArtQueue.PER_LANE;
    workers = new ThreadPoolExecutor(limit, limit, 30, TimeUnit.SECONDS, new ArrayBlockingQueue<>(limit),
        runnable -> new Thread(() -> {
          android.os.Process.setThreadPriority(android.os.Process.THREAD_PRIORITY_BACKGROUND);
          runnable.run();
        }, "StationArt"));
    workers.allowCoreThreadTimeOut(true);
  }

  void begin() {
    queue.begin();
  }

  Bitmap get(String url, String savedKey) {
    Sleeve sleeve = lookup(url, savedKey, true, true);
    return sleeve == null ? null : sleeve.image;
  }

  Bitmap cached(String key) {
    Sleeve sleeve = cache.get(key);
    return sleeve == null ? null : sleeve.image;
  }

  boolean draw(Canvas canvas, String[] row, RectF bounds, float radius) {
    Sleeve sleeve = lookup(row[2], row[3], true, !StationGrid.radio(row[0]) || deck.savedRadio.containsKey(row[0]));
    if (sleeve == null) return false;
    if (StationGrid.radio(row[0]) && sleeve.image.getHeight() != sleeve.image.getWidth()) {
      deck.radioImage(sleeve.image, bounds.left, bounds.top, bounds.width());
      return true;
    }
    if (sleeve.shader == null) {
      sleeve.shader = new BitmapShader(sleeve.image, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP);
    }
    if (!sleeve.bounds.equals(bounds)) {
      transform.setScale(bounds.width() / sleeve.image.getWidth(),
          bounds.height() / sleeve.image.getHeight());
      transform.postTranslate(bounds.left, bounds.top);
      sleeve.shader.setLocalMatrix(transform);
      sleeve.bounds.set(bounds);
    }
    if (StationGrid.radio(row[0]) && sleeve.image.hasAlpha()) {
      paint.setColor(Deck.LOGO_BACKING);
      canvas.drawRoundRect(bounds, radius, radius, paint);
    }
    paint.setShader(sleeve.shader);
    canvas.drawRoundRect(bounds, radius, radius, paint);
    paint.setShader(null);
    return true;
  }

  void warm(String[] row) {
    if (!row[3].isEmpty()) lookup(row[2], row[3], false, false);
  }

  private Sleeve lookup(String url, String savedKey, boolean visible, boolean networkAllowed) {
    if (url.isEmpty()) return null;
    boolean saved = !savedKey.isEmpty();
    // Saved keys are digests. Search URLs are transient and cannot mask
    // a future saved request to persist the same image.
    String key = saved ? savedKey : url;
    Sleeve hit = cache.get(key);
    if (hit != null) return hit;
    Long after = (saved ? retry : searchRetry).get(url);
    if (after == null || SystemClock.elapsedRealtime() >= after) {
      // An eight-column grid uses ~190 physical pixels per cover at 1080p.
      // Fit 16 cards and both adjacent rows within the same 6 MiB budget.
      int count = saved ? Math.max(deck.p.rows.length(), deck.entries.size()) : deck.entries.size();
      queue.want(key, url, count > 16 ? 208 : 288, saved, visible, networkAllowed);
    }
    return null;
  }

  void end() {
    queue.end();
    pump();
  }

  private void pump() {
    // onResume redraws the current viewport. Never drain an old page
    // in the background while someone is using another app.
    if (workers.isShutdown() || !deck.p.foreground) return;
    StationArtQueue.Request next;
    while ((next = queue.take()) != null) {
      StationArtQueue.Request task = next;
      workers.execute(() -> {
        Bitmap photo = load(task);
        deck.p.ui(() -> {
          if (workers.isShutdown()) return;
          boolean finished = photo != null || !task.disk;
          queue.complete(task, photo != null);
          if (photo != null) cache.put(task.key, new Sleeve(photo));
          else if (finished)
            (task.saved ? retry : searchRetry).put(task.url, SystemClock.elapsedRealtime() + 60000L);
          if (finished && task.visible && deck.p.foreground) deck.invalidate();
          // Start the next load immediately. Do not wait for another frame.
          pump();
        });
      });
    }
  }

  private Bitmap load(StationArtQueue.Request task) {
    try {
      byte[] bytes = deck.p.engine.callAttr("station_art", task.url, task.saved, task.disk)
          .toJava(byte[].class);
      if (bytes.length == 0) return null;
      Bitmap image = decode(bytes, task.edge);
      // Header probes cannot detect every truncated or unsupported image.
      if (image == null && task.saved) deck.p.engine.callAttr("invalid_station_art", task.url);
      return image;
    } catch (Exception ignored) {
      return null;
    }
  }

  private static Bitmap decode(byte[] bytes, int target) {
    BitmapFactory.Options options = new BitmapFactory.Options();
    options.inJustDecodeBounds = true;
    BitmapFactory.decodeByteArray(bytes, 0, bytes.length, options);
    int edge = Math.max(options.outWidth, options.outHeight);
    if (edge < 1 || edge > 8192) return null;
    options.inJustDecodeBounds = false;
    options.inSampleSize = 1;
    while (edge / (options.inSampleSize * 2) >= Math.min(target, 256)) options.inSampleSize *= 2;
    Bitmap photo = BitmapFactory.decodeByteArray(bytes, 0, bytes.length, options);
    if (photo != null) {
      int longest = Math.max(photo.getWidth(), photo.getHeight());
      if (longest > target) {
        float scale = (float) target / longest;
        photo = Bitmap.createScaledBitmap(photo, Math.max(1, Math.round(photo.getWidth() * scale)),
            Math.max(1, Math.round(photo.getHeight() * scale)), true);
      }
      photo.prepareToDraw();
    }
    return photo;
  }

  void close() {
    workers.shutdownNow();
    cache.evictAll();
  }
}
