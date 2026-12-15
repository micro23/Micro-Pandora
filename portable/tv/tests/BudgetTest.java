package org.micro23.micropandora.tv32;

public final class BudgetTest {
  static void check(boolean ok) {
    if (!ok) throw new AssertionError();
  }

  public static void main(String[] args) {
    RenderBudget b = new RenderBudget();
    for (int t = 0; t < 6000; t += 33) check(b.width(1, false, true, t) == 1920);
    for (int t = 6000; t < 12000; t += 150) check(b.width(1, false, false, t) == 1920);
    for (int t = 12000; t < 13500; t += 100) check(b.width(1, false, true, t) == 1920);
    for (int t = 13500; t < 19000; t += 90) b.width(1, false, true, t);
    check(b.width(1, false, true, 19000) == 1440);
    check(b.width(1, true, true, 19010) == 1920);
    check(b.width(4, true, true, 19020) == 1920);
    check(b.width(4, false, true, 19030) == 1920);
    check(b.width(6, false, true, 19040) == 1920);
    for (int mode = 0; mode < 8; mode++) {
      RenderBudget slow = new RenderBudget();
      for (int t = 0; t < 10000; t += 100) slow.width(mode, true, true, t);
      int width = slow.width(mode, true, true, 10000);
      if (mode == 7 || mode == 3) check(width == 0);
      else check(width == (mode == 2 || mode == 5 ? 1024 : 1440));
    }
    System.out.println("Render pacing thresholds and isolated effect sizes passed");
  }
}
