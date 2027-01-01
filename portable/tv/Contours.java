package org.micro23.micropandora.tv32;

import static android.opengl.GLES30.*;
import static java.lang.Math.*;

import java.nio.*;

/**
 * Build continuous, antialiased ribbons in logical player coordinates. Only the covered strips get
 * shaded. Degenerate triangles join them in one batch.
 */
final class Contours {
  static boolean handles(int mode) {
    return mode == 0 || mode == 1 || mode == 4;
  }

  static final String VERTEX =
      "#version 300 es\n"
          + "layout(location=0) in vec2 point;layout(location=1) in vec4 color;out lowp vec4"
          + " tint;void"
          + " main(){gl_Position=vec4(point.x/480.-1.,1.-point.y/270.,0.,1.);tint=color;}";
  // Includes reflected caustics and peak flares. Mirror uses at most 12,600 vertices.
  private static final int MAX_VERTICES = 16384;
  final FloatBuffer buffer =
      ByteBuffer.allocateDirect(MAX_VERTICES * 6 * 4).order(ByteOrder.nativeOrder()).asFloatBuffer();
  final float[] vertices = new float[buffer.capacity()];
  final float[] y = new float[193], slope = new float[193];
  final int[] vbo = new int[1];
  int n;
  boolean start;
  Field.Frame f;
  float w, h, red, green, blue;

  void color(float u) {
    pigment(f.visualColors.luminous(u));
  }

  void pigment(int argb) {
    red=(argb>>16&255)*(1f/255f);
    green=(argb>>8&255)*(1f/255f);
    blue=(argb&255)*(1f/255f);
  }

  void point(float x, float y, float opacity, float light) {
    boolean join = start && n != 0;
    start = false;
    if (join) {
      System.arraycopy(vertices, n - 6, vertices, n, 6);
      n += 6;
    }
    int pos = n;
    vertices[pos++] = x + f.left;
    vertices[pos++] = y + f.top;
    float white = max(0, light), base = 1 - abs(light);
    vertices[pos++] = (red * base + white) * opacity;
    vertices[pos++] = (green * base + white) * opacity;
    vertices[pos++] = (blue * base + white) * opacity;
    vertices[pos++] = opacity;
    n = pos;
    if (join) {
      System.arraycopy(vertices, n - 6, vertices, n, 6);
      n += 6;
    }
  }

  void rect(float l, float r, float top, float bottom, float a, float b, float light) {
    start = true;
    point(l, top, a, light);
    point(r, top, a, light);
    point(l, bottom, b, light);
    point(r, bottom, b, light);
  }

  void rail(float base) {
    for (int sign = -1; sign <= 1; sign += 2) {
      start = true;
      for (int i = 0; i <= 64; i++) {
        float u = i / 64f, x = u * w;
        color(u);
        float kick =
            f.beat
                * (1 - f.age)
                * max(0, 1 - abs(abs(x - f.center + f.left) / w - f.age * .55f) * 14);
        point(x, base, .62f + .36f * kick, .64f);
        point(x, base + sign * 1.35f, .13f, .12f);
      }
      start = true;
      for (int i = 0; i <= 32; i++) {
        float u = i / 32f;
        color(u);
        point(u * w, base + sign * 1.35f, .13f, .12f);
        point(u * w, base + sign * 9, 0, 0);
      }
    }
  }

  static float smooth(float v) {
    v = max(0, min(1, v));
    return v * v * (3 - 2 * v);
  }

  static float sample(float[] a, float u) {
    float at = min(.99999f, max(0, u)) * (a.length - 1);
    int i = (int) at;
    float t = at - i, l = a[i], r = a[i + 1], p = a[max(0, i - 1)], n = a[min(a.length - 1, i + 2)];
    return max(
        0,
        min(
            1,
            l
                + .5f
                    * t
                    * ((r - p) + t * ((2 * p - 5 * l + 4 * r - n) + t * (3 * (l - r) + n - p)))));
  }

  float limit(float x) {
    float d = abs(x - (f.center - f.left)) - f.safe / 2;
    return f.space + (h - f.space) * smooth(d / max(64, w * .08f));
  }

  static final float[] facets = {0, .07f, .16f, .26f, .68f, .76f, .92f, 1};
  static final float[] polish = {.8f, .35f, -.48f, .17f, -.38f, .59f, -.24f, .43f};

  // Premultiplied pointed flares, feathered to zero at all four corners.
  void flare(float x, float y, float dx, float dy, float alpha, float light) {
    for (int sign = -1; sign <= 1; sign += 2) {
      start = true;
      point(x - dx, y, 0, 0);
      point(x, y + dy * sign, 0, 0);
      point(x, y, alpha, light);
      point(x + dx, y, 0, 0);
    }
  }

  // A tapered reflection bent by short waves. Each strip shares its edge
  // vertices and spends triangles on glints instead of shading a full screen.
  final float[] ripple = new float[11];
  private static final float[] rippleSin = new float[11], rippleCos = new float[11];
  private static final float[] glintSin = new float[12], glintCos = new float[12];
  static {
    for (int j = 0; j < 11; j++) {
      rippleSin[j] = (float) sin(j * 13.67);
      rippleCos[j] = (float) cos(j * 13.67);
    }
    for (int j = 0; j < 12; j++) {
      glintSin[j] = (float) sin(j * (15.57 + 21.5 / 12));
      glintCos[j] = (float) cos(j * (15.57 + 21.5 / 12));
    }
  }


  void reflection(float x, float radius, float base, float depth, float power, int index) {
    if (depth < 2 || power <= .025f) return;
    float drift = f.phase * .32f + index * .67f;
    float offset = drift - (float)floor(drift);
    // Reuse the same two oscillators across all the vertices of one reflection.
    double turn = index * 2.35 - f.phase;
    float turnSin = (float) sin(turn), turnCos = (float) cos(turn);
    for (int j = 0; j <= 10; j++) {
      float t = j * .1f;
      ripple[j] = x + radius * t * (turnSin * rippleCos[j] + turnCos * rippleSin[j]);
    }
    for (int sign = -1; sign <= 1; sign += 2) {
      start = true;
      for (int j = 0; j <= 10; j++) {
        float t = j * .1f, y = base + depth * t;
        point(ripple[j], y, power * .61f * (1 - t), .08f);
        point(ripple[j] + sign * radius * (.72f + t), y, 0, 0);
      }
    }
    // Fractional travel also offsets the wave phase so no glint jumps when
    // it wraps from the near edge back to the horizon.
    double phase = index * 17.4 + offset * (15.57 + 21.5 / 12) + f.phase;
    float phaseSin = (float) sin(phase), phaseCos = (float) cos(phase);
    for (int j = 0; j < 12; j++) {
      float t = (j + offset) / 12;
      float wave = phaseSin * glintCos[j] + phaseCos * glintSin[j];
      float shape = (1 - t * t) * smooth(t * 11);
      float reach = radius * (1.68f + t * 2.1f + .65f * wave);
      float y = base + depth * t * t;
      // A tapered crest breaks up the vertical highlight.
      start = true;
      float mid = x + wave * t * radius;
      float a = shape * power * (.74f + .26f * wave);
      point(mid - reach, y, 0, 0);
      point(mid, y - 1.26f - t, 0, 0);
      point(mid, y, a, .59f);
      point(mid + reach, y, 0, 0);
      point(mid, y + 1.37f + t * 1.7f, 0, 0);
    }
  }

  private float response(float value) {
    return f.full ? value * (.35f + .65f * value) : value;
  }

  void bars(float floor, boolean rear) {
    float slot = w * (rear ? .89f : 1) / 32, startX = (w - 32 * slot) / 2;
    for (int i = 0; i < 32; i++) {
      float x = startX + slot * (i + .5f);
      // Pausing freezes the sampled envelope, including its caps and ribbon.
      // Keep the bars attached instead of collapsing only their stems.
      float level = f.values[i];
      // Let the strongest notes stand out on a TV. Secondary bars and the
      // held peak keep a common response curve, including on pause.
      float prominence = level - max(f.values[max(0, i - 1)], f.values[min(31, i + 1)]);
      float glint = smooth((prominence + .015f) * 7) * smooth(level * 2);
      level = response(level);
      float maxH = rear ? f.space * (f.full ? .32f : .62f) : min(floor - 6, limit(x) * .88f);
      float height = max(2, maxH * level * (rear && !f.full ? 2 - level : 1));
      float top = floor - height, r = slot * (rear ? .145f : .11f + .186f * level);
      color((i + .5f) / 32);
      if (f.full) {
        // Narrow companion meters add fine detail without duplicating a bar.
        float shoulder = min(level, f.values[(i + 1) % 32]);
        float m = x + slot * .42f;
        float reach = max(2, maxH * shoulder * (.12f + .25f * f.high));
        rect(m - .78f, m + .78f, floor - reach, floor, .92f, .22f, .22f);
        flare(m, floor - reach, 3, 2.5f, .81f, .69f);
        if (height > 11 && glint > .04f) {
          flare(x, top, 23 + 29 * level, 27, .73f * glint, .03f);
          flare(x, top, 28, 2.3f, .91f * glint, .93f);
          flare(x, top, 2.5f, 19, .93f * glint, .91f);
        }
      }
      start = true;
      for (int j = 0; j < facets.length; j++) {
        float px = x - r + 2 * r * facets[j];
        point(px, top, .99f, polish[j]);
        point(px, floor, rear ? .39f : .84f, polish[j] - .12f);
      }
      // A soft cap and a tight white edge read separately at 720p.
      rect(x - r, x + r, top, top + height * .27f, .43f, 0, .62f);
      if (!rear && height > 8)
        rect(x - r, x + r, top, top + 1.25f, .93f, 0, .89f);
      rect(x - r, x + r, top - 1, top + .6f, 0, .95f, .72f);
      rect(x - r, x + r, top - 6, top, .0f, .24f, .32f);
      if (!rear) {
        float cap = floor - maxH * response(f.peaks[i]);
        if (top - cap > 2) {
          if (glint > .28f) flare(x, cap, r * 2.5f, 4, .76f * glint, .68f);
          float opacity = .61f + .38f * glint;
          rect(x - r, x + r, cap - 1.6f, cap, 0, opacity, .19f);
          rect(x - r, x + r, cap, cap + 1.6f, opacity, 0, .19f);
        }
        if (f.full) {
          reflection(x, r * (1.38f + .86f * glint), floor,
              height * min(1, .96f * (h - floor) / max(1, maxH)), .13f + .55f * level + .32f * glint, i);
          flare(x, floor, slot, 4 + 16 * level, .36f + .46f * level, .78f);
        } else {
          rect(x - r, x + r, floor, floor + min(h - floor, height * .56f), .42f, 0, .12f);
        }
      }
    }
  }

  // A ribbon reuses the same x positions, mirrored palette and edge fade
  // for every highlight, shadow and reflection. Evaluate them once per span.
  final float[] column = new float[193], feather = new float[193];
  final float[] reds = new float[193], greens = new float[193], blues = new float[193];

  void prepareSpan(int count, float left, float span) {
    for (int i = 0; i <= count; i++) {
      float u = (float) i / count, x = left + span * u;
      column[i] = x;
      feather[i] = smooth(16 * min(u, 1 - u));
      pigment(f.visualColors.ribbon(x / w));
      reds[i] = red;
      greens[i] = green;
      blues[i] = blue;
    }
  }

  // Vertical feather width increases on steep slopes to keep apparent weight constant.
  void band(
      int count,
      float base,
      float amp,
      float a,
      float b,
      float from,
      float to,
      float light,
      float opacity) {
    band(count, base, amp, a, b, from, to, light, opacity, 1);
  }

  private void band(int count, float base, float amp, float a, float b, float from,
      float to, float light, float opacity, int step) {
    if (opacity == 0) return;
    // Handle the strip join once. The remaining pairs write one colored
    // vertex and one transparent edge with a local cursor until the strip is complete.
    start = true;
    float white = max(0, light), weight = 1 - abs(light);
    red = reds[0]; green = greens[0]; blue = blues[0];
    point(column[0], base - y[0] * amp * a + from * slope[0], opacity * feather[0], light);
    int pos = n;
    for (int i = 0; i <= count; i += step) {
      float x = column[i] + f.left;
      float height = y[i] * amp;
      if (i != 0) {
        float alpha = opacity * feather[i];
        vertices[pos++] = x;
        vertices[pos++] = base - height * a + from * slope[i] + f.top;
        vertices[pos++] = (reds[i] * weight + white) * alpha;
        vertices[pos++] = (greens[i] * weight + white) * alpha;
        vertices[pos++] = (blues[i] * weight + white) * alpha;
        vertices[pos++] = alpha;
      }
      vertices[pos++] = x;
      vertices[pos++] = base - height * b + to * slope[i] + f.top;
      vertices[pos++] = 0;
      vertices[pos++] = 0;
      vertices[pos++] = 0;
      vertices[pos++] = 0;
    }
    n = pos;
  }

  void ribbon(
      int count, float span, float base, float amp, float opacity, boolean silk) {
    for (int i = 0; i <= count; i++) {
      float dy = (y[min(count, i + 1)] - y[max(0, i - 1)]) * amp * count / (2 * span);
      slope[i] = min(6, (float) sqrt(1 + dy * dy));
    }
    band(count, base, amp, 1, 0, 0, 0, .06f, .42f * opacity);
    if (silk) {
      band(count, base, amp, .80f, 1, 0, 0, .37f, .38f * opacity);
      band(count, base, amp, .80f, .48f, 0, 0, .37f, .38f * opacity);
      band(count, base, amp, .91f, .91f, 0, 1.1f, .8f, .65f * opacity);
    }
    for (int s = -1; s <= 1; s += 2) {
      band(count, base, amp, 1, 1, 0, s * 6, .12f, opacity * .47f);
      band(count, base, amp, 1, 1, 0, s * 1.32f, .34f, opacity);
    }
  }

  void spectrum() {
    float base = f.full ? h * .632f : h - min(30, f.space * .28f);
    for (int i = 0; i <= 160; i++) {
      float level = response(sample(f.values, (32 * i / 160f - .5f) / 31));
      y[i] = min(base - 8, limit(w * i / 160f) * .86f) * level;
    }
    prepareSpan(160, 0, w);
    ribbon(160, w, base, 1, f.full ? .14f : .42f, false);
    bars(base, false);
    rail(base);
  }

  // Mirror uses the same crest for the two banks. There is no time or phase
  // difference between them, even when the size changes as lyrics reflow.
  private static final int MIRROR = 144;
  private final float[] levels = new float[MIRROR + 1];
  private final float[] crest = new float[MIRROR + 1], inner = new float[MIRROR + 1];

  void mirror() {
    float axis = h - f.space * .5f;
    float reach = max(1, f.space * .5f - 3);
    prepareSpan(MIRROR, 0, w);
    for (int i = 0; i <= MIRROR; i++) {
      float u = i / (float) MIRROR;
      levels[i] = sample(f.latest, u);
      // Amplify existing differences between channels on muted album art.
      // A neutral record keeps its silver highlights.
      float peak = max(reds[i], max(greens[i], blues[i]));
      float shade = min(reds[i], min(greens[i], blues[i]));
      float scale = min(2.4f, peak / max(.001f, peak - shade));
      reds[i] = max(0, peak - (peak - reds[i]) * scale);
      greens[i] = max(0, peak - (peak - greens[i]) * scale);
      blues[i] = max(0, peak - (peak - blues[i]) * scale);
    }

    // Mids roll against the main fold. A traveling high-frequency detail
    // weaves between its outer crest and a displaced edge on the same wave.
    for (int layer = 1; layer >= 0; layer--) {
      float drive = layer == 0 ? .42f * f.bass + .24f * f.energy + .10f * f.flash
          : .33f * f.mid + .22f * f.vocal + .12f * f.high + .08f * f.voice;
      float phase = layer == 0 ? -f.phase * .92f : f.phase * .78f + 1.6f;
      float sweep = layer == 0 ? 27.5f : 22.1f;
      for (int i = 0; i <= MIRROR; i++) {
        float u = i / (float) MIRROR;
        int j = layer == 0 ? i : MIRROR - i;
        float level = .5f * levels[j] + .25f * (levels[max(0, j - 6)] + levels[min(MIRROR, j + 6)]);
        float bend = (float) sin(u * 10.3f - phase * .74f);
        float angle = sweep * u + phase + .87f * bend + .56f * level;
        float wave = .5f + .5f * (float) cos(angle);
        float twist = .5f + .5f * (float) cos(angle - 1.26f + .56f * bend + .27f * f.air);
        float amplitude = .22f + .49f * level + .56f * drive + .09f * bend;
        // A soft knee keeps loud notes round and leaves room for the edge light.
        float excess = max(0, amplitude - .82f);
        amplitude -= excess * excess / (excess + .16f);
        float edge = smooth(6.5f * min(u, 1 - u));
        float strength = reach * amplitude * edge * (layer == 0 ? 1 : .84f);
        y[i] = crest[i] = strength * (.005f + .97f * wave * (.60f + .40f * wave));
        inner[i] = strength * (.016f + .49f * twist * twist);
        feather[i] = smooth(11 * min(u, 1 - u)) * (.87f + .13f * level);
      }
      for (int i = 0; i <= MIRROR; i++) {
        float dy = (y[min(MIRROR, i + 1)] - y[max(0, i - 1)]) * MIRROR / (2 * w);
        slope[i] = min(4, (float) sqrt(1 + dy * dy));
      }
      float alpha = layer == 0 ? 1 : .58f;
      band(MIRROR, axis, 1, 1, 0, 0, 0, -.12f, .31f * alpha);
      for (int side = -1; side <= 1; side += 2) {
        band(MIRROR, axis, 1, 1, 1, 0, side * 8, 0, .39f * alpha);
        band(MIRROR, axis, 1, 1, 1, 0, side * 1.26f, .22f, alpha);
      }
      // Catch light on each moving summit. Only a small part of the line
      // goes white, so the body keeps the record's colors.
      for (int i = 1, count = 0; i < MIRROR && count < 12; i++) {
        if (y[i] < y[i - 1] || y[i] <= y[i + 1]) continue;
        float gleam = alpha * smooth(y[i] / reach) * (.69f + .31f * f.air);
        red = reds[i]; green = greens[i]; blue = blues[i];
        // Fit the peak between columns so the glint follows it continuously.
        float left = y[i] - y[i - 1], right = y[i] - y[i + 1];
        float offset = .5f * (left - right) / (left + right);
        float x = column[i] + offset * w / MIRROR;
        flare(x, axis - y[i], 15, 7, .4f * gleam, .37f);
        flare(x, axis - y[i], 9, 2.1f, gleam, .96f);
        count++;
      }
      // The four faint filaments need half the edge density.
      for (int i = 0; i <= MIRROR; i += 2) slope[i] = .5f + .5f * slope[i];
      for (int j = 1; j <= 4; j++) {
        float t = j * .22f;
        for (int i = 0; i <= MIRROR; i += 2)
          y[i] = crest[i] + (inner[i] - crest[i]) * t;
        float opacity = alpha * (.32f + .09f * f.high - .043f * j);
        band(MIRROR, axis, 1, 1, 1, 0, 1.05f, .29f, opacity, 2);
        band(MIRROR, axis, 1, 1, 1, 0, -1.05f, .29f, opacity, 2);
      }
    }

    for (int i = 0; i <= MIRROR; i += 2) {
      float dist = abs(column[i] / w - .5f);
      float kick = f.beat * (1 - f.age) * smooth(1 - abs(dist - f.age * .55f) * 11);
      slope[i] = 1;
      feather[i] *= .2f + .62f * kick;
    }
    band(MIRROR, axis, 1, 0, 0, 0, -1.2f, .36f, 1, 2);
    band(MIRROR, axis, 1, 0, 0, 0, -6, 0, .46f, 2);

    // Mirror the premultiplied vertices instead of sampling the audio, colors
    // and slopes a second time. Two degenerate vertices connect the strips.
    int end = n;
    System.arraycopy(vertices, 0, vertices, end + 12, end);
    float twice = (axis + f.top) * 2;
    for (int i = end + 13; i < 2 * end + 12; i += 6)
      vertices[i] = twice - vertices[i];
    System.arraycopy(vertices, end - 6, vertices, end, 6);
    System.arraycopy(vertices, end + 12, vertices, end + 6, 6);
    n = 2 * end + 12;
  }

  void echo() {
    float depth = f.space * (f.full ? .59f : .372f), sky = h - depth, t = (f.position % 95) / 95f;
    bars(sky, true);
    rail(sky);
    for (int i = -16; i <= 16; i++) {
      float x = w * (.5f + .0115f * i), z = w * (.5f + .03f * i);
      color(z / w);
      start = true;
      point(x - .5f, sky, .08f, .3f);
      point(x + .5f, sky, .08f, .3f);
      point(z - .65f, h, .32f, .3f);
      point(z + .65f, h, .32f, .3f);
    }
    for (int i = 0; i < 16; i++) {
      float v = (i + t) / 16;
      v *= v;
      float half = w * (.18f + .30f * v);
      color(.5f);
      rect(w / 2 - half, w / 2 + half, sky + depth * v, sky + depth * v + 1, .32f, 0, .28f);
    }
    for (int i = 0; i < 7; i++) {
      float d = (i + t) / 7, base = sky + depth * (.055f + .85f * (float) pow(d, 1.35));
      float span = w * (.42f + .54f * d), left = (w - span) / 2;
      float a = smooth(d / .12f) * smooth((1 - d) / .14f);
      if (a == 0) continue;
      for (int j = 0; j <= 96; j++) {
        float u = j / 96f, v = sample(f.history[i], (u - .055f) / .89f);
        y[j] = depth * (.014f + v * (.36f + .31f * d)) * smooth(min(u, 1 - u) * 9);
      }
      prepareSpan(96, left, span);
      band(96, base, 1, 1, 0, 0, 0, -.90f, a * .85f);
      ribbon(96, span, base, 1, a, false);
      if (f.full) {
        // The wireframe touches the moving ridge at every sample.
        for (int j = 3; j < 96; j += 3) {
          float x = column[j];
          float drift = (x - w * .5f) * .055f;
          // Reuse the same column color that prepareSpan sampled for the ribbon.
          red = reds[j]; green = greens[j]; blue = blues[j];
          start = true;
          point(x - .45f, base - y[j], .42f * a, .35f);
          point(x + .45f, base - y[j], .42f * a, .35f);
          point(x + drift - .5f, base, .04f * a, .09f);
          point(x + drift + .5f, base, .04f * a, .09f);
        }
        color(.5f);
        flare(w / 2, base - y[48], 43, 5, a * .64f, .91f);
      }
    }
  }

  void draw(Field.Frame frame, float sx, float sy) {
    f = frame;
    w = f.right - f.left;
    h = f.bottom - f.top;
    n = 0;
    if (f.mode == 0) spectrum();
    else if (f.mode == 1) mirror();
    else echo();
    if (vbo[0] == 0) glGenBuffers(1, vbo, 0);
    buffer.clear();
    buffer.put(vertices, 0, n);
    buffer.flip();
    glBindBuffer(GL_ARRAY_BUFFER, vbo[0]);
    glBufferData(GL_ARRAY_BUFFER, n * 4, buffer, GL_STREAM_DRAW);
    glVertexAttribPointer(0, 2, GL_FLOAT, false, 24, 0);
    glVertexAttribPointer(1, 4, GL_FLOAT, false, 24, 8);
    glEnableVertexAttribArray(0);
    glEnableVertexAttribArray(1);
    glViewport(0, 0, round(960 * sx), round(540 * sy));
    glEnable(GL_SCISSOR_TEST);
    glScissor(round(f.left * sx), round((540 - f.bottom) * sy), round(w * sx), round(h * sy));
    glEnable(GL_BLEND);
    glBlendFunc(GL_ONE, GL_ONE_MINUS_SRC_ALPHA);
    glDrawArrays(GL_TRIANGLE_STRIP, 0, n / 6);
    glDisable(GL_BLEND);
    glDisable(GL_SCISSOR_TEST);
    glDisableVertexAttribArray(0);
    glDisableVertexAttribArray(1);
    glBindBuffer(GL_ARRAY_BUFFER, 0);
  }
}
