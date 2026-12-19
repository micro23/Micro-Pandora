package org.micro23.micropandora.tv32;

/** Center each row independently. Navigation follows the nearest card in the next row. */
final class StationGrid {
  final int count, columns, rows, visible;
  final boolean showAdd;
  int first, remembered;

  StationGrid(int count) { this(count, true); }

  StationGrid(int count, boolean showAdd) {
    this.showAdd = showAdd;
    this.count = count;
    columns = count <= 5 ? Math.max(1, count) : Math.min(8, (count + 1) / 2);
    rows = (count + columns - 1) / columns;
    visible = Math.min(2, rows);
  }

  int length(int row) {
    return Math.min(columns, count - row * columns);
  }

  void reveal(int index) {
    if (index < 0 || index >= count) return;
    remembered = index;
    int row = index / columns;
    first = Math.max(row - visible + 1, Math.min(first, row));
  }

  // Search, Add and Settings use the same indices as the compact drawer.
  int move(int index, int dx, int dy) {
    if (index < 0 || index == count) {
      if (dy > 0 && count > 0) return remembered;
      if (dx > 0) return index == -2 && showAdd ? -1 : count;
      if (dx < 0) return index == count && showAdd ? -1 : -2;
      return index == -1 && !showAdd ? -2 : index;
    }
    int row = index / columns, col = index % columns;
    if (dx != 0) return col + dx < 0 || col + dx >= length(row) ? index : index + dx;
    int next = row + dy;
    if (next < 0) {
      if (!showAdd) return col * 2 < columns ? -2 : count;
      return col * 3 < columns ? -2 : col * 3 < 2 * columns ? -1 : count;
    }
    if (next >= rows) return index;
    int target = Math.round(col + (length(next) - length(row)) * .5f);
    return next * columns + Math.max(0, Math.min(length(next) - 1, target));
  }
}
