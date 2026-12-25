package org.micro23.micropandora.tv32;

public final class MurmurationTest {
  private static void check(boolean ok) {
    if (!ok) throw new AssertionError();
  }

  static long pose(Murmuration m, int n) {
    long hash = 17;
    for (int i = 0; i < n; i++) {
      Murmuration.Bird b = m.birds[i];
      check(b.x > .03 && b.x < .97 && b.y > .03 && b.y < .97);
      check(Float.isFinite(b.heading) && b.frame >= 0 && b.frame <= 16);
      check(b.pose >= 0 && b.pose <= 3 && b.alpha > 0 && b.alpha <= 255);
      hash = hash * 31 + Double.doubleToLongBits(b.x);
      hash = hash * 31 + Double.doubleToLongBits(b.y);
      hash = hash * 31 + Float.floatToIntBits(b.heading);
      hash = hash * 31 + b.frame;
    }
    return hash;
  }

  // Compare identical elapsed times and seeds. Each control must change
  // the motion independently of the flock's idle circulation.
  static long sample(double bass, double mid, double air, double kick) {
    Murmuration m = new Murmuration();
    return pose(m, m.advance(956, 452, 60, 30, 540, bass, mid, air, .3, kick, 1, 0));
  }

  public static void main(String[] args) {
    Murmuration m = new Murmuration();
    check(Murmuration.wingspan(580, 73) == 4);
    check(Murmuration.wingspan(956, 452) <= 13);
    int n = m.advance(580, 73, 0, 0, 0, 0, 0, 0, 1, 0, 1, 0);
    check(n == 400);
    for (int k = 0; k < 1800; k++) {
      double t = k / 30.0, age = (k % 20) / 20.;
      n = m.advance(956, 452, t, t * .73, t * 32, 1, 1, 1, age, 1, .7, .8);
      check(n == 560);
      long frame = pose(m, n);
      m.advance(956, 452, t, t * .73, t * 32, 1, 1, 1, age, 1, .7, .8);
      check(frame == pose(m, n));
    }
    long quiet = sample(0, 0, 0, 0);
    check(quiet == sample(0, 0, 0, 0));
    check(quiet != sample(1, 0, 0, 0));
    check(quiet != sample(0, 1, 0, 0));
    check(quiet != sample(0, 0, 1, 0));
    check(quiet != sample(0, 0, 0, 1));
    System.out.println("400 to 560 starlings, on-stage bounds, atlas frames and pause passed");
  }
}
