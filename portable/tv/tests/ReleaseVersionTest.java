package org.micro23.micropandora.tv32;

public final class ReleaseVersionTest {
  static void check(String actual, String expected) {
    if (!actual.equals(expected)) throw new AssertionError(actual + " != " + expected);
  }
  public static void main(String[] args) {
    check(ReleaseVersion.label("1.4.62-tv", 1046200), "1.4.62-tv (Build 1046200)");
    check(ReleaseVersion.label("1.4.62-tv", 1046300), "1.4.62-tv (Build 1046300)");
    check(ReleaseVersion.label("1.4.62-tv", 5000000000L), "1.4.62-tv (Build 5000000000)");
    check(ReleaseVersion.label("1.4.62-tv", 0), "1.4.62-tv (Build unavailable)");
    check(ReleaseVersion.label(null, 1046200), "Build 1046200");
    check(ReleaseVersion.label(null, 0), "Version unavailable");
    System.out.println("Installed version/build labels: 6 cases passed");
  }
}
