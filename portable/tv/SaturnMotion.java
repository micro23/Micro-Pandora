package org.micro23.micropandora.tv32;

import java.util.Arrays;

/** Frame-rate independent envelopes. No peak-hold jumps or frame-dependent noise. */
final class SaturnMotion {
  /** One complete revolution every 84 visible playing seconds. */
  static final class SurfaceSpin {
    private static final long TURN = 84_000_000_000L;
    private static final long PAUSE_GAP = 500_000_000L;
    private long lastNs = -1, elapsed;
    private boolean wasRotating;

    float update(long nowNs, boolean rotating) {
      long step = nowNs - lastNs;
      if (rotating && wasRotating && lastNs >= 0 && step > 0 && step <= PAUSE_GAP)
        elapsed = (elapsed + step) % TURN;
      lastNs = nowNs;
      wasRotating = rotating;
      return (float)((double)elapsed / TURN);
    }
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
