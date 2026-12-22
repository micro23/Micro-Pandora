package org.micro23.micropandora.tv32;

/** Conservative framebuffer bounds outside which embedded Nebula is transparent. */
final class NebulaClip {
  private static final int PAD = 2; // cover rounding and fragment derivative neighbors

  static int lowX(int width) {
    return Math.max(0, (int) Math.floor(width * .008f) - PAD);
  }

  static int highX(int width) {
    return Math.min(width, (int) Math.ceil(width * .992f) + PAD);
  }

  static int lowY(int height, float field, float space, float title) {
    float edge = Math.min(field * .76f, space * 1.76f);
    float center = title > 0 ? space * 1.21f : edge;
    float min = .01f * Math.max(1f, Math.min(edge, center)) / field;
    return Math.max(0, (int) Math.floor(height * min) - PAD);
  }

  static int highY(int height, float field, float space, float title) {
    float edge = Math.min(field * .76f, space * 1.76f);
    float center = title > 0 ? space * 1.21f : edge;
    float max = 1.06f * Math.max(1f, Math.max(edge, center)) / field;
    return Math.min(height, (int) Math.ceil(height * max) + PAD);
  }
}
