package org.micro23.micropandora.tv32;

import static java.lang.Math.*;

/** The shared Starling.js flow field projected onto a 960 x 540 TV stage. */
final class Murmuration {
  static final class Bird {
    double seed, radius, depth, feather, glideSin, glideCos;
    double x, y, vx, vy, last = -1;
    float heading;
    boolean left;
    int alpha, pose, frame;
  }

  final Bird[] birds = new Bird[560];
  private long state = 37103;

  private double random() {
    state = (state * 1664525 + 1013904223) & 0xffffffffL;
    return state / 4294967296.;
  }

  Murmuration() {
    for (int i = 0; i < birds.length; i++) {
      Bird b = birds[i] = new Bird();
      b.seed = 2 * PI * ((i * .61803398875 + .025 * random()) % 1);
      b.radius = sqrt(random());
      b.depth = 2 * random() - 1;
      b.feather = 2 * PI * random();
      double glide = 2 * PI * random();
      b.glideSin = sin(glide);
      b.glideCos = cos(glide);
    }
  }

  static float wingspan(float w, float h) {
    return max(4, min(w * .0135f, h * .046f));
  }

  private static double front(double u, double age, double power) {
    if (power <= 0 || age >= 1) return 0;
    double d = (abs(u) - age * 1.09) / .29;
    return power * (1 - age) * exp(-d * d);
  }

  private static double bankLimit(double value) {
    double d = abs(value - .5) - .33;
    if (d <= 0) return value;
    double edge = .33 + .14 * d / (.14 + d);
    return value < .5 ? .5 - edge : .5 + edge;
  }

  int advance(float w, float h, double t, double travel, double wing, double bass, double bend,
              double air, double age, double wave, double oldAge, double oldWave) {
    int count = min(birds.length, max(400, 40 * round(w / 68)));
    double lift = .115 + .082 * bend + .016 * sin(.71 * t);
    double sweep = .61 * t + .48 * sin(.86 * t);
    double bank = .84 * cos(.52 * t), cb = cos(bank), sb = sin(bank);
    double span = .355 + .033 * bass + .024 * cos(.81 * t);
    double spread = .160 + .045 * bass;
    double cx = .5 + .044 * sin(.73 * t), cy = .5 + .047 * cos(.76 * t);
    double drift = .21 * sin(.41 * t);
    // Angle addition shares the per-frame oscillators across the flock.
    double rollSin = sin(.43 * t), rollCos = cos(.43 * t);
    double turnSin = sin(.36 * t), turnCos = cos(.36 * t);
    double swaySin = sin(1.9 * t), swayCos = cos(1.9 * t);
    double flapSin = sin(2.1 * t), flapCos = cos(2.1 * t);
    double glideSin = sin(1.54 * t), glideCos = cos(1.54 * t);
    for (int i = 0; i < count; i++) {
      Bird b = birds[i];
      // A common circulation plus depth shear keeps the flock together
      // without pairwise neighbor scans or allocating objects while playing.
      double a = b.seed + travel * (1 + .12 * b.depth) + drift * b.radius;
      double u = b.radius * cos(a), v = b.radius * sin(a);
      double cross = v * cb + b.depth * sb;
      double fold = u * (2.55 + .82 * bend) - sweep + .55 * cross;
      double sf = sin(fold), cf = cos(fold);
      double s2 = 2 * sf * cf, c2 = cf * cf - sf * sf;
      double pulse = max(front(u, age, wave), .65 * front(u, oldAge, oldWave));
      double x = cx + span * u + .055 * cross * sf + .034 * (s2 * rollCos + c2 * rollSin) + .016 * b.depth;
      double y = cy + lift * sf + cross * (spread + .047 * cf + .128 * pulse)
          + .042 * (c2 * turnCos - s2 * turnSin) + .038 * b.depth
          + .012 * (b.glideSin * swayCos + b.glideCos * swaySin);
      x = bankLimit(x);
      y = bankLimit(y);
      if (b.last != t) {
        // A track change or return from another mode starts with the local
        // flow direction. Repainting a paused frame never rotates a bird.
        if (b.last < 0 || t < b.last || t - b.last > .3) {
          b.vx = -.006 * v;
          b.vy = .003 * u - .009 * v * cf;
        } else {
          b.vx += .26 * (x - b.x - b.vx);
          b.vy += .26 * (y - b.y - b.vy);
        }
        b.x = x;
        b.y = y;
        b.last = t;
      }
      b.heading = (float) toDegrees(atan2(b.vy * h, b.vx * w));
      b.left = b.vx < 0;
      double flap = sin(wing + b.feather + .8 * (b.glideSin * flapCos + b.glideCos * flapSin));
      double glide = max(0, b.glideCos * glideCos - b.glideSin * glideSin) * (.65 - .36 * air);
      b.frame = (int) round(8 * (1 + flap * (1 - glide)));
      b.pose = (int) round(1.5 + 1.45 * sin(fold + .57 * b.depth));
      b.alpha = (int) (255 * min(1, .76 + .16 * cf + .21 * pulse + .09 * air));
    }
    return count;
  }
}
