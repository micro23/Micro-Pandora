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
    System.out.println("Automatic install permission gates: 160 cases passed");
  }
}
