package org.micro23.micropandora.tv32;

import static android.opengl.EGL14.*;
import static android.opengl.GLES30.*;

import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Color;
import android.opengl.*;
import java.io.File;
import java.nio.ByteBuffer;
import java.util.Arrays;
import java.util.Locale;
import java.util.Scanner;

/** On-device GLES comparison. Uses a pbuffer, no activity, playback, or user session. */
public final class PrismBench {
  private static final String VERTEX =
      "#version 300 es\nout vec2 qt_TexCoord0;void main(){"
      + "vec2 v=vec2(float((gl_VertexID<<1)&2),float(gl_VertexID&2));"
      + "qt_TexCoord0=vec2(v.x,1.-v.y);gl_Position=vec4(v*2.-1.,0.,1.);}";

  private static String read(String name) throws Exception {
    try (Scanner scanner = new Scanner(new File(name), "UTF-8").useDelimiter("\\A")) {
      return scanner.next();
    }
  }

  private static void uniform(int program, String name, float a, float b, float c, float d) {
    glUniform4f(glGetUniformLocation(program, name), a, b, c, d);
  }

  private static int pixelHash() {
    ByteBuffer samples = ByteBuffer.allocateDirect(1920 * 1080 * 4);
    glReadPixels(0, 0, 1920, 1080, GL_RGBA, GL_UNSIGNED_BYTE, samples);
    int lit = 0, hash = 1;
    for (int i = 0; i < samples.capacity(); i += 4 * 17) {
      int r = samples.get(i) & 255, g = samples.get(i + 1) & 255, b = samples.get(i + 2) & 255;
      if (r + g + b > 170) lit++;
      hash = hash * 31 + (r << 16) + (g << 8) + b;
    }
    if (lit < 100) throw new AssertionError("Blank Prism frame");
    return hash;
  }

  private static void measure(int p, PrismRenderer mesh, int ink, boolean full) {
    float w = full ? 956 : 932, h = full ? 452 : 119;
    float size = full ? Math.min(.41f*w, .815f*h) : .94f*h;
    float r = Color.red(ink)/255f, g = Color.green(ink)/255f, b = Color.blue(ink)/255f;
    glViewport(full ? 4 : 28, full ? 172 : 146, (int)w*2, (int)h*2);
    glUseProgram(p);
    glUniform1f(glGetUniformLocation(p, "qt_Opacity"), 1);
    uniform(p, "optics", w, h, size, 0);
    uniform(p, "pigment", r, g, b, 1);
    uniform(p, "spread", .23f*h, .21f*h, .32f, .26f);
    uniform(p, "lowerBands", .34f, .38f, .12f, .55f);
    uniform(p, "upperBands", .42f, .64f, .26f, .37f);
    uniform(p, "lowTravel", .12f, .25f, .87f, .36f);
    uniform(p, "highTravel", .8f, .72f, .33f, .28f);
    uniform(p, "lowAttack", .28f, .64f, .1f, .23f);
    uniform(p, "highAttack", .13f, .75f, .41f, .46f);
    double[] samples = new double[19];
    int quiet = 0;
    for (int i = -4; i < samples.length; i++) {
      long begin = System.nanoTime();
      glClear(GL_COLOR_BUFFER_BIT);
      uniform(p, "music", .66f, .18f, 2.61f, i == -2 ? 0 : .52f);
      if (mesh == null) {
        glEnable(GL_BLEND);
        glBlendFunc(GL_ONE, GL_ONE_MINUS_SRC_ALPHA);
        glDrawArrays(GL_TRIANGLES, 0, 3);
        glDisable(GL_BLEND);
      } else {
        mesh.draw(w, h, size, r, g, b);
      }
      glFinish();
      if (i >= 0) samples[i] = (System.nanoTime()-begin)/1e6;
      // Readback is excluded from the timed frames. Hold the clock still
      // to make sure a change of audio energy alone changes the spectrum.
      if (i == -2) quiet = pixelHash();
      if (i == -1 && quiet == pixelHash()) throw new AssertionError("Unresponsive spectrum");
      if (glGetError() != GL_NO_ERROR) throw new AssertionError("Prism draw failed");
    }
    Arrays.sort(samples);
    System.out.printf(Locale.ROOT, "%s %s p50 %.2f ms p90 %.2f ms%n",
        mesh == null ? "single pass" : "mesh", full ? "full" : "panel", samples[9], samples[17]);
  }

  public static void main(String[] args) throws Exception {
    Bitmap cover = BitmapFactory.decodeFile(args[0]);
    int[] pixels = new int[48*48];
    Bitmap.createScaledBitmap(cover, 48, 48, true).getPixels(pixels, 0, 48, 0, 0, 48, 48);
    int ink = AlbumPalette.sample(pixels).luminous(.16f);
    EGLDisplay d = eglGetDisplay(EGL_DEFAULT_DISPLAY);
    int[] n = new int[2];
    if (!eglInitialize(d,n,0,n,1)) throw new AssertionError("EGL initialization failed");
    EGLConfig[] cfg = new EGLConfig[1];
    int[] attrs = {EGL_RED_SIZE,8,EGL_GREEN_SIZE,8,EGL_BLUE_SIZE,8,EGL_ALPHA_SIZE,8,
        EGL_RENDERABLE_TYPE,64,EGL_SURFACE_TYPE,EGL_PBUFFER_BIT,EGL_NONE};
    if (!eglChooseConfig(d,attrs,0,cfg,0,1,n,0) || n[0] == 0) throw new AssertionError("GLES3 config");
    EGLContext context = eglCreateContext(d,cfg[0],EGL_NO_CONTEXT,
        new int[]{EGL_CONTEXT_CLIENT_VERSION,3,EGL_NONE},0);
    EGLSurface surface = eglCreatePbufferSurface(d,cfg[0],
        new int[]{EGL_WIDTH,1920,EGL_HEIGHT,1080,EGL_NONE},0);
    try {
      if (!eglMakeCurrent(d,surface,surface,context)) throw new AssertionError("GLES3 surface");
      System.out.println(glGetString(GL_RENDERER));
      int fallback = SaturnRenderer.program(VERTEX, read("prism-beam.frag"));
      PrismRenderer mesh = new PrismRenderer(BitmapFactory.decodeFile("prism-plate.png"),
          read("prism-light.vert"));
      for (boolean full : new boolean[]{true, false}) {
        measure(fallback, null, ink, full);
        measure(mesh.light, mesh, ink, full);
      }
    } finally {
      eglMakeCurrent(d,EGL_NO_SURFACE,EGL_NO_SURFACE,EGL_NO_CONTEXT);
      eglDestroySurface(d,surface);
      eglDestroyContext(d,context);
      eglTerminate(d);
    }
  }
}
