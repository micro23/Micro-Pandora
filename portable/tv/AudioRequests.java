package org.micro23.micropandora.tv32;

import java.util.concurrent.ArrayBlockingQueue;
import java.util.concurrent.ThreadPoolExecutor;
import java.util.concurrent.TimeUnit;

/** A slow cover, search or station refresh must never occupy an audio worker. */
final class AudioRequests extends ThreadPoolExecutor {
  AudioRequests() {
    // Allow one abandoned connection to time out alongside a new selection.
    // If both are busy, only the latest unopened selection still matters.
    super(2, 2, 30, TimeUnit.SECONDS, new ArrayBlockingQueue<>(1), new DiscardOldestPolicy());
    allowCoreThreadTimeOut(true);
  }

  void clearPending() {
    getQueue().clear();
  }
}
