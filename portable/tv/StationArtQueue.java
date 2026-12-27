package org.micro23.micropandora.tv32;

import java.util.ArrayList;

/** UI-thread demand for the current viewport. Never queue a scroll history in the executor. */
final class StationArtQueue {
  static final int PER_LANE = 2;

  static final class Request {
    final String key, url;
    final int edge;
    final boolean saved;
    boolean disk, running, wanted, visible, networkAllowed;

    Request(String key, String url, int edge, boolean saved) {
      this.key = key;
      this.url = url;
      this.edge = edge;
      disk = this.saved = saved;
    }
  }

  private final ArrayList<Request> requests = new ArrayList<>();
  private int local, network;

  void begin() {
    for (int i = 0; i < requests.size(); i++) {
      Request r = requests.get(i);
      r.wanted = r.visible = r.networkAllowed = false;
    }
  }

  void want(String key, String url, int edge, boolean saved, boolean visible) {
    want(key, url, edge, saved, visible, true);
  }

  void want(String key, String url, int edge, boolean saved, boolean visible, boolean networkAllowed) {
    for (int i = 0; i < requests.size(); i++) {
      Request r = requests.get(i);
      if (!r.key.equals(key)) continue;
      // A refreshed URL can still use the same bytes. If an old URL
      // fails, retry using the refreshed one on the next frame.
      if (!r.wanted && !r.running && !r.url.equals(url)) {
        requests.remove(i);
        break;
      }
      r.wanted = true;
      r.visible |= visible;
      r.networkAllowed |= networkAllowed;
      return;
    }
    Request r = new Request(key, url, edge, saved);
    r.wanted = true;
    r.visible = visible;
    r.networkAllowed = networkAllowed;
    requests.add(r);
  }

  void end() {
    for (int i = requests.size() - 1; i >= 0; i--) {
      Request r = requests.get(i);
      if (!r.running && !r.wanted) requests.remove(i);
    }
  }

  Request take() {
    Request next = null;
    for (int i = 0; i < requests.size(); i++) {
      Request r = requests.get(i);
      if (r.running || !r.wanted) continue;
      if (r.disk ? local >= PER_LANE : (network >= PER_LANE || !r.visible || !r.networkAllowed)) continue;
      next = r;
      if (r.visible) break;
    }
    if (next != null) {
      if (next.disk) local++;
      else network++;
      next.running = true;
    }
    return next;
  }

  void complete(Request r, boolean success) {
    if (r.disk) local--;
    else network--;
    r.running = false;
    // A missed neighbor stays dormant until it becomes visible. Only a
    // visible miss can start networking, and disk hits can always pass it.
    if (!success && r.disk && r.wanted) r.disk = false;
    else requests.remove(r);
  }
}
