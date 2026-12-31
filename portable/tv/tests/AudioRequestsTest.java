package org.micro23.micropandora.tv32;

import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;

public final class AudioRequestsTest {
  public static void main(String[] args) throws Exception {
    AudioRequests opens = new AudioRequests();
    CountDownLatch started = new CountDownLatch(2), release = new CountDownLatch(1);
    AtomicInteger played = new AtomicInteger();
    Runnable blocked = () -> {
      started.countDown();
      try { release.await(); }
      catch (InterruptedException e) { Thread.currentThread().interrupt(); }
    };
    try {
      opens.execute(blocked);
      opens.execute(blocked);
      if (!started.await(5, TimeUnit.SECONDS)) throw new AssertionError("Second pick blocked");
      opens.execute(() -> played.addAndGet(100));
      opens.clearPending();
      if (!opens.getQueue().isEmpty()) throw new AssertionError("Sign-out left audio queued");
      opens.execute(() -> played.addAndGet(10));
      opens.execute(played::incrementAndGet);
      release.countDown();
      opens.shutdown();
      if (!opens.awaitTermination(5, TimeUnit.SECONDS) || played.get() != 1)
        throw new AssertionError("Stale audio selection started");
    } finally {
      release.countDown();
      opens.shutdownNow();
    }
  }
}
