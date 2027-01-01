package org.micro23.micropandora.tv32;

/** Exercise production decisions on the host. No installer, device or account is touched. */
public final class CompatibilityProbe {
  private static final String ARM = "armeabi-v7a", ARM64 = "arm64-v8a";

  private static void device(int api, String scenario, boolean process64, String... abis) {
    String abi = TvCompatibility.processAbi(process64, abis);
    long install = 0;
    for (int flags = 0; flags < 32; flags++) {
      if (UpdateInstallPolicy.mayAutomaticallyCommit(api, (flags & 1) != 0, (flags & 2) != 0,
          (flags & 4) != 0, (flags & 8) != 0, (flags & 16) != 0)) install |= 1L << flags;
    }
    for (String gpu : new String[]{"es2", "es3", "context", "shader"}) {
      TvCompatibility.Graphics caps = new TvCompatibility.Graphics();
      int version = gpu.equals("es2") ? 0x20000 : 0x30002;
      caps.reportedVersion(version);
      if (gpu.equals("context")) caps.contextFailed();
      if (gpu.equals("shader")) caps.shaderFailed(6);
      int fallback = 0;
      for (int mode = 0; mode < 8; mode++) {
        if (caps.fallback(mode)) fallback |= 1 << mode;
      }
      for (String model : new String[]{"generic", "qualified"}) {
        boolean allowed = DirectPresentationPolicy.supportedFireTv("Amazon", "AFTKRT",
            model.equals("qualified") ? "karat" : "other", version);
        int full = 0, panel = 0;
        for (int mode = 0; mode < 8; mode++) {
          if (DirectPresentationPolicy.useDirect(false, false, allowed, caps.canStart(), true, mode))
            full |= 1 << mode;
          if (DirectPresentationPolicy.useDirect(false, false, allowed, caps.canStart(), false, mode))
            panel |= 1 << mode;
        }
        System.out.println("compat " + api + " " + scenario + " " + gpu + " " + model
            + " " + (abi.isEmpty() ? "none" : abi) + " " + install + " " + fallback
            + " " + full + " " + panel);
      }
    }
  }

  public static void main(String[] args) {
    for (int api = 24; api <= 37; api++) {
      device(api, "arm32", false, ARM);
      device(api, "arm64", true, ARM64);
      device(api, "dual32", false, ARM64, ARM);
      device(api, "dual64", true, ARM64, ARM);
      device(api, "x86", false, "x86");
      device(api, "mismatch", true, ARM);
    }
  }
}
