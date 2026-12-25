package org.micro23.micropandora.tv32;

import java.util.*;

public final class StationGridTest {
  static void check(boolean ok) {
    if (!ok) throw new AssertionError();
  }

  public static void main(String[] args) {
    for (int n = 0; n <= 500; n++) {
      StationGrid g = new StationGrid(n);
      check(g.visible * g.columns <= 16);
      Set<Integer> visited = new HashSet<>();
      Queue<Integer> queue = new ArrayDeque<>();
      queue.add(n == 0 ? -2 : 0);
      while (!queue.isEmpty()) {
        int i = queue.remove();
        if (!visited.add(i)) continue;
        check(i >= -2 && i <= n);
        g.reveal(i);
        if (i >= 0 && i < n) {
          check(i / g.columns >= g.first && i / g.columns < g.first + g.visible);
          check(g.move(-2, 0, 1) == i);
          if (i % g.columns == 0) check(g.move(i, -1, 0) == i);
        }
        queue.add(g.move(i, 0, -1));
        queue.add(g.move(i, 0, 1));
        queue.add(g.move(i, -1, 0));
        queue.add(g.move(i, 1, 0));
      }
      check(visited.size() == n + 3);
      check(g.move(-2, 1, 0) == -1);
      check(g.move(-1, -1, 0) == -2);
      check(g.move(-1, 1, 0) == n);
      check(g.move(n, -1, 0) == -1);
    }
    StationGrid g = new StationGrid(21);
    check(g.hint(false, false, false).contains("Menu to pin"));
    check(g.hint(false, true, false).contains("Menu to unpin"));
    check(g.hint(false, true, true).contains("Hold to unpin"));
    check(g.hint(false, false, true).contains("Swipe"));
    check(!new StationGrid(5).hint(false, false, true).contains("Swipe"));
    check(g.hint(true, false, false).contains("Select to add"));
    check(g.hint(true, false, true).contains("Tap to add"));
    check(g.move(8, 0, 1) == 16 && g.move(15, 0, 1) == 20);
    check(g.move(18, 0, -1) == 12);
    g.reveal(20);
    check(g.first == 1);
    List<String[]> cards = new ArrayList<>();
    for (int i = 0; i < 24; i++) cards.add(new String[]{"ST:" + i});
    StationGrid fresh = new StationGrid(cards.size());
    check(fresh.resume(g, 20, "ST:22", cards, 0) == 22);
    check(fresh.first == 1);
    for (int button : new int[]{-2, -1, g.count}) {
      check(fresh.resume(g, button, "ST:22", cards, 0) == (button < 0 ? button : fresh.count));
      check(fresh.move(button < 0 ? button : fresh.count, 0, 1) == 22);
    }
    check(new StationGrid(4).resume(g, 20, "ST:removed", cards.subList(0, 4), 0) == 3);
    check(new StationGrid(0).resume(g, 20, "ST:removed", Collections.emptyList(), -1) == -1);
    g.reveal(0);
    check(g.first == 0);
    System.out.println("Station grid navigation passed for 0–500 stations");
  }
}
