package org.micro23.micropandora.tv32;

import java.util.Arrays;

/** Frame-rate independent envelopes. No peak-hold jumps or frame-dependent noise. */
final class SaturnMotion {
  /** A common phase for the outer ring, inner ring, tilt and globe. */
  static final class OrbitClock {
    private static final long CYCLE = 216_000_000_000L;
    private long lastNs = -1, elapsed;
    private boolean wasRotating;

    // Fed by foreground playback, independently of the GL buffer queue.
    // The old render-driven clock threw away every slow interval over 500ms.
    long advance(long nowNs, boolean rotating) {
      long step = lastNs >= 0 && nowNs > lastNs && wasRotating ? nowNs - lastNs : 0;
      elapsed = (elapsed + step % CYCLE) % CYCLE;
      lastNs = nowNs;
      wasRotating = rotating;
      return step;
    }

    long elapsedNanos() { return elapsed; }
    static float ringSeconds(long elapsed) { return (float)((elapsed % 108_000_000_000L) / 1_000_000_000.0); }
    static float outerTurns(long elapsed) { return (float)((elapsed % 36_000_000_000L) / 36_000_000_000.0); }
    static float globeTurns(long elapsed) { return (float)((elapsed % 72_000_000_000L) / 72_000_000_000.0); }
  }

  final float[] bands = new float[56];
  float beat;

  void reset() {
    Arrays.fill(bands,0f);
    beat=0f;
  }

  static float blend(float seconds,float tau) {
    return (float)-Math.expm1(-seconds/tau);
  }

  void update(float[] signal,float hit,float dt) {
    // Fast enough to catch a kick; slower decay makes neighboring notes flow together.
    float rise=blend(dt,.086f), fall=blend(dt,.275f);
    for(int i=0;i<bands.length;i++) {
      float target=signal==null?0f:signal[i];
      bands[i]+=(target-bands[i])*(target>bands[i]?rise:fall);
    }
    beat+=(hit-beat)*(hit>beat?rise:fall);
  }
}
