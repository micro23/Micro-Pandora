package org.micro23.micropandora.tv32;

import java.util.ArrayList;
import java.util.List;
import java.text.BreakIterator;
import java.util.Locale;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

import static java.lang.Math.*;

/** Same phrase cadence as LyricPhrases.js, using the receiver's actual font measurements. */
final class LyricPages {
  interface Measure { float width(String text); }
  static final class Page {
    final int start;
    int end;
    String text, display, preview;
    Page(int start, int end, String text, String display) {
      this.start = start;
      this.end = end;
      this.text = text;
      this.display = display;
    }
  }

  private static final Pattern GAP = Pattern.compile("\\s+");
  private static final String BREATH = ",.!?;:，。！？、";
  final List<Page> pages = new ArrayList<>();
  private final float width;
  private final Measure lead, small;
  int maxRows = 1, maxPreview = 1;
  private Page previous;

  LyricPages(float width, Measure lead, Measure small) {
    this.width = width;
    this.lead = lead;
    this.small = small;
  }

  private int divide(String text) {
    int best = -1;
    float cost = Float.MAX_VALUE;
    Matcher spaces = GAP.matcher(text);
    while (spaces.find()) {
      int at = spaces.start();
      float fraction = at / (float) text.length();
      float score = abs(fraction-.5f) - (BREATH.indexOf(text.charAt(at-1)) >= 0 ? .13f : 0);
      if (score < cost) { best = at; cost = score; }
    }
    if (best < 0) {
      BreakIterator breaks = BreakIterator.getCharacterInstance(Locale.ROOT);
      breaks.setText(text);
      best = breaks.following(max(0,text.length()/2-1));
      return best >= text.length() ? -1 : best;
    }
    if (lead.width(text) <= 2*width && !fits(text,best)) {
      int distance = Integer.MAX_VALUE;
      spaces.reset();
      while (spaces.find()) {
        int at = spaces.start(), delta = abs(at - text.length()/2);
        if (delta < distance && fits(text,at)) { distance = delta; best = at; }
      }
    }
    return best;
  }

  private boolean fits(String text, int at) {
    return lead.width(text.substring(0,at)) <= width &&
        lead.width(text.substring(at).trim()) <= width;
  }

  private String display(String text, int at) {
    if (lead.width(text) <= width || at <= 0) return text;
    return fits(text,at) ? text.substring(0,at).trim()+"\n"+text.substring(at).trim() : null;
  }

  // Timed word boundaries can anchor a turn. They never select part of a line.
  void add(int start, int next, int duration, String text, int[][] anchors, int stop) {
    if (text.isEmpty()) { previous = null; return; }
    int tail = start + min(12000,max(4000,text.length()*120));
    if (anchors.length > 0 && anchors[anchors.length-1][0] < next)
      tail = max(tail,anchors[anchors.length-1][0]+2400);
    int end = next-start > max(9000,tail-start+3000) ? tail : next;
    if (duration > start) end = min(end,duration);
    if (stop > start) end = min(end,stop);
    place(text,0,start,end,anchors);
    if (stop > start && stop < next) previous = null;
  }

  private void place(String text, int offset, int from, int to, int[][] anchors) {
    if (pages.size() >= 4096) return;
    boolean lengthy = to-from >= 3600 && GAP.split(text,11).length > 10;
    int at = lengthy || lead.width(text) > width ? divide(text) : -1;
    String shaped = display(text,at);
    if (at > 0 && (shaped == null || lengthy)) {
      String first = text.substring(0,at).trim(), last = text.substring(at).trim();
      int index = text.length()-last.length();
      int turn = from + (int)((long)(to-from)*index/text.length());
      for (int[] mark : anchors) {
        if (mark[1] == offset+index && mark[0] > from && mark[0] < to) {
          turn = mark[0];
          break;
        }
      }
      place(first,offset,from,turn,anchors);
      place(last,offset+index,turn,to,anchors);
      return;
    }
    if (offset == 0 && previous != null && from-previous.start < 1650 && from <= previous.end+1) {
      String joined = previous.text+" "+text;
      String both = display(joined,lead.width(joined) <= width ? -1 : divide(joined));
      if (both != null) {
        previous.text = joined;
        previous.display = both;
        previous.end = to;
        return;
      }
    }
    previous = new Page(from,to,text,shaped);
    pages.add(previous);
  }

  void finish() {
    for (Page p : pages) {
      p.preview = small.width(p.text) <= width ? p.text : p.display;
      if (p.display.contains("\n")) maxRows = 2;
      if (p.preview.contains("\n")) maxPreview = 2;
    }
  }

  int indexAt(int time) {
    int lo=0, hi=pages.size();
    while (lo<hi) {
      int mid=(lo+hi)>>>1;
      if (pages.get(mid).start <= time) lo=mid+1;
      else hi=mid;
    }
    return lo-1;
  }
}
