package org.micro23.micropandora.tv32;

import static android.opengl.EGL14.*;
import static android.opengl.GLES30.*;

import android.animation.ValueAnimator;
import android.graphics.*;
import android.os.Build;
import android.os.SystemClock;
import android.provider.Settings;
import android.opengl.*;
import android.util.Log;
import android.view.*;
import java.io.*;
import java.util.*;

final class Field extends TextureView implements TextureView.SurfaceTextureListener {

  volatile Renderer renderer;
  volatile Frame frame;
  private long lastMotionCheck = -1000;
  private boolean animateSurface = true;

  private boolean orbitMotionAllowed() {
    if (Build.VERSION.SDK_INT >= 26) return ValueAnimator.areAnimatorsEnabled();
    // Android 7 does not expose areAnimatorsEnabled. Use the system-wide
    // animation scale, with a short cache off the GLES thread.
    long now = SystemClock.uptimeMillis();
    if (now - lastMotionCheck >= 1000) {
      lastMotionCheck = now;
      animateSurface = Settings.Global.getFloat(getContext().getContentResolver(),
          Settings.Global.ANIMATOR_DURATION_SCALE, 1f) != 0f;
    }
    return animateSurface;
  }

  synchronized void submit(Frame next) {

    if ((next.mode == 3 || next.mode == 7) && frame != null && frame.mode == next.mode) return;
    next.animatePlanet = next.mode == 2 && orbitMotionAllowed();
    frame = next;
    notifyAll();
  }

  static class Frame {
    int mode, position;
    float left, top, right, bottom, center, space, safe, phase, beat, age, bass, mid, high, voice;
    boolean playing, full, animatePlanet;
    float[] values, peaks, coarse, front, impulse;
    float flash, body, air, energy, vocal;

    AlbumPalette visualColors;
    float[][] history;
    float[] latest;
    float[] orbitAttack;
  }

  Field(Player p) {
    super(p);

    setOpaque(false);
    setSurfaceTextureListener(this);
  }

  public void onSurfaceTextureAvailable(SurfaceTexture surface, int w, int h) {
    surface.setDefaultBufferSize(1920, 1080);
    renderer = new Renderer(surface);
    renderer.start();
  }

  public void onSurfaceTextureUpdated(SurfaceTexture s) {}

  public void onSurfaceTextureSizeChanged(SurfaceTexture s, int w, int h) {
    Renderer r = renderer;
    int width = r == null ? 1920 : r.width;
    s.setDefaultBufferSize(width, width * 9 / 16);
  }

  public boolean onSurfaceTextureDestroyed(SurfaceTexture s) {
    if (renderer == null) return true;
    synchronized (this) {
      renderer.done = true;
      notifyAll();
    }
    renderer = null;
    return false;
  }

  class Renderer extends Thread {
    final SurfaceTexture surface;
    volatile boolean done;
    int program;
    float sx, sy;
    volatile int width = 1920;
    final Contours contours = new Contours();
    SaturnRenderer saturn;
    final SaturnMotion.OrbitClock orbit = new SaturnMotion.OrbitClock();
    boolean saturnBad;
    final RenderBudget budget = new RenderBudget();
    final int[] programs = new int[8], textures = new int[7];
    final Map<String, Integer> locs = new HashMap<>();
    AlbumPalette last;
    final java.nio.ByteBuffer palettePixels=java.nio.ByteBuffer.allocateDirect(AlbumPalette.SIZE*4*4);

    Renderer(SurfaceTexture s) {
      surface = s;
    }

    int shader(int type, String text) {
      int s = glCreateShader(type);
      glShaderSource(s, text);
      glCompileShader(s);
      int[] status = {0};
      glGetShaderiv(s, GL_COMPILE_STATUS, status, 0);
      if (status[0] == 0) throw new RuntimeException(glGetShaderInfoLog(s));
      return s;
    }

    int make(String name) throws Exception {
      String src;
      try (Scanner scan =
          new Scanner(getContext().getAssets().open(name + ".frag"), "UTF-8").useDelimiter("\\A")) {
        src = scan.next();
      }
      int v =
          shader(
              GL_VERTEX_SHADER,
              name.equals("contours")
                  ? Contours.VERTEX
                  : name.equals("prism-beam")
                      ? "#version 300 es\n"
                            + "out vec2 qt_TexCoord0;uniform vec4 ray;uniform float breadth;void"
                            + " main(){vec2 uv=vec2(float(gl_VertexID &"
                            + " 1),float(gl_VertexID>>1));qt_TexCoord0=uv;vec2"
                            + " d=normalize(ray.zw-ray.xy);vec2"
                            + " p=mix(ray.xy,ray.zw,uv.x)+vec2(-d.y,d.x)*(uv.y-.5)*breadth;gl_Position=vec4(p.x/480.-1.,1.-p.y/270.,0.,1.);}"
                      : "#version 300 es\n"
                            + "out vec2 qt_TexCoord0;void main(){ vec2"
                            + " p=vec2(float((gl_VertexID<<1)&2),float(gl_VertexID&2));qt_TexCoord0=vec2(p.x,1.-p.y);gl_Position=vec4(p*2.-1.,0.,1.);}");
      int f = shader(GL_FRAGMENT_SHADER, src);
      int p = glCreateProgram();
      glAttachShader(p, v);
      glAttachShader(p, f);
      glLinkProgram(p);
      glDeleteShader(v);
      glDeleteShader(f);
      int[] status = {0};
      glGetProgramiv(p, GL_LINK_STATUS, status, 0);
      if (status[0] == 0) throw new RuntimeException(glGetProgramInfoLog(p));
      Log.i("MicroField", name + " ready");
      return p;
    }

    int u(String name) {
      Integer n = locs.get(name);
      if (n == null) {
        n = glGetUniformLocation(program, name);
        locs.put(name, n);
      }
      return n;
    }

    void vec(String name, float a, float b, float c, float d) {
      glUniform4f(u(name), a, b, c, d);
    }

    void texture(int i, Bitmap b) {
      glActiveTexture(GL_TEXTURE0 + i);
      glBindTexture(GL_TEXTURE_2D, textures[i]);
      glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
      glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
      int wrap = i >= 1 && i < 5 ? GL_REPEAT : GL_CLAMP_TO_EDGE;
      glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, wrap);
      // The globe chart repeats at longitude ±pi but ends at its poles.
      glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, i == 2 ? GL_CLAMP_TO_EDGE : wrap);
      GLUtils.texImage2D(GL_TEXTURE_2D, 0, b, 0);
      b.recycle();
    }

    void bindCover(AlbumPalette palette) {
      if (last==palette) return;
      boolean first=last==null;
      last=palette;
      palettePixels.clear();
      for(int row=0;row<4;row++) for(int i=0;i<AlbumPalette.SIZE;i++) {
        int c=row==3?palette.atmosphere(i):palette.texel(i);
        if(row==1 || row==2) c=Deck.mix(c,-1,row==1?.08f:.43f);
        palettePixels.put((byte)(c>>16)).put((byte)(c>>8)).put((byte)c).put((byte)255);
      }
      palettePixels.flip();
      glActiveTexture(GL_TEXTURE0);
      glBindTexture(GL_TEXTURE_2D,textures[0]);
      if(first) {
        SaturnRenderer.filter(false);
        glTexImage2D(GL_TEXTURE_2D,0,GL_RGBA,AlbumPalette.SIZE,4,0,GL_RGBA,GL_UNSIGNED_BYTE,palettePixels);
      } else {
        glTexSubImage2D(GL_TEXTURE_2D,0,0,0,AlbumPalette.SIZE,4,GL_RGBA,GL_UNSIGNED_BYTE,palettePixels);
      }
    }

    void paint(Frame a) throws Exception {
      glClearColor(0, 0, 0, 0);
      glClear(GL_COLOR_BUFFER_BIT);
      int m = a.mode;
      orbit.advance(SystemClock.elapsedRealtimeNanos(), m == 2 && a.playing && a.animatePlanet);
      double tiltRoll = m == 2 ? orbit.globeTurns() * 2 * Math.PI : 0;
      if (m == 3 || m == 7) return;
      if (!Contours.handles(m)) bindCover(a.visualColors);
      if (m == 2 && !saturnBad) {
        try {
          if (saturn == null) {
            saturn = new SaturnRenderer();
            saturn.init(getContext().getAssets());
            Log.i("MicroField", "Saturn disc ready");
          }
          saturn.draw(a,sx,sy,orbit.ringSeconds(),(float)Math.cos(tiltRoll),(float)Math.sin(tiltRoll));
          program = 0; // Saturn has independent programs.
          return;
        } catch (RuntimeException | IOException e) {
          saturnBad = true;
          program = 0;
          Log.e("MicroField", "Saturn renderer failed; using legacy Orbit", e);
        }
      }
      if (Contours.handles(m)) m = 0;
      if (programs[m] == 0) {
        try {
          programs[m] =
              make(new String[] {"contours", "", "orbit", "", "", "nebula", "prism-beam"}[m]);
        } catch (Exception e) {
          Log.e("MicroField", "Mode " + m, e);
          programs[m] = -1;
        }
      }
      if (programs[m] < 0) return;
      if (program != programs[m]) {
        program = programs[m];
        glUseProgram(program);
        locs.clear();
      }
      if (m == 0) {
        contours.draw(a, sx, sy);
        return;
      }
      if (m == 6) {
        prism(a);
        return;
      }
      glUniform1i(u("paletteStrip"), 0);
      glUniform1i(u("noiseMap"), 1);
      glUniform1i(u("weatherMap"), 2);
      glUniform1i(u("dustProfile"), 3);
      glUniform1i(u("dustMap"), 4);
      float x = a.left, w = a.right - x, h = a.bottom - a.top, c = a.center - x, sp = a.space;
      if (m == 2) {
        h = sp * 1.08f;
        w = Math.min(h * 4.7f, 2 * Math.min(c, w - c));
        x = a.center - w / 2;
      }
      glViewport(
          Math.round(x * sx),
          Math.round((540 - a.bottom) * sy),
          Math.round(w * sx),
          Math.round(h * sy));
      glUniform2f(u("fieldSize"), w, h);
      glUniform1f(u("qt_Opacity"), 1);
      float play = a.playing ? 1 : 0,
          phase = a.phase,
          b = a.bass,
          mid = a.mid,
          hi = a.high,
          hit = a.beat;
      vec("geom", c, a.safe, sp, c);
      if (m == 2) {
        glUniform1f(u("outerRingTurns"), orbit.outerTurns());
        glUniform2f(u("globeSpin"), (float)Math.cos(tiltRoll), (float)Math.sin(tiltRoll));
        vec("motion", b, mid, hi, phase);
        vec("attacks", a.flash, a.body, a.air, a.voice);
        glUniform2f(u("pulse"), a.age, hit);
      }
      if (m == 5) {
        vec("motion", phase, b, mid, hi);
        glUniform1f(u("playing"), play);
        glUniform1f(u("immersive"), a.full ? 1 : 0);
        glUniform1i(u("cloudMap"),6);
        vec("nebulaAttacks", Math.min(1, .91f*a.flash + .32f*a.beat), a.vocal, a.air, a.age);
        glUniform4fv(u("lowerBands"), 1, a.coarse, 0);
        glUniform4fv(u("upperBands"), 1, a.coarse, 4);
      } else {
        for (int k = 0; k < 4; k++) glUniform4fv(u("b" + k), 1, a.latest, 4 * k);
      }
      glDrawArrays(GL_TRIANGLES, 0, 3);
    }

    void beam(
        float x,
        float y,
        float ex,
        float ey,
        int col,
        float drive,
        boolean incoming,
        boolean inside,
        float front,
        float impulse) {
      vec("ray", x, y, ex, ey);
      vec("pigment", Color.red(col) / 255f, Color.green(col) / 255f, Color.blue(col) / 255f, 1);
      glUniform1f(u("strength"), drive);
      glUniform1f(u("breadth"), 5 * (incoming ? .9f + 1.5f * drive : .95f + 4 * drive));
      glUniform1f(u("endLight"), inside || incoming ? 1 : 0);
      glUniform1f(u("fadeIn"), incoming ? 1 : 0);
      glUniform1f(u("qt_Opacity"), inside ? .88f : 1);
      glUniform2f(u("wave"), front, impulse);
      glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);
    }

    void prism(Frame a) {
      glUniform1i(u("paletteStrip"),0);
      glUniform1f(u("colorBand"),-1);
      glViewport(0, 0, Math.round(960 * sx), Math.round(540 * sy));
      glEnable(GL_BLEND);
      glBlendFunc(GL_ONE, GL_ONE_MINUS_SRC_ALPHA);
      float span = Math.min(a.center - a.left, a.right - a.center), h = a.space;
      float size = Math.min(span * .50f, h * .94f), cx = a.center, cy = a.bottom - h / 2;
      // Match PrismVisualizer.qml. The front foot spans 528 of 604 reference pixels.
      // Draw the plate first using the same quad and coordinate system as the beams.
      float scale = size * .96f / 528;
      float left = cx - size * .48f - 6 * scale;
      float middle = cy - size * .415f + (479 * .5f - 5) * scale;
      glUniform1i(u("plate"), 5);
      glUniform1i(u("drawPlate"), 1);
      vec("ray", left, middle, left + 604 * scale, middle);
      glUniform1f(u("breadth"), 479 * scale);
      glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);
      glUniform1i(u("drawPlate"), 0);
      float entry = cx - size * .2688f, ey = cy + size * .0498f;
      beam(cx - span * .974f, cy + .22f * h, entry, ey, 0xfff5fbff, a.energy, true, false, 1, 0);
      beam(entry, ey, cx, ey, 0xfff7f9ff, .26f + .38f * a.energy, false, true, 1, 0);
      float total = 0, peak = 0;
      for (float v : a.coarse) {
        total += v;
        peak = Math.max(peak, v);
      }
      float transientLevel = Math.max(a.flash, Math.max(a.body, a.air));
      float t =
          Math.max(
              0, Math.min(1, ((total - peak) / 7 - .18f) * (1 + .65f * transientLevel) / .38f));
      float open = t * t * (3 - 2 * t);
      for (int i = 0; i < 8; i++) {
        float f = i / 7f, facet = .56f + (.5f - f) * (.055f + a.energy * .075f);
        float x = cx + size * .48f * facet, y = cy + size * .83f * (facet - .5f);
        float drive = Math.min(1, a.coarse[i] * 1.28f), reach = .18f + .82f * drive;
        float spread =
            Math.min(1, f < .5f ? a.bass * 1.30f + .26f * a.flash : a.high * 1.30f + .24f * a.air);
        float radius = h * Math.min(.49f, .14f + .32f * spread + .28f * open);
        float end = x + (cx + span * .98f - x) * (reach + .32f * open * (1 - reach));
        glUniform1f(u("colorBand"),i);
        beam(cx, ey, x, y, 0xffffffff, drive * .52f, false, true, 1, 0);
        beam(
            x,
            y,
            end,
            cy + (1 - 2 * f) * radius,
            0xffffffff,
            .09f + .91f * drive,
            false,
            false,
            a.front[i],
            a.impulse[i]);
      }
      glDisable(GL_BLEND);
    }

    public void run() {
      EGLDisplay d = eglGetDisplay(EGL_DEFAULT_DISPLAY);
      int[] info = new int[2];
      eglInitialize(d, info, 0, info, 1);
      EGLConfig[] cfg = new EGLConfig[1];
      eglChooseConfig(
          d,
          new int[] {
            EGL_RED_SIZE,
            8,
            EGL_GREEN_SIZE,
            8,
            EGL_BLUE_SIZE,
            8,
            EGL_ALPHA_SIZE,
            8,
            EGL_RENDERABLE_TYPE,
            64,
            EGL_SURFACE_TYPE,
            EGL_WINDOW_BIT,
            EGL_NONE
          },
          0,
          cfg,
          0,
          1,
          info,
          0);
      EGLContext ctx =
          eglCreateContext(
              d, cfg[0], EGL_NO_CONTEXT, new int[] {EGL_CONTEXT_CLIENT_VERSION, 3, EGL_NONE}, 0);
      EGLSurface surf = eglCreateWindowSurface(d, cfg[0], surface, new int[] {EGL_NONE}, 0);
      try {
        if (!eglMakeCurrent(d, surf, surf, ctx)) throw new IOException("EGL context");
        eglQuerySurface(d, surf, EGL_WIDTH, info, 0);
        eglQuerySurface(d, surf, EGL_HEIGHT, info, 1);
        sx = info[0] / 960f;
        sy = info[1] / 540f;
        Log.i("MicroField", "Stage " + info[0] + "x" + info[1]);
        glGenTextures(textures.length, textures, 0);
        // The GPU interpolates a repeatable lattice instead of evaluating four
        // procedural hashes per noise sample for every pixel of the cloud.
        Bitmap lattice = Bitmap.createBitmap(256, 256, Bitmap.Config.ALPHA_8);
        byte[] data = new byte[lattice.getByteCount()];
        new Random(931).nextBytes(data);
        lattice.copyPixelsFromBuffer(java.nio.ByteBuffer.wrap(data));
        texture(1, lattice);
        try (InputStream in = getContext().getAssets().open("saturn-albedo.jpg")) {
          texture(2, BitmapFactory.decodeStream(in));
        }
        int k = 3;
        for (String name : new String[] {"orbit-dust", "nebula-dust", "prism-glass"})
          try (InputStream in = getContext().getAssets().open(name + ".png")) {
            texture(k++, BitmapFactory.decodeStream(in));
          }
        try (InputStream in = getContext().getAssets().open("nebula-density.jpg")) {
          texture(6, BitmapFactory.decodeStream(in));
        }
        Frame prior = null;
        int settling = 0, vizFrames = 0;
        long vizStart = 0;
        String vizView = "";
        while (!done) {
          Frame current;
          synchronized (Field.this) {
            while (!done && (frame == null || frame == prior)) Field.this.wait();
            if (done) break;
            current = frame;
          }
          boolean idle = current.mode == 7 || current.mode == 3;
          boolean redraw =
              prior == null
                  || current.mode != prior.mode
                  || (!idle
                      && (current.playing
                          || prior.playing
                          || current.bottom != prior.bottom
                          || current.left != prior.left
                          || current.visualColors != prior.visualColors
                          || current.space != prior.space));
          prior = current;
          if (redraw) {
            paint(current);
            if (!eglSwapBuffers(d, surf)) break;
            if (current.mode == 2 || current.mode == 5) {
              String view = current.full ? (current.bottom < 400 ? "full-lyrics" : "full")
                  : (current.left > 30 ? "drawer" : "panel") + (current.bottom < 450 ? "-lyrics" : "");
              view = (current.mode == 2 ? "Orbit " : "Nebula ") + view;
              if (current.mode == 2 && saturnBad) view += " (fallback)";
              if (!vizView.equals(view)) {
                vizView = view;
                Log.i("MicroField", "Visualizer layout " + view);
                vizFrames = 0;
                vizStart = 0;
              }
            } else {
              vizView = "";
            }
            if ((current.mode == 2 || current.mode == 5) && current.playing) {
              long ms = android.os.SystemClock.elapsedRealtime();
              if (vizStart == 0) vizStart = ms;
              vizFrames++;
              if (ms - vizStart >= 3000) {
                Log.i("MicroField", String.format(Locale.US, "Visualizer render %.1f FPS, %dx%d, %s",
                    1000f * (vizFrames - 1) / (ms - vizStart), info[0], info[1], vizView));
                vizFrames = 0;
                vizStart = 0;
              }
            } else {
              vizFrames = 0;
              vizStart = 0;
            }
            int next =
                budget.width(
                    current.mode,
                    current.full,
                    current.playing,
                    android.os.SystemClock.elapsedRealtime());
            if (!idle && next != width) {
              width = next;
              surface.setDefaultBufferSize(width, width * 9 / 16);
              settling = 4;
            }
            // A BufferQueue resize becomes visible after the next dequeue.
            if (settling > 0) {
              eglQuerySurface(d, surf, EGL_WIDTH, info, 0);
              eglQuerySurface(d, surf, EGL_HEIGHT, info, 1);
              sx = info[0] / 960f;
              sy = info[1] / 540f;
              if (--settling == 0) Log.i("MicroField", "Stage " + info[0] + "x" + info[1]);
            }
          }
        }
      } catch (Exception e) {
        Log.e("MicroField", "Graphics", e);
      } finally {
        eglMakeCurrent(d, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
        eglDestroySurface(d, surf);
        eglDestroyContext(d, ctx);
        eglTerminate(d);
        surface.release();
      }
    }
  }
}
