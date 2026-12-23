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
    System.out.println("Verified-cache refresh policy: 20 cases passed");
    System.out.println("Automatic install permission gates: 160 cases passed");
  }
}
