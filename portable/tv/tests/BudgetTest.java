package org.micro23.micropandora.tv32;

public final class BudgetTest {
  static void check(boolean ok) {
    if (!ok) throw new AssertionError();
  }

  public static void main(String[] args) {
    RenderBudget b = new RenderBudget();
    for (int t = 0; t < 6000; t += 33) check(b.width(1, false, true, t) == 640);
    for (int t = 6000; t < 12000; t += 150) check(b.width(1, false, false, t) == 640);
    for (int t = 12000; t < 13500; t += 100) check(b.width(1, false, true, t) == 640);
    for (int t = 13500; t < 19000; t += 90) b.width(1, false, true, t);
    check(b.width(1, false, true, 19000) == 384);
    check(b.width(1, true, true, 19010) == 640);
    check(b.width(4, true, true, 19020) == 448);
    check(b.width(4, false, true, 19030) == 640);
    check(b.width(6, false, true, 19040) == 960);
    System.out.println("Render pacing thresholds and isolated effect sizes passed");
  }
}
