package org.micro23.micropandora.tv32;

import java.util.Arrays;

/** Frame-rate independent envelopes. No peak-hold jumps or frame-dependent noise. */
final class SaturnMotion {
  /** A common phase for the outer ring, inner ring, tilt and globe. */
  static final class OrbitClock {
    private static final long CYCLE = 216_000_000_000L;
    private static final long PAUSE_GAP = 500_000_000L;
    private long lastNs = -1, elapsed;
    private boolean wasRotating;

    void advance(long nowNs, boolean rotating) {
      long step = nowNs - lastNs;
      if (rotating && wasRotating && lastNs >= 0 && step > 0 && step <= PAUSE_GAP)
        elapsed = (elapsed + step) % CYCLE;
      lastNs = nowNs;
      wasRotating = rotating;
    }

    float ringSeconds() { return (float)((elapsed % 108_000_000_000L) / 1_000_000_000.0); }
    float outerTurns() { return (float)((elapsed % 36_000_000_000L) / 36_000_000_000.0); }
    float globeTurns() { return (float)((elapsed % 72_000_000_000L) / 72_000_000_000.0); }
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
