package org.micro23.micropandora.tv32;

import java.util.*;

public final class StationGridTest {
  static void check(boolean ok) {
    if (!ok) throw new AssertionError();
  }

  static void liveRadio() {
    check(StationGrid.radio("FM:wpdh"));
    check(!StationGrid.inLibrary("FM:wpdh", false, false, false));
    check(StationGrid.inLibrary("ST:1", false, false, false));
    check(StationGrid.inLibrary("FM:wpdh", true, false, false));
    check(StationGrid.inLibrary("FM:wpdh", false, true, false));
    check(StationGrid.inLibrary("FM:wpdh", false, false, true));
    check(!StationGrid.radio("ST:wpdh"));
    check(!StationGrid.radio("SF:wpdh"));
    check(!new StationGrid.Filter("", true).pending);
    StationGrid.Filter personal = new StationGrid.Filter("Hudson", false);
    check(!personal.pending);
    check(personal.matches("personal", "Hudson Blues", ""));
    check(!personal.matches("ST:1", "Blues", "Hudson"));

    StationGrid.Filter lookup = new StationGrid.Filter("HUdson valley", true);
    check(lookup.pending);
    check(lookup.matches("FM:wrrv", "92.7 WRRV", "Hudson Valley, NY"));
    check(lookup.matches("ST:1", "Valley of the Hudson", ""));
    check(!lookup.matches("ST:2", "Valley", ""));
    lookup.radio.put("FM:wpdh", new String[]{"FM:wpdh", "101.5 WPDH"});
    lookup.radio.put("FM:wrrv", new String[]{"FM:wrrv", "92.7 WRRV"});
    lookup.radio.put("FM:wdst", new String[]{"FM:wdst", "Radio Woodstock"});
    check(lookup.matches("FM:wrrv", "My station", "New York"));
    List<String[]> merged = new ArrayList<>();
    merged.add(new String[]{"FM:wrrv", "My station"});
    merged.add(new String[]{"ST:1", "Hudson Valley Radio"});
    lookup.appendTo(merged);
    lookup.appendTo(merged);
    check(merged.size() == 4);
    check(merged.get(0)[1].equals("My station"));
    check(merged.get(1)[0].equals("ST:1"));
    check(merged.get(2)[0].equals("FM:wpdh"));
    check(merged.get(3)[0].equals("FM:wdst"));
    // Saving an unsaved match moves it into the underlying library, while
    // its filtered position and the user's renamed copy remain stable.
    merged.add(0, new String[]{"FM:wdst", "My Woodstock"});
    merged.remove(4);
    lookup.appendTo(merged);
    check(merged.size() == 4 && merged.get(3)[1].equals("My Woodstock"));
    merged.remove(3);
    lookup.appendTo(merged);
    check(merged.get(3)[1].equals("Radio Woodstock"));
    check(StationGrid.label("local", true).equals("Saved"));
    check(StationGrid.label("local", false).equals("Local"));
    check(StationGrid.label("national", false).equals("National"));
    check(StationGrid.label("unknown", false).equals("Live"));
    check(StationGrid.returnToSearch(true, false, false, 0));
    check(StationGrid.returnToSearch(false, true, true, 1));
    check(!StationGrid.returnToSearch(false, true, true, 2));
    check(!StationGrid.returnToSearch(false, false, false, 0));
    StationGrid grid = new StationGrid(merged.size());
    check(grid.hint(true, false, false, true).contains("Menu to pin"));
    check(grid.hint(true, false, false, true).contains("Select to add"));
    check(grid.hint(false, false, false, true).contains("Select to play"));
    check(grid.hint(true, true, true, true).contains("Hold to unpin"));
  }

  static void filters() {
    List<String> ids = new ArrayList<>();
    check(!StationGrid.remember(ids, "SF:seed"));
    check(!StationGrid.remember(ids, ""));
    for (int i = 0; i < 50; i++) check(StationGrid.remember(ids, "ST:" + i));
    check(ids.size() == StationGrid.RECENT_LIMIT && !ids.contains("ST:29"));
    check(StationGrid.remember(ids, "ST:30") && ids.get(0).equals("ST:30"));
    check(!StationGrid.remember(ids, "ST:30"));
    check(StationGrid.remember(ids, "FM:wpdh") && ids.size() == 20);
    check(StationGrid.Section.count(true) == 3 && StationGrid.Section.count(false) == 5);
    check(StationGrid.Section.RECENT.includes("FM:wpdh", false, ids, null));
    check(!StationGrid.Section.RECENT.includes("FM:wrrv", true, ids, null));
    check(StationGrid.Section.PINNED.includes("FM:wrrv", true, ids, null));
    check(!StationGrid.Section.PINNED.includes("FM:wpdh", false, ids, null));
    StationGrid.Filter local = new StationGrid.Filter("local", true);
    check(!StationGrid.Section.LOCAL.includes("ST:1", false, ids, local));
    local.radio.put("FM:wpdh", new String[]{"FM:wpdh", "WPDH"});
    check(StationGrid.Section.LOCAL.includes("FM:wpdh", false, ids, local));
    StationGrid.Filter paging = new StationGrid.Filter("rock", true);
    check(paging.limit == 30 && !paging.advance(29, 30));
    paging.complete(30);
    check(paging.more && !paging.advance(-1, 30) && !paging.advance(30, 30) && !paging.advance(20, 30));
    check(paging.advance(22, 30) && paging.limit == 60 && !paging.advance(28, 30));
    paging.complete(60);
    check(paging.advance(58, 60) && paging.limit == 90);
    paging.complete(64);
    check(!paging.more && !paging.advance(63, 64));
    List<String[]> page = new ArrayList<>();
    for (int i = 0; i < 30; i++) page.add(new String[]{"FM:" + i});
    StationGrid first = new StationGrid(page.size());
    first.reveal(29);
    for (int i = 30; i < 60; i++) page.add(new String[]{"FM:" + i});
    StationGrid next = new StationGrid(page.size());
    check(next.resume(first, 29, "FM:29", page, 0) == 29 && next.first == first.first);
  }

  public static void main(String[] args) {
    filters();
    liveRadio();
    for (int n = 0; n <= 500; n++) {
      StationGrid g = new StationGrid(n);
      check(g.focusSections(-2, true, false, false));
      check(g.focusSections(n, true, false, false));
      check(g.focusSections(0, false, true, false) == (n > 0));
      check(!g.focusSections(-1, true, false, true));
      check(!g.focusSections(g.columns, false, true, false));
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
