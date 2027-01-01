package org.micro23.micropandora.tv32;

import static android.opengl.EGL14.*;
import static android.opengl.GLES30.*;

import android.graphics.*;
import android.opengl.*;
import android.os.SystemClock;
import android.util.Log;
import android.view.*;
import android.widget.FrameLayout;
import android.widget.ImageView;
import javax.microedition.khronos.egl.EGL10;
import javax.microedition.khronos.opengles.GL10;
import java.io.*;
import java.util.*;

final class Field extends TextureView implements TextureView.SurfaceTextureListener {

  volatile Renderer renderer;
  final TvCompatibility.Graphics graphics = new TvCompatibility.Graphics();
  volatile Frame frame;
  private long submitCount; // On the producer under Field.this.
  private volatile long textureUpdates; // On the TextureView owner thread.
  private volatile long distinctTextureUpdates;
  private long lastTextureTimestamp; // On the TextureView owner thread.
  private volatile boolean directActive;
  private int textureRecovery; // Guarded by Field.this.
  private final Player owner;
  private FrameLayout directParent;
  private ImageView directBackground;
  private DirectSurface directSurface, retiringSurface;
  private boolean directBlocked, directRequested, directStarting;
  private long directRevision;
  // Snapshot audio and phase on the producer before the GL thread can skip
  // frames. No render-thread elapsed-time guess or 500ms playback cutoff.
  private final SaturnMotion.OrbitClock orbit = new SaturnMotion.OrbitClock();
  private final SaturnMotion orbitMotion = new SaturnMotion();

  synchronized void pauseOrbit() {
    orbit.advance(System.nanoTime(), false);
  }

  synchronized void submit(Frame next) {
    boolean animate = renderer != null && next.mode == 2 && next.playing;
    long orbitStep = orbit.advance(System.nanoTime(), animate);
    if ((next.mode == 3 || next.mode == 7) && frame != null && frame.mode == next.mode) return;
    if (next.mode == 2) {
      next.orbitTime = orbit.elapsedNanos();
      if (next.orbitAttack != null) {
        float dt = orbitStep == 0 ? 1f / 60f : Math.min(.275f, orbitStep * 1e-9f);
        orbitMotion.update(animate ? next.orbitAttack : null,
            animate ? Math.min(1, .60f * next.flash + .61f * next.beat) : 0, dt);
        System.arraycopy(orbitMotion.bands, 0, next.orbitAttack, 0, next.orbitAttack.length);
        next.orbitDrive = orbitMotion.beat;
      }
    } else if (frame != null && frame.mode == 2) {
      orbitMotion.reset();
    }
    next.submitSequence = ++submitCount;
    next.submitNs = System.nanoTime();
    frame = next;
    notifyAll();
  }

  void prepareDirect(FrameLayout parent, ImageView background) {
    directParent = parent;
    directBackground = background;
  }

  boolean hasRendererGles3() {
    Renderer candidate = renderer;
    return candidate != null && candidate.gles3;
  }

  // Main thread only. Deck enables this path on the supported model or in private comparisons.
  void updateDirect(boolean selected, Frame next, long revision) {
    if (directParent == null) return;
    selected = selected && owner.foreground;
    directRequested = selected;
    directRevision = revision;
    if (!selected) {
      if (directSurface != null) directSurface.stop();
      directBlocked = false;
      return;
    }
    int width = directBackground.getWidth(), height = directBackground.getHeight();
    if (directBlocked || retiringSurface != null || width <= 0 || height <= 0) return;
    // Deck calls from onDraw: create and insert only after traversal, or skip if
    // the user already backed out. Do not leave an unattached GL thread running.
    if (directSurface == null) {
      if (!directStarting) {
        directStarting = true;
        directParent.post(() -> {
          directStarting = false;
          if (!directRequested || directBlocked || retiringSurface != null || !isAttachedToWindow()) return;
          try {
            DirectSurface candidate = new DirectSurface();
            directSurface = candidate;
            directParent.addView(candidate, 0, new FrameLayout.LayoutParams(-1, -1));
            updateDirect(true, frame, directRevision);
            candidate.watchdog();
          } catch (RuntimeException | OutOfMemoryError e) {
            Log.w("MicroField", "Direct secure SurfaceView could not start" + " (" + e.getClass().getSimpleName() + ")");
            directBlocked = true;
            if (directSurface != null) directSurface.stop();
          }
        });
      }
      return;
    }
    DirectSurface candidate = directSurface;
    try {
      candidate.update(next, revision, width, height);
    } catch (RuntimeException | OutOfMemoryError e) {
      candidate.fail("could not compose app artwork", e);
    }
  }

  void suspendDirect() {
    if (directParent == null) return;
    directRequested = false;
    if (directSurface != null) directSurface.stop();
  }

  private void restoreTexture() {
    directActive = false;
    directBackground.setVisibility(View.VISIBLE);
    Field.this.setAlpha(1f);
    synchronized (Field.this) {
      // Even a paused matching layout needs its own current frame after a handoff.
      textureRecovery++;
      Field.this.notifyAll();
    }
  }

  final class DirectSurface extends GLSurfaceView implements GLSurfaceView.Renderer {
    private volatile DirectFrame pending;
    private volatile boolean stopped;
    private volatile Thread renderThread;
    private volatile long heartbeatMs;
    private final java.util.concurrent.atomic.AtomicInteger generation = new java.util.concurrent.atomic.AtomicInteger();
    private long transitionMs = SystemClock.uptimeMillis();
    private long expectFramesMs = -1;
    private final java.util.concurrent.atomic.AtomicBoolean failed = new java.util.concurrent.atomic.AtomicBoolean();
    private long revision = Long.MIN_VALUE;
    private Bitmap backdrop;
    private Field.Renderer graphics; // GLES thread only; recreated with every EGL context.
    private int width, height, draws;
    private boolean readyPosted;
    private final VisualizerPipelineStats.DirectRate rate = new VisualizerPipelineStats.DirectRate();

    DirectSurface() {
      super(Field.this.getContext());
      // The activity's FLAG_SECURE does not replace the separate SurfaceView layer flag.
      setSecure(true);
      getHolder().setFormat(PixelFormat.OPAQUE);
      setFocusable(false);
      setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
      setEGLContextClientVersion(3);
      setEGLConfigChooser(8, 8, 8, 8, 0, 0);
      setEGLWindowSurfaceFactory(new EGLWindowSurfaceFactory() {
        @Override public javax.microedition.khronos.egl.EGLSurface createWindowSurface(
            EGL10 egl, javax.microedition.khronos.egl.EGLDisplay display,
            javax.microedition.khronos.egl.EGLConfig config, Object nativeWindow) {
          renderThread = Thread.currentThread();
          try {
            javax.microedition.khronos.egl.EGLSurface surface =
                egl.eglCreateWindowSurface(display, config, nativeWindow, null);
            if (surface == null || surface == EGL10.EGL_NO_SURFACE) {
              fail("EGL window unavailable (0x" + Integer.toHexString(egl.eglGetError()) + ")", null);
              return EGL10.EGL_NO_SURFACE;
            }
            return surface;
          } catch (RuntimeException e) {
            fail("EGL window unavailable", e);
            return EGL10.EGL_NO_SURFACE;
          }
        }

        @Override public void destroySurface(EGL10 egl,
            javax.microedition.khronos.egl.EGLDisplay display,
            javax.microedition.khronos.egl.EGLSurface surface) {
          egl.eglDestroySurface(display, surface);
        }
      });
      setRenderer(this);
      setRenderMode(RENDERMODE_WHEN_DIRTY);
      // This is queued before attachment. The framework runs queued work
      // before EGL initialization, so its Java-side setup failures can fall
      // back instead of terminating the whole player process.
      queueEvent(this::guardRenderThread);
    }

    void update(Frame frame, long nextRevision, int w, int h) {
      if (stopped || frame == null) return;
      long now = SystemClock.uptimeMillis();
      if (!frame.playing) expectFramesMs = -1;
      else if (expectFramesMs < 0) expectFramesMs = now;
      DirectFrame prior = pending;
      boolean resized = prior == null || prior.width != w || prior.height != h;
      if (resized || nextRevision != revision) {
        // Capture the same center crop and contrast gradient as the normal
        // player. Only solid backgrounds and the color wash use a tiny texture.
        int tw = AlbumBackdrop.textureWidth(w, frame.coverWidth);
        int th = frame.coverWidth > 0 ? Math.max(1, Math.round(tw * (float) h / w)) : AlbumBackdrop.HEIGHT;
        Bitmap next = Bitmap.createBitmap(tw, th, Bitmap.Config.ARGB_8888);
        Canvas canvas = new Canvas(next);
        canvas.scale(next.getWidth() / (float) w, next.getHeight() / (float) h);
        directBackground.draw(canvas);
        backdrop = next;
        revision = nextRevision;
      }
      if (!resized && prior.backdrop == backdrop && !frame.needsRedraw(prior.frame)) return;
      pending = new DirectFrame(frame, backdrop, w, h);
      requestRender();
    }

    private void guardRenderThread() {
      Thread worker = Thread.currentThread();
      renderThread = worker;
      Thread.UncaughtExceptionHandler prior = worker.getUncaughtExceptionHandler();
      worker.setUncaughtExceptionHandler((thread, error) -> {
        if (error instanceof RuntimeException || error instanceof OutOfMemoryError) {
          fail("platform EGL worker stopped", error);
        } else if (prior != null) {
          prior.uncaughtException(thread, error);
        }
      });
    }

    @Override public void surfaceDestroyed(SurfaceHolder holder) {
      // A paused visualizer has no heartbeat, so learn of the lost holder
      // here and do not let an already-posted ready callback hide the standard view.
      generation.incrementAndGet();
      if (directSurface == this && !stopped) {
        transitionMs = SystemClock.uptimeMillis();
        if (directActive) restoreTexture();
      }
      super.surfaceDestroyed(holder);
    }

    private void resetHandoff() {
      int next = generation.incrementAndGet();
      rate.clear();
      draws = 0;
      readyPosted = false;
      heartbeatMs = 0;
      Field.this.post(() -> {
        if (directSurface != this || stopped || generation.get() != next) return;
        transitionMs = SystemClock.uptimeMillis();
        if (directActive) restoreTexture();
      });
    }

    @Override public void onSurfaceCreated(GL10 ignored, javax.microedition.khronos.egl.EGLConfig config) {
      renderThread = Thread.currentThread();
      resetHandoff();
      try {
        graphics = new Field.Renderer(null);
        graphics.initGl();
      } catch (Exception | OutOfMemoryError e) {
        fail("GL initialization failed", e);
      }
    }

    @Override public void onSurfaceChanged(GL10 ignored, int w, int h) {
      resetHandoff();
      width = w;
      height = h;
      if (graphics != null) graphics.resizeGl(w, h);
      requestRender();
    }

    void watchdog() {
      if (directSurface != this || stopped || !owner.foreground) return;
      int result = DirectPresentDeadline.check(SystemClock.uptimeMillis(), transitionMs,
          expectFramesMs, heartbeatMs, directActive);
      if (result == DirectPresentDeadline.OK) Field.this.postDelayed(this::watchdog, 500);
      else fail(result == DirectPresentDeadline.NO_READY_FRAME ? "no ready frame" : "presentation stalled", null);
    }

    @Override public void onDrawFrame(GL10 ignored) {
      DirectFrame current = pending;
      if (stopped || graphics == null || current == null
          || !DirectPresentDeadline.resolvedSize(width, height,
              current.width, current.height)) return;
      try {
        graphics.paint(current.frame, current.backdrop, width, height);
        heartbeatMs = SystemClock.uptimeMillis();
        if (draws < 2) {
          int err = glGetError();
          if (err != GL_NO_ERROR) {
            fail("GL draw error 0x" + Integer.toHexString(err), null);
            return;
          }
        }
        // At entry to the second draw the framework has swapped the first buffer.
        if (++draws < 2) requestRender();
        else if (!readyPosted) {
          readyPosted = true;
          int readyGeneration = generation.get();
          Field.this.post(() -> {
            if (directSurface != this || stopped || readyGeneration != generation.get() || !owner.foreground) return;
            directBackground.setVisibility(View.INVISIBLE);
            Field.this.setAlpha(0f);
            directActive = true;
            Log.i("MicroField", "Direct secure SurfaceView ready");
          });
        }
        boolean lyrics = current.frame.bottom < 400;
        double hz = rate.record(System.nanoTime(), current.frame.playing, current.frame.mode, lyrics);
        if (hz > 0) {
          Log.i("MicroField", String.format(Locale.US,
              "Direct secure SurfaceView draw %.1f Hz, %dx%d, %s %s",
              hz, width, height, current.frame.mode == 2 ? "Orbit" : "Nebula", lyrics ? "full-lyrics" : "full"));
        }
      } catch (Exception | OutOfMemoryError e) {
        fail("GL rendering failed", e);
      }
    }

    void fail(String detail, Throwable error) {
      if (stopped || !failed.compareAndSet(false, true)) return;
      Log.w("MicroField", "Direct secure SurfaceView fallback: " + detail
          + (error == null ? "" : " (" + error.getClass().getSimpleName() + ")"));
      Field.this.post(() -> {
        if (directSurface != this) return;
        directBlocked = true;
        stop();
      });
    }

    void stop() {
      stopped = true;
      pending = null;
      backdrop = null;
      directSurface = null;
      retiringSurface = this;
      restoreTexture();
      // GLSurfaceView detach waits for its GL thread. Keep this layer safely
      // behind opaque original content instead of waiting on a stuck driver.
      // Healthy workers acknowledge the barrier before we remove their view.
      Thread worker = renderThread;
      if (!isAttachedToWindow() || (worker != null && !worker.isAlive())) {
        Field.this.post(this::finishRetirement);
      } else {
        // Queueing itself can wait on the driver's global lock during EGL
        // setup/teardown. Keep that wait off the application's UI thread too.
        Thread retire = new Thread(() -> queueEvent(() -> Field.this.post(this::finishRetirement)),
            "TV secure surface retirement");
        retire.setDaemon(true);
        retire.start();
        Field.this.postDelayed(() -> {
          Thread current = renderThread;
          if (current != null && !current.isAlive()) finishRetirement();
        }, 500);
      }
    }

    void finishRetirement() {
      if (retiringSurface != this) return;
      directParent.removeView(this);
      retiringSurface = null;
      if (owner.foreground && directRequested) updateDirect(true, frame, directRevision);
    }
  }

  static final class DirectFrame {
    final Frame frame;
    final Bitmap backdrop;
    final int width, height;
    DirectFrame(Frame frame, Bitmap backdrop, int width, int height) {
      this.width = width;
      this.height = height;
      this.frame = frame;
      this.backdrop = backdrop;
    }
  }

  static class Frame extends VisualizerFrameState {
    int position, coverWidth;
    float phase, beat, age, bass, mid, high, voice;
    float[] values, peaks, coarse, front, impulse;
    float flash, body, air, energy, vocal;

    float[][] history;
    float[] latest;
    float[] orbitAttack;
    float orbitDrive;
    long orbitTime, submitSequence, submitNs;
  }

  Field(Player p) {
    super(p);
    owner = p;

    setOpaque(false);
    setSurfaceTextureListener(this);
  }

  public void onSurfaceTextureAvailable(SurfaceTexture surface, int w, int h) {
    if (!graphics.canStart()) return;
    lastTextureTimestamp = 0;
    renderer = new Renderer(surface);
    renderer.start();
  }

  public void onSurfaceTextureUpdated(SurfaceTexture s) {
    textureUpdates++;
    // Callback count alone can include a duplicate latching the same image.
    // This is still a TextureView proxy, not proof of physical scan-out.
    long stamp = s.getTimestamp();
    if (stamp != 0 && stamp != lastTextureTimestamp) {
      lastTextureTimestamp = stamp;
      distinctTextureUpdates++;
    }
  }

  public void onSurfaceTextureSizeChanged(SurfaceTexture s, int w, int h) {
    // TextureView has already resized this buffer to its actual drawable size.
    // Pick up the new EGL viewport even when paused or Off.
    synchronized (this) {
      if (renderer != null && s == renderer.surface) {
        renderer.sizeChanges++;
        notifyAll();
      }
    }
  }

  public boolean onSurfaceTextureDestroyed(SurfaceTexture s) {
    synchronized (this) {
      if (renderer == null || s != renderer.surface) return true;
      pauseOrbit();
      renderer.done = true;
      notifyAll();
      boolean releasedByView = renderer.finished;
      renderer = null;
      return releasedByView;
    }
  }

  // Nebula reads only cloudMap.r and dustMap.a. Store the same eight bits
  // per texel in R8 and expose red as alpha on the dust texture alone.
  static final class NebulaMask {
    static final int ROWS = 16;

    static void pack(int[] pixels, byte[] bytes, int count, boolean alpha) {
      int shift = alpha ? 24 : 16;
      for (int i = 0; i < count; i++) bytes[i] = (byte)(pixels[i] >>> shift);
    }

    // Runs once per map and GL context. A small strip bounds conversion
    // scratch space even while the original bitmap is still available for fallback.
    static boolean upload(Bitmap bitmap, boolean alpha) {
      int width = bitmap.getWidth(), height = bitmap.getHeight();
      int[] pixels = new int[width * ROWS];
      byte[] bytes = new byte[pixels.length];
      java.nio.ByteBuffer data = java.nio.ByteBuffer.allocateDirect(bytes.length);
      int[] alignment = new int[1];
      glGetIntegerv(GL_UNPACK_ALIGNMENT, alignment, 0);
      if (glGetError() != GL_NO_ERROR) return false;
      try {
        // The dust map is 727 pixels wide. Never read padding from the next row.
        glPixelStorei(GL_UNPACK_ALIGNMENT, 1);
        glTexImage2D(GL_TEXTURE_2D, 0, GL_R8, width, height, 0, GL_RED, GL_UNSIGNED_BYTE, null);
        if (glGetError() != GL_NO_ERROR) return false;
        for (int y = 0; y < height; y += ROWS) {
          int rows = Math.min(ROWS, height - y);
          bitmap.getPixels(pixels, 0, width, 0, y, width, rows);
          pack(pixels, bytes, rows * width, alpha);
          data.clear();
          data.put(bytes, 0, rows * width);
          data.flip();
          glTexSubImage2D(GL_TEXTURE_2D, 0, 0, y, width, rows, GL_RED, GL_UNSIGNED_BYTE, data);
        }
        if (glGetError() != GL_NO_ERROR) return false;
        if (alpha) glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_SWIZZLE_A, GL_RED);
        return glGetError() == GL_NO_ERROR;
      } finally {
        glPixelStorei(GL_UNPACK_ALIGNMENT, alignment[0]);
      }
    }
  }

  class Renderer extends Thread {
    final SurfaceTexture surface;
    volatile boolean done, gles3;
    boolean finished; // Guarded by Field.this, along with SurfaceTexture ownership.
    int program, uniformProgram, backdropProgram, backdropTexture;
    Bitmap lastBackdrop;
    float sx, sy;
    int sizeChanges; // Guarded by Field.this.
    Contours contours; // Allocated only for effects that upload CPU-built ribbons.
    SaturnRenderer saturn;
    final SaturnRenderer.Sky sky = new SaturnRenderer.Sky();
    boolean saturnBad;
    int saturnVariant;
    NebulaColumns nebulaColumns;
    boolean nebulaFastUnavailable;
    PrismRenderer prismMesh;
    boolean orbitTextures, nebulaTextures;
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
      return make(name, "");
    }

    int make(String name, String define) throws Exception {
      String src;
      try (Scanner scan =
          new Scanner(getContext().getAssets().open(name + ".frag"), "UTF-8").useDelimiter("\\A")) {
        src = scan.next();
      }
      if (!define.isEmpty()) {
        // GLSL requires #version first; use only fixed defines from Field.
        int afterVersion = src.indexOf('\n') + 1;
        src = src.substring(0, afterVersion) + "#define " + define + "\n" + src.substring(afterVersion);
      }
      int v =
          shader(
              GL_VERTEX_SHADER,
              name.equals("contours")
                  ? Contours.VERTEX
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
      try {
        if (i == 4 || i == 6) {
          try {
            if (NebulaMask.upload(b, i == 4)) return;
          } catch (RuntimeException | OutOfMemoryError unavailable) {
            // Retain the original upload path for unsupported bitmap/driver combinations.
          }
          Log.w("MicroField", "Nebula mask " + i + " using full texture");
        }
        GLUtils.texImage2D(GL_TEXTURE_2D, 0, b, 0);
      } finally {
        b.recycle();
      }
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

    void paint(Frame a, Bitmap backdrop, int width, int height) throws Exception {
      if (backdrop == null) {
        glClearColor(0, 0, 0, 0);
        glClear(GL_COLOR_BUFFER_BIT);
      } else {
        paintBackdrop(backdrop, width, height);
      }
      int m = a.mode;
      double tiltRoll = m == 2 ? SaturnMotion.OrbitClock.globeTurns(a.orbitTime) * 2 * Math.PI : 0;
      if (m == 3 || m == 7) return;
      if (m == 2 || m == 5) {
        if (m == 2 && !orbitTextures) loadOrbitTextures();
        if (m == 5 && !nebulaTextures) loadNebulaTextures();
        bindCover(a.visualColors);
      }
      if (m == 2 && !saturnBad) {
        try {
          if (saturn == null) {
            saturn = new SaturnRenderer();
            saturn.init(getContext().getAssets());
            Log.i("MicroField", "Saturn disc ready");
          }
          saturnVariant = saturn.draw(a,sx,sy,SaturnMotion.OrbitClock.ringSeconds(a.orbitTime),(float)Math.cos(tiltRoll),(float)Math.sin(tiltRoll),sky);
          program = 0; // Saturn has independent programs.
          return;
        } catch (RuntimeException | IOException e) {
          saturnBad = true;
          program = 0;
          Log.e("MicroField", "Saturn renderer failed; using legacy Orbit" + " (" + e.getClass().getSimpleName() + ")");
        }
      }
      if (Contours.handles(m)) m = 0;
      if (m == 6 && programs[m] == 0) {
        try {
          String rays = SaturnRenderer.read(getContext().getAssets(), "prism-light.vert");
          prismMesh = new PrismRenderer(assetBitmap("prism-plate.png"), rays);
          programs[m] = prismMesh.light;
        } catch (Exception | OutOfMemoryError e) {
          Log.w("MicroField", "Prism mesh unavailable, using single pass" + " (" + e.getClass().getSimpleName() + ")");
        } finally {
          program = 0; // Prism initialization selects its own program.
        }
      }
      if (programs[m] == 0) {
        try {
          programs[m] =
              make(new String[] {"contours", "", "orbit", "", "", "nebula", "prism-beam"}[m]);
        } catch (Exception e) {
          Log.e("MicroField", "Mode " + m + " (" + e.getClass().getSimpleName() + ")");
          if (surface == null) throw e; // DirectSurface must first restore TextureView.
          programs[m] = -1;
          int unavailable = m;
          Field.this.post(() -> {
            if (renderer != this || done) return;
            graphics.shaderFailed(unavailable);
            if (owner.deck != null) owner.deck.invalidate();
          });
        }
      }
      if (programs[m] < 0) return;
      if (m == 0 || m == 6) {
        use(programs[m]);
        if (m == 0) {
          if (contours == null) contours = new Contours();
          contours.draw(a, sx, sy);
        } else prism(a);
        return;
      }
      float x = a.left, w = a.right - x, h = a.bottom - a.top, c = a.center - x, sp = a.space;
      if (m == 2) {
        h = sp * 1.08f;
        w = Math.min(h * 4.7f, 2 * Math.min(c, w - c));
        x = a.center - w / 2;
      }
      int vx = Math.round(x * sx), vy = Math.round((540 - a.bottom) * sy);
      int vw = Math.round(w * sx), vh = Math.round(h * sy);
      boolean nebulaFast = m == 5 && a.full && vh > 0 && fastNebula(a, vw);
      use(nebulaFast ? nebulaColumns.fullscreen : programs[m]);
      glUniform1i(u("paletteStrip"), 0);
      glUniform1i(u("noiseMap"), 1);
      glUniform1i(u("weatherMap"), 2);
      glUniform1i(u("dustProfile"), 3);
      glUniform1i(u("dustMap"), 4);
      glViewport(vx, vy, vw, vh);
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
        SaturnRenderer.setGlow(u("uOrbitGlow"), a.orbitGlow);
        glUniform1f(u("outerRingTurns"), SaturnMotion.OrbitClock.outerTurns(a.orbitTime));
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
        if (nebulaFast) {
          glUniform1i(u("nebulaColumns"), NebulaColumns.TEXTURE_UNIT);
          glUniform1i(u("viewportX"), vx);
        }
        vec("nebulaAttacks", NebulaColumns.kick(a), a.vocal, a.air, a.age);
        glUniform4fv(u("lowerBands"), 1, a.coarse, 0);
        glUniform4fv(u("upperBands"), 1, a.coarse, 4);
      } else {
        for (int k = 0; k < 4; k++) glUniform4fv(u("b" + k), 1, a.latest, 4 * k);
      }
      if (m == 5 && !a.full && w > 0 && h > 0 && vw > 0 && vh > 0) {
        // Leave the viewport untouched: only trim the known-transparent
        // bounds after the full clear, including a derivative safety margin.
        int x0 = NebulaClip.lowX(vw), x1 = NebulaClip.highX(vw);
        int y0 = NebulaClip.lowY(vh, h, sp, a.safe), y1 = NebulaClip.highY(vh, h, sp, a.safe);
        glEnable(GL_SCISSOR_TEST);
        try {
          glScissor(vx + x0, vy + y0, Math.max(0, x1 - x0), Math.max(0, y1 - y0));
          glDrawArrays(GL_TRIANGLES, 0, 3);
        } finally {
          glDisable(GL_SCISSOR_TEST);
        }
      } else {
        if (backdrop != null) {
          glEnable(GL_BLEND);
          glBlendFunc(GL_ONE, GL_ONE_MINUS_SRC_ALPHA);
        }
        try {
          glDrawArrays(GL_TRIANGLES, 0, 3);
          if (m == 5 && a.full) {
            // Stars need a few covered pixels each. Screen blending keeps
            // the white cloud core intact on both TV presentation paths.
            glEnable(GL_BLEND);
            glBlendFuncSeparate(GL_ONE_MINUS_DST_COLOR, GL_ONE, GL_ONE, GL_ONE_MINUS_SRC_ALPHA);
            glEnable(GL_SCISSOR_TEST);
            glScissor(vx, vy, vw, vh);
            // Shared GL program may still hold the last Orbit cover color.
            sky.draw(Math.min(sx, sy), phase * .73f, play > 0 ? .74f + .23f * hi : .36f, 0);
            program = 0;
            glDisable(GL_SCISSOR_TEST);
          }
        } finally {
          if (backdrop != null || (m == 5 && a.full)) glDisable(GL_BLEND);
        }
      }
    }

    private void paintBackdrop(Bitmap bitmap, int width, int height) {
      // The static, precomposited backdrop is uploaded once per revision.
      if (backdropProgram == 0) {
        backdropProgram = SaturnRenderer.program(
            "#version 300 es\nout vec2 uv;void main(){ vec2 p=vec2(float((gl_VertexID<<1)&2),float(gl_VertexID&2));"
                + "uv=vec2(p.x,1.-p.y);gl_Position=vec4(p*2.-1.,0.,1.);}",
            "#version 300 es\nprecision mediump float;in vec2 uv;uniform sampler2D art;out vec4 c;"
                + "void main(){c=vec4(texture(art,uv).rgb,1.);}");
        int[] tex = new int[1];
        glGenTextures(1, tex, 0);
        backdropTexture = tex[0];
        glUseProgram(backdropProgram);
        glUniform1i(glGetUniformLocation(backdropProgram, "art"), 8);
      }
      glActiveTexture(GL_TEXTURE8);
      glBindTexture(GL_TEXTURE_2D, backdropTexture);
      if (lastBackdrop != bitmap) {
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
        GLUtils.texImage2D(GL_TEXTURE_2D, 0, bitmap, 0);
        lastBackdrop = bitmap;
      }
      glViewport(0, 0, width, height);
      glUseProgram(backdropProgram);
      glDrawArrays(GL_TRIANGLES, 0, 3);
      program = 0;
      glActiveTexture(GL_TEXTURE0);
    }

    void use(int next) {
      if (program == next) return;
      program = next;
      glUseProgram(program);
      // The Nebula coefficient pass and direct compositing temporarily bind
      // other programs every frame. Their uniforms use independent locations.
      if (uniformProgram != next) {
        uniformProgram = next;
        locs.clear();
      }
    }

    boolean fastNebula(Frame a, int width) {
      if (nebulaFastUnavailable || width < 1) return false;
      try {
        if (nebulaColumns == null) nebulaColumns = new NebulaColumns(
            make("nebula", "NEBULA_COLUMN_PASS"), make("nebula", "NEBULA_FULLSCREEN"));
        // The independent prepass selects a different GLES program.
        program = 0;
        if (nebulaColumns.render(a, width)) return true;
      } catch (Exception e) {
        Log.w("MicroField", "Nebula fullscreen prepass unavailable" + " (" + e.getClass().getSimpleName() + ")");
      }
      // A failed shader or framebuffer must never blank the existing view.
      nebulaFastUnavailable = true;
      return false;
    }

    // Both render paths use the same audio snapshot and safe player area.
    void prism(Frame a) {
      float w = a.right - a.left, h = a.space;
      float size = a.full ? Math.min(.41f * w, .815f * h) : Math.min(.25f * w, .94f * h);
      if (size <= 0) return;
      float total = 0, peak = 0;
      for (float v : a.coarse) {
        total += v;
        peak = Math.max(peak, v);
      }
      float attack = Math.max(a.flash, Math.max(a.body, a.air));
      float t = Math.max(0, Math.min(1, ((total - peak) / 7 - .18f) * (1 + .65f * attack) / .38f));
      int ink = a.visualColors.luminous(.16f);
      glViewport(Math.round(a.left * sx), Math.round((540 - a.bottom) * sy),
          Math.round(w * sx), Math.round(h * sy));
      glUniform1f(u("qt_Opacity"), 1);
      vec("optics", w, h, size, 0);
      // The mesh and the shared fragment shader consume radii in stage pixels.
      float body = .32f + .16f * t * t * (3 - 2 * t);
      float warm = .355f * h * (body + .27f * a.bass + .25f * a.flash);
      float cool = .355f * h * (body + .27f * a.high + .25f * a.air);
      vec("music", a.energy, a.flash, a.phase, attack);
      vec("spread", warm, cool, a.body, a.air);
      float r = Color.red(ink) / 255f, g = Color.green(ink) / 255f, b = Color.blue(ink) / 255f;
      if (prismMesh == null) vec("pigment", r, g, b, 1);
      glUniform4fv(u("lowerBands"), 1, a.coarse, 0);
      glUniform4fv(u("upperBands"), 1, a.coarse, 4);
      glUniform4fv(u("lowTravel"), 1, a.front, 0);
      glUniform4fv(u("highTravel"), 1, a.front, 4);
      glUniform4fv(u("lowAttack"), 1, a.impulse, 0);
      glUniform4fv(u("highAttack"), 1, a.impulse, 4);
      if (prismMesh != null) {
        prismMesh.draw(w, h, size, r, g, b);
        return;
      }
      glEnable(GL_BLEND);
      glBlendFunc(GL_ONE, GL_ONE_MINUS_SRC_ALPHA);
      glDrawArrays(GL_TRIANGLES, 0, 3);
      glDisable(GL_BLEND);
    }

    void initGl() {
      glGenTextures(textures.length, textures, 0);
    }

    Bitmap assetBitmap(String name) throws IOException {
      try (InputStream in = getContext().getAssets().open(name)) {
        Bitmap bitmap = BitmapFactory.decodeStream(in);
        if (bitmap == null) throw new IOException("Unable to decode " + name);
        return bitmap;
      }
    }

    // A library launch and five of seven styles need none of these maps.
    // Decode on the render thread, once per consuming mode and context.
    void loadOrbitTextures() throws IOException {
      texture(2, assetBitmap("saturn-albedo.jpg"));
      texture(3, assetBitmap("orbit-dust.png"));
      glActiveTexture(GL_TEXTURE0);
      orbitTextures = true;
    }

    void loadNebulaTextures() throws IOException {
      // The GPU interpolates a repeatable lattice instead of evaluating four
      // procedural hashes per noise sample for every pixel of the cloud.
      Bitmap lattice = Bitmap.createBitmap(256, 256, Bitmap.Config.ALPHA_8);
      byte[] data = new byte[lattice.getByteCount()];
      new Random(931).nextBytes(data);
      lattice.copyPixelsFromBuffer(java.nio.ByteBuffer.wrap(data));
      texture(1, lattice);
      texture(4, assetBitmap("nebula-dust.png"));
      texture(6, assetBitmap("nebula-density.jpg"));
      glActiveTexture(GL_TEXTURE0);
      nebulaTextures = true;
    }

    void resizeGl(int width, int height) {
      sx = width / 960f;
      sy = height / 540f;
    }

    public void run() {
      EGLDisplay d = EGL_NO_DISPLAY;
      EGLContext ctx = EGL_NO_CONTEXT;
      EGLSurface surf = EGL_NO_SURFACE;
      boolean initialized = false;
      try {
        d = eglGetDisplay(EGL_DEFAULT_DISPLAY);
        int[] info = new int[2];
        if (d == null || d == EGL_NO_DISPLAY || !eglInitialize(d, info, 0, info, 1))
          throw new IOException("EGL display");
        initialized = true;
        EGLConfig[] cfg = new EGLConfig[1];
        if (!eglChooseConfig(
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
          0) || info[0] < 1 || cfg[0] == null) throw new IOException("EGL configuration");
        ctx = eglCreateContext(d, cfg[0], EGL_NO_CONTEXT,
            new int[] {EGL_CONTEXT_CLIENT_VERSION, 3, EGL_NONE}, 0);
        if (ctx == null || ctx == EGL_NO_CONTEXT) throw new IOException("EGL context");
        surf = eglCreateWindowSurface(d, cfg[0], surface, new int[] {EGL_NONE}, 0);
        if (surf == null || surf == EGL_NO_SURFACE) throw new IOException("EGL surface");
        if (!eglMakeCurrent(d, surf, surf, ctx)) throw new IOException("EGL context");
        int[] major = {0};
        glGetIntegerv(GL_MAJOR_VERSION, major, 0);
        gles3 = major[0] >= 3;
        if (!gles3) throw new IOException("OpenGL ES 3 unavailable");
        int[] swapMin = {1};
        boolean immediateSupported =
            eglGetConfigAttrib(d, cfg[0], EGL_MIN_SWAP_INTERVAL, swapMin, 0) && swapMin[0] == 0;
        boolean requestedImmediate = false, activeImmediate = false;
        eglQuerySurface(d, surf, EGL_WIDTH, info, 0);
        eglQuerySurface(d, surf, EGL_HEIGHT, info, 1);
        sx = info[0] / 960f;
        sy = info[1] / 540f;
        Log.i("MicroField", "Stage " + info[0] + "x" + info[1]);
        initGl();
        Frame prior = null;
        int observedSizeChanges = 0, observedRecovery = 0, settling = 0;
        String vizView = "";
        VisualizerPipelineStats.Layout layout = new VisualizerPipelineStats.Layout();
        VisualizerPipelineStats pipeline = new VisualizerPipelineStats();
        while (!done) {
          Frame current;
          boolean restore;
          synchronized (Field.this) {
            while (!done && (directActive || frame == null ||
                (frame == prior && settling == 0 && sizeChanges == observedSizeChanges
                    && textureRecovery == observedRecovery))) {
              Field.this.wait();
            }
            if (done) break;
            if (sizeChanges != observedSizeChanges) {
              observedSizeChanges = sizeChanges;
              settling = 4;
            }
            current = frame;
            restore = textureRecovery != observedRecovery;
            observedRecovery = textureRecovery;
          }
          boolean redraw = restore || settling > 0 || current.needsRedraw(prior);
          prior = current;
          if (redraw) {
            if (requestedImmediate != current.immediate) {
              requestedImmediate = current.immediate;
              // UI already produces once per display callback. Interval 0 probes whether
              // throwing away stale queued frames is better than waiting for the consumer.
              if (immediateSupported && eglSwapInterval(d, requestedImmediate ? 0 : 1)) {
                activeImmediate = requestedImmediate;
              } else {
                Log.w("MicroField", "Swap interval change unavailable; minimum " + swapMin[0]);
              }
            }
            boolean measured = current.mode == 2 || current.mode == 5 || current.mode == 6;
            // Resizing and returning from SurfaceView invalidate a partial sample.
            boolean profile = measured && current.playing && settling == 0;
            if (restore) pipeline.clear();
            long paintStart = profile ? System.nanoTime() : 0;
            paint(current, null, 0, 0);
            long paintEnd = profile ? System.nanoTime() : 0;
            if (!eglSwapBuffers(d, surf)) throw new IOException("EGL swap");
            if (measured) {
              boolean fallback = current.mode == 2 && (saturnBad || saturnVariant != current.orbitVariant)
                  || current.mode == 6 && prismMesh == null;
              String view = layout.describe(current, fallback, activeImmediate);
              if (!vizView.equals(view)) {
                vizView = view;
                pipeline.clear();
                Log.i("MicroField", "Visualizer layout " + view);
              }
            } else {
              vizView = "";
            }
            if (profile) {
              VisualizerPipelineStats.Window timing = pipeline.record(current.submitSequence,
                  textureUpdates, distinctTextureUpdates, current.submitNs, paintStart, paintEnd, System.nanoTime());
              if (timing != null) {
                Log.i("MicroField", String.format(Locale.US,
                    "Visualizer pipeline %s: producer %.1f Hz, texture %.1f Hz, submit-to-draw p95 %.0f ms, "
                        + "draw CPU p95 %.0f ms, swap CPU p95 %.0f ms, distinct textures %.1f Hz",
                    vizView, timing.producerHz, timing.textureHz, timing.delivery95,
                    timing.drawCpu95, timing.swapCpu95, timing.distinctTextureHz));
                Log.i("MicroField", String.format(Locale.US, "Visualizer render %.1f FPS, %dx%d, %s",
                    timing.renderHz, info[0], info[1], vizView));
              }
            } else {
              pipeline.clear();
            }
            // The compositor's drawable size can take a few buffer swaps to settle.
            if (settling > 0) {
              eglQuerySurface(d, surf, EGL_WIDTH, info, 0);
              eglQuerySurface(d, surf, EGL_HEIGHT, info, 1);
              sx = info[0] / 960f;
              sy = info[1] / 540f;
              if (--settling == 0) Log.i("MicroField", "Stage " + info[0] + "x" + info[1]);
            }
          }
        }
      } catch (Exception | OutOfMemoryError e) {
        if (!done) {
          Log.w("MicroField", "Using Canvas spectrum (" + e.getClass().getSimpleName() + ")");
          Field.this.post(() -> {
            // A detached or replaced renderer cannot downgrade its successor.
            if (renderer != this || done) return;
            graphics.contextFailed();
            suspendDirect();
            setVisibility(GONE);
            if (owner.deck != null) owner.deck.invalidate();
          });
        }
      } finally {
        gles3 = false;
        if (initialized) {
          eglMakeCurrent(d, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
          if (surf != null && surf != EGL_NO_SURFACE) eglDestroySurface(d, surf);
          if (ctx != null && ctx != EGL_NO_CONTEXT) eglDestroyContext(d, ctx);
          eglTerminate(d);
        }
        synchronized (Field.this) {
          // Only take ownership if onSurfaceTextureDestroyed returned false.
          // A failed startup can finish while TextureView still uses this buffer.
          finished = true;
          if (done) surface.release();
        }
      }
    }
  }
}
