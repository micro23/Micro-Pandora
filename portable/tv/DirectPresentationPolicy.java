package org.micro23.micropandora.tv32;

/** Keep the production presentation change on the one physically validated Fire TV model. */
final class DirectPresentationPolicy {
  private static final int GLES_3 = 0x00030000;

  private DirectPresentationPolicy() {}

  static boolean supportedFireTv(String manufacturer, String model, String device, int glesVersion) {
    return "Amazon".equalsIgnoreCase(manufacturer) && "AFTKRT".equals(model)
        && "karat".equals(device) && glesVersion >= GLES_3;
  }

  static boolean useDirect(boolean comparison, boolean selectedComparisonMode, boolean supported,
      boolean liveGles3, boolean fullscreen, int visualizer) {
    if (!liveGles3 || !fullscreen
        || (visualizer != OrbitComparison.ORBIT && visualizer != OrbitComparison.NEBULA)) return false;
    return comparison ? selectedComparisonMode : supported;
  }
}
