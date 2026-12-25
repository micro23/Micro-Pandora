package org.micro23.micropandora.tv32;

import static java.lang.Math.*;

import android.graphics.*;

/** Starling.js flight paths sampled against the playback clock. */
final class Flight {
  static final double TAU = PI * 2;
  final Bird[] birds = new Bird[260];
  final Rect src = new Rect();
  final RectF dst = new RectF();
  final Paint paint = new Paint(7);
  final ColorFilter[] tint = new ColorFilter[TINT_SAMPLES];
  AlbumPalette colors;
  // Two GPU point batches behind the flock, stationary in stage coordinates.
  private final Paint stars = new Paint(Paint.ANTI_ALIAS_FLAG);
  private final float[] sky = new float[240];
  private float skyW, skyH;

  private void night(Canvas c, float left, float top, float w, float h, float air) {
    if (skyW != w || skyH != h) {
      skyW = w; skyH = h;
      int seed = 37103;
      for (int i = 0; i < sky.length; i++) {
        seed = seed * 1664525 + 1013904223;
        sky[i] = ((seed >>> 8) / 16777216f) * ((i & 1) == 0 ? w : h);
      }
    }
    c.save();
    c.translate(left, top);
    stars.setColor(0xffc6ebff);
    stars.setAlpha(56);
    stars.setStrokeWidth(.8f);
    c.drawPoints(sky, 0, 192, stars);
    stars.setAlpha(106 + (int)(65 * air));
    stars.setStrokeWidth(1.25f);
    c.drawPoints(sky, 192, 48, stars);
    c.restore();
  }
  private static final int TINT_SAMPLES=64;
  long seed = 37103;

  double rand() {
    seed = (seed * 1664525 + 1013904223) & 0xffffffffL;
    return seed / 4294967296.;
  }

  class Bird {
    int slot, pose;
    boolean leader, close;
    double depth, lane, offset, roll, bank, wing, span;
    final double speed, phaseSin, phaseCos, bankSin, bankCos;

    Bird(int i) {
      slot = i;
      leader = i < 5;
      close = i == 1 || i == 3;
      depth = leader ? .985 + .015 * rand() : rand();
      lane =
          leader
              ? new double[] {.042, .306, .387, .436, .664}[i]
              : (.11 + i * .61803398875 + rand() * .029) % 1;
      pose = leader ? new int[] {3, 1, 2, 0, 3}[i] : i % 4;
      offset = rand() + rand() + rand() - 1.5;
      roll = TAU * rand();
      bank = rand() < .5 ? -1 : 1;
      wing = TAU * rand();
      speed = .76 + .23 * depth;
      phaseSin = sin(roll); phaseCos = cos(roll);
      bankSin = sin(roll * .42 + bank * .4); bankCos = cos(roll * .42 + bank * .4);
      span = leader ? 3.6 + 1.05 * rand() : (.59 + 1.40 * pow(depth, 5)) * (.78 + .43 * rand());
    }
  }

  Flight() {
    for (int i = 0; i < birds.length; i++) birds[i] = new Bird(i);
    java.util.Arrays.sort(
        birds,
        (a, b) -> Double.compare(a.depth + (a.leader ? 1 : 0), b.depth + (b.leader ? 1 : 0)));
  }

  double front(double x, double age, double power) {
    if (power <= 0 || age >= 1) return 0;
    double d = (abs(x - .5) - age * .58) / .13;
    return power * (1 - age) * exp(-d * d);
  }

  void draw(
      Canvas c, Bitmap atlas, float left, float top, float w, float h, Envelope e, AlbumPalette palette) {
    if (atlas == null) return;
    if (colors != palette) {
      colors = palette;
      // Mirrored space-based colors keep the flock cohesive in both directions.
      java.util.Map<Integer,ColorFilter> filters=new java.util.HashMap<>();
      for (int i=0;i<tint.length;i++) {
        int argb=palette.luminous((i+.5f)/tint.length);
        if(!filters.containsKey(argb)) filters.put(argb,new PorterDuffColorFilter(argb,PorterDuff.Mode.SRC_IN));
        tint[i]=filters.get(argb);
      }
    }
    c.save();
    c.clipRect(left, top, left + w, top + h);
    if (h >= 180) night(c, left, top, w, h, e.air);
    double t = e.time, bend = e.mid, scale = min(h * .045, min(w * .012, 9.5));
    double liftSin=sin(t*.43), liftCos=cos(t*.43);
    double driftSin=sin(t*.9), driftCos=cos(t*.9);
    double rollSin=sin(t*.28), rollCos=cos(t*.28);
    double glideSin=sin(t*.64), glideCos=cos(t*.64);
    for (Bird b : birds) {
      double speed = b.speed,
          u = (b.lane + e.flight * speed) % 1,
          du = speed * (.08 + .04 * e.bass);
      double curl = 2 * TAU * u - .16 * t + .5 + b.offset * .26, rate = 2 * TAU * du - .16;
      double curlSin=sin(curl), curlCos=cos(curl);
      double reach = (.078 + .08 * bend + .012 * liftSin) * (b.leader ? .61 : 1);
      double edge = min(1, 10 * min(u, 1 - u)), gate = edge * edge * (3 - 2 * edge);
      double gateRate = 60 * edge * (1 - edge) * (u < .5 ? du : -du);
      double fx = -.085 + 1.17 * (u + gate * reach * curlSin), sweep = TAU * u - t * .34 - .80;
      double twist = sin(sweep + 1.1), turn = .097 + .155 * bend;
      double spread = max(front(fx, e.age, e.wave), .65 * front(fx, e.oldAge, e.oldWave));
      double crossing = (u - .49) / .15,
          lift = b.leader ? 0 : (.045 + .075 * bend) * exp(-crossing * crossing);
      double y =
          .51
              + .132 * sin(sweep)
              - turn * curlCos
              + b.bank * (.05 * twist + .036 * e.bass + .21 * spread)
              + (b.slot == 1 ? .28 : b.slot == 3 ? -.115 : 0)
              - lift
              + b.offset * (.059 + .063 * abs(twist))
              + .022 * (driftSin * b.phaseCos + driftCos * b.phaseSin)
              + (b.depth - .48) * .091 * (curlSin * .79608379855 + curlCos * .60518640574)
              + (b.leader
                  ? (b.close ? .12 : .074) * b.bank
                  : .034 * (rollCos * b.phaseSin + rollSin * b.phaseCos) + b.bank * .021);
      double shear = b.leader ? 0 : .2, x = fx + (.5 - y) * shear;
      if (x <= 0 || x >= 1) continue;
      // The motion derivative and wing pose are unnecessary outside the clip.
      if (y < -.32 || y > 1.32) continue;
      double dx =
          1.17
              * (du
                  + gate * reach * curlCos * rate
                  + (reach * gateRate + gate * .00516 * liftCos) * curlSin);
      double dy =
          (.132 * cos(sweep) + b.bank * .05 * cos(sweep + 1.1)) * (TAU * du - .34)
              + turn * curlSin * rate
              + 2 * crossing * lift * du / .15;
      double angle =
          atan2(h * dy * (b.leader ? .29 : 1), w * (dx - shear * dy)) + b.bank * .65 * spread;
      double flap = sin(e.wing + b.wing + .48 * sin(sweep + b.roll)),
          bank = curlSin * b.bankCos + curlCos * b.bankSin;
      double size =
          scale
              * b.span
              * (.98 + .16 * bank)
              * (b.close ? (b.slot == 3 ? 1.11 : 1.24) : b.slot == 2 ? .76 : 1);
      double glide =
          b.leader
              ? min(1, max(0, max((.47 - y) / .22, 1.8 * cos(t * .7 + b.roll) + .35)))
              : max(0, glideCos * b.phaseCos - glideSin * b.phaseSin);
      int frame = (int) round(8 * (1 + flap) * (1 - (b.leader ? .73 : .59) * glide));
      float radius = (float) (size * (b.leader ? 1.38 : 1.60));
      if (y*h < -radius*1.42 || y*h > h + radius*1.42) continue;
      int alpha = (int) (255 * min(1, 21 * min(x, 1 - x)) * (.40 + .59 * b.depth));
      c.save();
      c.translate(left + (float) x * w, top + (float) y * h);
      c.rotate((float) toDegrees(angle));
      dst.set(-radius, -radius, radius, radius);
      paint.setColorFilter(tint[Math.min(tint.length-1,(int)(x*tint.length))]);
      if (b.leader || size > 7) {
        src.set(frame * 96, (b.pose + 4) * 96, (frame + 1) * 96, (b.pose + 5) * 96);
        paint.setAlpha(alpha / 2);
        c.drawBitmap(atlas, src, dst, paint);
      }
      src.set(frame * 96, b.pose * 96, (frame + 1) * 96, (b.pose + 1) * 96);
      paint.setAlpha(alpha);
      c.drawBitmap(atlas, src, dst, paint);
      c.restore();
    }
    c.restore();
  }
}
