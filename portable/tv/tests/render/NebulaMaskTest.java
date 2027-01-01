package org.micro23.micropandora.tv32;

import java.util.Arrays;

/** Host-side pixel check. Run with the same classpath as ContourBench. */
public final class NebulaMaskTest {
  private static void verify(int width, int height, boolean alpha) {
    int[] pixels = new int[width * Field.NebulaMask.ROWS];
    byte[] bytes = new byte[pixels.length];
    int seen = 0;
    for (int y = 0; y < height; y += Field.NebulaMask.ROWS) {
      int count = width * Math.min(Field.NebulaMask.ROWS, height - y);
      Arrays.fill(bytes, (byte)0x5a);
      for (int i = 0; i < count; ++i) {
        int channel = (seen + i) & 255;
        // Keep unused channels distinct so an accidental green/blue read fails.
        pixels[i] = alpha ? (channel << 24) | 0x58d60a : 0xff0035dc | (channel << 16);
      }
      Field.NebulaMask.pack(pixels, bytes, count, alpha);
      for (int i = 0; i < bytes.length; i++) {
        int expected = i < count ? (seen + i) & 255 : 0x5a;
        if ((bytes[i] & 255) != expected) throw new AssertionError("Mask byte " + (seen + i));
      }
      seen += count;
    }
    if (seen != width * height) throw new AssertionError("Partial upload");
  }

  public static void main(String[] args) {
    verify(960, 512, false);
    verify(727, 140, true);
    verify(1, 1, false);
    verify(3, 17, true);
    System.out.println("Nebula mask red and alpha bytes passed");
  }
}
