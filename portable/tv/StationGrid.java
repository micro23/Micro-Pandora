package org.micro23.micropandora.tv32;

import java.util.*;

/** Center each row independently. Navigation follows the nearest card in the next row. */
final class StationGrid {
  enum Section {
    ALL("All", ""), PINNED("Pinned", ""), RECENT("Recent", ""),
    LOCAL("Local", "local"), NATIONAL("Nationwide", "nationwide");
    final String title, query;
    Section(String title, String query) { this.title = title; this.query = query; }
    static int count(boolean personal) { return personal ? 3 : 5; }
    boolean includes(String id, boolean pinned, List<String> recent, Filter lookup) {
      if (this == PINNED) return pinned;
      if (this == RECENT) return recent.contains(id);
      // A Pandora title or local alias containing “Local” must not change
      // the geographic scope defined by the radio directory.
      return this == ALL || lookup != null && lookup.radio.containsKey(id);
    }
  }

  static final int RECENT_LIMIT = 20;
  static boolean remember(List<String> recent, String id) {
    if (id.isEmpty() || id.startsWith("SF:") || (!recent.isEmpty() && id.equals(recent.get(0)))) return false;
    recent.remove(id);
    recent.add(0, id);
    if (recent.size() > RECENT_LIMIT) recent.remove(recent.size()-1);
    return true;
  }
  final int count, columns, rows, visible;
  int first, remembered;

  static final int PLAYLIST_ROWS = 12;
  final boolean playlist;

  StationGrid(int count) { this(count, false); }

  StationGrid(int count, boolean playlist) {
    this.playlist = playlist;
    this.count = count;
    columns = playlist ? 1 : count <= 5 ? Math.max(1, count) : Math.min(8, (count + 1) / 2);
    rows = (count + columns - 1) / columns;
    visible = Math.min(playlist ? PLAYLIST_ROWS : 2, rows);
  }

  int length(int row) {
    return Math.min(columns, count - row * columns);
  }

  static boolean radio(String id) {
    return id.startsWith("FM:");
  }

  // Before explicit saves, tuning alone wrote a row. Leave those rows
  // recoverable in Manage, search and Recent without filling My Stations.
  static boolean inLibrary(String id, boolean pinned, boolean added, boolean renamed) {
    return !radio(id) || pinned || added || renamed;
  }

  static String label(String scope, boolean saved) {
    if (saved) return "Saved";
    if ("local".equals(scope)) return "Local";
    if ("national".equals(scope)) return "National";
    return "Live";
  }

  static boolean returnToSearch(boolean results, boolean filtered, boolean side, int zone) {
    return (results || filtered) && (!side || zone != 2);
  }

  boolean focusSections(int index, boolean down, boolean up, boolean results) {
    if (results) return false;
    return down && (index < 0 || index == count) || up && index >= 0 && index < Math.min(count, columns);
  }

  // Results arrive independently from library refreshes. Keep the catalog order,
  // but prefer the saved copy (including a local rename) when IDs overlap.
  static final class Filter {
    static final int PAGE = 30;
    final String query;
    final String[] words;
    final Map<String, String[]> radio = new LinkedHashMap<>();
    private final List<String> order = new ArrayList<>();
    boolean pending, more;
    int limit = PAGE;

    Filter(String query, boolean includeRadio) {
      this.query = query;
      words = query.toLowerCase(Locale.ROOT).split(" +");
      pending = includeRadio && !query.isEmpty();
    }

    void complete(int found) {
      pending = false;
      more = found >= limit && limit < 10000;
    }

    boolean advance(int index, int count) {
      if (pending || !more || index < 0 || index >= count || index < count - 8) return false;
      pending = true;
      limit = Math.min(10000, limit + PAGE);
      return true;
    }

    boolean matches(String id, String name, String location) {
      if (query.isEmpty() || radio.containsKey(id)) return true;
      String normalized = (radio(id) ? name + " " + location : name).toLowerCase(Locale.ROOT);
      for (String word : words) if (!normalized.contains(word)) return false;
      return true;
    }

    void appendTo(List<String[]> entries) {
      if (radio.isEmpty()) return;
      Map<String, String[]> byId = new LinkedHashMap<>();
      for (String[] row : entries) byId.put(row[0], row);
      for (String[] row : radio.values()) byId.putIfAbsent(row[0], row);
      // Pinning a directory result saves it. Keep its position for Back
      // instead of moving it to the top while the filter is still active.
      entries.clear();
      for (String id : order) {
        String[] row = byId.remove(id);
        if (row != null) entries.add(row);
      }
      entries.addAll(byId.values());
      order.clear();
      for (String[] row : entries) order.add(row[0]);
    }
  }

  String hint(boolean results, boolean pinned, boolean touch) {
    return hint(results, pinned, touch, false);
  }

  String hint(boolean results, boolean pinned, boolean touch, boolean live) {
    if (results && !live) return touch ? "Tap to add" : "Select to add";
    String action = pinned ? "unpin" : "pin";
    if (touch) return (results ? "Tap to add" : "Tap to play") + "   ·   Hold to " + action + (rows > visible ? "   ·   Swipe to scroll" : "");
    return (results ? "Select to add" : "Select to play") + "   ·   Menu to " + action;
  }

  void reveal(int index) {
    if (index < 0 || index >= count) return;
    remembered = index;
    int row = index / columns;
    first = Math.max(row - visible + 1, Math.min(first, row));
  }

  // Keep the focused station (or the card reached by Down from a button)
  // under the remote when a live refresh inserts, removes or reorders rows.
  int resume(StationGrid previous, int focus, String key, java.util.List<String[]> cards, int fallback) {
    int index = Math.min(count - 1, focus >= 0 && focus < previous.count ? focus : previous.remembered);
    for (int i = 0; i < count; i++) {
      if (cards.get(i)[0].equals(key)) {
        index = i;
        break;
      }
    }
    first = Math.min(previous.first, rows - visible);
    reveal(index);
    if (focus < 0) return focus;
    if (focus == previous.count) return count;
    return index < 0 ? fallback : index;
  }

  // Search, Add and Settings use the same indices as the compact drawer.
  int move(int index, int dx, int dy) {
    if (index < 0 || index == count) {
      if (dy > 0 && count > 0) return remembered;
      if (dx > 0) return index == -2 ? -1 : count;
      if (dx < 0) return index == count ? -1 : -2;
      return index;
    }
    int row = index / columns, col = index % columns;
    if (dx != 0) return col + dx < 0 || col + dx >= length(row) ? index : index + dx;
    int next = row + dy;
    if (next < 0) {
      return col * 3 < columns ? -2 : col * 3 < 2 * columns ? -1 : count;
    }
    if (next >= rows) return index;
    int target = Math.round(col + (length(next) - length(row)) * .5f);
    return next * columns + Math.max(0, Math.min(length(next) - 1, target));
  }
}
