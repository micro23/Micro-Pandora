package org.micro23.micropandora.tv32;

/** A conservative clip must not discard a single shader-live fragment. */
public class NebulaClipTest {
  static float smooth(float from, float to, float x) {
    float f = Math.max(0, Math.min(1, (x - from) / (to - from)));
    return f * f * (3 - 2 * f);
  }

  public static void main(String[] args) {
    for (int px : new int[] {1, 7, 137, 1912, 3824}) {
      for (int x = 0; x < px; x++) {
        if (x >= NebulaClip.lowX(px) && x < NebulaClip.highX(px)) continue;
        float u = (x + .5f) / px;
        if (smooth(.008f, .095f, Math.min(u, 1-u)) != 0) throw new AssertionError("Visible X clipped");
      }
    }
    for (float h : new float[] {.3f, 4f, 175f, 421f, 452f})
      for (float space : new float[] {0, .04f, 5, 50, 95, 300, 452})
        for (float title : new float[] {0, 40, 300})
          for (float scale : new float[] {.84f, 1.33f, 2, 4}) {
            int px = Math.max(1, Math.round(h * scale));
            for (int y = 0; y < px; y++) {
              if (y >= NebulaClip.lowY(px, h, space, title)
                  && y < NebulaClip.highY(px, h, space, title)) continue;
              for (int step = 0; step <= 5; step++) {
                float edge = Math.min(h * .76f, space * 1.76f);
                float blend = title <= 0 ? 0 : step / 5f;
                float panel = edge * (1 - blend) + space * 1.21f * blend;
                float fy = (y + .5f) / px * h / Math.max(1, panel);
                if (smooth(.01f, .14f, fy) * (1 - smooth(.84f, 1.06f, fy)) != 0) {
                  throw new AssertionError("Visible Y clipped");
                }
              }
            }
          }
    System.out.println("Nebula clip: panel, drawer, lyrics, title bounds and fractional buffer sizes passed");
  }
}
