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
    }
    for (int n = 0; n <= 500; n++) {
      StationGrid saved = new StationGrid(n, false);
      Set<Integer> visited = new HashSet<>();
      Queue<Integer> queue = new ArrayDeque<>();
      queue.add(-2);
      while (!queue.isEmpty()) {
        int i = queue.remove();
        if (!visited.add(i)) continue;
        check(i != -1 && i >= -2 && i <= n);
        saved.reveal(i);
        queue.add(saved.move(i, 0, -1));
        queue.add(saved.move(i, 0, 1));
        queue.add(saved.move(i, -1, 0));
        queue.add(saved.move(i, 1, 0));
      }
      check(visited.size() == n + 2);
    }
    StationGrid g = new StationGrid(21);
    check(g.move(8, 0, 1) == 16 && g.move(15, 0, 1) == 20);
    check(g.move(18, 0, -1) == 12);
    g.reveal(20);
    check(g.first == 1);
    g.reveal(0);
    check(g.first == 0);
    System.out.println("Station grid navigation passed for 0–500 stations");
  }
}
