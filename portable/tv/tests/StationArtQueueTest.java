package org.micro23.micropandora.tv32;

import org.micro23.micropandora.tv32.StationArtQueue.Request;

public final class StationArtQueueTest {
  static void check(boolean ok) {
    if (!ok) throw new AssertionError();
  }

  public static void main(String[] args) {
    StationArtQueue q = new StationArtQueue();
    q.begin();
    q.want("neighbor", "C", 208, true, false);
    q.want("first", "A", 208, true, true);
    q.want("first", "A2", 208, true, false);
    q.want("second", "B", 208, true, true);
    q.want("third", "D", 208, true, true);
    q.end();
    Request a = q.take(), b = q.take();
    check(a.url.equals("A") && b.url.equals("B") && a.disk && b.disk);
    check(q.take() == null);
    q.complete(a, false);
    q.complete(b, false);
    check(q.take() == a && !a.disk);
    check(q.take() == b && !b.disk);
    // Two slow downloads must not hold up the remaining cached art.
    Request d = q.take(), c = q.take();
    check(d.disk && d.visible && d.url.equals("D"));
    check(c.disk && !c.visible && c.url.equals("C"));
    q.complete(d, true);
    q.complete(c, false);
    q.complete(a, true);
    q.complete(b, false);
    check(q.take() == null); // No speculative downloads.
    q.begin();
    q.want("neighbor", "C", 208, true, true);
    q.end();
    check(q.take() == c && !c.disk);
    q.complete(c, true);

    // Scrolling must replace pending rows, without waiting for an old page.
    q.begin();
    for (int i = 0; i < 16; i++) q.want("card" + i, "url" + i, 208, true, true);
    q.end();
    a = q.take();
    b = q.take();
    q.begin();
    q.want("other", "new", 208, true, true);
    q.want("search", "search", 208, false, true);
    q.end();
    check(!a.visible && !b.visible);
    Request search = q.take();
    check(!search.disk && !search.saved);
    q.complete(search, true);
    q.complete(a, false);
    q.complete(b, false);
    Request next = q.take();
    check(next.disk && next.url.equals("new"));
    check(q.take() == null);
    q.complete(next, false);
    q.begin();
    q.want("other", "rotated", 208, true, true);
    q.end();
    next = q.take();
    check(next.url.equals("rotated"));
    q.complete(next, true);
    check(q.take() == null);
    // A live search can immediately reuse a thumbnail from disk. Even a
    // visible miss must stay local until that station is saved or selected.
    q.begin();
    q.want("radio", "logo", 208, true, true, false);
    q.end();
    Request logo = q.take();
    check(logo.disk && logo.visible);
    q.complete(logo, false);
    check(q.take() == null);
    q.begin();
    q.want("radio", "logo", 208, true, true, false);
    q.end();
    check(q.take() == null);
    q.begin();
    q.want("radio", "logo", 208, true, true, true);
    q.end();
    check(q.take() == logo && !logo.disk);
    q.complete(logo, true);
    check(q.take() == null);
    System.out.println("Station art disk priority, request bounds, scrolling and reuse passed");
  }
}
