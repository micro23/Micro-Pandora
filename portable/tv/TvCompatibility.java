package org.micro23.micropandora.tv32;

/** Runtime capabilities are independent of the brand printed on a TV or its remote. */
final class TvCompatibility {
  private TvCompatibility() {}

  // A 64-bit SoC can run a 32-bit OS or a 32-bit installation on a dual-ABI OS.
  static String processAbi(boolean is64Bit, String[] supported) {
    String expected = is64Bit ? "arm64-v8a" : "armeabi-v7a";
    for (String abi : supported) if (expected.equals(abi)) return expected;
    return "";
  }

  static String platform(boolean fire, boolean chrome, String release, int sdk) {
    String version = release + " (API " + sdk + ")";
    if (chrome) return "ChromeOS · Android " + version;
    if (!fire) return "Android TV " + version;
    // Fire OS family from Amazon's API table. Never infer a firmware revision.
    String family = sdk == 25 ? "6" : sdk == 28 ? "7" : sdk == 29 || sdk == 30 ? "8"
        : sdk >= 31 && sdk <= 34 ? "14" : sdk == 35 || sdk == 36 ? "16" : "";
    return (family.isEmpty() ? "Fire TV" : "Fire OS " + family) + " · Android " + version;
  }

  static boolean handlesBack(int popup, boolean full, int zone, boolean results,
      boolean filtered, boolean hasTrack) {
    // At the unfiltered launch grid Android owns Back, including its exit animation.
    return popup != 0 || full || zone != 2 || results || filtered || hasTrack;
  }

  /** Per player, UI thread only. A failed shader must not disable unrelated effects. */
  static final class Graphics {
    private boolean unavailable;
    private int failed;

    void reportedVersion(int version) {
      // Some vendors report zero. Let the live EGL probe decide in that case.
      if (version > 0 && version < 0x30000) unavailable = true;
    }

    void contextFailed() { unavailable = true; }
    boolean canStart() { return !unavailable; }

    void shaderFailed(int mode) {
      // Spectrum, Mirror and Echo share the same contour program.
      int contours = (1 << 0) | (1 << 1) | (1 << 4);
      failed |= (contours & (1 << mode)) != 0 ? contours : 1 << mode;
    }

    boolean fallback(int mode) {
      return mode != 3 && mode != 7 && (unavailable || (failed & (1 << mode)) != 0);
    }

    String description(int mode, boolean running) {
      if (mode == 7) return "Visuals off";
      if (mode == 3) return "Starling · Canvas";
      if (fallback(mode)) return "Spectrum · Canvas fallback";
      return running ? "OpenGL ES 3 active" : "OpenGL ES 3 pending";
    }
  }
}
