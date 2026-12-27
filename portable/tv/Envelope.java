package org.micro23.micropandora.tv32;

import static java.lang.Math.*;

/** AudioEnvelope.qml and Visualizer.qml translated to elapsed playback time. */
final class Envelope {
  final float[] level = new float[56],
      held = new float[56],
      peak = new float[56],
      zero = new float[56];
  final float[] coarse = new float[8], rayAge = new float[8], rayPower = new float[8];
  final float[] display = new float[32], caps = new float[32];
  float[][] trail = new float[7][16];
  float[] previous = zero;
  float bass,
      mid,
      high,
      vocal,
      flash,
      phase,
      age = 1,
      oldAge = 1,
      wave,
      oldWave,
      kick,
      body,
      air,
      bodyAttack,
      airAttack;
  float time, flight, wing, energy, flockBass, flockMid, flockHigh;
  int last = -1, slice = -1;
  private final float[][] ambient = new float[2][56];
  private int ambientSlice = -1;

  void drift(int elapsedMs, int mode) {
    int frame = elapsedMs / 25;
    if (ambientSlice != frame) {
      ambientSlice = frame;
      float[] next = previous == ambient[0] ? ambient[1] : ambient[0];
      VisualizerFrameState.ambient(next, elapsedMs);
      sample(next);
    }
    step(null, elapsedMs, mode);
  }

  void sample(float[] v) {
    float a = 0, b = 0, c = 0;
    for (int i = 0; i < 56; i++) {
      float rise = v[i] - previous[i];
      held[i] = max(held[i], v[i]);
      if (i < 18) a = max(a, rise);
      else if (i < 42) b = max(b, rise);
      else c = max(c, rise);
    }
    if (a > .04 + .06 * bass && age >= .16) {
      oldAge = age;
      oldWave = wave;
      age = 0;
      kick = min(1, a * 3.2f);
    }
    bodyAttack = max(bodyAttack, min(1, (b - .025f) * 3.2f));
    airAttack = max(airAttack, min(1, (c - .022f) * 3.6f));
    for (int i = 0; i < 8; i++) {
      float rise = Stereo.group(v, i, 8) - Stereo.group(previous, i, 8);
      if (rise > .045f && (rayAge[i] > .19f || rayPower[i] == 0)) {
        rayAge[i] = 0;
        rayPower[i] = min(1, rise * 3.5f);
      }
    }
    previous = v;
  }

  static float approach(float dt, float seconds) {
    return (float) (1 - exp(-dt / seconds));
  }

  void step(Bands bands, int ms, int mode) {
    int elapsed = last < 0 ? 25 : ms - last;
    if (elapsed == 0) return;
    int begin = last < 0 || elapsed < 0 || elapsed > 300 ? max(0, ms / 25 - 2) : last / 25 + 1;
    for (int i = begin; i <= ms / 25; i++) {
      float[] frame = bands == null ? null : bands.at(i * 25);
      if (frame != null) sample(frame);
    }
    float dt = min(.09f, max(.001f, elapsed * .001f));
    last = ms;
    float up = approach(dt, mode == 5 ? .086f : mode == 6 ? .16f : .075f);
    float down = approach(dt, mode == 5 ? .255f : mode == 6 ? .36f : .23f);
    float decay = 1 - approach(dt, .070f), attack = approach(dt, .035f);
    for (int i = 0; i < 56; i++) {
      float target = max(previous[i], held[i]);
      level[i] += (target - level[i]) * (target > level[i] ? up : down);
      held[i] = target * decay;
      peak[i] =
          max(
              level[i],
              target > peak[i] ? peak[i] + (target - peak[i]) * attack : peak[i] - dt * .78f);
    }
    for (int k = 0; k < 32; k++) {
      display[k] = Stereo.group(level, k, 32);
      caps[k] = Stereo.group(peak, k, 32);
    }
    for (int k = 0; k < 8; k++) {
      coarse[k] = Stereo.group(level, k, 8);
      rayAge[k] = min(1, rayAge[k] + dt / (.35f - .01f * k));
    }
    if (ms / 95 != slice) {
      slice = ms / 95;
      for (int k = 6; k > 0; k--) trail[k] = trail[k - 1];
      trail[0] = new float[16];
    }
    for (int k = 0; k < 16; k++) trail[0][k] = Stereo.group(level, k, 16);
    bass = max(coarse[0], max(coarse[1], coarse[2]));
    mid = max(coarse[3], max(coarse[4], coarse[5]));
    high = max(coarse[6], coarse[7]);
    vocal = max(coarse[3], max(coarse[4], coarse[5] * .75f));
    age = min(1, age + dt * 1.5f);
    oldAge = min(1, oldAge + dt * 1.5f);
    wave = kick * min(1, age / .11f);
    float blend = approach(dt, .065f);
    flash += (wave * max(0, 1 - age * 3) - flash) * blend;
    body += (bodyAttack - body) * blend;
    air += (airAttack - air) * blend;
    bodyAttack *= 1 - approach(dt, .11f);
    airAttack *= 1 - approach(dt, .11f);
    energy = .55f * max(bass, max(mid, high)) + .15f * (bass + mid + high);
    phase += dt * (energy * 2.1f + high * .5f);
    time += dt;
    if (mode == 3) {
      float follow = approach(dt, .20f);
      flockBass += (bass - flockBass) * follow;
      flockMid += (mid - flockMid) * follow;
      flockHigh += (high - flockHigh) * follow;
      flight += dt * (.42f + .31f * flockBass);
      wing += dt * (14 + 18 * flockHigh);
    }
  }
}
