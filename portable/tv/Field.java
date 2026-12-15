package org.micro23.micropandora.tv32;

import static android.opengl.EGL14.*;
import static android.opengl.GLES30.*;

import android.graphics.*;
import android.opengl.*;
import android.util.Log;
import android.view.*;
import java.io.*;
import java.util.*;

final class Field extends TextureView implements TextureView.SurfaceTextureListener {
  volatile Renderer renderer;
  volatile Frame frame;

  synchronized void submit(Frame next) {
    frame = next;
    notifyAll();
  }

  static class Frame {
    int mode, position;
    float left, top, right, bottom, center, space, safe, phase, beat, age, bass, mid, high, voice;
    boolean playing, full;
    float[] values, peaks, coarse, front, impulse;
    float flash, body, air, energy, vocal;

    int[] palette;
    float[][] history;
  }

  Field(Player p) {
    super(p);
    setOpaque(false);
    setSurfaceTextureListener(this);
  }

  public void onSurfaceTextureAvailable(SurfaceTexture surface, int w, int h) {
    surface.setDefaultBufferSize(640, 360);
    renderer = new Renderer(surface);
    renderer.start();
  }

  public void onSurfaceTextureUpdated(SurfaceTexture s) {}

  public void onSurfaceTextureSizeChanged(SurfaceTexture s, int w, int h) {
    Renderer r = renderer;
    int width = r == null ? 640 : r.width;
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
    volatile int width = 640;
    final RenderBudget budget = new RenderBudget();
    final int[] programs = new int[8], textures = new int[5];
    final Map<String, Integer> locs = new HashMap<>();
    int[] last;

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
              name.equals("prism-beam")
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
      int wrap = i >= 2 ? GL_REPEAT : GL_CLAMP_TO_EDGE;
      glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, wrap);
      glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, wrap);
      GLUtils.texImage2D(GL_TEXTURE_2D, 0, b, 0);
      b.recycle();
    }

    void paint(Frame a) throws Exception {
      glClearColor(0, 0, 0, 0);
      glClear(GL_COLOR_BUFFER_BIT);
      int m = a.mode;
      if (m == 3 || m == 7) return;
      if (programs[m] == 0) {
        try {
          programs[m] =
              make(
                  new String[] {"spectrum", "mirror", "orbit", "", "echo", "nebula", "prism-beam"}
                      [m]);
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
      if (m == 6) {
        prism(a);
        return;
      }
      if (last != a.palette) {
        last = a.palette;
        Bitmap b = Bitmap.createBitmap(128, 3, Bitmap.Config.ARGB_8888);
        for (int x = 0; x < 128; x++) {
          float t = x / 127f * 4;
          int j = Math.min(3, (int) t);
          int col = Deck.mix(last[j], last[j + 1], t - j);
          b.setPixel(x, 0, col);
          b.setPixel(x, 1, Deck.mix(col, -1, .08f));
          b.setPixel(x, 2, Deck.mix(col, -1, .43f));
        }
        texture(0, b);
      }
      glUniform1i(u("paletteStrip"), 0);
      glUniform1i(u("glassMap"), 1);
      glUniform1i(u("weatherMap"), 2);
      glUniform1i(u("dustProfile"), 3);
      glUniform1i(u("dustMap"), 4);
      float x = a.left, w = a.right - x, h = a.bottom - a.top, c = a.center - x, sp = a.space;
      if (m == 2) {
        h = sp * 1.08f;
        w = Math.min(h * 4.7f, 2 * Math.min(c, w - c));
        x = a.center - w / 2;
      }
      if (m == 4) {
        h = sp * .62f;
        glUniform1f(u("skyPad"), sp - h);
      }
      glViewport(
          Math.round(x * sx),
          Math.round((540 - a.bottom) * sy),
          Math.round(w * sx),
          Math.round((m == 4 ? sp : h) * sy));
      glUniform2f(u("fieldSize"), w, h);
      glUniform1f(u("qt_Opacity"), 1);
      float play = a.playing ? 1 : 0,
          phase = a.phase,
          b = a.bass,
          mid = a.mid,
          hi = a.high,
          hit = a.beat;
      vec("geom", c, a.safe, sp, m == 0 ? h - Math.min(sp * .28f, 30) : m == 1 ? h - sp * .48f : c);
      vec("motion", c, phase, a.flash, play);
      vec("audio", b, mid, hi, a.body);
      vec("wave", a.age, hit, m == 1 ? a.air : b, hi);
      vec("lyric", a.voice, a.voice, a.vocal, 127);
      if (m == 2) {
        vec("motion", b, mid, hi, phase);
        vec("attacks", a.flash, a.body, a.air, a.voice);
        glUniform2f(u("pulse"), a.age, hit);
      }
      if (m == 4) {
        vec("motion", (a.position % 95) / 95f, phase, b, play);
        vec("wave", hi, a.flash, a.age, hit);
        for (int k = 0; k < 7; k++)
          for (int j = 0; j < 4; j++)
            glUniform4fv(u("s" + k + (char) ('a' + j)), 1, a.history[k], 4 * j);
      }
      if (m == 5) {
        vec("motion", phase, b, mid, hi);
        glUniform1f(u("playing"), play);
      }
      for (int k = 0; k < 8; k++) {
        int j = 4 * k;
        float[] v = a.values;
        if (m == 0) {
          glUniform4fv(u("b" + k), 1, v, j);
          glUniform4fv(u("p" + k), 1, a.peaks, j);
        }
        if (m == 4) glUniform4fv(u("rear" + k), 1, v, j);
        if (k < 4 && (m == 1 || m == 2)) glUniform4fv(u("b" + k), 1, a.history[0], j);
        if (k == 0 || k == 1) glUniform4fv(u(k == 0 ? "lowerBands" : "upperBands"), 1, a.coarse, j);
      }
      glDrawArrays(GL_TRIANGLES, 0, 3);
    }

    final int[] colors = {
      0xffff5138, 0xffff8f3a, 0xffffd342, 0xffa2ef4a, 0xff61f6cd, 0xff62cafa, 0xff6370ff, 0xffb269ff
    };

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
      glUniform1f(u("qt_Opacity"), inside ? .54f : 1);
      glUniform2f(u("wave"), front, impulse);
      glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);
    }

    void prism(Frame a) {
      glViewport(0, 0, Math.round(960 * sx), Math.round(540 * sy));
      glEnable(GL_BLEND);
      glBlendFunc(GL_ONE, GL_ONE_MINUS_SRC_ALPHA);
      float span = Math.min(a.center - a.left, a.right - a.center), h = a.space;
      float size = Math.min(span * .50f, h * .94f), cx = a.center, cy = a.bottom - h / 2;
      float entry = cx - size * .2688f, ey = cy + size * .0498f;
      beam(cx - span * .974f, cy + .22f * h, entry, ey, 0xfff5fbff, a.energy, true, false, 1, 0);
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
        float f = i / 7f, facet = .56f + (.5f - f) * (.10f + a.energy * .14f);
        float x = cx + size * .48f * facet, y = cy + size * .83f * (facet - .5f);
        float drive = Math.min(1, a.coarse[i] * 1.28f), reach = .18f + .82f * drive;
        float spread =
            Math.min(1, f < .5f ? a.bass * 1.30f + .26f * a.flash : a.high * 1.30f + .24f * a.air);
        float radius = h * Math.min(.49f, .14f + .32f * spread + .28f * open);
        float end = x + (cx + span * .98f - x) * (reach + .32f * open * (1 - reach));
        beam(entry, ey, x, y, colors[i], drive * .52f, false, true, 1, 0);
        beam(
            x,
            y,
            end,
            cy + (1 - 2 * f) * radius,
            colors[i],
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
        glGenTextures(5, textures, 0);
        int k = 1;
        for (String name :
            new String[] {"meter-glass", "orbit-clouds", "orbit-dust", "nebula-dust"})
          try (InputStream in = getContext().getAssets().open(name + ".png")) {
            texture(k++, BitmapFactory.decodeStream(in));
          }
        Frame prior = null;
        int settling = 0;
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
                          || current.palette != prior.palette
                          || current.space != prior.space));
          prior = current;
          if (redraw) {
            paint(current);
            if (!eglSwapBuffers(d, surf)) break;
            int next =
                budget.width(
                    current.mode,
                    current.full,
                    current.playing,
                    android.os.SystemClock.elapsedRealtime());
            if (next != width) {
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
