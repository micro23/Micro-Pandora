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
  // Mirror is the largest batch: 39 strips of 386 vertices plus joins and rails.
  private static final int MAX_VERTICES = 16384;
  final FloatBuffer buffer =
      ByteBuffer.allocateDirect(MAX_VERTICES * 6 * 4).order(ByteOrder.nativeOrder()).asFloatBuffer();
  final float[] vertices = new float[buffer.capacity()];
  final float[] y = new float[193], slope = new float[193];
  final float[] levels=new float[193], headroom=new float[193], falloff=new float[193];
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
    vertices[n++] = x + f.left;
    vertices[n++] = y + f.top;
    float white = max(0, light), base = 1 - abs(light);
    vertices[n++] = (red * base + white) * opacity;
    vertices[n++] = (green * base + white) * opacity;
    vertices[n++] = (blue * base + white) * opacity;
    vertices[n++] = opacity;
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

  static final float[] facets = {0, .06f, .23f, .68f, .72f, .76f, .97f, 1};
  static final float[] polish = {.57f, .03f, .31f, .02f, .53f, -.42f, -.09f, -.46f};

  void bars(float floor, boolean rear) {
    float slot = w * (rear ? .78f : 1) / 32, startX = (w - 32 * slot) / 2;
    for (int i = 0; i < 32; i++) {
      float x = startX + slot * (i + .5f);
      // Pausing freezes the sampled envelope, including its caps and ribbon.
      // Keep the bars attached instead of collapsing only their stems.
      float level = f.values[i];
      float maxH = rear ? f.space * (f.full ? .36f : .62f) : min(floor - 6, limit(x) * .88f);
      float height = max(2, maxH * level * (rear ? 2 - level : 1));
      float top = floor - height, r = slot * (rear ? .29f : .235f + .125f * level);
      color((i + .5f) / 32);
      start = true;
      for (int j = 0; j < facets.length; j++) {
        float px = x - r + 2 * r * facets[j];
        point(px, top, .96f, polish[j]);
        point(px, floor, rear ? .28f : .64f, polish[j] - .12f);
      }
      // A soft cap and a tight white edge read separately at 720p.
      rect(x - r, x + r, top, top + height * .27f, .43f, 0, .62f);
      if (!rear && height > 8)
        rect(x - r, x + r, top, top + 1.25f, .93f, 0, .89f);
      rect(x - r, x + r, top - 1, top + .6f, 0, .95f, .72f);
      rect(x - r, x + r, top - 6, top, .0f, .24f, .32f);
      if (!rear) {
        float cap = floor - maxH * f.peaks[i];
        if (top - cap > 2) {
          if (level > .42f) {
            // Feather from the center of the peak in both axes.
            for (int sign = -1; sign <= 1; sign += 2) {
              start = true;
              point(x - r * 1.85f, cap, 0, 0);
              point(x, cap + 4 * sign, 0, 0);
              point(x, cap, .96f, .68f);
              point(x + r * 1.85f, cap, 0, 0);
            }
          }
          rect(x - r, x + r, cap - 1.6f, cap, 0, 1, .84f);
          rect(x - r, x + r, cap, cap + 1.6f, 1, 0, .84f);
        }
        rect(x - r, x + r, floor, floor + min(h - floor, height * .56f), .42f, 0, .12f);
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
    if (opacity == 0) return;
    start = true;
    float white = max(0, light), weight = 1 - abs(light);
    for (int i = 0; i <= count; i++) {
      float height = y[i] * amp;
      float alpha = opacity * feather[i];
      if (i == 0) {
        red = reds[i]; green = greens[i]; blue = blues[i];
        point(column[i], base - height * a + from * slope[i], alpha, light);
      } else {
        vertices[n++] = column[i] + f.left;
        vertices[n++] = base - height * a + from * slope[i] + f.top;
        vertices[n++] = (reds[i] * weight + white) * alpha;
        vertices[n++] = (greens[i] * weight + white) * alpha;
        vertices[n++] = (blues[i] * weight + white) * alpha;
        vertices[n++] = alpha;
      }
      // Premultiplied color on the transparent edge is always zero.
      vertices[n++] = column[i] + f.left;
      vertices[n++] = base - height * b + to * slope[i] + f.top;
      vertices[n++] = 0;
      vertices[n++] = 0;
      vertices[n++] = 0;
      vertices[n++] = 0;
    }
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
      band(count, base, amp, 1, 1, 0, s * 6, .32f, opacity * .33f);
      band(count, base, amp, 1, 1, 0, s * 1.32f, .58f, opacity);
    }
  }

  void spectrum() {
    float base = h - min(f.full ? 62 : 30, f.space * .28f);
    for (int i = 0; i <= 160; i++)
      y[i] =
          min(base - 8, limit(w * i / 160f) * .86f) * sample(f.values, (32 * i / 160f - .5f) / 31);
    prepareSpan(160, 0, w);
    ribbon(160, w, base, 1, .42f, false);
    bars(base, false);
    rail(base);
  }

  void mirror() {
    float axis = h - f.space * .48f;
    prepareSpan(192, 0, w);
    for (int i = 0; i <= 192; i++) {
      float u=i/192f;
      // Reuse the same cubic samples backwards for the opposing wave.
      levels[i]=sample(f.latest,u);
      float dist=(column[i]-f.center+f.left)/w;
      // Gather the reflected layers into one optical waist in full screen.
      float waist=f.full ? .045f+.955f*smooth(abs(dist)*4.2f) : 1;
      headroom[i]=min(axis * .86f, limit(column[i]) * .71f)*waist;
      falloff[i]=(.45f + .55f * (float) exp(-13 * dist * dist));
    }
    for (int layer = 0; layer < 3; layer++) {
      for (int i = 0; i <= 192; i++) {
        float u = i / 192f, x = w * u;
        float level=levels[i], opposite=levels[192-i];
        float dist = (x - f.center + f.left) / w;
        float power;
        if (layer == 0)
          power =
              (.08f + .92f * (level * .9f + opposite * .1f))
                  * (.86f + .14f * (float) sin(u * 11 - f.phase * 1.25) + .1f * f.flash);
        else if (layer == 1)
          power =
              (.05f
                      + (.42f * f.mid + .58f * f.vocal + .25f * f.voice)
                          * falloff[i])
                  * (.68f + .32f * (float) cos(dist * 24 - f.phase * 1.35 + opposite * .42f));
        else
          power =
              (.04f + (.66f * f.high + .34f * opposite) * (.56f + .22f * f.air))
                  * (.6f + .4f * (float) sin(u * 25 - f.phase * 2.8));
        y[i] = max(1.5f, headroom[i] * power) * feather[i];
      }
      float strength = 1 - layer * .18f;
      ribbon(192, w, axis, 1, strength, true);
      ribbon(192, w, axis, -min(f.full ? .90f : .66f, (h - axis) / max(1, axis * .86f)), strength * .62f, false);
    }
    rail(axis);
  }

  void echo() {
    float depth = f.space * (f.full ? .59f : .372f), sky = h - depth, t = (f.position % 95) / 95f;
    bars(sky, true);
    rail(sky);
    for (int i = -4; i <= 4; i++) {
      float x = w * (.5f + .046f * i), z = w * (.5f + .12f * i);
      color(z / w);
      start = true;
      point(x - .5f, sky, .08f, .3f);
      point(x + .5f, sky, .08f, .3f);
      point(z - .65f, h, .32f, .3f);
      point(z + .65f, h, .32f, .3f);
    }
    for (int i = 0; i < 8; i++) {
      float v = (i + t) / 8;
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
      for (int j = 0; j <= 120; j++) {
        float u = j / 120f, v = sample(f.history[i], (u - .055f) / .89f);
        y[j] = depth * (.014f + v * (.36f + .31f * d)) * smooth(min(u, 1 - u) * 9);
      }
      prepareSpan(120, left, span);
      band(120, base, 1, 1, 0, 0, 0, -.90f, a * .85f);
      ribbon(120, span, base, 1, a, false);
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
