package org.micro23.micropandora.tv32;

import android.graphics.Canvas;
import android.graphics.Paint;
import android.text.Layout;
import android.text.StaticLayout;
import android.text.TextPaint;
import org.json.JSONArray;

import static java.lang.Math.*;

/** One renderer for the TV deck and fullscreen. Only reshape text on a page turn. */
final class LyricStrip {
  private final TextPaint lead = new TextPaint(Paint.ANTI_ALIAS_FLAG | Paint.SUBPIXEL_TEXT_FLAG);
  private final TextPaint small = new TextPaint(lead.getFlags());
  private JSONArray source;
  private int width, duration, key;
  private boolean expanded;
  private LyricPages plan;
  private StaticLayout current, upcoming;
  private float panelWidth, panelHeight, reserve;

  private StaticLayout layout(String text, TextPaint paint) {
    return StaticLayout.Builder.obtain(text,0,text.length(),paint,width)
        .setAlignment(Layout.Alignment.ALIGN_CENTER)
        .setIncludePad(false)
        .setBreakStrategy(Layout.BREAK_STRATEGY_SIMPLE)
        .setHyphenationFrequency(Layout.HYPHENATION_FREQUENCY_NONE)
        .build();
  }

  float prepare(Deck d, float available) {
    int span = (int)available - 24;
    if (source == d.p.lrc && width == span && expanded == d.full && duration == d.duration)
      return reserve;
    width = span;
    source = d.p.lrc;
    duration = d.duration;
    expanded = d.full;
    lead.setTypeface(d.sans);
    small.setTypeface(d.sans);
    lead.setTextSize(expanded ? 28 : 21);
    lead.setFakeBoldText(true);
    small.setTextSize(expanded ? 21 : 16);
    plan = new LyricPages(width-4,lead::measureText,small::measureText);
    key = Integer.MIN_VALUE;
    for (int i=0; i<source.length() && i<1200; i++) {
      JSONArray row = source.optJSONArray(i), next = source.optJSONArray(i+1);
      JSONArray marks = row.optJSONArray(2);
      int[][] anchors = new int[marks == null ? 0 : min(128,marks.length())][2];
      for (int j=0; j<anchors.length; j++) {
        JSONArray mark = marks.optJSONArray(j);
        anchors[j][0] = mark.optInt(0);
        anchors[j][1] = mark.optInt(1);
      }
      plan.add(row.optInt(0),next == null ? Integer.MAX_VALUE : next.optInt(0),
          duration,row.optString(1).trim(),anchors,row.optInt(3,-1));
    }
    plan.finish();
    reserve = plan.pages.isEmpty() ? 0 :
        ceilHeight(lead)*plan.maxRows + ceilHeight(small)*plan.maxPreview + 17;
    return reserve;
  }

  private static float ceilHeight(TextPaint paint) {
    // Leave room for the glyphs even if a fallback font reports tiny line spacing.
    return (float)ceil(max(paint.getTextSize(),paint.getFontSpacing()));
  }

  private static float widest(StaticLayout label) {
    float result = 0;
    if (label != null) for (int i=0; i<label.getLineCount(); i++)
      result = max(result,label.getLineWidth(i));
    return result;
  }

  void draw(Deck d, Field.Frame frame, float cx, float bottom, int ink, int muted) {
    int index = plan.indexAt(d.pos);
    LyricPages.Page page = index < 0 ? null : plan.pages.get(index);
    LyricPages.Page next = index+1 < plan.pages.size() ? plan.pages.get(index+1) : null;
    boolean active = page != null && d.pos < page.end;
    if (!active && (next == null || next.start-d.pos > 5000)) return;
    int id = 2*index + (active ? 1 : 0);
    if (key != id) {
      current = layout(active ? page.display : next.display,lead);
      upcoming = active && next != null ? layout(next.preview,small) : null;
      panelWidth = min(width+20, (float)ceil(max(widest(current),widest(upcoming)))+20);
      panelHeight = current.getHeight()+10+(upcoming == null ? 0 : upcoming.getHeight()+3);
      key = id;
    }
    float top = bottom - (reserve + panelHeight)/2;
    d.round(cx-panelWidth/2,top,panelWidth,panelHeight,8,d.alpha(d.shell,226));
    lead.setColor(active ? ink : muted);
    small.setColor(muted);
    Canvas c = d.c;
    c.save();
    c.translate(cx-width*.5f,top+5);
    current.draw(c);
    if (upcoming != null) {
      c.translate(0,current.getHeight()+3);
      upcoming.draw(c);
    }
    c.restore();
    if (active) frame.voice = max(0,1-(d.pos-page.start)/400f);
  }
}
