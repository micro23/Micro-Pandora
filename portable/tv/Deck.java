package org.micro23.micropandora.tv32;

import static android.view.KeyEvent.*;
import static java.lang.Math.*;

import android.app.AlertDialog;
import android.content.*;
import android.graphics.*;
import android.os.*;
import android.text.*;
import android.view.*;
import android.widget.*;
import java.util.*;
import org.json.*;

final class Deck extends View implements Choreographer.FrameCallback {
  final Player p;
  final Field field;
  final ImageView background;
  final SharedPreferences prefs;
  final Typeface sans, icons;
  final Bitmap birds;
  final Paint brush = new Paint(7);
  int[] palette;
  int ink, muted, panel, shell, accent;
  final String[] modes = {
    "Spectrum", "Mirror", "Orbit", "Starling", "Echo", "Nebula", "Prism", "Off", "Random"
  };
  final String[] marks = {"󰄧", "󰥛", "󰀘", "󱗆", "󰋁", "󰙴", "󰜋", "󰎊", "󰒝"};
  final String[] tools = {"󰒓", "󰋗"};
  final String[] footer = {"󰔒", "󰎈", "󰐊", "󰒭", "󰔔"};
  final String[] themeNames = {"Album cover", "Dark mode", "Light mode"};
  int theme, viz;
  final Shuffle rotation = new Shuffle();

  int selected() {
    return rotation.random ? 8 : viz;
  }

  void setMode(int id) {
    viz = rotation.choose(id);
  }

  boolean side, lyrics, full, results, autoHideStations;
  int zone = 0, col = 2, sel = 0, start = 0, popup = 0, choice = 0;
  String filter = "", notice = "";
  long until;
  final ArrayList<String[]> entries = new ArrayList<>();
  final Set<String> pins;
  Bitmap cover;
  Canvas c;
  int pos, duration;
  Envelope env = new Envelope();
  final FullScreen immersive = new FullScreen();
  final Flight flight = new Flight();
  int lastTrack = -1;
  float[] levels = env.display;
  boolean running;
  static final int WHITE = 0xfffcfaff;

  Deck(Player owner, ImageView bg, Field f) {
    super(owner);
    p = owner;
    field = f;
    background = bg;
    prefs = p.getSharedPreferences("stage", 0);
    pins = new HashSet<>(prefs.getStringSet("pins", Collections.emptySet()));
    setMode(prefs.getInt("mode", 0));
    theme = prefs.getInt("theme", 0);
    side = prefs.getBoolean("side", true);
    autoHideStations = prefs.getBoolean("autoHideStations", true);
    lyrics = prefs.getBoolean("lyrics", true);
    sans = Typeface.createFromAsset(p.getAssets(), "AdwaitaSans-Regular.ttf");
    icons = Typeface.createFromAsset(p.getAssets(), "JetBrainsMonoNLNerdFontMono-Regular.ttf");
    birds = asset("starling-flight");
    setContentDescription("Micro-Pandora station library");
    setFocusable(true);
    setFocusableInTouchMode(true);
    setArt(null);
  }

  Bitmap asset(String name) {
    try (java.io.InputStream in = p.getAssets().open(name + ".png")) {
      return BitmapFactory.decodeStream(in);
    } catch (Exception e) {
      return null;
    }
  }

  static int mix(int a, int b, float f) {
    return Color.rgb(
        (int) (Color.red(a) * (1 - f) + Color.red(b) * f),
        (int) (Color.green(a) * (1 - f) + Color.green(b) * f),
        (int) (Color.blue(a) * (1 - f) + Color.blue(b) * f));
  }

  int alpha(int color, int value) {
    return (color & 0xffffff) | (value << 24);
  }

  void setArt(Bitmap b) {
    cover = b;
    boolean light = theme == 2;
    ink = light ? 0xff18172c : WHITE;
    muted = light ? 0xff464158 : 0xffcfcadd;
    panel = light ? 0xd8ffffff : 0xc71d1e30;
    shell = light ? 0xe8f4f3ff : 0xc3090915;
    palette = new int[] {0xff6354ca, 0xff9183e3, 0xffffb5b0, 0xff98a3ee, 0xff5b52ae};
    background.setBackgroundColor(light ? 0xffdedfeb : 0xff121324);
    background.setImageBitmap(null);
    if (b != null && theme == 0) {
      Bitmap tiny = Bitmap.createScaledBitmap(b, 48, 48, true);
      int[] pix = new int[2304];
      tiny.getPixels(pix, 0, 48, 0, 0, 48, 48);
      int[] sw = new int[5];
      float[] hsv = new float[3];
      int[] bins = new int[24], tones = new int[24];
      float[] best = new float[24];
      for (int i = 0; i < pix.length; i++) {
        Color.colorToHSV(pix[i], hsv);
        if (hsv[1] < .10f || hsv[2] < .12f) continue;
        int group = (int) hsv[0] / 15 % 24;
        bins[group]++;
        float score = hsv[1] * .55f + .45f * (1 - abs(hsv[2] - .82f));
        if (score > best[group]) {
          best[group] = score;
          hsv[2] = max(.64f, hsv[2]);
          hsv[1] = min(.78f, hsv[1]);
          tones[group] = Color.HSVToColor(hsv);
        }
      }
      for (int j = 0; j < 5; j++) {
        int chosen = -1;
        float high = 0;
        for (int k = 0; k < 24; k++) {
          float v = best[k] * (float) sqrt(bins[k]);
          if (v > high) {
            high = v;
            chosen = k;
          }
        }
        if (chosen < 0) {
          sw[j] = j == 0 ? palette[0] : mix(sw[0], WHITE, j * .09f);
          continue;
        }
        sw[j] = tones[chosen];
        for (int k = -1; k <= 1; k++) bins[(chosen + k + 24) % 24] = 0;
      }
      palette = new int[] {sw[0], mix(sw[0], sw[1], .62f), mix(sw[2], WHITE, .16f), sw[1], sw[0]};
      // The swatch thumbnail is deliberately tiny. Display the original texture.
      background.setImageBitmap(b);
      background.setColorFilter(0x78080a1b, PorterDuff.Mode.SRC_ATOP);
      panel = alpha(mix(0xff151624, palette[0], .065f), 206);
    }
    accent = light ? 0xff64469b : mix(palette[2], WHITE, .32f);
    int base = mix(panel, shell, .46f);
    int primary = theme == 0 ? palette[0] : accent;
    int secondary = theme == 0 ? palette[3] : accent;
    stationWash =
        new LinearGradient(
            8,
            8,
            264,
            470,
            new int[] {
              mix(base, primary, light ? .13f : .27f),
              mix(base, secondary, .06f),
              mix(base, secondary, light ? .09f : .18f)
            },
            new float[] {0, .58f, 1},
            Shader.TileMode.CLAMP);
    stationFocus = light ? accent : mix(accent, WHITE, .38f);
    stationText = light ? WHITE : 0xff12111e;
    invalidate();
  }

  void save() {
    prefs
        .edit()
        .putInt("mode", selected())
        .putInt("theme", theme)
        .putBoolean("side", side)
        .putBoolean("autoHideStations", autoHideStations)
        .putBoolean("lyrics", lyrics)
        .putStringSet("pins", new HashSet<>(pins))
        .apply();
  }

  void say(String s) {
    notice = s;
    until = SystemClock.uptimeMillis() + 4000;
    if (launchGrid() && !s.isEmpty()) postInvalidateDelayed(4000);
    invalidate();
  }

  void rows(JSONArray data, boolean search) {
    entries.clear();
    results = search;
    for (int k = 0; k < (search ? 1 : 2); k++)
      for (int i = 0; i < data.length(); i++) {
        JSONArray row = data.optJSONArray(i);
        if (row == null) continue;
        String id = row.optString(0), name = row.optString(1);
        if (!search && pins.contains(id) != (k == 0)) continue;
        boolean match = true;
        if (!search)
          for (String word : filter.toLowerCase(Locale.ROOT).split(" +"))
            if (!name.toLowerCase(Locale.ROOT).contains(word)) match = false;
        if (match) entries.add(new String[] {id, name, row.optString(2, "")});
      }
    grid = new StationGrid(entries.size());
    sel = 0;
    start = 0;
    for (int i = 0; i < entries.size(); i++)
      if (entries.get(i)[0].equals(
          p.stationId.isEmpty() ? prefs.getString("last", "") : p.stationId)) sel = i;
    if (entries.isEmpty()) sel = -2;
    if (search || p.track == null) {
      zone = 2;
      side = true;
      full = false;
    }
    invalidate();
  }

  void round(float x, float y, float w, float h, float r, int color) {
    brush.setColor(color);
    c.drawRoundRect(x, y, x + w, y + h, r, r, brush);
  }

  void outline(float x, float y, float w, float h, float r, boolean focus) {
    brush.setStyle(Paint.Style.STROKE);
    brush.setStrokeWidth(focus ? 1.6f : .65f);
    round(x, y, w, h, r, focus ? ink : alpha(ink, 48));
    brush.setStyle(Paint.Style.FILL);
  }

  void tile(float x, float y, float w, float h, boolean focus, int fill) {
    round(x, y, w, h, 6, focus ? mix(shell, accent, .35f) : fill);
    outline(x, y, w, h, 6, focus);
  }

  void text(
      String s,
      float x,
      float y,
      float size,
      int color,
      float width,
      boolean center,
      boolean bold,
      boolean glyph) {
    if (s == null || s.isEmpty()) return;
    brush.setColor(color);
    brush.setTextSize(size);
    brush.setTypeface(glyph ? icons : sans);
    brush.setFakeBoldText(bold);
    brush.setTextAlign(center ? Paint.Align.CENTER : Paint.Align.LEFT);
    if (!glyph && brush.measureText(s) > width) {
      brush.setTextSize(max(size * .81f, size * width / brush.measureText(s)));
      if (brush.measureText(s) > width)
        s =
            s.substring(0, brush.breakText(s, true, max(1, width - brush.measureText("…")), null))
                + "…";
    }
    c.drawText(s, x, y - (brush.ascent() + brush.descent()) * .5f, brush);
    brush.setFakeBoldText(false);
  }

  void icon(String s, float x, float y, float size, int color) {
    text(s, x, y, size, color, 50, true, false, true);
  }

  void label(String s, float x, float y, float size, int color, float width) {
    text(s, x, y, size, color, width, false, false, false);
  }

  void center(String s, float x, float y, float size, int color, float width) {
    text(s, x, y, size, color, width, true, false, false);
  }

  void image(Bitmap b, float x, float y, float size) {
    if (b != null) {
      brush.setColor(-1);
      c.drawBitmap(b, null, new RectF(x, y, x + size, y + size), brush);
    } else {
      round(x, y, size, size, 4, panel);
      icon("󰝚", x + size / 2, y + size / 2, size * .38f, accent);
    }
  }

  boolean focus(int z, int n) {
    return popup == 0 && zone == z && (z == 2 ? sel : col) == n;
  }

  static final int LIBRARY_EDGE = 302;
  static final int VISIBLE_ROWS = 7;
  LinearGradient stationWash;
  int stationFocus, stationText;
  final StationArt stationArt = new StationArt(this);
  final RectF sleeveBounds = new RectF();
  final Path sleeveClip = new Path();

  StationGrid grid = new StationGrid(0);

  boolean launchGrid() {
    return p.track == null;
  }

  void gridButton(int index, float x, float width, String glyph, String title) {
    target(2,index,x,12,width,49);
    boolean active = focus(2, index);
    round(x, 20, width, 34, 10, active ? stationFocus : alpha(ink, 22));
    icon(glyph, x + 18, 37, 16, active ? stationText : accent);
    label(title, x + 34, 37, 13, active ? stationText : ink, width - 44);
  }

  // Register bounds in the same logical space and paint order as the controls.
  final RectF[] targets = new RectF[64];
  final int[] areas = new int[64], items = new int[64];
  int targetCount, pressedArea, pressedItem, pressedPopup;
  float downX, downY;
  boolean dragged;
  void target(int area, int item, float x, float y, float w, float h) {
    if (targetCount >= targets.length) return;
    int n = targetCount++;
    if (targets[n] == null) targets[n] = new RectF();
    targets[n].set(x,y,x+w,y+h);
    areas[n] = area;
    items[n] = item;
  }
  int hit(float x,float y) {
    for (int n=targetCount-1;n>=0;n--)
      if (targets[n].contains(x,y)) return n;
    return -1;
  }
  @Override public boolean onTouchEvent(MotionEvent e) {
    float x=e.getX()*960f/getWidth(), y=e.getY()*540f/getHeight();
    int n=hit(x,y);
    switch(e.getActionMasked()) {
      case MotionEvent.ACTION_DOWN:
        downX=x; downY=y; dragged=false; pressedPopup=popup;
        pressedArea=n<0?-1:areas[n]; pressedItem=n<0?-1:items[n];
        return true;
      case MotionEvent.ACTION_POINTER_DOWN:
      case MotionEvent.ACTION_CANCEL:
        pressedPopup=-1;
        return true;
      case MotionEvent.ACTION_MOVE:
        if (abs(x-downX)>10 || abs(y-downY)>10) dragged=true;
        return true;
      case MotionEvent.ACTION_UP:
        if (pressedPopup!=popup) return true;
        int direction = y<downY ? 1 : -1;
        if (dragged || abs(y-downY)>10 || abs(x-downX)>10) {
          if (abs(y-downY)<22 || abs(y-downY)<abs(x-downX)) return true;
          if (popup==5) {
            editIndex=max(0,min(p.rows.length()-1,editIndex+direction*4));
            removeAction=false;
          } else if (popup==0 && !entries.isEmpty() && (launchGrid() || (side && !full && downX<LIBRARY_EDGE))) {
            boolean cards=launchGrid();
            zone=2;
            if (cards) sel=direction>0?min(entries.size()-1,(grid.first+grid.visible)*grid.columns):max(0,(grid.first-1)*grid.columns);
            else sel=max(0,min(entries.size()-1,start+VISIBLE_ROWS/2+direction*4));
          }
        } else if (n<0) {
          if (pressedArea==-1 && (popup!=0 || full)) key(KEYCODE_BACK,0);
        } else if (areas[n]==pressedArea && items[n]==pressedItem) {
          if (popup==5) {
            editIndex=pressedItem;
            removeAction=pressedArea==6;
            manageKey(KEYCODE_ENTER,0);
          } else if (popup!=0) {
            choice=pressedItem;
            select();
          } else {
            zone=pressedArea;
            if (zone==2) sel=pressedItem; else col=pressedItem;
            if (zone==2 && !results && sel>=0 && sel<entries.size()
                && e.getEventTime()-e.getDownTime()>=550) pin(entries.get(sel)[0]);
            else select();
          }
        }
        invalidate();
        return true;
    }
    return true;
  }

  void stationCards() {
    int count = entries.size();
    grid.reveal(sel);
    brush.setShader(stationWash);
    round(8, 8, 944, 524, 16, WHITE);
    brush.setShader(null);
    outline(8, 8, 944, 524, 16, false);
    text(results ? "Add station" : "Your stations", 28, 37, 22, ink, 172, false, true, false);
    label(sel >= 0 && sel < count ? (sel + 1) + " / " + count : Integer.toString(count),
        205, 37, 13, muted, 94);
    gridButton(-2, 374, 290, "󰍉", filter.isEmpty() ? "Search stations" : filter);
    gridButton(-1, 674, 138, "󰐕", "Add station");
    gridButton(count, 822, 110, "󰒓", "Settings");
    if (count == 0) {
      center(results || !filter.isEmpty() ? "No matches. Press Back to clear." :
          "Choose Add station to find your first station.", 480, 265, 19, ink, 800);
      return;
    }

    float gap = 12;
    float width = min((910 + gap) / grid.columns - gap, grid.rows == 1 ? 350 : 172);
    float art = width - 10, height = width + 26;
    float top = 277 - (grid.visible * (height + gap) - gap) / 2;
    for (int r = grid.first; r < grid.first + grid.visible; r++) {
      int length = grid.length(r);
      float y = top + (r - grid.first) * (height + gap);
      for (int j = 0; j < length; j++) {
        int i = r * grid.columns + j;
        float x = 480 + (j - (length - 1) * .5f) * (width + gap) - width / 2;
        target(2,i,x,y,width,height);
        String[] row = entries.get(i);
        boolean active = focus(2, i);
        if (active) round(x - 4, y - 4, width + 8, height + 8, 15, alpha(stationFocus, 80));
        round(x, y, width, height, 11, active ? stationFocus : shell);
        if (!active) outline(x, y, width, height, 11, false);
        sleeveBounds.set(x + 5, y + 5, x + 5 + art, y + 5 + art);
        sleeveClip.rewind();
        sleeveClip.addRoundRect(sleeveBounds, 8, 8, Path.Direction.CW);
        c.save();
        c.clipPath(sleeveClip);
        image(stationArt.get(row[2], !results), x + 5, y + 5, art);
        c.restore();
        if (pins.contains(row[0])) {
          round(x + width - 30, y + 9, 21, 21, 11, stationFocus);
          icon("󰐃", x + width - 19.5f, y + 19.5f, 14, stationText);
        }
        if (active) {
          round(x + 10, y + art - 25, 25, 25, 13, stationFocus);
          icon("󰐊", x + 23, y + art - 12.5f, 18, stationText);
        }
        String title = row[1];
        if (title.length() > 6 && title.endsWith(" Radio")) title = title.substring(0, title.length() - 6);
        text(title, x + width / 2, y + height - 16, min(18, width * .13f),
            active ? stationText : ink, width - 12, true, true, false);
      }
    }
    if (grid.rows > grid.visible) {
      float h = max(18, 380f * grid.visible / grid.rows);
      round(940, 87, 3, 380, 2, alpha(ink, 35));
      round(940, 87 + (380 - h) * grid.first / (grid.rows - grid.visible), 3, h, 2, stationFocus);
    }
    String hint = results ? "Select to add and play" : "Tap to play   ·   Hold to pin   ·   Swipe to scroll";
    if (sel >= 0 && sel < count) hint = entries.get(sel)[1] + "     ·     " + hint;
    center(hint, 480, 508, 14, muted, 890);
  }

  void stationList(float width) {
    target(2,-2,15,51,226,42); target(2,-1,242,51,48,42); target(2,entries.size(),15,428,110,40);
    float extra = width - 286;
    float mid = 8 + width / 2;
    int count = entries.size();
    boolean searching = results || !filter.isEmpty();
    int contrast = stationText;
    brush.setShader(stationWash);
    round(8, 8, width, 462, 13, WHITE);
    brush.setShader(null);
    outline(8, 8, width, 462, 13, false);
    text(results ? "Add station" : "Stations", 24, 33, 21, ink, 184, false, true, false);
    String position = sel >= 0 && sel < count ? (sel + 1) + " / " + count : Integer.toString(count);
    center(position, 245 + extra, 34, 12, muted, 66);

    boolean search = focus(2, -2), add = focus(2, -1);
    round(19, 55, 220 + extra, 34, 9, search ? stationFocus : alpha(ink, 22));
    icon("󰍉", 36, 72, 16, search ? contrast : muted);
    label(
        filter.isEmpty() ? "Search stations" : filter, 52, 72, 13, search ? contrast : muted, 177 + extra);
    round(246 + extra, 55, 36, 34, 9, add ? stationFocus : alpha(accent, 44));
    icon("󰐕", 264 + extra, 72, 19, add ? contrast : accent);
    if (count == 0) {
      icon("󰍉", mid, 216, 30, accent);
      text(searching ? "No matches" : "No stations yet", mid, 251, 16, ink, 245, true, true, false);
      center(
          searching ? "Press Back to clear search" : "Choose + to add your first station",
          mid,
          277,
          12,
          muted,
          248);
    }
    start = Math.max(0, min(count - VISIBLE_ROWS, sel - VISIBLE_ROWS / 2));
    for (int i = start; i < min(count, start + VISIBLE_ROWS); i++) {
      String[] row = entries.get(i);
      boolean selected = focus(2, i),
          active = row[0].equals(p.stationId),
          pinned = pins.contains(row[0]);
      float y = 120 + (i - start) * 46;
      target(2,i,16,y-22,266,44);
      int fg = selected ? contrast : ink;
      int detail = selected ? contrast : accent;
      if (selected || active)
        round(18, y - 21, 262 + extra, 42, 9, selected ? stationFocus : alpha(accent, 42));
      sleeveBounds.set(24, y - 16, 56, y + 16);
      sleeveClip.rewind();
      sleeveClip.addRoundRect(sleeveBounds, 5, 5, Path.Direction.CW);
      c.save();
      c.clipPath(sleeveClip);
      brush.setColor(-1);
      Bitmap photo = stationArt.get(row[2], !results);
      if (photo != null) c.drawBitmap(photo, null, sleeveBounds, brush);
      else {
        round(24, y - 16, 32, 32, 5, alpha(fg, 24));
        icon("󰐹", 40, y, 18, fg);
      }
      c.restore();
      text(
          row[1],
          66,
          active ? y - 7 : y,
          14.5f,
          fg,
          (pinned ? 182 : 205) + extra,
          false,
          selected || active,
          false);
      if (active) {
        for (int j = 0; j < 4; j++) {
          float h = running ? 3 + 7 * levels[3 + j * 6] : 5;
          round(67 + j * 3, y + 10 - h / 2, 2, h, 1, detail);
        }
        label(running ? "Now playing" : "Paused", 84, y + 10, 10.5f, detail, 151);
      }
      if (pinned) icon("󰐃", 263 + extra, y, 14, detail);
    }
    if (count > VISIBLE_ROWS) {
      float h = max(18, 318f * VISIBLE_ROWS / count);
      round(285 + extra, 99, 2, 318, 1, alpha(ink, 26));
      round(285 + extra, 99 + (318 - h) * start / (count - VISIBLE_ROWS), 2, h, 1, alpha(ink, 155));
    }

    round(22, 425, 258 + extra, 1, 0, alpha(ink, 29));
    boolean settings = focus(2, count);
    if (settings) round(18, 431, 102, 33, 8, stationFocus);
    icon("󰒓", 35, 447, 15, settings ? contrast : muted);
    label("Settings", 51, 447, 13, settings ? contrast : ink, 67);
    String hint =
        sel == -1
            ? "Add station"
            : searching
                ? "Back to clear search"
                : sel >= 0 && sel < count
                    ? (pins.contains(entries.get(sel)[0]) ? "Left to unpin" : "Left to pin")
                    : "Rewind to close";
    center(hint, 203 + extra, 447, 11.5f, muted, 149);
  }

  void indicator(float x, float y) {
    for (int i = 0; i < 4; i++) {
      float h = running ? 2 + 7 * levels[3 + i * 6] : i % 2 == 0 ? 6 : 3;
      round(x - 4 + i * 2.4f, y - h / 2, 1.3f, h, .65f, accent);
    }
  }

  void header(float x) {
    target(1,0,x,3,78,36); target(1,1,737,3,86,36); target(1,2,824,3,59,36); target(1,3,884,3,33,36); target(1,4,917,3,37,36);
    tile(x, 9, 72, 24, focus(1, 0), shell);
    outline(x + 8, 16, 10, 9, 1, false);
    round(x + 11, 16, 1, 9, 0, muted);
    center("Stations", x + 44, 21, 11, ink, 51);
    float tx = 885;
    tile(tx - 144, 9, 80, 24, focus(1, 1), shell);
    icon(marks[selected()], tx - 132, 21, 11, accent);
    center(modes[selected()], tx - 102, 21, 10, ink, 46);
    icon("󰅀", tx - 73, 21, 10, muted);
    tile(tx - 59, 9, 54, 24, focus(1, 2), shell);
    icon("󰎈", tx - 48, 21, 11, lyrics ? accent : muted);
    center("Lyrics", tx - 26, 21, 10, lyrics ? ink : muted, 34);
    tile(tx, 9, 952 - tx, 24, false, shell);
    for (int i = 0; i < tools.length; i++) {
      float cx = tx + 17 + 32 * i;
      if (focus(1, 3 + i)) tile(cx - 14, 7, 28, 28, true, shell);
      icon(tools[i], cx, 21, 15, ink);
    }
  }

  String val(String k) {
    return p.track == null ? "" : p.track.optString(k);
  }

  void footer() {
    round(8, 478, 944, 55, 10, panel);
    outline(8, 478, 944, 55, 10, false);
    brush.setShader(new LinearGradient(0, 478, 0, 504, 0x21ffffff, 0, Shader.TileMode.CLAMP));
    round(8, 478, 944, 55, 10, WHITE);
    brush.setShader(null);
    image(cover, 17, 486, 39);
    text(
        p.track == null ? "Nothing playing" : val("name"),
        64,
        497,
        12,
        ink,
        255,
        false,
        true,
        false);
    label(val("artist"), 64, 514, 11, muted, 255);
    float[] xs = {408, 442, 480, 518, 552};
    for (int k = 0; k < 5; k++) {
      boolean enabled =
          p.track != null
              && (k == 2
                  || p.track.optBoolean(k == 3 ? "can_skip" : k == 1 ? "can_snooze" : "can_rate"));
      int color = enabled ? ink : alpha(ink, 88);
      if ((k == 0 && val("rating").equals("DOWN")) || (k == 4 && val("rating").equals("UP")))
        color = 0xffff6657;
      float x = xs[k];
      target(0,k,x-17,478,34,41);
      boolean focused = focus(0, k);
      if (k == 2) {
        brush.setShader(
            new LinearGradient(
                x - 16,
                485,
                x + 18,
                507,
                accent,
                mix(palette[0], WHITE, .52f),
                Shader.TileMode.CLAMP));
        round(x - 17, 482, 34, 34, 17, -1);
        brush.setShader(null);
        if (focused) outline(x - 19, 480, 38, 38, 19, true);
        icon(running ? "󰏤" : "󰐊", x, 499, 20, 0xff14121e);
      } else {
        if (focused) tile(x - 14, 485, 28, 28, true, shell);
        icon(k == 4 && color == 0xffff6657 ? "󰔓" : footer[k], x, 499, 15, color);
        if (k == 1) {
          text("z", x + 5, 496, 8, color, 10, false, true, false);
          text("Z", x + 8, 491, 6, color, 10, false, true, false);
        }
      }
    }
    center(p.stamp(pos), 350, 524, 9.5f, muted, 44);
    center(p.stamp(duration), 610, 524, 9.5f, muted, 44);
    round(367, 522, 226, 3, 2, alpha(muted, 65));
    float progress = min(226, 226f * pos / max(1, duration));
    round(367, 522, progress, 3, 2, accent);
    round(365 + progress, 521, 5, 5, 3, ink);
    tile(776, 490, 160, 30, focus(0, 5), shell);
    target(0,5,768,482,176,46);
    icon("󰊓", 791, 505, 15, accent);
    center("Full screen", 863, 505, 13, ink, 133);
  }

  void meter() {
    running = p.ready && p.player != null && p.player.isPlaying();
    pos = p.ready ? max(0, p.player.getCurrentPosition()) : 0;

    if (lastTrack != p.index) {
      lastTrack = p.index;
      duration = 0;
      env = new Envelope();
      levels = env.display;
    }
    if (p.ready && duration <= 0) duration = max(0, p.player.getDuration());
    viz = rotation.tick(SystemClock.elapsedRealtime(), running);
    if (running && viz != 7) env.step(p.bands, pos, viz);
  }

  void stage(float left) {
    float width = 952 - left, cx = left + width / 2, available = 2 * min(cx - left, 952 - cx) - 18;
    boolean singing = lyrics && p.lrc.length() > 0;
    float bottom = singing ? 401 : 467;
    float size = new float[] {215, 215, 187, 179, 118, 212, 165, 227}[viz];
    if (singing) size -= viz == 4 ? 19 : 52;
    if (p.track == null) size = 155;
    float title = min(37, 20 + size * .077f), y = 54 + size;
    String name = p.track == null ? "Nothing playing" : val("name");
    String artist = val("artist"), album = val("album");
    if (album.equalsIgnoreCase(name) || album.equalsIgnoreCase(artist)) album = "";
    float ty = y + title * .80f,
        ay = ty + title * .58f + 13,
        by = ay + (artist.isEmpty() ? 0 : 20),
        sy = by + (album.isEmpty() ? 0 : 21);
    float space = max(37, bottom - sy - 12);
    Field.Frame a = new Field.Frame();
    a.mode = p.track == null ? 7 : viz;
    a.left = left + 6;
    a.right = 946;
    a.top = 46;
    a.bottom = bottom;
    a.center = cx;
    a.space = space;
    a.safe = max(size + 22, min(available * .65f, name.length() * title * .51f));
    layoutFrame = a;
    if (full) {
      a.left = 14;
      a.right = 946;
      a.top = 22;
      a.bottom = singing ? 334 : 447;
      a.space = a.bottom - 34;
      a.safe = 0;
      if (viz == 6) prism(480, a.bottom - a.space / 2, 466, a.space);
      if (viz == 3) flight.draw(c, birds, 14, 34, 932, a.space, env, palette);
      immersive.draw(this, a, singing);
      if (!running) {
        round(451, 24, 58, 35, 17, shell);
        icon("󰏤", 480, 41, 23, ink);
      }
      return;
    }
    outline(left, 40, width, 430, 10, false);
    float span = min(cx - a.left, a.right - cx);
    if (p.track != null) {
      if (viz == 6) prism(cx, bottom - space * .5f, span, space);
      if (viz == 3) flight.draw(c, birds, left + 12, sy + 13, width - 24, space, env, palette);
    }
    if (theme != 2) brush.setShadowLayer(6, 0, 2, 0xdd000000);
    image(cover, cx - size / 2, 54, size);
    brush.clearShadowLayer();
    if (theme != 2) brush.setShadowLayer(4, 0, 2, 0xff000000);
    text(name, cx, ty, title, ink, available, true, true, false);
    center(artist, cx, ay, 16, ink, available);
    center(album, cx, by, 13, muted, available);
    brush.clearShadowLayer();
    if (p.track == null) {
      center("Select a station to begin", cx, ty + 37, 15, muted, available);
      center(
          "Menu for visualizers   •   Down during playback for full screen",
          cx,
          ty + 68,
          12,
          accent,
          available);
      return;
    }
    float sw = min(available, min(299, max(104, 41 + p.station.length() * 5.6f)));
    round(cx - sw / 2, sy - 10, sw, 20, 10, shell);
    outline(cx - sw / 2, sy - 10, sw, 20, 10, focus(3, 0));
    indicator(cx - sw / 2 + 10, sy);
    target(3,0,cx-sw/2,sy-14,sw,28);
    text(p.station, cx, sy, 10.2f, ink, sw - 30, true, true, false);
    icon(pins.contains(p.stationId) ? "󰐃" : "󰤱", cx + sw / 2 - 10, sy, 10, accent);
    if (singing) {
      int i = 0;
      while (i < p.lrc.length() && p.lrc.optJSONArray(i).optInt(0) <= pos + 100) i++;
      String cur = i > 0 ? p.lrc.optJSONArray(i - 1).optString(1) : "";
      String next = i < p.lrc.length() ? p.lrc.optJSONArray(i).optString(1) : "";
      brush.setTypeface(sans);
      brush.setFakeBoldText(true);
      brush.setTextSize(20);
      float tw = brush.measureText(cur), lyricSize = min(20, 20 * available / max(1, tw));
      brush.setTextSize(lyricSize);
      tw = brush.measureText(cur);
      brush.setFakeBoldText(false);
      brush.setTextSize(13);
      float w = min(available + 15, max(tw, brush.measureText(next)) + 19);
      if (w > 20) round(cx - w / 2, 407, w, 48, 6, alpha(shell, 202));
      if (i > 0 && !cur.isEmpty()) {
        JSONArray row = p.lrc.optJSONArray(i - 1);
        int begin = row.optInt(0),
            end = i < p.lrc.length() ? p.lrc.optJSONArray(i).optInt(0) : duration;
        int ix =
            min(
                cur.length() - 1,
                (int) (max(0, pos - begin) * (long) cur.length() / max(1, end - begin)));
        int from = cur.lastIndexOf(' ', ix) + 1, to = cur.indexOf(' ', ix + 1);
        if (to < 0) to = cur.length();
        JSONArray spans = row.optJSONArray(2);
        if (spans != null)
          for (int k = 0; k < spans.length(); k++) {
            JSONArray seg = spans.optJSONArray(k);
            if (seg.optInt(0) > pos) break;
            from = seg.optInt(1);
            to = seg.optInt(2);
          }
        brush.setFakeBoldText(true);
        brush.setTextSize(lyricSize);
        if (to > from && to <= cur.length())
          round(
              cx - tw / 2 + brush.measureText(cur, 0, from) - 1,
              410,
              brush.measureText(cur, from, to) + 2,
              23,
              2,
              alpha(accent, 80));
        text(cur, cx, 421, lyricSize, ink, available + 2, true, true, false);
        a.voice = max(0, 1 - (pos - begin) / 400f);
      }
      center(next, cx, 444, 13, muted, available);
    }
  }

  void prism(float x, float y, float span, float h) {
    float size = min(span * .50f, h * .94f);
    // The GL pass composites glass and rays together. Only light the optical center here.
    float splitY = y + size * .0498f;
    brush.setShader(
        new RadialGradient(
            x,
            splitY,
            max(3.5f, size * .0575f) * (1 + 1.15f * env.flash),
            0xdeffffff,
            0x00ffffff,
            Shader.TileMode.CLAMP));
    round(x - 42, splitY - 42, 84, 84, 42, -1);
    brush.setShader(null);
    float foot = size * .415f + y;
    brush.setShader(
        new LinearGradient(
            x - size * .43f,
            foot,
            x + size * .43f,
            foot,
            new int[] {0x00ffffff, 0x99e8f0ff, 0x00ffffff},
            null,
            Shader.TileMode.CLAMP));
    round(x - size * .43f, foot, size * .86f, 1 + env.energy, 1, -1);
    brush.setShader(null);
  }

  void expand() {
    if (p.track == null) {
      say("Choose a station to start the visualizer.");
      return;
    }
    if (viz == 7) {
      setMode(0);
      save();
    }
    full = true;
    zone = 0;
    col = 2;
    say("Left for lyrics     •     Right for effects     •     Back for player");
  }

  String[] options() {
    if (popup == 1) return modes;
    if (popup == 2)
      return new String[] {
        "Player theme     ·     " + themeNames[theme],
        "Synced lyrics     ·     " + (lyrics ? "On" : "Off"),
        "Visualizer     ·     " + modes[selected()],
        "Manage stations",
        "Auto-hide Stations",
        "Updates",
        "Automatic updates",
        "Sign out",
        "Back to player"
      };
    if (popup == 4) return new String[] {"Cancel", "Sign out of Pandora"};
    return new String[] {
      "Back     ·     Stations / Player",
      "Up from Play     ·     Pin this station",
      "Menu     ·     Visualizers",
      "Next / Fast Forward     ·     Skip song",
      "Down     ·     Full screen",
      "Rewind     ·     Show or hide Stations",
      "Left past Thumbs down     ·     Stations",
      "Full screen     ·     Left lyrics / Right effect",
      "Select to return"
    };
  }

  void menu(int which) {
    popup = which;
    choice = which == 1 ? selected() : 0;
    invalidate();
  }

  int editIndex;
  boolean removeAction, savingStation;

  void manageStations() {
    int count = p.rows.length();
    editIndex = max(0, min(editIndex, count - 1));
    int first = max(0, min(count - 7, editIndex - 3));
    c.drawColor(mix(shell, panel, .3f));
    text("Manage stations", 48, 44, 24, ink, 600, false, true, false);
    center(count > 0 ? (editIndex + 1) + " / " + count : "", 858, 44, 15, muted, 115);
    if (count == 0) center("No stations to manage", 480, 260, 17, muted, 800);
    for (int i = first; i < min(count, first + 7); i++) {
      JSONArray row = p.rows.optJSONArray(i);
      if (row == null) continue;
      float y = 75 + (i - first) * 59;
      target(5,i,635,y+5,123,44); target(6,i,770,y+5,128,44);
      boolean current = i == editIndex;
      boolean playing = row.optString(0).equals(p.stationId);
      round(46, y, 868, 53, 10, current ? mix(shell, accent, .24f) : alpha(ink, 15));
      if (current) outline(46, y, 868, 53, 10, true);
      image(stationArt.get(row.optString(2), true), 54, y + 6, 41);
      text(row.optString(1), 112, y + 26, 16, ink, 495, false, current, false);
      boolean rename = current && !removeAction;
      boolean remove = current && removeAction;
      round(635, y + 10, 123, 33, 17, rename ? stationFocus : alpha(ink, 16));
      center("Rename", 696, y + 26, 14, rename ? stationText : ink, 116);
      round(770, y + 10, 128, 33, 17, remove ? stationFocus : alpha(ink, 16));
      center(playing ? "In use" : "Remove", 834, y + 26, 14,
          remove ? stationText : playing ? muted : ink, 116);
    }
    center(savingStation ? "Saving…" : "Up / Down   Browse     ·     Left / Right   Choose action     ·     Back   Settings",
        480, 508, 13, muted, 850);
  }

  void editDialog() {
    JSONArray row = p.rows.optJSONArray(editIndex);
    if (row == null || savingStation) return;
    String key = row.optString(0), name = row.optString(1);
    boolean remove = removeAction;
    if (remove && key.equals(p.stationId)) {
      say("Play another station before removing this one.");
      return;
    }
    AlertDialog.Builder dialog = new AlertDialog.Builder(p).setNegativeButton("Cancel", null);
    if (remove) {
      dialog.setTitle("Remove “" + name + "”?")
          .setMessage("This removes the station from your Pandora library on every device.")
          .setPositiveButton("Remove from Pandora", (d, k) -> saveStation(key, true, ""));
    } else {
      EditText input = new EditText(p);
      input.setSingleLine(true);
      input.setText(name);
      input.selectAll();
      dialog.setTitle("Rename station").setView(input)
          .setPositiveButton("Save name", (d, k) -> {
            String title = input.getText().toString().trim();
            if (!title.equals(name)) saveStation(key, false, title);
          });
    }
    AlertDialog alert = dialog.show();
    if (remove) alert.getButton(AlertDialog.BUTTON_NEGATIVE).requestFocus();
  }

  void saveStation(String key, boolean remove, String title) {
    if (savingStation || p.deck != this) return;
    savingStation = true;
    invalidate();
    p.request(remove ? "remove" : "rename", key, title, 0, response -> {
      if (p.deck != this) return;
      p.rows = response.getJSONArray("rows");
      if (remove) {
        pins.remove(key);
        if (key.equals(prefs.getString("last", ""))) prefs.edit().remove("last").apply();
        save();
      } else if (key.equals(p.stationId)) p.station = title;
      removeAction = false;
      library();
      say(remove ? "Station removed" : "Station renamed");
    });
  }

  boolean manageKey(int key, int repeat) {
    if (savingStation) return true;
    if (key == KEYCODE_BACK) {
      menu(2);
      choice = 3;
    } else if (key == KEYCODE_DPAD_UP || key == KEYCODE_DPAD_DOWN) {
      editIndex = max(0, min(p.rows.length() - 1, editIndex + (key == KEYCODE_DPAD_UP ? -1 : 1)));
      removeAction = false;
    } else if (key == KEYCODE_DPAD_RIGHT || key == KEYCODE_DPAD_LEFT) {
      removeAction = key == KEYCODE_DPAD_RIGHT;
    } else if (repeat == 0 && (key == KEYCODE_ENTER || key == KEYCODE_DPAD_CENTER)) editDialog();
    invalidate();
    return true;
  }

  void preferences() {
    float left = side && !full ? LIBRARY_EDGE : 8, x = left + 45, w = 952 - left - 90;
    round(left, 40, 952 - left, 430, 11, mix(panel, shell, .43f));
    text("Settings", x, 74, 21, ink, w, false, true, false);
    String[] names = {
      "Player theme",
      "Synced lyrics",
      "Visualizer",
      "Stations",
      "Auto-hide Stations",
      "App updates",
      "Automatic updates",
      "Pandora account",
      "Now playing"
    };
    String[] captions = {
      themeNames[theme],
      lyrics ? "On" : "Off",
      modes[selected()],
      "Manage stations",
      autoHideStations ? "On" : "Off",
      p.updates.status,
      p.updates.enabled() ? "On" : "Off",
      "Sign out",
      "Return"
    };
    String[] notes = {
      "Choose album colors, dark mode or light mode.",
      "Use song details to find timed lyrics on LRCLIB.",
      "Choose how the player responds to music.",
      "Rename or remove stations from Pandora.",
      "Hide the list when your chosen station starts playing.",
      "Check GitHub for a signed Fire TV update.",
      "Check and download while the app is open. You approve installation.",
      "Your saved session is encrypted on this TV.",
      "Micro-Pandora 1.4.20   /   Fire TV"
    };
    for (int j = 0; j < names.length; j++) {
      float y = 86 + j * 42;
      target(4,j,x,y,w,40);
      tile(x, y, w, 40, choice == j, alpha(ink, 18));
      text(names[j], x + 14, y + 13, 14, ink, w - 162, false, true, false);
      label(notes[j], x + 14, y + 30, 11, muted, w - 165);
      round(x + w - 138, y + 7, 124, 29, j == 3 ? 15 : 6, j == 3 ? alpha(accent, 64) : alpha(ink, 26));
      center(captions[j], x + w - 76, y + 21, 12, ink, 116);
    }
  }

  void drawMenu() {
    String[] list = options();
    float w = popup == 1 ? 220 : 380,
        h = 62 + list.length * 39,
        x = popup == 1 ? 590 : (960 - w) * .5f,
        y = popup == 1 ? 42 : (540 - h) * .5f;
    if (popup == 2) {
      preferences();
      return;
    }
    if (popup != 1) c.drawColor(0x77000000);
    round(x, y, w, h, 11, mix(panel, shell, .6f));
    outline(x, y, w, h, 11, false);
    text(
        popup == 1
            ? "Visualizer"
            : popup == 2 ? "Settings" : popup == 4 ? "Sign out?" : "Remote controls",
        x + 16,
        y + 20,
        15,
        ink,
        w - 28,
        false,
        true,
        false);
    for (int k = 0; k < list.length; k++) {
      float yy = y + 61 + 39 * k;
      target(4,k,x,yy-19,w,38);
      if (choice == k) tile(x + 9, yy - 17, w - 18, 34, true, shell);
      if (popup == 1) {
        icon(marks[k], x + 25, yy, 12, accent);
        if (k == selected()) icon("󰄬", x + w - 24, yy, 12, accent);
      }
      label(
          popup == 1 && k == 8 ? "Random   ·   30s" : list[k],
          x + (popup == 1 ? 42 : 19),
          yy,
          15,
          ink,
          w - 49);
    }
  }

  Field.Frame layoutFrame;
  boolean scheduled;
  long lastTick, lastDraw;

  // Keep the player display list cached between progress/lyrics changes.
  // Only the birds and prism also animate Canvas content.
  void publish() {
    Field.Frame l = layoutFrame;
    Field.Frame a = new Field.Frame();
    a.mode = l.mode;
    a.full = full;
    a.playing = running;
    a.position = pos;
    a.left = l.left;
    a.right = l.right;
    a.top = l.top;
    a.bottom = l.bottom;
    a.space = l.space;
    a.center = l.center;
    a.safe = l.safe;
    a.voice = l.voice;
    a.phase = env.phase;
    a.bass = env.bass;
    a.mid = env.mid;
    a.high = env.high;
    a.age = env.age;
    a.beat = env.wave;
    a.flash = env.flash;
    a.body = env.body;
    a.air = env.air;
    a.energy = env.energy;
    a.vocal = env.vocal;
    a.palette = palette;

    if (viz == 0 || viz == 4) a.values = levels.clone();
    if (viz == 0) a.peaks = env.caps.clone();
    if (viz == 1 || viz == 2 || viz == 4) {
      a.history = env.trail.clone();
      a.history[0] = env.trail[0].clone();
    }
    if (viz == 6) {
      a.front = env.rayAge.clone();
      a.impulse = env.rayPower.clone();
    }
    a.coarse = env.coarse.clone();
    field.submit(a);
  }

  void schedule() {
    // The idle library only redraws for focus, artwork and status changes.
    if (!scheduled && !launchGrid() && p.foreground && isAttachedToWindow()) {
      scheduled = true;
      Choreographer.getInstance().postFrameCallbackDelayed(this, running && viz != 7 ? 0 : 150);
    }
  }

  @Override
  public void doFrame(long ns) {
    scheduled = false;
    if (!p.foreground || !isAttachedToWindow() || launchGrid()) return;
    // Orbit in the panel, Starling and Prism have smaller GPU workloads.
    boolean light = viz == 3 || viz == 6 || (viz == 2 && !full);
    if (ns - lastTick >= (light ? 15000000L : 31000000L)) {
      lastTick = ns;
      int old = viz;
      boolean active = running;
      meter();
      if (old != viz
          || active != running
          || viz == 3
          || viz == 6
          || layoutFrame.mode != viz
          || SystemClock.uptimeMillis() - lastDraw >= (lyrics && p.lrc.length() > 0 ? 65 : 160)) {
        invalidate();
      } else if (running && viz != 7) publish();
    }
    schedule();
  }

  @Override
  protected void onDetachedFromWindow() {
    Choreographer.getInstance().removeFrameCallback(this);
    scheduled = false;
    super.onDetachedFromWindow();
  }

  public void onDraw(Canvas canvas) {
    targetCount=0;
    c = canvas;
    c.save();
    c.scale(getWidth() / 960f, getHeight() / 540f);
    lastDraw = SystemClock.uptimeMillis();
    if (layoutFrame == null) meter();
    boolean libraryOnly = launchGrid();
    if (libraryOnly) {
      full = false;
      zone = 2;
    }
    float left = side && !full ? LIBRARY_EDGE : 8;
    if (libraryOnly || popup == 5) {
      layoutFrame = new Field.Frame();
      layoutFrame.mode = 7;
    } else {
      stage(left);
    }
    if (!full && popup != 5) {
      if (libraryOnly) stationCards();
      else {
        if (side) stationList(286);
        header(left);
        footer();
      }
      if (p.updates.ready) round(libraryOnly ? 927 : 910, libraryOnly ? 21 : 9, 6, 6, 3, accent);
    }
    if (popup!=0) targetCount=0;
    if (popup == 5) manageStations();
    else if (popup > 0) drawMenu();
    if (!notice.isEmpty() && SystemClock.uptimeMillis() < until) {
      if (libraryOnly || popup == 5) round(20, 490, 920, 35, 10, shell);
      float w = min(649, notice.length() * 6.4f + 40);
      float y = libraryOnly || popup == 5 ? 508 : full ? (running ? 42 : 77) : 452;
      round(480 - w / 2, y - 14, w, 28, 9, shell);
      center(notice, 480, y, 12, ink, w - 20);
    }
    c.restore();
    c = null;
    String description =
        popup == 1
            ? "Visualizer picker"
            : popup == 2
                ? "Settings"
                : popup == 5 ? "Manage stations" : popup != 0
                    ? "Dialog"
                    : p.track == null
                        ? "Micro-Pandora station library"
                        : running ? "Playing with " + modes[selected()] : "Paused";
    if (!description.equals(getContentDescription())) setContentDescription(description);
    publish();
    schedule();
  }

  void library() {
    results = false;
    filter = "";
    rows(p.rows, false);
  }

  void toggleStations() {
    if (popup == 5) return;
    // A full-screen effect hides the sidebar even when the saved layout includes it.
    if (!side || full) openStations();
    else closeStations();
  }

  void closeStations() {
    full = false;
    popup = 0;
    notice = "";
    side = false;
    zone = 0;
    col = 2;
    save();
    requestFocus();
    invalidate();
  }

  void openStations() {
    popup = 0;
    notice = "";
    showSide();
    library();
    requestFocus();
  }

  void showSide() {
    full = false;
    side = true;
    zone = 2;
    save();
  }

  void pin(String id) {
    if (id.startsWith("SF:") || id.isEmpty()) return;
    boolean add = pins.add(id);
    if (!add) pins.remove(id);
    save();
    rows(p.rows, false);
    for (int i = 0; i < entries.size(); i++) if (entries.get(i)[0].equals(id)) sel = i;
    say(add ? "Pinned to My list" : "Removed from My list");
  }

  void search(boolean catalog) {
    EditText edit = new EditText(p);
    edit.setSingleLine();
    edit.setText(catalog ? "" : filter);
    edit.setHint(catalog ? "Artist, song or genre" : "Filter your stations");
    AlertDialog dialog =
        new AlertDialog.Builder(p)
            .setTitle(catalog ? "Add station" : "Search stations")
            .setView(edit)
            .setNegativeButton("Cancel", null)
            .setPositiveButton(
                "Search",
                (d, k) -> {
                  String q = edit.getText().toString().trim();
                  showSide();
                  if (catalog && !q.isEmpty()) {
                    say("Searching Pandora…");
                    p.request(
                        "search",
                        q,
                        "",
                        0,
                        j -> {
                          filter = q;
                          rows(j.getJSONArray("results"), true);
                          say(
                              entries.isEmpty()
                                  ? "No matches"
                                  : "Select a result to add and play it.");
                        });
                  } else {
                    filter = q;
                    rows(p.rows, false);
                  }
                })
            .create();
    dialog.show();
    edit.requestFocus();
  }

  void select() {
    if (popup > 0) {
      int which = popup;
      popup = 0;
      if (which == 1) {
        setMode(choice);
        if (viz == 7) full = false;
        save();
        if (p.track == null) say(modes[selected()] + " selected. Choose a station to listen.");
      }
      if (which == 2)
        switch (choice) {
          case 0:
            theme = (theme + 1) % 3;
            setArt(cover);
            save();
            popup = 2;
            break;
          case 1:
            toggleLyrics();
            popup = 2;
            break;
          case 2:
            menu(1);
            break;
          case 3:
            editIndex = 0;
            removeAction = false;
            menu(5);
            break;
          case 4:
            autoHideStations = !autoHideStations;
            save();
            popup = 2;
            break;
          case 5:
            popup = 2;
            p.updates.check(true);
            break;
          case 6:
            popup = 2;
            p.updates.toggle();
            break;
          case 7:
            menu(4);
            break;
        }
      if (which == 4 && choice == 1) {
        pins.clear();
        prefs.edit().remove("last").apply();
        save();
        p.logout();
      }
      return;
    }
    if (zone == 3) {
      pin(p.stationId);
      return;
    }
    if (zone == 2) {
      if (sel == -2) {
        search(false);
        return;
      }
      if (sel == -1) {
        search(true);
        return;
      }
      if (sel >= entries.size()) {
        menu(2);
        return;
      }
      String[] row = entries.get(sel);
      p.choose(row[0], row[1]);
      return;
    }
    if (zone == 1) {
      switch (col) {
        case 0:
          toggleStations();
          break;
        case 1:
          menu(1);
          break;
        case 2:
          toggleLyrics();
          break;
        case 3:
          menu(2);
          break;
        case 4:
          menu(3);
          break;
      }
      return;
    }
    if (col == 5) {
      expand();
      return;
    }
    if (p.track == null) {
      showSide();
      return;
    }
    if (col == 2) {
      p.toggle();
      return;
    }
    if (col == 3) {
      p.skip();
      return;
    }
    if (!p.track.optBoolean(col == 1 ? "can_snooze" : "can_rate")) {
      say("Pandora hasn’t enabled this action for this track.");
      return;
    }
    PlaybackControls button = PlaybackControls.values()[col];
    p.act(button.command, button.rating);
  }

  void toggleLyrics() {
    lyrics = !lyrics;
    save();
    if (lyrics && p.lrc.length() == 0) p.fetchLyrics();
    say(lyrics ? "Synced lyrics on" : "Synced lyrics off");
  }

  boolean key(int key, int repeat) {
    if (popup == 5) return manageKey(key, repeat);
    if (key == KEYCODE_DPAD_LEFT && popup == 0 && full) {
      if (repeat == 0) toggleLyrics();
      return true;
    }
    if (full && popup == 0) {
      if (key == KEYCODE_BACK || key == KEYCODE_DPAD_UP || key == KEYCODE_DPAD_DOWN) {
        full = false;
        notice = "";
      } else if (key == KEYCODE_DPAD_RIGHT) {
        if (repeat % 5 == 0) {
          setMode(rotation.nextSelection());
          save();
          say(rotation.random ? "Random   ·   30s" : modes[selected()]);
        }
      } else if (key == KEYCODE_DPAD_CENTER || key == KEYCODE_ENTER) {
        if (repeat == 0) p.toggle();
      } else if (key == KEYCODE_MENU) menu(1);
      else return false;
      invalidate();
      return true;
    }
    if (key == KEYCODE_BACK) {
      if (popup > 0) popup = 0;
      else if (full) full = false;
      else if (results || !filter.isEmpty()) library();
      else if (zone == 2) {
        if (p.track == null) return false;
        zone = 0;
        col = 2;
      } else showSide();
    } else if (key == KEYCODE_MENU) {
      if (repeat == 0 && popup == 0 && launchGrid() && !results && sel >= 0 && sel < entries.size())
        pin(entries.get(sel)[0]);
      else if (repeat == 0) menu(popup == 1 ? 0 : 1);
    } else if (key == KEYCODE_DPAD_CENTER || key == KEYCODE_ENTER) {
      if (repeat == 0) select();
    } else if (key >= 19 && key <= 22) {
      boolean up = key == 19, down = key == 20, left = key == 21, right = key == 22;
      int dir = left || up ? -1 : 1;
      if (popup > 0) {
        int len = options().length;
        choice = (choice + dir + len) % len;
      } else if (launchGrid()) {
        grid.reveal(sel);
        sel = grid.move(sel, left ? -1 : right ? 1 : 0, up ? -1 : down ? 1 : 0);
        grid.reveal(sel);
        notice = "";
      } else if (zone == 2) {
        if (right && sel == -2) sel = -1;
        else if (left && sel == -1) sel = -2;
        else if (right) {
          zone = p.track != null && sel >= 0 && sel < entries.size() ? 0 : 1;
          col = 0;
        } else if (left && !results && sel >= 0 && sel < entries.size() && repeat == 0)
          pin(entries.get(sel)[0]);
        else if (up && sel < 0) {
          zone = 1;
          col = 0;
        } else if (down && sel == entries.size()) {
          zone = 0;
          col = 2;
        } else if (up || down) sel = sel < 0 ? 0 : sel == 0 && up ? -2 : sel + dir;
      } else if (zone == 1) {
        if (down) {
          if (col == 0 && side) showSide();
          else {
            zone = 0;
            col = 2;
          }
        } else if (left && col == 0) openStations();
        else if (left || right) {
          col = max(0, min(4, col + dir));
          if (col >= 3)
            say(col == 3 ? "Settings" : "Remote controls");
          else say("");
        }
      } else if (zone == 3) {
        if (left) showSide();
        else {
          zone = up || right ? 1 : 0;
          col = zone == 1 ? 1 : 2;
        }
      } else if (up) {
        if (col == 2 && p.track != null) {
          zone = 3;
          col = 0;
        } else {
          zone = 1;
          col = col == 5 ? 3 : 1;
        }
      } else if (down) expand();
      else if (left || right) {
        PlaybackControls next = PlaybackControls.move(col, dir);
        if (next == null) {
          if (repeat == 0) openStations();
        } else {
          col = next.ordinal();
          say(next.label);
        }
      }
    } else return false;
    invalidate();
    return true;
  }

  void playing() {
    if (p.track != null && p.stationId != null && !p.stationId.startsWith("SF:"))
      prefs.edit().putString("last", p.stationId).apply();
    setArt(p.art);
    invalidate();
  }

  void stationSelected() {
    if (autoHideStations && side) closeStations();
    if (results) {
      filter = "";
      results = false;
      rows(p.rows, false);
      p.request(
          "stations",
          "",
          "",
          0,
          j -> {
            p.rows = j.getJSONArray("rows");
            rows(p.rows, false);
          });
    }
  }
}
