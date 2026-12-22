package org.micro23.micropandora.tv32;

final class DirectPresentationPolicyTest {
  static final int ES2 = 0x20000, ES3 = 0x30000, ES32 = 0x30002;

  static void need(boolean condition, String message) {
    if (!condition) throw new AssertionError(message);
  }

  public static void main(String[] args) {
    need(DirectPresentationPolicy.supportedFireTv("Amazon", "AFTKRT", "karat", ES3)
        && DirectPresentationPolicy.supportedFireTv("amazon", "AFTKRT", "karat", ES32),
        "accept the exact qualified model advertising GLES 3.x");
    need(!DirectPresentationPolicy.supportedFireTv("Other brand", "AFTKRT", "karat", ES32)
        && !DirectPresentationPolicy.supportedFireTv("Amazon", "AFTKA", "karat", ES32)
        && !DirectPresentationPolicy.supportedFireTv("Amazon", "AFTKRT", "other", ES32)
        && !DirectPresentationPolicy.supportedFireTv("Amazon", "AFTKRT", "karat", ES2)
        && !DirectPresentationPolicy.supportedFireTv(null, null, null, 0),
        "wrong/unknown hardware or inadequate capability remains on TextureView");
    for (int mode = 0; mode <= 8; mode++) {
      boolean wanted = mode == OrbitComparison.ORBIT || mode == OrbitComparison.NEBULA;
      need(DirectPresentationPolicy.useDirect(false, false, true, true, true, mode) == wanted,
          "only qualified fullscreen Orbit and Nebula use the production path");
      need(!DirectPresentationPolicy.useDirect(false, true, false, true, true, mode),
          "QA selection cannot reach unsupported production hardware");
      need(!DirectPresentationPolicy.useDirect(false, false, true, false, true, mode),
          "advertised GLES 3.x is not enough without a working live context");
      need(!DirectPresentationPolicy.useDirect(false, false, true, true, false, mode),
          "embedded visualizers retain legacy appearance and composition");
      need(!DirectPresentationPolicy.useDirect(true, false, true, true, true, mode)
          && DirectPresentationPolicy.useDirect(true, true, false, true, true, mode) == wanted,
          "an explicit private comparison still has an uncontaminated control");
    }
    System.out.println("Direct presentation gate passed: exact hardware, working GLES 3, fullscreen mode and QA control isolation");
  }
}
