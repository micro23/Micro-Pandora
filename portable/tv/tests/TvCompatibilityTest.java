package org.micro23.micropandora.tv32;

final class TvCompatibilityTest {
  private static void check(boolean yes, String detail) {
    if (!yes) throw new AssertionError(detail);
  }

  private static void device(boolean fire, boolean chrome, int sdk, String release,
      String platform, boolean is64Bit, String expected, String... abis) {
    String label = TvCompatibility.platform(fire, chrome, release, sdk);
    check(label.startsWith(platform) && label.endsWith(release + " (API " + sdk + ")"), label);
    check(expected.equals(TvCompatibility.processAbi(is64Bit, abis)), label + " process ABI");
  }

  public static void main(String[] args) {
    for (int[] window : new int[][]{{960, 540}, {1280, 720}, {1366, 768}, {1920, 1080},
        {3840, 2160}, {720, 480}, {1024, 768}, {1280, 800}, {2160, 1080}, {800, 1280}}) {
      int w = window[0], h = window[1];
      int width = TvControlLayout.stageWidth(w, h);
      int height = TvControlLayout.stageHeight(w, h);
      check(width <= w && height <= h && (width == w || height == h), "fill available space");
      check(Math.abs(width * 9 - height * 16) <= 8, "aspect ratio at " + w + " × " + h);
      if (w * 9 == h * 16) check(width == w && height == h, "no change on 16:9 TVs");
    }
    String arm = "armeabi-v7a", arm64 = "arm64-v8a";
    device(true, false, 25, "7.1", "Fire OS 6", false, arm, arm);
    device(true, false, 28, "9", "Fire OS 7", false, arm, arm, "armeabi");
    device(true, false, 29, "10", "Fire OS 8", false, arm, arm64, arm);
    device(true, false, 30, "11", "Fire OS 8", false, arm, arm, "armeabi");
    device(false, true, 33, "13", "ChromeOS", true, arm64, "x86_64", arm64);
    device(false, false, 24, "7.0", "Android TV", false, "", "x86");
    device(false, false, 34, "14", "Android TV", true, "", arm);
    device(true, false, 37, "17", "Fire TV", true, arm64, arm64);
    for (int sdk = 24; sdk <= 37; sdk++) {
      device(false, false, sdk, "x", "Android TV", true, arm64, arm64, arm);
      device(false, false, sdk, "x", "Android TV", false, arm, arm64, arm);
      if (sdk >= 31 && sdk <= 36)
        device(true, false, sdk, "x", sdk <= 34 ? "Fire OS 14" : "Fire OS 16", true, arm64, arm64);
    }
    check(!TvCompatibility.handlesBack(0, false, 2, false, false, false), "system Back at root");
    for (int popup = 1; popup <= 5; popup++)
      check(TvCompatibility.handlesBack(popup, false, 2, false, false, false), "dialog " + popup);
    check(TvCompatibility.handlesBack(0, false, 4, false, false, false), "sections");
    check(TvCompatibility.handlesBack(0, false, 2, true, false, false), "search");
    check(TvCompatibility.handlesBack(0, false, 2, false, true, false), "filter");
    check(TvCompatibility.handlesBack(0, false, 2, false, false, true), "station drawer");
    check(TvCompatibility.handlesBack(0, true, 0, false, false, true), "fullscreen");

    for (int version : new int[]{0, 0x20000, 0x30000, 0x30002}) {
      TvCompatibility.Graphics graphics = new TvCompatibility.Graphics();
      graphics.reportedVersion(version);
      check(graphics.canStart() == (version != 0x20000), "live probe for unknown version");
      if (graphics.canStart()) {
        for (int mode = 0; mode < 8; mode++) check(!graphics.fallback(mode), "normal effects");
        graphics.shaderFailed(6);
        check(graphics.fallback(6) && !graphics.fallback(5), "isolate Prism failure");
        graphics.shaderFailed(1);
        for (int mode : new int[]{0, 1, 4}) check(graphics.fallback(mode), "shared contour program");
        check(!graphics.fallback(2), "Orbit still available");
        graphics.contextFailed();
      }
      for (int mode = 0; mode < 8; mode++)
        check(graphics.fallback(mode) == (mode != 3 && mode != 7), "Canvas and Off " + mode);
    }
    System.out.println("TV platform, process ABI, Back and graphics compatibility passed");
  }
}
