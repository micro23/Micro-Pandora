package org.micro23.micropandora.tv32;

import android.app.Dialog;
import android.graphics.drawable.ColorDrawable;
import android.view.*;
import android.widget.*;
import android.graphics.*;
import java.io.*;
import org.json.JSONArray;
import org.json.JSONObject;

/** Offline, data-only skin catalog. Keep the last selection and only its active layers. */
final class WinampSkins {
  final Deck deck;
  final WinampEqualizer eq;
  final RectF bounds = new RectF();
  JSONArray rows;
  String[] names;
  int index;
  volatile int revision;
  float aspect;
  boolean compact;
  static final int VOLUME = 18, PREVIOUS = 20, TIME = 21, PANEL = 8;
  static final int MENU_TARGET = 22;
  static final int MAIN = 9, FILE = 10, PLAY = 11, OPTIONS = 12, VIEW = 13, INFO = 14;
  private static final String[] TITLES = {"Winamp", "File", "Play", "Options", "View", "Track information"};
  static boolean isMenu(int id) { return id >= MAIN && id <= INFO; }
  static String menuTitle(int id) { return TITLES[id-MAIN]; }

  // The separately staged demo has a local sample library and no account.
  boolean sampleLibrary() { return false; }

  String[] menuRows(int id) {
    switch (id) {
      case MAIN:
        return new String[]{"Skins", "File", "Play", "Options", "View", "Track information"};
      case FILE:
        if (sampleLibrary()) {
          String[] stations = new String[deck.entries.size()];
          for (int i=0;i<stations.length;i++) stations[i]=(i+1)+".  "+deck.entries.get(i)[1];
          return stations;
        }
        return new String[]{"Playlist Editor", "Find station", deck.p.personalActive ? "Add audio" : "Add station"};
      case PLAY:
        return new String[]{deck.running ? "Pause" : "Play", "Volume",
            deck.p.personalActive ? "Playlist Editor" : "Previous station",
            deck.p.liveRadio() ? "Track information" : "Next track"};
      case OPTIONS:
        return new String[]{"Skins", "Equalizer", "Volume", timeAction(), "Visualizer"};
      case VIEW:
        return new String[]{deck.side && !deck.full ? "Hide playlist" : "Playlist Editor",
            compact ? "Restore player" : "Windowshade", "Visualizer", "Track information"};
      case INFO:
        return new String[]{"Title   ·   "+deck.val("name"), "Artist   ·   "+deck.val("artist"),
            "Album   ·   "+deck.val("album"), "Station   ·   "+deck.p.station, "Done"};
      default: throw new IllegalArgumentException("Unknown player menu");
    }
  }

  void chooseMenu(int id, int row) {
    deck.menu(0);
    if (deck.skins!=this || deck.p.deck!=deck || row<0 || row>=menuRows(id).length) return;
    switch (id) {
      case MAIN:
        if (row==0) picker();
        else deck.menu(MAIN+row);
        break;
      case FILE:
        if (sampleLibrary()) { deck.full=false; deck.side=true; deck.activateTarget(2,row,false); }
        else if (row==0) deck.openStations();
        else if (row==1) { deck.showSide(); deck.filterSavedStations(); }
        else deck.activateTarget(2,-1,false);
        break;
      case PLAY:
        if (row==0) deck.activateTarget(0,2,false);
        else if (row==1) deck.menu(PANEL);
        else if (row==2) {
          if (deck.p.personalActive) deck.openStations();
          else deck.previousStation();
        } else if (deck.p.liveRadio()) deck.menu(INFO);
        else deck.activateTarget(0,3,false);
        break;
      case OPTIONS:
        if (row==0) picker();
        else if (row==1) eq.open();
        else if (row==2) deck.menu(PANEL);
        else if (row==3) toggleTime();
        else deck.menu(1);
        break;
      case VIEW:
        if (row==0 && sampleLibrary() && deck.full) { deck.full=false; deck.side=true; }
        else if (row==0) deck.activateTarget(1,0,false);
        else if (row==1) toggleShade();
        else if (row==2) deck.menu(1);
        else deck.menu(INFO);
        break;
      case INFO: break;
    }
  }

  static final int MUTE = 0, LOWER = 1, RAISE = 2, SHOW = 3;
  int level = 100;
  private int restore = 100;

  String volumeLabel() {
    return level == 0 ? "Muted" : "Volume  " + level + "%";
  }

  void volume(int action) {
    if (deck.skins != this || deck.p.deck != deck) return;
    if (action == SHOW) { deck.menu(PANEL); return; }
    int next = action == MUTE ? (level == 0 ? restore : 0)
        : Math.max(0,Math.min(100, level + (action == RAISE ? 5 : -5)));
    try {
      deck.p.setPlayerLevel(next);
    } catch (IllegalStateException unavailable) {
      deck.say("Player volume unavailable");
      return;
    }
    level = next;
    if (level > 0) restore = level;
    if (deck.popup == 0) deck.hint(volumeLabel());
    deck.invalidate();
  }

  void leave() {
    eq.release();
    if (level == 100 || deck.p.deck != deck) return;
    deck.p.pause();
    deck.p.intent.autoplay = false;
    deck.p.setPlayerLevel(100);
    deck.say("Playback paused. Winamp volume reset.");
  }

  void toggleShade() {
    if (rows == null || deck.skins != this) return;
    compact = !compact;
    deck.zone = 0;
    deck.col = PlaybackControls.PLAY.ordinal();
    deck.full = false;
    load(index);
    deck.invalidate();
  }
  Bitmap playlist;
  int list, listInk, selection, selectedInk, button, buttonInk, display;
  Part[] parts = new Part[0];
  static final class Slider {
    final boolean vertical, reverse, knob;
    final float thumbW, thumbH, trackW, trackH, opacity;
    final int frames, columns;
    final Bitmap track, thumb, pressed;
    final Rect source = new Rect();

    Slider(WinampSkins owner, JSONObject spec) {
      vertical = spec.optBoolean("vertical");
      reverse = spec.optBoolean("reverse");
      knob = spec.optBoolean("knob");
      thumbW = (float)spec.optDouble("thumbW");
      thumbH = (float)spec.optDouble("thumbH");
      trackW = (float)spec.optDouble("trackW");
      trackH = (float)spec.optDouble("trackH");
      opacity = (float)spec.optDouble("opacity",1);
      frames = spec.optInt("frames",1);
      columns = spec.optInt("columns",1);
      track = owner.read(spec.optString("track"));
      thumb = owner.read(spec.optString("thumb"));
      pressed = owner.read(spec.optString("pressed"));
    }
  }

  void slider(Slider s,float value,float x,float y,float w,float h,boolean active) {
    float t = Math.max(0,Math.min(1,s.reverse ? 1-value : value));
    float cx=x+w/2, cy=y+h/2;
    deck.brush.setColor(Color.WHITE);
    deck.brush.setAlpha(Math.round(255*s.opacity));
    if (s.track != null) {
      int frame = Math.round(t*(s.frames-1));
      int fw = s.track.getWidth()/s.columns, fh = s.track.getHeight()/((s.frames+s.columns-1)/s.columns);
      int start = frame%s.columns*fw, top = frame/s.columns*fh;
      s.source.set(start,top,start+fw,top+fh);
      float dx=w*s.trackW/2, dy=h*s.trackH/2;
      bounds.set(cx-dx,cy-dy,cx+dx,cy+dy);
      deck.c.drawBitmap(s.track,s.source,bounds,deck.brush);
    }
    Bitmap cap = active && s.pressed!=null ? s.pressed : s.thumb;
    if (cap != null) {
      float a=w*s.thumbW,b=h*s.thumbH;
      float left=x+(w-a)*(s.vertical ? .5f : t), top=y+(h-b)*(s.vertical ? 1-t : .5f);
      bounds.set(left,top,left+a,top+b);
      if (s.knob) {
        deck.c.save();
        deck.c.rotate((t-.5f)*270,cx,cy);
      }
      deck.c.drawBitmap(cap,null,bounds,deck.brush);
      if (s.knob) deck.c.restore();
    }
    deck.brush.setAlpha(255);
  }

  static final class Part {
    final String action, normal, pressed, when;
    final float x,y,w,h,spin;
    Bitmap idle, down;
    Slider control;
    Part(JSONArray a) {
      normal = a.optString(5);
      // The original catalog reuses transport actions on the Modern menu strip.
      action = normal.endsWith("-menuPlay.webp") ? "menuPlay"
          : normal.endsWith("-menuFile.webp") ? "menuFile"
          : normal.endsWith("-menuView.webp") ? "menuView"
          : normal.endsWith("-menuOptions.webp") ? "menuOptions" : a.optString(0);
      x = (float)a.optDouble(1);
      y = (float)a.optDouble(2);
      w = (float)a.optDouble(3);
      h = (float)a.optDouble(4);
      pressed = a.optString(6);
      when = a.optString(7);
      spin = (float)a.optDouble(8);
    }
  }
  int body, ink, trim;
  Label[] labels = new Label[0];

  static final class Label {
    final String text;
    final float x,y,w,h;
    final int color;
    final boolean center;
    Label(JSONArray a) {
      text = a.optString(0);
      x = (float)a.optDouble(1);
      y = (float)a.optDouble(2);
      w = (float)a.optDouble(3);
      h = (float)a.optDouble(4);
      color = Color.parseColor(a.optString(5));
      center = a.optBoolean(6);
    }
  }

  WinampSkins(Deck d) {
    deck = d;
    eq = new WinampEqualizer(this);
    try (BufferedReader in = new BufferedReader(new InputStreamReader(
        d.p.getAssets().open("winamp/Catalog.js"), "UTF-8"))) {
      String data = in.readLine();
      rows = new JSONArray(data.substring(data.indexOf('[')));
      names = new String[rows.length()];
      for (int i=0; i<names.length; i++) names[i] = rows.getJSONArray(i).getString(0);
      load(d.prefs.getInt("winampSkin",0));
    } catch (Exception ex) {
      names = new String[]{"Winamp Classic"};
      body = 0xff28283d;
      ink = Color.GREEN;
      trim = 0xffffd54a;
    }
  }

  private void load(int id) {
    index = id >= 0 && id < names.length ? id : 0;
    JSONArray skin = rows.optJSONArray(index);
    body = Color.parseColor(skin.optString(2));
    ink = TransportPalette.readable(Color.parseColor(skin.optString(3)), 0xff292933, Color.WHITE);
    trim = TransportPalette.readable(Color.parseColor(skin.optString(4)), Color.BLACK, 0xffffd54a);
    JSONArray shade = compact ? skin.optJSONArray(16) : null;
    compact = shade != null;
    JSONArray fields = compact ? shade.optJSONArray(1) : skin.optJSONArray(5);
    JSONArray layers = compact ? shade.optJSONArray(2) : skin.optJSONArray(6);
    labels = new Label[fields.length()];
    for (int i=0; i<labels.length; i++) labels[i] = new Label(fields.optJSONArray(i));
    aspect = (float)(compact ? shade.optDouble(0) : skin.optDouble(1));
    list = Color.parseColor(skin.optString(9));
    listInk = readable(Color.parseColor(skin.optString(10)),list);
    selection = Color.parseColor(skin.optString(11));
    selectedInk = readable(Color.parseColor(skin.optString(12)),selection);
    button = Color.parseColor(skin.optString(13));
    buttonInk = readable(Color.parseColor(skin.optString(14)),button);
    display = Color.parseColor(skin.optString(15));
    playlist = null;
    parts = new Part[0];
    int token = ++revision;
    deck.p.io.execute(() -> {
      Part[] next = new Part[layers.length()];
      for (int i=0; i<next.length; i++) {
        if (revision != token) return;
        Part layer = next[i] = new Part(layers.optJSONArray(i));
        layer.idle = read(layer.normal);
        layer.down = read(layer.pressed);
        JSONObject control = layers.optJSONArray(i).optJSONObject(10);
        if (control!=null) layer.control = new Slider(this,control);
      }
      Bitmap pl = read(skin.optString(7));
      deck.p.ui(() -> {
        if (token != revision || deck.skins != this) return;
        parts = next;
        playlist = pl;
        deck.invalidate();
      });
    });
  }

  static int readable(int fg, int bg) {
    return TransportPalette.readable(fg,bg,Color.luminance(bg) > .179 ? Color.BLACK : Color.WHITE);
  }

  Bitmap read(String file) { return file.isEmpty() ? null : deck.asset("winamp/" + file); }

  void picture(Bitmap layer,float x,float y,float w,float h) {
    bounds.set(x,y,x+w,y+h);
    deck.brush.setColor(Color.WHITE);
    deck.c.drawBitmap(layer,null,bounds,deck.brush);
  }

  void window(Bitmap image, float x,float y,float w,float h) {
    if (image == null) deck.bevel(x,y,w,h,deck.panel);
    else picture(image,x,y,w,h);
  }

  void preview(int id) {
    if (rows == null || names.length < 2 || deck.skins != this) return;
    int next = (id + names.length) % names.length;
    if (next == index) return;
    load(next);
    deck.paletteTheme = -1;
    deck.setArt(deck.p.art);
  }

  void select(int id) {
    preview(id);
    if (deck.skins == this) deck.prefs.edit().putInt("winampSkin",index).apply();
  }

  // Keep the player visible while browsing. Only an explicit selection persists.
  void picker() {
    if (rows == null || deck.skins != this) return;
    int original = index;
    Dialog dialog = new Dialog(deck.p, android.R.style.Theme_Material_NoActionBar);
    Window window = dialog.getWindow();
    window.setBackgroundDrawable(new ColorDrawable(Color.TRANSPARENT));
    window.clearFlags(WindowManager.LayoutParams.FLAG_DIM_BEHIND);
    window.setGravity(Gravity.LEFT | Gravity.CENTER_VERTICAL);
    LinearLayout panel = new LinearLayout(deck.p);
    panel.setOrientation(LinearLayout.VERTICAL);
    panel.setPadding(6,6,6,6);
    TextView title = new TextView(deck.p);
    title.setTextSize(16);
    title.setGravity(Gravity.CENTER);
    title.setPadding(4,16,4,16);
    panel.addView(title,-1,-2);
    ListView menu = new ListView(deck.p);
    menu.setDividerHeight(0);
    menu.setSelector(new ColorDrawable(Color.TRANSPARENT));
    panel.addView(menu,new LinearLayout.LayoutParams(-1,0,1));
    TextView hint = new TextView(deck.p);
    hint.setText("OK  Save   •   Back  Cancel");
    hint.setGravity(Gravity.CENTER);
    hint.setTextSize(13);
    hint.setPadding(4,14,4,14);
    panel.addView(hint,-1,-2);
    Runnable repaint = () -> {
      panel.setBackgroundColor(button);
      title.setBackgroundColor(display);
      title.setTextColor(readable(ink,display));
      title.setText((index > 40 ? "COLOR" : "SKIN") + "    " + (index+1) + " / " + names.length);
      menu.setBackgroundColor(list);
      hint.setTextColor(buttonInk);
      menu.invalidateViews();
    };
    menu.setAdapter(new ArrayAdapter<String>(deck.p,android.R.layout.simple_list_item_1,names) {
      @Override public View getView(int pos, View recycled, ViewGroup parent) {
        TextView row = recycled == null ? new TextView(deck.p) : (TextView)recycled;
        row.setTextSize(15);
        row.setPadding(24,15,18,15);
        row.setText((pos == original ? "✓  " : "") + names[pos]);
        row.setBackgroundColor(pos == index ? selection : list);
        row.setTextColor(pos == index ? selectedInk : listInk);
        return row;
      }
    });
    menu.setSelection(original);
    repaint.run();
    dialog.setOnKeyListener((view,key,event) -> {
      int step;
      switch (key) {
        case KeyEvent.KEYCODE_DPAD_DOWN: step = 1; break;
        case KeyEvent.KEYCODE_DPAD_UP: step = -1; break;
        case KeyEvent.KEYCODE_DPAD_RIGHT: step = 10; break;
        case KeyEvent.KEYCODE_DPAD_LEFT: step = -10; break;
        case KeyEvent.KEYCODE_ENTER:
        case KeyEvent.KEYCODE_DPAD_CENTER:
          if (event.getAction() == KeyEvent.ACTION_UP) {
            select(index);
            dialog.dismiss();
          }
          return true;
        default: return false;
      }
      if (event.getAction() == KeyEvent.ACTION_DOWN) {
        preview(index + step);
        menu.setSelection(index);
        repaint.run();
      }
      return true;
    });
    menu.setOnItemClickListener((parent,view,pos,id) -> {
      select(pos);
      dialog.dismiss();
    });
    dialog.setOnCancelListener(d -> preview(original));
    dialog.setContentView(panel);
    dialog.show();
    window.setLayout(Math.max(deck.getWidth()/4, (int)(210*deck.getResources().getDisplayMetrics().density)),
        WindowManager.LayoutParams.MATCH_PARENT);
    menu.requestFocus();
  }

  private String title, artist, album, station, song, details;

  boolean remaining;
  private int secondsLeft = -1;
  private String countdown;

  boolean hasClock() {
    if (deck.duration <= 0 || deck.p.liveRadio()) return false;
    for (Label field : labels) if ("{elapsed}".equals(field.text)) return true;
    return false;
  }

  String timeAction() {
    return !hasClock() ? "Clock unavailable" : remaining ? "Show elapsed time" : "Show remaining time";
  }

  void toggleTime() {
    if (!hasClock()) { deck.say(timeAction()); return; }
    remaining = !remaining;
    deck.invalidate();
  }

  String clockText() {
    if (!remaining || deck.duration <= 0 || deck.p.liveRadio()) return deck.elapsed;
    int left = Math.max(0, deck.duration - deck.pos) / 1000;
    if (secondsLeft != left) {
      secondsLeft = left;
      countdown = "−" + deck.p.stamp(left * 1000);
    }
    return countdown;
  }

  private void refreshCredits() {
    String name = deck.val("name"), performer = deck.val("artist"), record = deck.val("album");
    String source = deck.p.station == null ? "" : deck.p.station;
    if (name.equals(title) && performer.equals(artist) && record.equals(album) && source.equals(station)) return;
    title = name;
    artist = performer;
    album = record;
    station = source;
    java.util.LinkedHashSet<String> fields = new java.util.LinkedHashSet<>();
    fields.add(artist);
    fields.add(album);
    fields.add(station);
    fields.remove("");
    fields.remove(title);
    details = android.text.TextUtils.join("  ·  ", fields);
    song = details.isEmpty() ? title : title.isEmpty() ? details : title + "  ·  " + details;
  }

  boolean draw(float cx, float cy, float width, float height) {
    if (parts.length == 0) return false;
    float w = Math.min(width,height*aspect), h = w/aspect;
    float left = cx-w/2, top = cy-h/2;
    for (Part part:parts) {
      if (part.when.equals("playing") && !deck.running || part.when.equals("!playing") && deck.running) continue;
      float x=left+w*part.x, y=top+h*part.y, a=w*part.w, b=h*part.h;
      int zone=-1, item=-1;
      switch (part.action) {
        case "play": zone=deck.running ? 15 : 0; item=deck.running ? 1 : 2; break;
        case "pause": zone=deck.running ? 0 : 15; item=deck.running ? 2 : 0; break;
        case "stop": zone=15; item=0; break;
        case "next": if (!deck.p.liveRadio()) { zone=0; item=3; } break;
        case "previous": if (!deck.p.personalActive) { zone=PREVIOUS; item=0; } break;
        case "menuPlaylist": case "playlist": case "library": case "open": zone=1; item=0; break;
        case "video": case "cover": zone=1; item=1; break;
        case "shade": case "minimize": zone=14; item=0; break;
        case "spectrum": zone=1; item=deck.phone.adaptive && !part.normal.isEmpty() ? 1 : 2; break;
        case "eq": case "drawer": zone=16; item=0; break;
        case "config": zone=1; item=4; break;
        case "menuPlay": zone=MENU_TARGET; item=PLAY; break;
        case "menuFile": zone=MENU_TARGET; item=FILE; break;
        case "menuOptions": zone=MENU_TARGET; item=OPTIONS; break;
        case "menuView": zone=MENU_TARGET; item=VIEW; break;
        case "info": zone=MENU_TARGET; item=INFO; break;
        case "menu": case "skins": zone=13; item=0; break;
        case "volume": zone=VOLUME; item=SHOW; break;
        case "mute": zone=VOLUME; item=MUTE; break;
        case "quieter": zone=VOLUME; item=LOWER; break;
        case "louder": zone=VOLUME; item=RAISE; break;
        case "bookmark": zone=3; item=0; break;
      }
      boolean focus = zone>=0 && deck.focus(zone,item) && deck.popup==0;
      Bitmap art = (focus || zone==VOLUME && item==MUTE && level==0) && part.down!=null ? part.down : part.idle;
      if (art!=null) {
        if (part.spin!=0) {
          deck.c.save();
          deck.c.rotate((deck.pos*.001f*part.spin)%360,x+a/2,y+b/2);
        }
        picture(art,x,y,a,b);
        if (part.spin!=0) deck.c.restore();
      }

      if (zone>=0 && deck.popup==0 && !deck.full) {
        deck.target(zone,item,x,y,a,b);
        if (focus) deck.outline(x-1,y-1,a+2,b+2,0,true);
      }
      if (part.action.equals("spectrum") && part.normal.isEmpty() && deck.viz!=7) {
        float step=a/deck.levels.length;
        for (int j=0;j<deck.levels.length;j++) {
          float value=Math.min(b,Math.max(1,deck.levels[j]*b));
          deck.round(x+j*step,y+b-value,.78f*step,value,0,readable(ink,display));
        }
      } else if (part.action.equals("cover") && deck.cover!=null) {
        picture(deck.cover,x,y,a,b);
      } else if (part.control!=null) {
        boolean volume = part.action.equals("volume");
        if (volume || !deck.p.liveRadio())
          slider(part.control,volume ? level/100f : deck.pos/(float)Math.max(1,deck.duration),x,y,a,b,focus);
      }
    }
    bounds.set(left,top,left+w,top+h);
    refreshCredits();
    for (Label field : labels) {
      String value = field.text;
      switch (value) {
        case "{title}": value = title; break;
        case "{song}": value = song; break;
        case "{remaining}": value = deck.p.stamp(deck.duration-deck.pos); break;
        case "{artist}": value = details; break;
        case "{elapsed}": value = clockText(); break;
        case "{duration}": value = deck.total; break;
      }
      if (value == null || value.isEmpty()) continue;
      float x = bounds.left + w*field.x, y = bounds.top + h*field.y;
      float size = h*field.h*.8f;
      if ("{elapsed}".equals(field.text)) {
        if (deck.popup == 0 && !deck.full && hasClock()) deck.target(TIME,0,x,y,w*field.w,h*field.h);
        size = Math.min(size,w*field.w/(.66f*value.length()));
      }
      deck.text(value, field.center ? x + w*field.w/2 : x, y + h*field.h/2,
          size,index>=41 ? ink : field.color,w*field.w,field.center,false,false);
    }
    return true;
  }
}
