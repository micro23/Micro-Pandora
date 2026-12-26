package org.micro23.micropandora.tv32;

public final class UpdateInstallPolicyTest {
  public static void main(String[] args) {
    for (int sdk : new int[] {24, 30, 31, 33, 36}) {
      for (int bitmask = 0; bitmask < 32; bitmask++) {
        boolean actual = UpdateInstallPolicy.mayAutomaticallyCommit(sdk,
            (bitmask & 1) != 0, (bitmask & 2) != 0, (bitmask & 4) != 0,
            (bitmask & 8) != 0, (bitmask & 16) != 0);
        if (actual != (sdk >= 31 && bitmask == 31))
          throw new AssertionError("Unexpected install policy: " + sdk + "/" + bitmask);
      }
    }
    for (long elapsed : new long[] {-1, 0, 99, 100, 101}) {
      for (boolean explicit : new boolean[] {false, true}) {
        for (boolean verified : new boolean[] {false, true}) {
          boolean actual = UpdateInstallPolicy.shouldRefresh(explicit, verified, elapsed, 100);
          if (actual != (explicit || !verified || elapsed < 0 || elapsed >= 100))
            throw new AssertionError("Incorrect refresh of cached release");
        }
      }
    }
    if (!UpdateInstallPolicy.shouldRefresh(true, true, 1, 100))
      throw new AssertionError("Explicit checks must use the feed even with a fresh cache");
    long now = 1_000_000_000L, minute = 60_000L;
    long interval = UpdateInstallPolicy.INTERVAL;
    if (UpdateInstallPolicy.checkDelay(now, 0, 0, 0) != 0
        || UpdateInstallPolicy.checkDelay(now, now + 1, 0, 0) != 0
        || UpdateInstallPolicy.checkDelay(now, now - interval, 0, 0) != 0
        || UpdateInstallPolicy.checkDelay(now, now - interval + 1, 0, 0) != 1
        || UpdateInstallPolicy.checkDelay(now, now, now + 1, 1) != 0)
      throw new AssertionError("Startup, clock correction or check deadline");
    int attempt = 0;
    for (int minutes : new int[] {5, 10, 20, 40, 80, 120, 120, 120}) {
      long delay = minute * minutes;
      if (UpdateInstallPolicy.checkDelay(now, now, now, ++attempt) != delay
          || UpdateInstallPolicy.checkDelay(now, now, now - delay, attempt) != 0)
        throw new AssertionError("Incorrect retry delay " + attempt);
    }
    long expired = now - UpdateInstallPolicy.INSTALL_TIMEOUT;
    if (UpdateInstallPolicy.expiredSession(true, now, expired)
        || UpdateInstallPolicy.expiredSession(false, now, expired + 1)
        || UpdateInstallPolicy.expiredSession(false, now, now + 1)
        || !UpdateInstallPolicy.expiredSession(false, now, expired))
      throw new AssertionError("Unsafe or stuck installation session");
    if (!UpdateInstallPolicy.newer(1047200, 1047300, 1047300)
        || UpdateInstallPolicy.newer(1047200, 1047200, 1047200)
        || UpdateInstallPolicy.newer(1047200, 1047100, 1047100)
        || UpdateInstallPolicy.newer(1047200, (1L << 32) + 1047300, 1047300)
        || UpdateInstallPolicy.newer(1047200, 1047400, 1047300)
        || UpdateInstallPolicy.newer(1047200, 1_000_000_000, 1_000_000_000))
      throw new AssertionError("Incorrect build accepted");
    System.out.println("Verified cache, rollback, retry, version and installer expiry policy passed");
    System.out.println("Automatic install permission gates: 160 cases passed");
  }
}
