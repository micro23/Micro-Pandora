package org.micro23.micropandora.tv32;

import static android.view.KeyEvent.*;
import static java.lang.Math.*;
import static org.micro23.micropandora.tv32.StationGrid.radio;
import org.micro23.micropandora.tv32.StationGrid.Section;

import android.app.ActivityManager;
import android.app.AlertDialog;
import android.content.*;
import android.graphics.*;
import android.graphics.drawable.GradientDrawable;
import android.os.*;
import android.text.*;
import android.view.*;
import android.view.accessibility.AccessibilityNodeInfo;
import android.view.accessibility.AccessibilityNodeProvider;
import android.view.accessibility.AccessibilityEvent;
import android.view.accessibility.AccessibilityManager;
import android.view.inputmethod.EditorInfo;
import android.widget.*;
import java.util.*;
import org.json.*;

final class Deck extends View implements Choreographer.FrameCallback {
  final Player p;
  final Field field;
  final ImageView background;
  final SharedPreferences prefs;
  final Typeface sans, icons;
  Bitmap birds, horizon;
  private boolean requestedHorizon;
  boolean reportedGrid;
  final Paint brush = new Paint(7);
  int[] palette;
  AlbumPalette visualColors=AlbumPalette.DEFAULT;
  private int orbitGlow;
  private Bitmap paletteCover;
  WinampSkins skins;
  final WinampPhone phone = new WinampPhone(this);
  int paletteTheme=-1;
  boolean originalCover, shadedForEffects;
  int ink, muted, panel, shell, accent;
  TransportPalette transport = new TransportPalette(0, false, 0, 0, 0);
  final String[] marks = {"󰄧", "󰥛", "󰀘", "󱗆", "󰋁", "󰙴", "󰜋", "󰎊", "󰒝"};
  final String[] tools = {"󰒓", "󰋗"};
  final String[] footer = {"󰔒", "󰎈", "󰐊", "󰒭", "󰔔"};
  final String[] vizOptions;
  final boolean orbitComparison, directPresentationDevice;
  private final String platform, processAbi;
  private Runnable unregisterBack;
  int theme, viz, orbitVariant;
  boolean immediateVisuals, directVisuals;
  long backdropRevision;

  int visualizerChoice() {
    return selected();
  }
  String visualizerName() {return vizOptions[visualizerChoice()];}
  void chooseVisualizer(int i) {
    setMode(i);
  }
  void nextVisualizer() {
    // Off stays in the picker. Private builds retain their extra comparison choices.
    chooseVisualizer(orbitComparison ? (visualizerChoice() + 1) % vizOptions.length
                                     : rotation.nextSelection());
  }
  final Shuffle rotation = new Shuffle();

  int selected() {
    return OrbitComparison.choice(orbitVariant,viz,rotation.random,immediateVisuals,directVisuals);
  }

  void setMode(int id) {
    orbitVariant = OrbitComparison.variant(id,orbitComparison);
    immediateVisuals = OrbitComparison.immediate(id,orbitComparison);
    directVisuals = OrbitComparison.surface(id,orbitComparison);
    int next = OrbitComparison.mode(id,orbitComparison);
    // Changing only the shader/geometry path cannot reset the Orbit clock
    // or enter the random bag. Retain the same underlying renderer mode.
    if ((next == 2 || next == 5) && next == viz && !rotation.random) return;
    boolean wasOff = viz == 7;
    viz = rotation.choose(next);
    if (wasOff != (viz == 7) && p.deck == this) {
      p.updateAnalysis();
      env = new Envelope();
      levels = env.display;
      updateSurface();
    }
    // A mode change can leave the current track and its decoded artwork intact.
    if (paletteCover != null && wasOff != (viz == 7)) setArt(p.art);
  }

  boolean side, lyrics, full, results, autoHideStations;
  int zone = 0, col = 2, sel = 0, start = 0, popup = 0, choice = 0;
  String filter = "", catalogQuery = "", notice = "";
  private StationGrid.Filter filterResults;
  private static final Section[] SECTIONS = Section.values();
  private Section section = Section.ALL;
  private final ArrayList<String> recent = new ArrayList<>();
  private String recentKey = "";
  private boolean filtered() { return section != Section.ALL || !filter.isEmpty(); }
  private String radioScope = "";
  private final Set<String> pendingPins = new HashSet<>();
  final Map<String, JSONArray> savedRadio = new HashMap<>();
  private JSONArray catalogRows;
  AlertDialog catalogDialog;
  final String versionLabel;
  long until;
  final ArrayList<String[]> entries = new ArrayList<>();
  final Set<String> pins = new HashSet<>();
  final Set<String> radioPins = new HashSet<>();
  private final Set<String> radioAdded = new HashSet<>();
  Bitmap cover;
  Canvas c;
  int pos, duration;
  Envelope env = new Envelope();
  final FullScreen immersive = new FullScreen();
  final LyricStrip lyricStrip = new LyricStrip();
  Flight flight;
  int lastTrack = -1;
  float[] levels = env.display;
  boolean running;
  static final int WHITE = 0xfffcfaff;

  Deck(Player owner, ImageView bg, Field f) {
    super(owner);
    p = owner;
    versionLabel = "Micro-Pandora " + p.installedRelease();
    field = f;
    background = bg;
    boolean comparison = false;
    try {
      android.content.pm.ApplicationInfo app = p.getPackageManager().getApplicationInfo(
          p.getPackageName(), android.content.pm.PackageManager.GET_META_DATA);
      comparison = app.metaData != null && app.metaData.getBoolean(OrbitComparison.MANIFEST_FLAG);
    } catch (android.content.pm.PackageManager.NameNotFoundException ignored) {}
    orbitComparison = comparison;
    String[] standard = {"Spectrum", "Mirror", "Orbit", "Starling", "Echo", "Nebula", "Prism", "Off", "Random"};
    vizOptions = comparison ? new String[] {"Spectrum", "Mirror", "Orbit", "Starling", "Echo",
        "Nebula", "Prism", "Off", "Random", OrbitComparison.CLIPPED_LABEL, OrbitComparison.INDEXED_LABEL,
        "Orbit: Immediate Swap", "Nebula: Immediate Swap", "Orbit: Direct Surface", "Nebula: Direct Surface"}
        : standard;
    platform = TvCompatibility.platform(p.fireTv(), p.chromeOs(), Build.VERSION.RELEASE, Build.VERSION.SDK_INT);
    String abi = Updates.nativeAbi();
    processAbi = abi.isEmpty() ? "No matching ARM update" : abi;
    int reportedGles = 0;
    try {
      ActivityManager activity = p.getSystemService(ActivityManager.class);
      android.content.pm.ConfigurationInfo configuration =
          activity == null ? null : activity.getDeviceConfigurationInfo();
      if (configuration != null) reportedGles = configuration.reqGlEsVersion;
    } catch (RuntimeException ignored) {} // Unknown capability. Try the real context.
    field.graphics.reportedVersion(reportedGles);
    directPresentationDevice = !orbitComparison && DirectPresentationPolicy.supportedFireTv(
        Build.MANUFACTURER, Build.MODEL, Build.DEVICE, reportedGles);
    if (orbitComparison || directPresentationDevice)
      field.prepareDirect((FrameLayout) field.getParent(), background);
    prefs = p.getSharedPreferences("stage", 0);
    loadPins();
    // Read defaults only for unset keys; upgrades respect any saved selection.
    setMode(prefs.getInt("mode", Shuffle.RANDOM_SELECTION));
    theme = AlbumBackdrop.saved(prefs.getInt("theme", AlbumBackdrop.COVER));
    side = prefs.getBoolean("side", true);
    autoHideStations = prefs.getBoolean("autoHideStations", true);
    lyrics = prefs.getBoolean("lyrics", true);
    sans = Typeface.createFromAsset(p.getAssets(), "AdwaitaSans-Regular.ttf");
    icons = Typeface.createFromAsset(p.getAssets(), "JetBrainsMonoNLNerdFontMono-Regular.ttf");
    setContentDescription("Micro-Pandora station library");
    setFocusable(true);
    setFocusableInTouchMode(true);
    setArt(null);
  }

  Bitmap asset(String name) {
    try (java.io.InputStream in = p.getAssets().open(name)) {
      Bitmap image = BitmapFactory.decodeStream(in);
      if (image != null) image.prepareToDraw();
      return image;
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

  void setArt(TrackArtwork art) {
    Bitmap b = art == null ? null : art.cover;
    cover = b == null && p.liveRadio() ? stationArt.cached(val("logoKey")) : b;
    boolean original = AlbumBackdrop.original(theme, b != null);
    boolean effects = original && viz != 7;
    if (paletteTheme==theme && paletteCover==b && shadedForEffects==effects) return;
    originalCover=original;
    shadedForEffects=effects;
    paletteCover=b;
    backdropRevision++;
    paletteTheme=theme;
    boolean album = b != null && AlbumBackdrop.usesPalette(theme);
    visualColors=album ? art.colors : AlbumPalette.DEFAULT;
    // The glow follows the actual cover even on the plain dark/light stages.
    orbitGlow = b == null ? 0 : art.colors.orbitGlow();
    boolean light = theme == 2;
    ink = light ? 0xff18172c : WHITE;
    muted = light ? 0xff464158 : 0xffcfcadd;
    panel = light ? 0xd8ffffff : 0xc71d1e30;
    shell = light ? 0xe8f4f3ff : 0xc3090915;
    palette = new int[] {0xff6354ca, 0xff9183e3, 0xffffb5b0, 0xff98a3ee, 0xff5b52ae};
    background.setBackgroundColor(light ? 0xffdedfeb : 0xff121324);
    background.setImageBitmap(null);
    background.setForeground(null);
    int dominant = visualColors.colors[0];
    int companion = visualColors.colors[min(1, visualColors.colors.length - 1)];
    if (album) {
      palette = art.controls;
      // Reuse the decoded cover with the ImageView's existing center crop. The
      // gradient belongs to the image, behind the sharp sleeve and all controls.
      background.setImageBitmap(original ? b : art.backdrop);
      panel = alpha(mix(0xff151624, palette[0], .065f), 206);
    }
    if (original) {
      background.setForeground(new GradientDrawable(GradientDrawable.Orientation.TOP_BOTTOM,
          AlbumBackdrop.shading(dominant, effects)));
      shell = alpha(mix(0xff09090c, dominant, .10f), 221);
      muted = mix(WHITE, companion, .15f);
      accent = mix(companion, WHITE, .66f);
      panel = alpha(mix(0xff111114, dominant, .14f), 214);
    } else {
      accent = light ? 0xff64469b : mix(palette[2], WHITE, .32f);
    }
    if (classic()) {
      if (skins == null) skins = new WinampSkins(this);
      ink = skins.ink;
      muted = 0xffbdced6;
      accent = skins.trim;
      panel = mix(0xff171722, skins.body, .68f);
      shell = Color.BLACK;
      background.setBackgroundColor(Color.BLACK);
    }
    if (!classic() && skins != null) {
      skins.leave();
      skins = null;
    }
    transport = classic()
        ? new TransportPalette(skins.display, skins.ink, skins.trim, skins.button, skins.buttonInk,
            skins.selection, skins.selectedInk)
        : new TransportPalette(theme, b != null, dominant, companion, accent);
    float playX = CONTROL_X[PlaybackControls.PLAY.ordinal()];
    playGradient = new LinearGradient(playX - 16, 485, playX + 18, 507,
        transport.playStart, transport.playEnd, Shader.TileMode.CLAMP);
    int base = mix(panel, shell, .46f);
    int primary = original ? dominant : AlbumBackdrop.usesPalette(theme) ? palette[0] : accent;
    int secondary = original ? companion : AlbumBackdrop.usesPalette(theme) ? palette[3] : accent;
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
    if (grid.playlist != classic()) {
      StationGrid previous = grid;
      grid = new StationGrid(entries.size(), classic());
      grid.reveal(sel >= 0 && sel < entries.size() ? sel : previous.remembered);
    }
    stationFocus = light ? accent : mix(accent, WHITE, .38f);
    stationText = light ? WHITE : 0xff12111e;
    if (classic()) {
      stationFocus = skins.selection;
      stationText = skins.selectedInk;
    }
    invalidate();
  }

  android.content.SharedPreferences sourcePreferences() {
    return p.personalActive ? p.personal.prefs : prefs;
  }

  private void loadPins() {
    pins.clear();
    for (String id : sourcePreferences().getStringSet("pins", Collections.emptySet()))
      if (!radio(id)) pins.add(id);
    syncRadioScope();
  }

  private void syncRadioScope() {
    String scope = p.personalActive ? "" : p.radioScope;
    String key = p.personalActive ? "recent.personal" : scope.isEmpty() ? "" : "recent." + scope;
    if (!key.equals(recentKey)) {
      recentKey = key;
      recent.clear();
      if (!key.isEmpty()) try {
        JSONArray saved = new JSONArray(sourcePreferences().getString(key, "[]"));
        for (int i = 0; i < min(StationGrid.RECENT_LIMIT, saved.length()); i++)
          recent.add(saved.optString(i));
      } catch (JSONException ignored) {}
    }
    if (radioScope.equals(scope)) return;
    radioScope = scope;
    radioPins.clear();
    radioAdded.clear();
    pendingPins.clear();
    if (!scope.isEmpty()) {
      radioPins.addAll(prefs.getStringSet("radio.pins." + scope, Collections.emptySet()));
      radioAdded.addAll(prefs.getStringSet("radio.added." + scope, Collections.emptySet()));
      radioAdded.addAll(radioPins);
    }
  }

  void recordListen(String id) {
    if (recentKey.isEmpty() || !radioScope.equals(p.radioScope)) return;
    if (StationGrid.remember(recent, id)) saveRecent();
  }

  // Resolve on input, against the full library even during search. History
  // contains only IDs confirmed by playback, never station credentials.
  JSONArray previousStationRow() {
    if (!classic() || !p.signed || p.personalActive || p.closed || p.changing || p.intent.actionPending
        || p.track == null || p.stationId.isEmpty() || radioScope.isEmpty() || !radioScope.equals(p.radioScope)
        || !recentKey.equals("recent." + radioScope)) return null;
    for (String id : recent) {
      if (id.isEmpty() || id.equals(p.stationId) || id.startsWith("SF:")) continue;
      if (radio(id) && !savedRadio.containsKey(id)) continue;
      for (int i = 0; i < p.rows.length(); i++) {
        JSONArray row = p.rows.optJSONArray(i);
        if (row != null && id.equals(row.optString(0))) return row;
      }
    }
    return null;
  }

  void previousStation() {
    if (!classic() || !p.foreground || p.closed || p.changing || popup != 0) return;
    JSONArray row = previousStationRow();
    if (row != null) p.choose(row.optString(0), row.optString(1));
    else say("No previous station available");
  }

  private void saveRecent() {
    if (!recentKey.isEmpty()) sourcePreferences().edit().putString(recentKey, new JSONArray(recent).toString()).apply();
  }

  private Set<String> pinSet(String id) {
    return radio(id) ? radioPins : pins;
  }

  private boolean pinned(String id) {
    return pinSet(id).contains(id);
  }

  private String lastStation() {
    if (!radioScope.isEmpty()) {
      String live = prefs.getString("radio.last." + radioScope, "");
      if (radio(live)) return live;
    }
    String last = sourcePreferences().getString("last", "");
    return radio(last) ? "" : last;
  }

  private void rememberStation(String id) {
    SharedPreferences.Editor edit = sourcePreferences().edit();
    if (!radioScope.isEmpty()) {
      if (radio(id)) edit.putString("radio.last." + radioScope, id);
      else edit.remove("radio.last." + radioScope);
    }
    if (id.isEmpty() || radio(id)) edit.remove("last");
    else edit.putString("last", id);
    edit.apply();
  }

  void sourceChanged() {
    dismissCatalog();
    loadPins();
    filterResults = null;
    section = Section.ALL;
    catalogRows = null;
    results = false;
    savedRadio.clear();
    pendingPins.clear();
    savingStation=false;
    popup=0; full=false; filter=""; catalogQuery="";
    setArt(null);
  }

  void save() {
    prefs
        .edit()
        .putInt("mode", OrbitComparison.mode(selected(),orbitComparison))
        .putInt("theme", theme)
        .putBoolean("side", side)
        .putBoolean("autoHideStations", autoHideStations)
        .putBoolean("lyrics", lyrics)
        .apply();
    sourcePreferences().edit().putStringSet("pins",new HashSet<>(pins)).apply();
    if (!radioScope.isEmpty() && radioScope.equals(p.radioScope) && !p.personalActive)
      prefs.edit().putStringSet("radio.pins." + radioScope, new HashSet<>(radioPins))
          .putStringSet("radio.added." + radioScope, new HashSet<>(radioAdded)).apply();
  }

  private final Runnable expireNotice = this::invalidate;
  private boolean guidance;

  void say(String s) {
    guidance = false;
    notice = s;
    until = SystemClock.uptimeMillis() + 4000;
    // Paused and station-management screens have no regular redraws.
    removeCallbacks(expireNotice);
    if (!s.isEmpty()) postDelayed(expireNotice, 4000);
    invalidate();
  }

  // Remote guidance can replace an earlier hint, never a transport error,
  // account notice or explicit update result still on screen.
  void hint(String text) {
    if (!guidance && !notice.isEmpty() && SystemClock.uptimeMillis() < until) return;
    say(text);
    guidance = true;
  }

  private String[] stationRow(JSONArray row, boolean directory) {
    String id = row.optString(0), name = row.optString(1), location = row.optString(4, "");
    if (!radio(id)) return new String[] {id, name, row.optString(2, ""), row.optString(3, "")};
    JSONArray saved = directory ? null : savedRadio.get(id);
    if (saved != null) name = saved.optString(1, name);
    String badge = StationGrid.label(row.optString(5), saved != null);
    String detail = (results || filtered() ? badge : "LIVE")
        + (location.isEmpty() ? "" : "   ·   " + location);
    String mark = row.optString(6);
    return new String[] {id, name, row.optString(2, ""), row.optString(3, ""), location,
        detail, mark.isEmpty() ? row.optString(7) : mark, badge};
  }

  private void indexSavedRadio() {
    savedRadio.clear();
    if (p.personalActive) return;
    for (int i = 0; i < p.rows.length(); i++) {
      JSONArray row = p.rows.optJSONArray(i);
      if (row != null && radio(row.optString(0))) {
        String id = row.optString(0);
        if (StationGrid.inLibrary(id, pinned(id), radioAdded.contains(id), row.optBoolean(8)))
          savedRadio.put(id, row);
      }
    }
  }

  void rows(JSONArray data, boolean search) {
    syncRadioScope();
    indexSavedRadio();
    if (filter.isEmpty()) filterResults = null;
    entries.clear();
    results = search;
    catalogRows = search ? data : null;
    for (int k = 0; k < (search ? 1 : 2); k++)
      for (int i = 0; i < data.length(); i++) {
        JSONArray row = data.optJSONArray(i);
        if (row == null) continue;
        String id = row.optString(0);
        if (!search && pinned(id) != (k == 0)) continue;
        if (!search && section == Section.ALL && filter.isEmpty() && radio(id)
            && !savedRadio.containsKey(id)) continue;
        if (!search && !section.includes(id, k == 0, recent, filterResults)) continue;
        if (search || filterResults == null
            || filterResults.matches(id, row.optString(1), row.optString(4, "")))
          entries.add(stationRow(row, false));
      }
    if (!search && filterResults != null) filterResults.appendTo(entries);
    if (!search && section == Section.RECENT)
      Collections.sort(entries, Comparator.comparingInt(row -> recent.indexOf(row[0])));
    measureStationDrawer();
    grid = new StationGrid(entries.size(), classic());
    sel = 0;
    start = 0;
    String last = p.stationId.isEmpty() ? lastStation() : p.stationId;
    for (int i = 0; i < entries.size(); i++)
      if (entries.get(i)[0].equals(last)) { sel = i; break; }
    if (entries.isEmpty()) sel = !p.personalActive && !filtered() ? -1 : -2;
    if (search || p.track == null) {
      if (search || zone != 4 || col >= Section.count(p.personalActive)) zone = 2;
      side = true;
      full = false;
    }
    invalidate();
  }

  void refreshed(JSONArray data) {
    // A search, filter, menu or station pick may be in progress. Replacing
    // a cached library must not reset a user's active screen or focus.
    JSONArray editing = popup == 5 ? p.rows.optJSONArray(editIndex) : null;
    if (pressedArea == 5 || pressedArea == 6 || !results && (pressedArea == 2 || pressedArea == 7)) {
      // A touch-down index may now point at another station.
      pressedArea = -2;
      targetCount = 0;
    }
    p.rows = data;
    if (editing != null) {
      int i = 0;
      while (i < data.length() && !editing.optString(0).equals(data.optJSONArray(i).optString(0))) i++;
      if (i < data.length()) editIndex = i;
      else removeAction = false;
    }
    if (results) {
      syncRadioScope();
      indexSavedRadio();
      for (int i = 0; i < entries.size(); i++) {
        if (radio(entries.get(i)[0])) entries.set(i, stationRow(catalogRows.optJSONArray(i), false));
      }
      invalidate();
      return;
    }
    StationGrid previous = grid;
    int focus = sel;
    int index = focus >= 0 && focus < entries.size() ? focus : previous.remembered;
    String key = entries.isEmpty() ? "" : entries.get(index)[0];
    rows(data, false);
    sel = grid.resume(previous, focus, key, entries, sel);
    if (entries.isEmpty() && focus >= 0) sel = -2;
  }

  boolean classic() { return theme == AlbumBackdrop.WINAMP; }

  // Winamp Classic case and LCD colors from peiris/winamp skin.json.
  void bevel(float x, float y, float w, float h, int face) {
    boolean recess = face == Color.BLACK;
    round(x, y, w, h, 0, recess ? 0xff8b8ba3 : 0xff101019);
    round(x, y, w - 1.5f, h - 1.5f, 0, recess ? 0xff101019 : 0xffc3c3d6);
    round(x + 1.5f, y + 1.5f, w - 3, h - 3, 0, face);
  }

  void stripes(float x, float y, float width) {
    for (int i = 0; i < 5; i++) {
      round(x, y + 3*i, width, 2, 0, 0xff937635);
      round(x, y + 3*i, width, 1, 0, mix(accent, WHITE, .42f));
    }
  }

  void round(float x, float y, float w, float h, float r, int color) {
    if (classic() && w > 6 && h > 6) r = 0;
    brush.setColor(color);
    c.drawRoundRect(x, y, x + w, y + h, r, r, brush);
  }

  void outline(float x, float y, float w, float h, float r, boolean focus) {
    brush.setStyle(Paint.Style.STROKE);
    // Keep the focus ring readable across both light and dark cover art.
    if (focus) {
      brush.setStrokeWidth(4.5f);
      round(x, y, w, h, r, Color.luminance(ink) > .45f ? 0xb0000000 : 0xb0ffffff);
    }
    brush.setStrokeWidth(focus ? 2.5f : .65f);
    round(x, y, w, h, r, focus ? ink : alpha(ink, 48));
    brush.setStyle(Paint.Style.FILL);
  }

  void tile(float x, float y, float w, float h, boolean focus, int fill) {
    if (classic()) {
      bevel(x, y, w, h, focus ? mix(0xff000000,stationFocus,.3f) : Color.BLACK);
      if (focus) outline(x, y, w, h, 0, true);
      return;
    }
    round(x, y, w, h, 6, focus ? mix(shell, accent, .35f) : fill);
    outline(x, y, w, h, 6, focus);
  }

  // Only allocate state for strings that cannot fit even after a small
  // font adjustment. Their clocks follow visibility, independent of music.
  private static final class LongLabel {
    String value;
    long start;
    boolean seen;
  }
  private final ArrayList<LongLabel> longLabels = new ArrayList<>();
  private long nextScroll, scheduledScroll;
  private boolean stationary;
  private final Runnable advanceLabel = () -> {
    scheduledScroll = 0;
    if (!longLabels.isEmpty() && isAttachedToWindow()) invalidate();
  };

  private float scroll(String value, float overflow) {
    if (stationary) return 0;
    LongLabel hit = null;
    for (int i = 0; i < longLabels.size(); i++) {
      LongLabel label = longLabels.get(i);
      if (label.value.equals(value)) { hit = label; break; }
    }
    if (hit == null) {
      hit = new LongLabel();
      hit.value = value;
      hit.start = lastDraw;
      longLabels.add(hit);
    }
    hit.seen = true;
    nextScroll = min(nextScroll, lastDraw + TvControlLayout.scrollDelay(overflow, lastDraw - hit.start));
    return TvControlLayout.scrollOffset(overflow, lastDraw - hit.start);
  }

  // Return the same fitted extent used by the paint pass for metadata layout.
  float text(
      String s,
      float x,
      float y,
      float size,
      int color,
      float width,
      boolean center,
      boolean bold,
      boolean glyph) {
    if (s == null || s.isEmpty()) return 0;
    brush.setColor(color);
    brush.setTextSize(size);
    brush.setTypeface(glyph ? icons : sans);
    brush.setFakeBoldText(bold);
    brush.setTextAlign(center ? Paint.Align.CENTER : Paint.Align.LEFT);
    float extent = glyph ? 0 : measureLine(s, size, width);
    float baseline = y - (brush.ascent() + brush.descent()) * .5f;
    if (!glyph && extent > width) {
      float left = center ? x - width / 2 : x;
      c.save();
      c.clipRect(left, y - size, left + width, y + size);
      brush.setTextAlign(Paint.Align.LEFT);
      c.drawText(s, left - scroll(s, extent - width), baseline, brush);
      c.restore();
      extent = width;
    } else {
      c.drawText(s, x, baseline, brush);
    }
    brush.setFakeBoldText(false);
    return extent;
  }

  // Both the text plate and paint pass use the same fitted line width.
  private float measureLine(String s, float size, float width) {
    float original = brush.measureText(s);
    if (original <= width) return original;
    brush.setTextSize(max(size * .81f, size * (width - 1) / original));
    return brush.measureText(s);
  }

  float fittedTextWidth(String s, float size, boolean bold, float width) {
    if (s == null || s.isEmpty()) return 0;
    brush.setTypeface(sans);
    brush.setTextSize(size);
    brush.setFakeBoldText(bold);
    float measured = min(width, measureLine(s, size, width));
    brush.setFakeBoldText(false);
    return measured;
  }

  void icon(String s, float x, float y, float size, int color) {
    text(s, x, y, size, color, 50, true, false, true);
  }

  void label(String s, float x, float y, float size, int color, float width) {
    text(s, x, y, size, color, width, false, false, false);
  }

  float center(String s, float x, float y, float size, int color, float width) {
    return text(s, x, y, size, color, width, true, false, false);
  }

  private final RectF imageBounds = new RectF();

  void image(Bitmap b, float x, float y, float size) {
    if (b != null) {
      brush.setColor(-1);
      imageBounds.set(x, y, x + size, y + size);
      c.drawBitmap(b, null, imageBounds, brush);
    } else {
      round(x, y, size, size, 4, panel);
      icon("󰝚", x + size / 2, y + size / 2, size * .38f, accent);
    }
  }

  static final int LOGO_BACKING = 0xff767a80;

  // Brand marks can be wide or transparent. Show the entire logo on a
  // square tile, with the same broadcast mark at every missing-art size.
  void radioImage(Bitmap logo, float x, float y, float size) {
    radioImage(logo, x, y, size, val("mark"));
  }

  void radioImage(Bitmap logo, float x, float y, float size, String mark) {
    round(x, y, size, size, size * .10f, panel);
    if (logo != null) {
      float scale = size / max(logo.getWidth(), logo.getHeight());
      float dx = (size - logo.getWidth() * scale) / 2;
      float dy = (size - logo.getHeight() * scale) / 2;
      imageBounds.set(x + dx, y + dy, x + size - dx, y + size - dy);
      if (logo.hasAlpha()) {
        brush.setColor(LOGO_BACKING);
        c.drawRect(imageBounds, brush);
      }
      brush.setColor(WHITE);
      c.drawBitmap(logo, null, imageBounds, brush);
      return;
    }
    c.save();
    boolean marked = !mark.isEmpty() && size >= 30;
    c.translate(x + size / 2, y + size * (marked ? .32f : .42f));
    float scale = size / (marked ? 138 : 100);
    c.scale(scale, scale);
    brush.setStrokeCap(Paint.Cap.ROUND);
    brush.setStyle(Paint.Style.STROKE);
    brush.setStrokeWidth(size < 80 ? 5 : 3);
    brush.setColor(ink);
    c.drawLine(-13, 35, 0, 5, brush);
    c.drawLine(13, 35, 0, 5, brush);
    c.drawLine(-8, 24, 8, 24, brush);
    for (int i = 0; i < 3; i++) {
      float radius = 14 + i * 10;
      brush.setColor(alpha(accent, 255 - i * 38));
      c.drawArc(-radius, -radius, radius, radius, -46, 92, false, brush);
      c.drawArc(-radius, -radius, radius, radius, 134, 92, false, brush);
    }
    brush.setStyle(Paint.Style.FILL);
    brush.setStrokeCap(Paint.Cap.BUTT);
    brush.setColor(ink);
    c.drawCircle(0, 0, size < 80 ? 7 : 5, brush);
    c.restore();
    if (marked) text(mark, x + size / 2, y + size * .79f, size * .19f, ink, size * .88f, true, true, false);
  }

  void stationBadge(String title, float x, float y) {
    float width = "National".equals(title) ? 57 : 42;
    round(x, y, width, 18, 5, stationFocus);
    text(title, x + width / 2, y + 9, 11, stationText, width - 6, true, true, false);
  }

  void liveBadge(float x, float y) {
    round(x, y, 43, 17, 5, stationFocus);
    round(x + 6, y + 6, 5, 5, 3, stationText);
    text("LIVE", x + 26, y + 8.5f, 10, stationText, 26, true, true, false);
  }

  boolean focus(int z, int n) {
    return popup == 0 && zone == z && (z == 2 ? sel : col) == n;
  }

  static final int DRAWER_MIN = 224, DRAWER_MAX = 336;
  static final int STATION_NAME_PADDING = 120;
  static final float STATION_NAME_SIZE = 16;
  static final int VISIBLE_ROWS = 7;
  final Paint stationNameMeasure = new Paint(7);
  int stationDrawerWidth = DRAWER_MIN;
  // Coordinates of the playlist drawn in this frame, also used for touch paging.
  float playlistTop, playlistBottom;
  int playlistRows = StationGrid.PLAYLIST_ROWS;

  private boolean dockShade() {
    return classic() && skins != null && skins.compact && side && !full && !launchGrid();
  }

  private boolean inStationDrawer(float x, float y) {
    if (!side || full) return false;
    return dockShade() ? x >= 8 && x < 952 && y >= playlistTop && y < playlistBottom
        : x < stationDrawerEdge();
  }
  float nowPlayingWidth = 88, pausedWidth = 49;

  void measureStationDrawer() {
    // Reserve equal space for artwork and pins: a title stays centered even
    // when its row isn't pinned. Use the boldest state so focus never resizes it.
    stationNameMeasure.setTypeface(sans);
    stationNameMeasure.setTextSize(STATION_NAME_SIZE);
    stationNameMeasure.setFakeBoldText(true);
    float widest = 0;
    for (String[] row : entries) {
      widest = max(widest, stationNameMeasure.measureText(row[1]));
      if (widest + STATION_NAME_PADDING + 6 >= DRAWER_MAX) break;
    }
    stationDrawerWidth = max(DRAWER_MIN, min(DRAWER_MAX, (int) ceil(widest) + STATION_NAME_PADDING + 6));
    stationNameMeasure.setTextSize(10.5f);
    nowPlayingWidth = stationNameMeasure.measureText("NOW PLAYING") + 2;
    pausedWidth = stationNameMeasure.measureText("PAUSED") + 2;
  }

  float stationDrawerEdge() {
    return stationDrawerWidth + 16;
  }
  LinearGradient stationWash;
  int stationFocus, stationText;
  final StationArt stationArt = new StationArt(this);
  final RectF sleeveBounds = new RectF();

  StationGrid grid = new StationGrid(0);

  boolean launchGrid() {
    return StationDrawerNav.showLaunchGrid(p.track != null, p.changing, p.station);
  }

  void gridButton(int index, float x, float width, String glyph, String title) {
    target(2,index,x,12,width,49);
    boolean active = focus(2, index);
    round(x, 20, width, 34, 10, active ? stationFocus : alpha(ink, 22));
    icon(glyph, x + 18, 37, 16, active ? stationText : accent);
    boolean clear = index == -2 && (results || section == Section.ALL && !filter.isEmpty());
    label(title, x + 34, 37, 13, active ? stationText : ink, width - (clear ? 70 : 44));
    if (clear) {
      target(11, 0, x + width - 36, 17, 36, 40);
      center("×", x + width - 17, 37, 20, active ? stationText : ink, 22);
    }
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
  // Touch, D-pad alternatives and accessibility use the same selection rules.
  void activateTarget(int area, int item, boolean held) {
    if (area==WinampPhone.COMMAND && phone.adaptive) { phone.command(item); return; }
    if (area==WinampSkins.MENU_TARGET && classic() && popup==0 && !full && WinampSkins.isMenu(item)) {
      menu(item);
      return;
    }
    if (area==WinampSkins.TIME && classic() && popup==0 && !full) { skins.toggleTime(); return; }
    if (area==WinampSkins.PREVIOUS) { previousStation(); return; }
    if (area==WinampSkins.VOLUME && classic() && popup==0) { skins.volume(item); return; }
    if (area==16 && classic()) { skins.eq.open(); return; }
    if (area==17 && classic() && popup==7) { skins.eq.adjust(item,0); return; }
    if (area==14 && classic()) { skins.toggleShade(); return; }
    if (area==15 && classic()) {
      if (item == 1) p.play(); else p.pause();
      return;
    }
    if (area==13 && classic()) { skins.picker(); return; }
    if (popup==5) {
      editIndex=item;
      removeAction=area==6;
      manageKey(KEYCODE_ENTER,0);
    } else if (popup!=0) {
      choice=item;
      select();
    } else if (area==7) {
      zone=2;
      sel=item;
      if (canPinSelection()) pin(entries.get(sel)[0]);
    } else if (area==11) {
      library();
    } else if (area==12) {
      if (launchGrid()) chooseSection(item);
      else sectionPicker();
    } else if (area==8 && !full) {
      expand();
    } else if (area==9 && full) {
      if (p.liveRadio()) p.toggle();
      else toggleLyrics();
    } else {
      zone=area;
      if (zone==2) sel=item; else col=item;
      if (zone==2 && canPinSelection()
          && held) pin(entries.get(sel)[0]);
      else select();
    }
  }

  int hit(float x,float y) {
    for (int n=targetCount-1;n>=0;n--)
      if (targets[n].contains(x,y)) return n;
    return -1;
  }
  @Override public boolean onTouchEvent(MotionEvent e) {
    float x=(e.getX()-phone.dx)/phone.scale, y=(e.getY()-phone.dy)/phone.scaleY;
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
        if (classic() && popup==7 && pressedArea==17 && pressedItem>=4) {
          if (phone.adaptive) { phone.adjust(pressedItem,x); return true; }
          int level = Math.round((284-y)/7f);
          if (y >= 190 && y <= 378) {
            int change = level-skins.eq.gains[pressedItem-4];
            if (change != 0) skins.eq.adjust(pressedItem,change);
          } else {
            skins.eq.cursor = pressedItem;
            invalidate();
          }
          return true;
        }
        int direction = y<downY ? 1 : -1;
        if (dragged || abs(y-downY)>10 || abs(x-downX)>10) {
          if (abs(y-downY)<22 || abs(y-downY)<abs(x-downX)) return true;
          if (phone.adaptive && phone.rows.contains(downX,downY)) {
            zone=2;
            int delta = max(1,Math.round(abs(y-downY)*playlistRows/phone.rows.height()));
            int first=max(0,min(entries.size()-playlistRows,start+direction*delta));
            sel=max(0,min(entries.size()-1,first+playlistRows/2));
          } else if (popup==5) {
            editIndex=max(0,min(p.rows.length()-1,editIndex+direction*4));
            removeAction=false;
          } else if (popup==0 && !entries.isEmpty() && (launchGrid() || inStationDrawer(downX,downY))) {
            boolean cards=launchGrid();
            zone=2;
            if (cards) sel=direction>0?min(entries.size()-1,(grid.first+grid.visible)*grid.columns):max(0,(grid.first-1)*grid.columns);
            else sel=max(0,min(entries.size()-1,start+(classic() ? playlistRows : VISIBLE_ROWS)/2+direction*4));
          }
        } else if (n<0) {
          if (pressedArea==-1 && (popup!=0 || full)) key(KEYCODE_BACK,0);
        } else if (areas[n]==pressedArea && items[n]==pressedItem) {
          activateTarget(pressedArea, pressedItem, e.getEventTime()-e.getDownTime()>=550);
        }
        nextResults();
        invalidate();
        return true;
    }
    return true;
  }

  void warmNeighbors(int first, int end, int distance) {
    if (results || p.personalActive) return;
    for (int i = max(0, first - distance); i < first; i++) stationArt.warm(entries.get(i));
    for (int i = end; i < min(entries.size(), end + distance); i++) stationArt.warm(entries.get(i));
  }

  private String localArea() {
    return filter.startsWith("metro:") ? filter.substring(6) : "Hudson Valley, NY";
  }

  private AlertDialog.Builder stationPrompt(String title) {
    AlertDialog.Builder builder = new AlertDialog.Builder(p).setTitle(title);
    if (classic() && skins!=null) new WinampDialog(skins).title(builder,title);
    return builder;
  }

  private AlertDialog showPrompt(AlertDialog dialog, EditText input) {
    if (classic() && skins!=null) new WinampDialog(skins).show(dialog,input);
    else dialog.show();
    return dialog;
  }

  private AlertDialog stationChoices(String title, String[] labels, int selected,
                                     DialogInterface.OnClickListener listener) {
    AlertDialog.Builder builder = stationPrompt(title).setNegativeButton("Cancel", null);
    if (classic() && skins!=null) new WinampDialog(skins).choices(builder,labels,selected,listener);
    else builder.setSingleChoiceItems(labels,selected,listener);
    return showPrompt(builder.create(),null);
  }

  private void chooseSection(int i) {
    if (i < 0 || i >= Section.count(p.personalActive)) return;
    if (SECTIONS[i] != Section.LOCAL) {
      browse(SECTIONS[i], SECTIONS[i].query);
      return;
    }
    int epoch = p.sourceEpoch;
    int revision = ++catalogRevision;
    p.request("radio-areas", "", "", 0, reply -> {
      if (p.deck != this || epoch != p.sourceEpoch || revision != catalogRevision) return;
      JSONArray areas = reply.getJSONArray("areas");
      String[] choices = new String[areas.length() + 1];
      choices[0] = "Hudson Valley, NY";
      int selected = 0;
      for (int j = 1; j < choices.length; j++) {
        choices[j] = areas.getString(j - 1);
        if (filter.equals("metro:" + choices[j])) selected = j;
      }
      catalogDialog = stationChoices("Local radio", choices, selected, (dialog, choice) -> {
            dialog.dismiss();
            if (p.deck == this && epoch == p.sourceEpoch && revision == catalogRevision)
              browse(Section.LOCAL, choice == 0 ? "local" : "metro:" + choices[choice]);
          });
    }, error -> say(error));
  }

  private void sectionPicker() {
    String[] choices = new String[Section.count(p.personalActive)];
    for (int i = 0; i < choices.length; i++) choices[i] = SECTIONS[i].title;
    int epoch = p.sourceEpoch;
    stationChoices("Show stations", choices, section.ordinal(), (dialog, choice) -> {
          dialog.dismiss();
          if (p.deck == this && epoch == p.sourceEpoch) chooseSection(choice);
        });
  }

  private String countLabel(int count) {
    String total = Integer.toString(count);
    if (!results && filterResults != null && filterResults.more) total += "+";
    return sel >= 0 && sel < count ? (sel + 1) + " / " + total : total;
  }

  String emptyLabel() {
    if (searchingRadio()) return "Searching live radio…";
    if (results) return "No matches";
    if (section == Section.PINNED) return "No pinned stations yet";
    if (section == Section.RECENT) return "No recent listening yet";
    return filtered() ? "No matches" : p.personalActive ? "No audio yet" : "No stations yet";
  }

  private void cardTitle(String title, float cx, float y, float width, int color, boolean active) {
    float size = min(17, width * .14f);
    brush.setTypeface(sans);
    brush.setFakeBoldText(true);
    brush.setTextSize(size);
    int split = TvControlLayout.titleBreak(title, brush.breakText(title, true, width, null));
    stationary = !active;
    if (split > 0) {
      size = min(size, 14);
      text(title.substring(0, split).trim(), cx, y - 8, size, color, width, true, true, false);
      text(title.substring(split).trim(), cx, y + 8, size, color, width, true, true, false);
    } else text(title, cx, y, size, color, width, true, true, false);
    stationary = false;
  }

  void stationCards() {
    int count = entries.size();
    grid.reveal(sel);
    brush.setShader(stationWash);
    round(8, 8, 944, 524, 16, WHITE);
    brush.setShader(null);
    outline(8, 8, 944, 524, 16, false);
    text(p.personalActive ? "Personal music" : results ? "Add station" : "Your stations", 28, 37, 22, ink, 172, false, true, false);
    label(countLabel(count), 205, 37, 13, muted, 126);
    if (!results) {
      for (int i = 0; i < Section.count(p.personalActive); i++) {
        float x = 28 + i * 111;
        boolean selected = i == section.ordinal(), focused = focus(4, i);
        target(12, i, x, 58, 105, 35);
        round(x, 61, 105, 28, 14, focused ? stationFocus : selected ? shell : alpha(ink, 14));
        if (selected || focused) outline(x, 61, 105, 28, 14, true);
        text(SECTIONS[i].title, x + 52.5f, 75, 13.5f, focused ? stationText : ink, 97, true, selected, false);
      }
      if (searchingRadio() && count > 0) label("Searching live radio…", 729, 75, 13, muted, 199);
      else if (section == Section.LOCAL) label(localArea(), 600, 75, 14, ink, 328);
    }
    gridButton(-2, 374, 290, "󰍉", results ? catalogQuery :
        section != Section.ALL || filter.isEmpty() ? (p.personalActive ? "Filter audio" : "Filter stations and live radio") : filter);
    gridButton(-1, 674, 138, results ? "󰐹" : "󰐕",
        results ? "My stations" : p.personalActive ? "Add music" : "Add station");
    gridButton(count, 822, 110, "󰒓", "Settings");
    if (count == 0) {
      center(emptyLabel(), 480, 251, 21, ink, 800);
      if (!searchingRadio()) center(results || filtered() ? "Back to all stations" :
          p.personalActive ? "Choose Add music to pick files or a folder." : "Choose Add station or browse Local and Nationwide.", 480, 284, 15, muted, 800);
      return;
    }

    float gap = 12;
    float width = min((910 + gap) / grid.columns - gap, grid.rows == 1 ? 340 : 150);
    float art = width - 10, height = width + 36;
    float top = 291 - (grid.visible * (height + gap) - gap) / 2;
    for (int r = grid.first; r < grid.first + grid.visible; r++) {
      int length = grid.length(r);
      float y = top + (r - grid.first) * (height + gap);
      for (int j = 0; j < length; j++) {
        int i = r * grid.columns + j;
        float x = 480 + (j - (length - 1) * .5f) * (width + gap) - width / 2;
        target(2,i,x,y,width,height);
        String[] row = entries.get(i);
        boolean live = radio(row[0]);
        boolean active = focus(2, i);
        if (active) round(x - 4, y - 4, width + 8, height + 8, 15, alpha(stationFocus, 80));
        round(x, y, width, height, 11, active ? stationFocus : shell);
        if (!active) outline(x, y, width, height, 11, false);
        sleeveBounds.set(x + 5, y + 5, x + 5 + art, y + 5 + art);
        if (!stationArt.draw(c, row, sleeveBounds, 8)) {
          if (live) radioImage(null, x + 5, y + 5, art, row[6]);
          else {
            round(x + 5, y + 5, art, art, 8, panel);
            icon("󰝚", x + 5 + art / 2, y + 5 + art / 2, art * .38f, accent);
          }
        }
        if (results || filtered()) {
          if (live || !results) stationBadge(live ? row[7] : "Saved", x + 9, y + 9);
        } else if (live) liveBadge(x + 9, y + 9);
        boolean pin = pinned(row[0]);
        if ((!results || live) && (pin || active || isInTouchMode())) {
          target(7, i, x + width - 37, y, 37, 38);
          round(x + width - 32, y + 8, 24, 24, 12, pin ? stationFocus : shell);
          icon(pin ? "󰐃" : "󰤱", x + width - 20, y + 20, 16, pin ? stationText : ink);
        }
        if (active && !live) {
          round(x + 10, y + art - 25, 25, 25, 13, stationFocus);
          icon(results ? "󰐕" : "󰐊", x + 23, y + art - 12.5f, 18, stationText);
        }
        cardTitle(row[1], x + width / 2, y + height - 21, width - 12, active ? stationText : ink, active);
      }
    }
    if (grid.rows > grid.visible) {
      warmNeighbors(grid.first * grid.columns, (grid.first + grid.visible) * grid.columns, grid.columns);
      float h = max(18, 380f * grid.visible / grid.rows);
      round(940, 87, 3, 380, 2, alpha(ink, 35));
      round(940, 87 + (380 - h) * grid.first / (grid.rows - grid.visible), 3, h, 2, stationFocus);
    }
    // Keep the remote actions readable even with a long station title.
    if (zone == 4) {
      center("Select to show " + SECTIONS[col].title + "   ·   Up to filter   ·   Down to stations",
          480, 508, 14, muted, 890);
    } else if (sel >= 0 && sel < count) {
      String[] row = entries.get(sel);
      String hint = grid.hint(results, pinned(row[0]), isInTouchMode(), radio(row[0]));
      text(radio(row[0]) && !row[4].isEmpty() ? row[1] + "   ·   " + row[4] : row[1],
          32, 508, 16, ink, 490, false, true, false);
      float extent = fittedTextWidth(hint, 14, false, 388);
      label(hint, 928 - extent, 508, 14, muted, 388);
    } else {
      center(isInTouchMode() ? "Tap a station to play" : "Press Down to return to the station grid",
          480, 508, 14, muted, 890);
    }
  }

  private void playlistButton(int area, int item, String label, float x, float y, float w) {
    boolean selected = area == 12 ? focus(4,item) : focus(area,item);
    target(area,item,x,y,w,32);
    bevel(x,y+1,w,30,selected ? skins.selection : skins.button);
    text(label,x+w/2,y+16,13,selected ? skins.selectedInk : skins.buttonInk,w-8,true,true,false);
    if (selected) outline(x,y,w,32,0,true);
  }

  // PlaylistView.swift numbers a single list, independently marking focus and playback.
  // Stations use a live marker or pin instead of an invented track duration.
  private void playlist(float width, boolean library) {
    boolean docked = !library && dockShade();
    float top = docked ? playlistTop : 8, bottom = docked ? playlistBottom : 530;
    float offset = top-8, footer = bottom-48;
    float firstY = top+106, rail = footer-8-firstY;
    int count = entries.size(), rows = max(1,(int)(rail/30));
    playlistRows = rows;
    float rowHeight = rail/rows;
    float edge = width, mid = 8+width/2, inner = width-16;
    int lcd = WinampSkins.readable(skins.ink,skins.display);
    skins.window(skins.playlist,8,top,width,bottom-top);
    round(16,top+8,inner,bottom-top-16,0,skins.list);
    round(16,top+8,inner,26,0,skins.display);
    float trim = (inner-154)/2;
    stripes(20,offset+23,trim);
    stripes(mid+73,offset+23,trim);
    center("PLAYLIST EDITOR",mid,offset+29,14,lcd,144);
    boolean clear = results || section == Section.ALL && !filter.isEmpty();
    String query = results ? catalogQuery : section == Section.LOCAL ? localArea()
        : clear ? filter : p.personalActive ? "Find music" : "Find station";
    float search = library ? inner-302 : inner-68;
    playlistButton(2,-2,query,16,offset+45,search-(clear ? 32 : 0));
    if (clear) playlistButton(11,0,"×",16+search-31,offset+45,31);
    playlistButton(2,-1,results ? "BACK" : "ADD",19+search,offset+45,library ? 145 : 65);
    if (library) playlistButton(2,count,"SETTINGS",edge-151,offset+45,151);
    if (results) center("SEARCH RESULTS",mid,offset+95,13,skins.listInk,inner-12);
    else if (library) {
      int n = Section.count(p.personalActive);
      float span = (inner+3)/n;
      for (int i=0;i<n;i++) {
        playlistButton(12,i,SECTIONS[i].title,16+i*span,offset+79,span-3);
        if (section.ordinal()==i) round(22+i*span,offset+107,span-15,2,0,focus(4,i)?skins.selectedInk:skins.buttonInk);
      }
    } else {
      int fg = focus(4,0) ? skins.selectedInk : skins.listInk;
      if (focus(4,0)) round(16,offset+79,inner,32,0,skins.selection);
      target(12,0,16,offset+79,inner,32);
      text(section == Section.ALL ? "STATIONS" : section.title,23,offset+95,13,fg,inner-100,false,true,false);
      center("LIST  ▾",edge-36,offset+95,12,fg,66);
    }
    if (library) grid.reveal(sel);
    start = library ? grid.first : max(0,min(count-rows,sel-rows/2));
    if (count==0) center(emptyLabel(),mid,firstY+rail/2,15,skins.listInk,inner-12);

    float right = edge-14;
    float numberWidth = max(29,9*Integer.toString(count).length()+7);
    for (int i=start;i<min(count,start+rows);i++) {
      String[] row = entries.get(i);
      boolean focused = focus(2,i), current = row[0].equals(p.stationId), live = radio(row[0]);
      boolean pin = pinned(row[0]), canPin = !results || live;
      float y = firstY+(i-start)*rowHeight, cy = y+rowHeight/2;
      int fg = focused ? skins.selectedInk : skins.listInk;
      target(2,i,16,y,right-16,rowHeight);
      if (focused) round(16,y,right-16,rowHeight,0,skins.selection);
      if (current) icon(running ? "󰐊" : "󰏤",26,cy,15,fg);
      String number = (i+1)+".";
      float end = 32+numberWidth;
      label(number,end-fittedTextWidth(number,13,false,numberWidth),cy,13,fg,numberWidth);
      float limit = right-33;
      if (live) {
        float detail = library || docked ? 220 : 39;
        limit -= detail;
        center((library || docked) && row.length>5 && !row[5].isEmpty() ? row[5] : "LIVE",
            limit+detail/2,cy,11,fg,detail-4);
      }
      stationary = !focused && !current;
      text(row[1],end+5,cy,library || docked ? 16 : 14,fg,limit-end-7,false,current||focused,false);
      stationary = false;
      if (canPin && (pin || focused || isInTouchMode())) {
        target(7,i,right-30,y,30,rowHeight);
        icon(pin ? "󰐃" : "󰤱",right-15,cy,15,fg);
      }
    }
    bevel(edge-12,firstY,12,rail,skins.display);
    float thumb = count<=rows ? rail-4 : max(22,(rail-4)*rows/count);
    bevel(edge-11,firstY+2+(rail-4-thumb)*start/max(1,count-rows),10,thumb,skins.button);
    if (!library) playlistButton(2,count,"SETTINGS",16,footer,87);
    float x = library ? 16 : 106;
    bevel(x,footer,edge-x,32,skins.display);
    String info = countLabel(count);
    if (library && count>0) info = (searchingRadio() ? "Searching live radio…" : grid.hint(results,
        canPinSelection() && pinned(entries.get(sel)[0]),isInTouchMode(),canPinSelection() && radio(entries.get(sel)[0])))+"     •     "+info;
    center(info,(x+edge)/2,footer+16,14,lcd,edge-x-10);
  }

  void stationList(float width) {
    float extra = width - 286, right = width + 8, mid = 8 + width / 2;
    int count = entries.size();
    boolean searching = results || section == Section.ALL && !filter.isEmpty(), light = theme == 2;
    int key = light ? accent : stationFocus;
    int quiet = light ? mix(muted, accent, .14f) : mix(muted, ink, .12f);
    int control = light ? 0xfff7f4fc : mix(0xff232438, key, .06f);
    int addFill = mix(control, key, light ? .10f : .19f);
    int picked = light ? mix(0xfffaf6ff, key, .13f) : mix(0xff2b173c, key, .14f);
    int onPicked = light ? 0xff201238 : 0xfffcf7ff;
    int divider = alpha(ink, light ? 29 : 45);

    brush.setShader(stationWash);
    round(8, 8, width, 462, 15, WHITE);
    brush.setShader(null);
    outline(8, 8, width, 462, 15, false);

    text(results ? "Add station" : "Stations", 24, 34, 21, ink, width - (results ? 35 : 127), false, true, false);
    if (!results) {
      boolean active = zone == 4 && popup == 0;
      float bx = right - 113;
      target(12, 0, bx, 13, 102, 42);
      round(bx, 18, 102, 32, 9, active ? key : control);
      text(this.section == Section.ALL ? "Browse" : this.section.title, bx + 8, 34, 13,
          active ? stationText : ink, 73, false, true, false);
      icon("󰅀", bx + 90, 34, 13, active ? stationText : ink);
    }

    float searchW = width - 103, addX = 26 + searchW;
    boolean search = focus(2, -2), add = focus(2, -1);
    target(2, -2, 19, 62, searchW, 39);
    round(19, 64, searchW, 34, 8, search ? key : divider);
    round(20, 65, searchW - 2, 32, 7, search ? picked : control);
    icon("󰍉", 36, 81, 16, search ? onPicked : key);
    label(results ? catalogQuery : section == Section.LOCAL ? localArea() : filter.isEmpty() ? "Filter" : filter, 51, 81, 13.5f,
        search ? onPicked : ink, searchW - (searching ? 68 : 42));
    if (searching) {
      target(11, 0, 19 + searchW - 32, 62, 32, 39);
      center("×", 19 + searchW - 16, 81, 19, search ? onPicked : ink, 22);
    }
    target(2, -1, addX, 62, 65, 39);
    round(addX, 64, 65, 34, 8, add ? key : divider);
    round(addX + 1, 65, 63, 32, 7, add ? picked : addFill);
    icon(results ? "󰐹" : "󰐕", addX + 16, 81, 16, add ? onPicked : key);
    text(results ? "Back" : "Add", addX + 27, 81, 13.5f, add ? onPicked : ink, 36, false, add, false);

    String section = results ? "SEARCH RESULTS" : searchingRadio() ? "SEARCHING…" :
        searching ? "MATCHING STATIONS" : this.section != Section.ALL ? this.section.title.toUpperCase(Locale.ROOT) : "YOUR STATIONS";
    text(section, 25, 113, 11.5f, quiet, 181 + extra, false, true, false);
    String position = countLabel(count);
    center(position, right - 41, 113, 12, quiet, 62);

    if (count == 0) {
      round(mid - 23, 193, 46, 46, 14, alpha(key, light ? 25 : 32));
      icon(searching ? "󰍉" : "󰐹", mid, 216, 24, key);
      text(emptyLabel(), mid, 254, 19, ink,
          width - 27, true, true, false);
      center(searching || filtered() ? "Back to all stations" : p.personalActive ? "Choose Add music" : "Choose Add to find a station",
          mid, 280, 13.5f, quiet, width - 26);
    }

    start = max(0, min(count - VISIBLE_ROWS, sel - VISIBLE_ROWS / 2));
    warmNeighbors(start, start + VISIBLE_ROWS, 2);
    for (int i = start; i < min(count, start + VISIBLE_ROWS); i++) {
      String[] row = entries.get(i);
      boolean selected = focus(2, i), active = row[0].equals(p.stationId), live = radio(row[0]),
          pinned = pinned(row[0]);
      float y = 142 + (i - start) * 42;
      target(2, i, 16, y - 21, width - 22, 42);
      int fg = selected ? onPicked : ink;
      int detail = selected ? (light ? accent : mix(key, WHITE, .20f)) : key;
      if (selected) {
        round(17, y - 20, width - 25, 40, 9, key);
        round(18.3f, y - 18.7f, width - 27.6f, 37.4f, 8, picked);
        round(20.6f, y - 8, 2.7f, 16, 1.35f, key);
      } else if (active) {
        round(18, y - 20, width - 27, 40, 8, alpha(key, 8));
      }
      sleeveBounds.set(28, y - 15, 58, y + 15);
      if (!stationArt.draw(c, row, sleeveBounds, 5)) {
        if (live) radioImage(null, 28, y - 15, 30, row[6]);
        else {
          round(28, y - 15, 30, 30, 5, alpha(key, 35));
          icon("󰐹", 43, y, 16, detail);
        }
      }
      boolean hasDetail = active || live || searching;
      stationary = !selected;
      text(row[1], mid, hasDetail ? y - 6.5f : y, STATION_NAME_SIZE, fg,
          width - STATION_NAME_PADDING, true, selected || active, false);
      if (live) {
        text(active ? (p.liveStatus().isEmpty() ? "LIVE   ·   NOW PLAYING" : p.liveStatus()) : row[5],
            mid, y + 10, 10.5f, detail, width - STATION_NAME_PADDING, true, true, false);
      } else if (searching && !active) {
        center(results ? "Pandora" : "Saved", mid, y + 10, 11, detail, width - STATION_NAME_PADDING);
      } else if (active) {
        String status = running ? "NOW PLAYING" : "PAUSED";
        float statusWidth = running ? nowPlayingWidth : pausedWidth;
        float meterX = mid - (statusWidth + 16) / 2;
        for (int j = 0; j < 4; j++) {
          float h = running ? 3 + 7 * levels[3 + j * 6] : 5;
          round(meterX + j * 3, y + 10 - h / 2, 1.8f, h, .9f, detail);
        }
        text(status, mid + 8, y + 10, 10.5f, detail, statusWidth, true, true, false);
      }
      stationary = false;
      if ((!results || live) && (pinned || selected || isInTouchMode())) {
        target(7, i, right - 50, y - 20, 36, 40);
        icon(pinned ? "󰐃" : "󰤱", right - 32, y, 17, selected || active ? detail : quiet);
      }
    }
    if (count > VISIBLE_ROWS) {
      float rail = 293, h = max(18, rail * VISIBLE_ROWS / count);
      round(right - 9, 125, 1.5f, rail, 1, alpha(ink, 17));
      round(right - 9, 125 + (rail - h) * start / (count - VISIBLE_ROWS), 1.5f, h, 1,
          alpha(key, light ? 106 : 105));
    }

    round(22, 424, width - 28, 1, 0, divider);
    boolean settings = focus(2, count);
    target(2, count, 17, 428, 107, 39);
    if (settings) {
      round(17, 432, 106, 29, 8, key);
      round(18, 433, 104, 27, 7, picked);
    }
    icon("󰒓", 34, 446, 15, settings ? onPicked : key);
    text("Settings", 49, 446, 14, settings ? onPicked : ink, 69, false, settings, false);
    String hint = zone == 4 ? "Choose a list" : canPinSelection() && radio(entries.get(sel)[0])
        ? (pinned(entries.get(sel)[0]) ? "Left to unpin" : "Left to pin")
        : results ? (sel == -2 ? "Search again" : sel == -1 ? "My stations" : "Select to add")
        : sel == -1 ? (p.personalActive ? "Open Music Sources" : "Find a station")
        : searching && count > 0 ? "Back to clear"
        : sel >= 0 && sel < count
            ? (pinned(entries.get(sel)[0]) ? "Left to unpin" : "Left to pin")
            : "Rewind to close";
    float hintRight = right - 15, hintWidth = min(139, hintRight - 130);
    center(hint, hintRight - hintWidth / 2, 446, 12.5f, quiet, hintWidth);
  }

  void indicator(float x, float y) {
    for (int i = 0; i < 4; i++) {
      float h = running ? 2 + 7 * levels[3 + i * 6] : i % 2 == 0 ? 6 : 3;
      round(x - 4 + i * 2.4f, y - h / 2, 1.3f, h, .65f, accent);
    }
  }

  void header(float x) {
    boolean live = p.liveRadio();
    float fullX = TvControlLayout.fullScreenX(x);
    if (classic()) {
      // Modern supplies its own title and menu. Up still exposes remote navigation.
      if ((skins.index >= 41 || skins.compact) && zone != 1 && skins.level == 100) return;
      skins.window(skins.playlist,x - 3,4,958 - x,35);
      if (zone != 1) {
        float mid = (x+952)/2;
        round(x+4,9,944-x,24,0,skins.display);
        stripes(x+10,15,mid-x-104);
        int titleInk = WinampSkins.readable(skins.ink,skins.display);
        stripes(mid+94,15,952-mid-104 - (skins.level < 100 ? 104 : 0));
        if (skins.level < 100) center(skins.volumeLabel(),894,21,14,titleInk,100);
        center(skins.names[skins.index],mid,21,14,titleInk,184);
        target(13,0,x,4,952-x,35);
        return;
      }
      float start = fullX + TvControlLayout.FULLSCREEN_WIDTH + 5;
      float end = live ? 563 : 734;
      if (end - start > 154) {
        float mid = (start + end)/2;
        stripes(start, 15, mid - start - 68);
        round(mid-67,8,134,25,0,shell);
        target(13,0,mid-67,8,134,25);
        center(skins.index == 0 ? "W I N A M P" : skins.names[skins.index], mid, 21, 14, Color.WHITE, 130);
        stripes(mid + 68, 15, end - mid - 68);
      }
    }
    target(1, HeaderControls.STATIONS.ordinal(), x, 3, 78, 36);
    target(1, HeaderControls.FULL_SCREEN.ordinal(), fullX, 3, TvControlLayout.FULLSCREEN_WIDTH + 6, 36);
    target(1, HeaderControls.VISUALIZER.ordinal(), 737, 3, 86, 36);
    target(1, HeaderControls.LYRICS.ordinal(), 824, 3, 59, 36);
    target(1, HeaderControls.SETTINGS.ordinal(), 884, 3, 33, 36);
    target(1, HeaderControls.HELP.ordinal(), 917, 3, 37, 36);
    tile(x, 9, 72, 24, focus(1, HeaderControls.STATIONS.ordinal()), shell);
    outline(x + 8, 16, 10, 9, 1, false);
    round(x + 11, 16, 1, 9, 0, muted);
    center("Stations", x + 44, 21, 11, ink, 51);
    // Full screen is a light header action. The box is reserved for active
    // D-pad focus, with the same touch bounds when it is not focused.
    if (classic() || focus(1, HeaderControls.FULL_SCREEN.ordinal()))
      tile(fullX, 9, TvControlLayout.FULLSCREEN_WIDTH, 24, focus(1, HeaderControls.FULL_SCREEN.ordinal()), shell);
    icon("󰊓", fullX + 11, 21, 11, ink);
    center("Full screen", fullX + 48, 21, 11, ink, TvControlLayout.FULLSCREEN_WIDTH - 22);
    float tx = 885;
    if (live) {
      liveBadge(679, 12.5f);
      if (viz != 7) {
        round(577, 9, 96, 24, 8, shell);
        center("Ambient visuals", 625, 21, 11, ink, 88);
      }
    }
    tile(tx - 144, 9, 80, 24, focus(1, HeaderControls.VISUALIZER.ordinal()), shell);
    icon(marks[OrbitComparison.mode(selected(),orbitComparison)], tx - 132, 21, 11, accent);
    center(visualizerName(), tx - 102, 21, 10, ink, 46);
    icon("󰅀", tx - 73, 21, 10, muted);
    tile(tx - 59, 9, 54, 24, focus(1, HeaderControls.LYRICS.ordinal()), shell);
    boolean canRead = lyrics && (!live || p.broadcast.hasSong());
    icon("󰎈", tx - 48, 21, 11, canRead ? accent : muted);
    center("Lyrics", tx - 26, 21, 10, canRead ? ink : muted, 34);
    tile(tx, 9, 952 - tx, 24, false, shell);
    for (int i = 0; i < tools.length; i++) {
      float cx = tx + 17 + 32 * i;
      if (focus(1, HeaderControls.SETTINGS.ordinal() + i)) tile(cx - 14, 7, 28, 28, true, shell);
      icon(tools[i], cx, 21, 15, ink);
    }
  }

  String val(String k) {
    if (p.liveRadio() && p.broadcast.hasSong()) {
      if (k.equals("name")) return p.broadcast.title;
      if (k.equals("artist")) return p.broadcast.artist;
      if (k.equals("album")) return p.station;
    }
    return p.track == null ? "" : p.track.optString(k);
  }

  void liveState(float x, float y) {
    String status = p.liveStatus();
    if (status.isEmpty()) return;
    float w = fittedTextWidth(status, 14, true, 294) + 24;
    round(x - w / 2, y - 15, w, 30, 9, transport.surface);
    text(status, x, y, 14, transport.time, w - 20, true, true, false);
  }

  boolean connectingLive() {
    return p.liveRadio() && ((!p.ready && !p.retry) || p.liveBuffering);
  }

  private static final float[] CONTROL_X = {408, 442, 480, 518, 552};
  private static final PlaybackControls[] CONTROLS = PlaybackControls.values();
  private int elapsedSecond = -1, totalSecond = -1;
  String elapsed, total;
  private LinearGradient playGradient;

  float footerTime(String stamp, float centerX) {
    float extent = fittedTextWidth(stamp, 9.5f, false, 44);
    float width = TvControlLayout.footerTimeWidth(extent);
    round(centerX - width / 2, 517, width, 14, 5, transport.surface);
    center(stamp, centerX, 524, 9.5f, transport.time, 44);
    return width;
  }

  void footer() {
    // No shared player pill. Keep contrast immediately beneath the glyphs
    // and time/progress, while leaving the intervening artwork uncovered.
    boolean live = p.liveRadio();
    for (int k = 0; k < 5; k++) {
      if (live && k != PlaybackControls.PLAY.ordinal()) continue;
      boolean enabled = p.controlEnabled(CONTROLS[k]);
      boolean rated = (k == 0 && val("rating").equals("DOWN")) || (k == 4 && val("rating").equals("UP"));
      float x = CONTROL_X[k];
      target(0,k,x-17,478,34,41);
      boolean focused = focus(0, k);
      int color = rated ? (focused ? transport.focusActive : transport.active)
          : focused ? transport.focusIcon : transport.icon;
      if (!enabled) color = alpha(color, 104);
      if (k == 2) {
        brush.setShader(playGradient);
        round(x - 17, 482, 34, 34, 17, -1);
        brush.setShader(null);
        if (focused) outline(x - 19, 480, 38, 38, 19, true);
        icon(running || connectingLive() ? "󰏤" : "󰐊", x, 499, 20, transport.playGlyph);
      } else {
        if (focused) {
          round(x - 14, 485, 28, 28, 6, transport.focus);
          outline(x - 14, 485, 28, 28, 6, true);
        } else {
          round(x - 12, 487, 24, 24, 8, transport.surface);
        }
        icon(rated ? (k == 4 ? "󰔓" : "󰔑") : footer[k], x, 499, 15, color);
        if (k == 1) {
          text("z", x + 5, 496, 8, color, 10, false, true, false);
          text("Z", x + 8, 491, 6, color, 10, false, true, false);
        }
      }
    }
    if (live) {
      liveState(side ? (952 + stationDrawerEdge()) / 2 : 480, 454);
      return;
    }
    float elapsedWidth = footerTime(elapsed, 350);
    float totalWidth = footerTime(total, 610);
    float start = TvControlLayout.footerTrackStart(elapsedWidth);
    float end = TvControlLayout.footerTrackEnd(totalWidth);
    float length = end - start;
    round(start - 3, 519, length + 6, 9, 4, transport.surface);
    round(start, 522, length, 3, 2, transport.track);
    float progress = min(length, length * pos / max(1, duration));
    round(start, 522, progress, 3, 2, transport.progress);
    round(start - 2 + progress, 521, 5, 5, 3, transport.icon);
  }

  void meter() {
    meter(p.ready && p.player != null && p.player.isPlaying());
  }

  private long lastAmbient;

  private void meter(boolean playing) {
    running = playing;
    if (lastTrack != p.index) {
      lastTrack = p.index;
      pos = duration = 0;
      lastAmbient = 0;
      env = new Envelope();
      levels = env.display;
    }
    long now = SystemClock.elapsedRealtime();
    boolean active = running && !covered() && !p.liveBuffering;
    viz = rotation.tick(now, active);
    if (p.liveRadio()) {
      if (active && viz != 7) {
        if (lastAmbient > 0) pos += min(100, now - lastAmbient);
        env.drift(pos, viz);
      }
      lastAmbient = active ? now : 0;
    } else {
      pos = p.ready ? max(0, p.player.getCurrentPosition()) : 0;
      if (p.ready && duration <= 0) duration = max(0, p.player.getDuration());
      if (p.bands != null) p.bands.follow(pos);
      if (active && viz != 7) env.step(p.bands, pos, viz);
    }
  }

  private static final float[] STAGE_SIZES={215,215,187,179,118,212,165,227};

  private void updateSurface() {
    if (p.track == null || viz == 7 || !field.graphics.canStart()) {
      field.updateDirect(false, null, backdropRevision);
      field.setVisibility(GONE);
    } else field.setVisibility(VISIBLE);
  }

  @Override protected void onAttachedToWindow() {
    super.onAttachedToWindow();
    if (!isHardwareAccelerated()) {
      field.graphics.contextFailed();
      updateSurface();
    }
  }

  // Reuse the existing envelope, palette and lyric-safe area. No decoder,
  // texture, bitmap or per-frame array is needed for the fallback itself.
  static void canvasSpectrum(Canvas canvas, Paint paint, float[] levels, AlbumPalette palette,
      int ink, float left, float top, float width, float height) {
    if (width <= 0 || height <= 0) return;
    float step = width / levels.length, bar = step * .72f;
    float radius = min(4, bar * .5f);
    for (int i = 0; i < levels.length; i++) {
      float x = left + i * step + (step - bar) * .5f;
      float h = min(height, 2 + height * max(0, levels[i]));
      int color = palette.ribbon((i + .5f) / levels.length);
      paint.setColor(mix(color, ink, .32f));
      canvas.drawRoundRect(x, top + height - h, x + bar, top + height, radius, radius, paint);
    }
  }

  private String measuredStation;
  private float stationWidth;

  void stage(float left) {
    boolean live = p.liveRadio();
    // Keep audio levels for the skin, but clear the separate effect surface.
    int mode = classic() && !full ? 7 : VisualizerFrameState.displayMode(viz, p.track != null);
    if (mode == 3 && flight == null) {
      flight = new Flight();
      p.io.execute(() -> {
        Bitmap atlas = asset("starling-flight.png");
        p.ui(() -> {
          birds = atlas;
          invalidate();
        });
      });
    }
    if (mode == 3 && full && !originalCover && !requestedHorizon) {
      requestedHorizon = true;
      p.io.execute(() -> {
        Bitmap sky = asset("starling-sky.jpg");
        p.ui(() -> {
          horizon = sky;
          invalidate();
        });
      });
    }
    float width = 952 - left, cx = left + width / 2, available = 2 * min(cx - left, 952 - cx) - 18;
    float reserve = !live && lyrics && p.lrc.length() > 0 ? lyricStrip.prepare(this,full ? 928 : available) : 0;
    boolean singing = reserve > 0;
    float bottom = singing ? 459 - reserve : 467;
    float size = STAGE_SIZES[mode];
    if (singing) size -= (mode == 4 ? 19 : 52) + max(0,reserve-70)*.55f;
    if (p.track == null) size = 155;
    float title = min(37, 20 + size * .077f), y = 54 + size;
    String name = p.track == null ? "Opening station…" : val("name");
    String artist = val("artist"), album = val("album");
    if (album.equalsIgnoreCase(name) || album.equalsIgnoreCase(artist)) album = "";
    float ty = y + title * .80f,
        ay = ty + title * .58f + 13,
        by = ay + (artist.isEmpty() ? 0 : 20),
        sy = by + (album.isEmpty() ? 0 : 21);
    float space = max(37, bottom - sy - 12);
    Field.Frame a = new Field.Frame();
    a.mode = mode;
    a.left = left + 6;
    a.right = 946;
    a.top = 46;
    a.bottom = bottom;
    a.center = cx;
    a.space = space;
    layoutFrame = a;
    if (full && phone.adaptive) { phone.expanded(a); return; }
    if (full) {
      a.left = 2;
      a.right = 958;
      a.center = 480;
      a.top = 2;
      // Orbit extends its ring below the stage. Leave it clear of the captions.
      a.bottom = (singing ? 449 - reserve : 454) - (mode == 2 ? 10 : 0);
      a.space = a.bottom - a.top;
      a.safe = 0;
      if (mode == 3) flight.draw(c, birds, originalCover ? null : horizon, a.left, a.top, a.right-a.left, a.space, env, visualColors, theme == 2);
      if (field.graphics.fallback(mode))
        canvasSpectrum(c, brush, levels, visualColors, ink, 48, a.top + a.space * .18f, 864, a.space * .78f);
      immersive.draw(this, a, singing);
      if (!running && !live && !(classic() && mode == 7 && !singing)) {
        round(451, 24, 58, 35, 17, shell);
        icon("󰏤", 480, 41, 23, ink);
      }
      return;
    }
    if (classic()) {
      winampStage(a,left,bottom+64,singing);
      return;
    }
    // Main stage is edge-to-edge artwork; focus outlines belong to controls.
    if (mode == 3)
      flight.draw(c, birds, null, left + 12, sy + 13, width - 24, space, env, visualColors, theme == 2);
    if (field.graphics.fallback(mode))
      canvasSpectrum(c, brush, levels, visualColors, ink, left + 12, sy + 14, width - 24, bottom - sy - 14);
    if (theme != 2) brush.setShadowLayer(6, 0, 2, 0xdd000000);
    if (live) {
      radioImage(cover, cx - size / 2, 54, size);
      target(8, 0, cx - size / 2, 54, size, size);
    } else image(cover, cx - size / 2, 54, size);
    brush.clearShadowLayer();
    if (theme != 2) brush.setShadowLayer(4, 0, 2, 0xff000000);
    float titleWidth = text(name, cx, ty, title, ink, available, true, true, false);
    float artistWidth = center(artist, cx, ay, 16, ink, available);
    float albumWidth = center(album, cx, by, 13, muted, available);
    brush.clearShadowLayer();
    if (p.track == null) {
      center(p.station, cx, ty + 37, 15, muted, available);
      return;
    }
    String station = live ? (pinned(p.stationId) ? "Unpin station" : "Pin station") : p.station;
    if (!station.equals(measuredStation)) {
      measuredStation = station;
      stationWidth = min(299, max(104, fittedTextWidth(station, 10.2f, true, 269) + 36));
    }
    float sw = min(available, stationWidth);
    // Keep tall peaks away from wide titles and credits, including non-Latin text.
    a.safe = TvControlLayout.protectedWidth(size, sw, titleWidth, max(artistWidth, albumWidth), available);
    round(cx - sw / 2, sy - 10, sw, 20, 10, shell);
    outline(cx - sw / 2, sy - 10, sw, 20, 10, focus(3, 0));
    if (!live) indicator(cx - sw / 2 + 10, sy);
    if (mode != 7) target(8,0,a.left,sy+14,a.right-a.left,bottom-sy-14);
    target(3,0,cx-sw/2,sy-14,sw,28);
    text(station, cx, sy, 10.2f, ink, sw - 30, true, true, false);
    icon(pinned(p.stationId) ? "󰐃" : "󰤱", cx + sw / 2 - 10, sy, 10, accent);
    if (singing) lyricStrip.draw(this, a, cx, 462, ink, muted);
  }

  void winampStage(Field.Frame a, float left, float bottom, boolean singing) {
    float w = 952-left;
    boolean header = zone == 1 || skins.level < 100 || (!skins.compact && skins.index < 41);
    float top = header ? 44 : 8;
    float h = bottom-top;
    if (dockShade()) {
      // Keep the skin's aspect, including a gap for the focus outline.
      h = min(h, (w-4)/skins.aspect+4);
      playlistTop = top+h+4;
      playlistBottom = bottom-1;
    }
    a.top = top;
    a.bottom = top+h;
    a.space = h;
    if (!skins.draw(left+w/2,top+h/2,w-4,h-4))
      center(skins.names[skins.index],left+w/2,top+h/2,16,ink,w-28);
    if (singing) lyricStrip.draw(this,a,left+w/2,526,ink,muted);
  }

  void expand() {
    if (p.track == null) {
      say("Choose a station to start the visualizer.");
      return;
    }
    full = true;
    zone = 0;
    col = 2;
    hint(p.liveRadio() ? "Left for lyrics   ·   Right for ambient visuals   ·   Back to return"
        : "Left for lyrics   ·   Right for effects   ·   Back to return");
  }

  String[] options() {
    if (WinampSkins.isMenu(popup) && classic()) return skins.menuRows(popup);
    if (popup == WinampSkins.PANEL && classic())
      return new String[]{skins.level == 0 ? "Unmute" : "Mute", "Volume down", "Volume up", "Done"};
    if (popup == 6 && classic()) {
      String volume = skins.volumeLabel() + "     ‹  › adjust    OK " + (skins.level == 0 ? "unmute" : "mute");
      String shade = skins.compact ? "Restore player" : "Windowshade";
      if (p.personalActive) return new String[]{"Skins", "Visualizer", "Lyrics", skins.timeAction(), "Player menus", "Equalizer", shade, volume, "Settings"};
      return p.liveRadio()
          ? new String[]{"Skins", "Visualizer", "Lyrics", "Previous station", skins.timeAction(), "Player menus", "Equalizer", shade, volume, "Settings"}
          : new String[]{"Skins", "Visualizer", "Lyrics", "Thumbs up", "Thumbs down", "Snooze", "Previous station", skins.timeAction(), "Player menus", "Equalizer", shade, volume, "Settings"};
    }
    if (popup == 1) return vizOptions;
    if (popup == 2) return settingNames();
    if (popup == 4) return new String[] {"Cancel", "Sign out of Pandora"};
    return new String[] {
      "Back     ·     Stations / Player",
      classic() ? "Up from Play     ·     Navigation" : "Up from Play     ·     Pin this station",
      p.liveRadio() ? "Menu     ·     Ambient visuals" : classic() && !p.personalActive ? "Menu     ·     Skins, effects and feedback" : "Menu     ·     Visualizers",
      p.liveRadio() ? "Select or Play/Pause     ·     Pause or rejoin live" : "Next / Fast Forward     ·     Skip song",
      "Down     ·     Full screen",
      "Rewind     ·     Show or hide Stations",
      p.liveRadio() || classic() ? "Left from Play     ·     Stations" : "Left past Thumbs down     ·     Stations",
      "Full screen     ·     Left lyrics / Right effect",
      p.liveRadio() ? "Full screen     ·     Back, Up, Down or tap artwork to return"
          : "Full screen     ·     Back, Up, Down or tap visualizer to return",
      "Select to return"
    };
  }

  void menu(int which) {
    if (which!=0 && classic() && guidance) notice="";
    popup = which;
    choice = which == 1 ? visualizerChoice() : 0;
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
      Bitmap art = stationArt.get(row.optString(2), row.optString(3));
      boolean live = radio(row.optString(0));
      if (live) radioImage(art, 54, y + 6, 41, row.optString(6).isEmpty() ? row.optString(7) : row.optString(6));
      else image(art, 54, y + 6, 41);
      if (live) liveBadge(112, y + 18);
      text(row.optString(1), live ? 166 : 112, y + 26, 16, ink, live ? 441 : 495, false, current, false);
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
    if(p.personalActive && !p.personal.custom(key)) {
      say("This built-in library can’t be renamed or removed.");
      return;
    }
    boolean remove = removeAction;
    if (remove && key.equals(p.stationId)) {
      say("Play another station before removing this one.");
      return;
    }
    AlertDialog.Builder dialog = stationPrompt(remove ? "Remove “" + name + "”?" : "Rename station")
        .setNegativeButton("Cancel", null);
    EditText input = remove ? null : new EditText(p);
    if (remove) {
      dialog.setMessage(radio(key) ? "This removes the saved live station from your library on this TV."
              : p.personalActive ? "This removes the source. For a picked folder, it also revokes access and forgets favorites from that folder. Your audio files are not deleted."
              : "This removes the station from your Pandora library on every device.")
          .setPositiveButton(radio(key) ? "Remove station" : p.personalActive ? "Remove source" : "Remove from Pandora",
              (d, k) -> saveStation(key, true, ""));
    } else {
      input.setSingleLine(true);
      input.setText(name);
      input.selectAll();
      dialog.setView(input)
          .setPositiveButton("Save name", (d, k) -> {
            String title = input.getText().toString().trim();
            if (!title.equals(name)) saveStation(key, false, title);
          });
    }
    AlertDialog alert = showPrompt(dialog.create(),input);
    if (remove) {
      Button cancel = alert.getButton(AlertDialog.BUTTON_NEGATIVE);
      if (classic()) cancel.setFocusableInTouchMode(true);
      cancel.requestFocus();
    }
  }

  void saveStation(String key, boolean remove, String title) {
    if (savingStation || p.deck != this) return;
    if(p.personalActive) {
      if(!remove && title.isEmpty()) {say("Enter a name.");return;}
      p.personal.edit(key,title,remove);
      if(remove) {
        if (recent.remove(key)) saveRecent();
        pins.remove(key);
        if(key.equals(sourcePreferences().getString("last",""))) sourcePreferences().edit().remove("last").apply();
        save();
      } else if(key.equals(p.stationId)) p.station=title;
      removeAction=false;
      refreshed(p.personal.rows());
      say(remove?"Music source removed":"Music source renamed");
      return;
    }
    savingStation = true;
    invalidate();
    p.request(remove ? "remove" : "rename", key, title, 0, response -> {
      if (p.deck != this) return;
      if (remove) {
        if (recent.remove(key)) saveRecent();
        pinSet(key).remove(key);
        radioAdded.remove(key);
        if (key.equals(lastStation())) rememberStation("");
        save();
      } else if (key.equals(p.stationId)) {
        p.station = title;
        if (p.liveRadio()) p.track.put("name", title);
      }
      removeAction = false;
      refreshed(response.getJSONArray("rows"));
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

  private String[] settingNames() {
    return new String[] {
      "Theme",
      p.liveRadio() ? "Song lyrics" : "Synced lyrics",
      p.liveRadio() ? "Ambient visuals" : "Visualizer",
      "Stations",
      "Auto-hide Stations",
      "Music sources",
      p.personalActive ? "Pandora radio" : "Pandora account",
      "App updates",
      "Update preferences",
      p.track == null ? "Station library" : "Now playing"
    };
  }

  private String settingDescription = "";
  void preferences() {
    c.drawColor(mix(panel, shell, .43f));
    if (classic()) {
      skins.window(skins.playlist,8,8,944,524);
      round(18,16,924,508,0,shell);
      stripes(170,33,440);
    }
    text("Settings", 34, 39, 25, ink, 450, false, true, false);
    center(versionLabel, 773, 39, 14, muted, 302);
    String[] names = settingNames();
    String[] captions = {
      AlbumBackdrop.NAMES[theme],
      lyrics ? "On" : "Off",
      visualizerName(),
      "Manage stations",
      autoHideStations ? "On" : "Off",
      p.personalActive ? "Personal library" : "Pandora",
      p.personalActive ? "Switch" : "Sign out",
      p.updates.status,
      !p.updates.enabled() ? "Off" : p.updates.autoInstall() ? "Install when idle" : "Checks on",
      "Return"
    };
    String[] notes = {
      classic() ? "Left or Right to choose a skin. Select to change theme." : "Choose artwork, album colors, dark, light or Winamp View.",
      p.liveRadio() ? "Open Lyrics for a song identified by the station." :
          p.personalActive ? "Timed lyrics are not fetched for personal music." : "Use song details to find timed lyrics on LRCLIB.",
      p.liveRadio() ? "Broadcasts use gentle, unsynced motion." : "Choose how the player responds to music.",
      p.personalActive ? "Rename or remove a source without deleting its music." : "Rename or remove Pandora and saved live stations.",
      "Close the list when playback starts.",
      "Choose Pandora, live radio or your own audio.",
      p.personalActive ? "Return to your Pandora stations and personal settings." : "Your saved session is encrypted on this TV.",
      "Check for an update to this TV.",
      "Manage downloads and installation when idle.",
      p.track == null ? "Return to the station library." : "Return to the player."
    };
    // One stable control per row. Keep help for the focused action at a
    // readable distance from the values, even with the player drawer open.
    for (int j = 0; j < names.length; j++) {
      float y = 72 + j * 41 + (j >= 3 ? 6 : 0) + (j >= 7 ? 6 : 0);
      boolean active = choice == j;
      target(4, j, 32, y, 547, 38);
      round(32, y, 547, 38, 9, active ? stationFocus : alpha(ink, 16));
      text(names[j], 48, y + 19, 16, active ? stationText : ink, 270, false, active, false);
      stationary = !active;
      float width = fittedTextWidth(captions[j], 14, active, 214);
      text(captions[j], 562 - width, y + 19, 14, active ? stationText : muted, 214, false, active, false);
      stationary = false;
      if (j == 7 && p.updates.ready) round(164, y+15, 8, 8, 4, active ? stationText : accent);
    }
    round(601, 72, 327, 419, 14, shell);
    String group = choice < 3 ? "LISTENING" : choice < 7 ? "LIBRARY & ACCOUNT" :
        choice < 9 ? "UPDATES" : "PLAYER";
    text(group, 625, 103, 12, accent, 278, false, true, false);
    text(names[choice], 625, 139, 21, ink, 278, false, true, false);
    String line = notes[choice];
    for (float y = 178; !line.isEmpty(); y += 23) {
      brush.setTextSize(16);
      int fit = brush.breakText(line, true, 278, null);
      int split = TvControlLayout.titleBreak(line, fit);
      if (split == 0) split = line.length();
      label(line.substring(0, split), 625, y, 16, muted, 278);
      line = line.substring(split).trim();
    }
    settingDescription = names[choice] + ", " + captions[choice] + ". " + notes[choice];
    if (choice == 0 && classic()) {
      center(skins.names[skins.index], 764, 252, 18, ink, 275);
      if (!skins.draw(764, 350, 250, 155)) {
        bevel(640, 303, 248, 80, panel);
        stripes(650, 312, 228);
        bevel(650, 331, 228, 42, shell);
        center("MICRO-PANDORA", 764, 352, 19, ink, 201);
      }
    }
    if (choice == 7 || choice == 8) {
      String[] device = {Build.MODEL, platform, processAbi + " · " + getWidth() + " × " + getHeight(),
          field.graphics.description(viz, field.hasRendererGles3())};
      text("THIS TV", 625, 290, 12, accent, 278, false, true, false);
      for (int i = 0; i < device.length; i++) {
        label(device[i], 625, 320 + i * 26, 14, ink, 278);
        settingDescription += ". " + device[i];
      }
    }
    label("Select to choose   ·   Back to return", 625, 459, 14, muted, 278);
  }

  void drawMenu() {
    if (popup == 7 && classic()) { skins.eq.draw(); return; }
    if (popup == 2) {
      preferences();
      return;
    }
    String[] list = options();
    final boolean compact = popup == 1 && orbitComparison;
    final int row = compact ? 29 : popup == 6 ? 34 : 39, first = compact ? 49 : 61;
    float w = popup == 1 ? (orbitComparison ? 286 : p.liveRadio() ? 258 : 220) : 380,
        h = first + list.length * row + 1,
        x = popup == 1 ? (orbitComparison ? 554 : 590) : (960 - w) * .5f,
        y = popup == 1 ? 42 : (540 - h) * .5f;
    if (popup != 1) c.drawColor(0x77000000);
    boolean skinned = classic();
    int menuInk = skinned ? skins.listInk : ink;
    if (skinned) {
      skins.window(skins.playlist,x,y,w,h);
      round(x+7,y+7,w-14,h-14,0,skins.list);
      bevel(x+7,y+7,w-14,27,skins.button);
    } else {
      round(x, y, w, h, 11, mix(panel, shell, .6f));
      outline(x, y, w, h, 11, false);
    }
    text(
        popup == 1
            ? p.liveRadio() ? "Ambient visuals" : "Visualizer"
            : WinampSkins.isMenu(popup) ? WinampSkins.menuTitle(popup)
            : popup == WinampSkins.PANEL ? skins.volumeLabel() : popup == 6 ? "Winamp" : popup == 4 ? "Sign out?" : "Remote controls",
        x + 16,
        y + 20,
        15,
        skinned ? skins.buttonInk : ink,
        w - 28,
        false,
        true,
        false);
    if (popup == 1 && rotation.random && p.track != null)
      center(vizOptions[viz], x + w - 56, y + 20, 13, skinned ? skins.buttonInk : muted, 88);
    for (int k = 0; k < list.length; k++) {
      float yy = y + first + row * k;
      target(4,k,x,yy-row*.5f,w,row-1);
      boolean focused = choice == k;
      if (focused) round(x + 9, yy - (row-5)*.5f, w - 18, row-5, skinned ? 0 : 7, stationFocus);
      if (focused && skinned) round(x+10,yy-(row-9)*.5f,3,row-9,0,skins.selectedInk);
      if (popup == 1) {
        int detail = focused ? stationText : skinned ? menuInk : accent;
        icon(marks[OrbitComparison.mode(k,orbitComparison)], x + 25, yy, 15, detail);
        if (k == visualizerChoice()) icon("󰄬", x + w - 24, yy, 15, detail);
      }
      text(popup == 1 && k == Shuffle.RANDOM_SELECTION ? "Random   ·   30s" : list[k],
          x + (popup == 1 ? 42 : 19), yy, 15, focused ? stationText : menuInk,
          w - (popup == 1 ? 82 : 38), false, focused, false);
    }
  }

  Field.Frame layoutFrame;
  boolean scheduled;
  long lastDraw;

  // Keep the player display list cached between progress/lyrics changes.
  // Only the flock animates Canvas content at display cadence.
  void publish() {
    Field.Frame l = layoutFrame;
    if (field.graphics.fallback(l.mode)) {
      if (field.frame != null && field.frame.mode != 7) {
        Field.Frame clear = new Field.Frame();
        clear.mode = 7;
        field.submit(clear);
        field.updateDirect(false, clear, backdropRevision);
      }
      return;
    }
    // Starling paints on Canvas and Off has no GL content. Publish each
    // transition once so the old GL frame and direct surface are cleared.
    Field.Frame last = field.frame;
    if ((l.mode == 3 || l.mode == 7) && last != null && last.mode == l.mode) return;
    Field.Frame a = new Field.Frame();
    a.mode = l.mode;
    a.orbitVariant = a.mode == 2 ? orbitVariant : OrbitComparison.CONTROL;
    a.immediate = immediateVisuals && (a.mode == 2 || a.mode == 5);
    a.full = full;
    a.playing = p.foreground && running && l.mode != 7 && !covered() && !p.liveBuffering;
    a.position = pos;
    a.left = l.left;
    a.right = l.right;
    a.top = l.top;
    a.bottom = l.bottom;
    a.space = l.space;
    a.center = l.center;
    a.safe = l.safe;
    a.voice = l.voice;
    // Nebula drift follows playback, not the envelope's capped smoothing
    // step. A missed render frame must not slow the cloud's motion.
    a.phase = viz == 5 ? pos * .001f : env.phase;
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
    a.visualColors = visualColors;
    a.coverWidth = originalCover ? cover.getWidth() : 0;

    int mode = a.mode;
    if (mode == 0 || mode == 4) a.values = levels.clone();
    if (mode == 0) a.peaks = env.caps.clone();
    if (mode == 1 || mode == 2) a.latest = env.trail[0].clone();
    if (mode == 4) {
      a.history = env.trail.clone();
      a.history[0] = env.trail[0].clone();
    }
    if (mode == 2) {
      a.orbitGlow = orbitGlow;
      a.orbitAttack = new float[56];
      for (int i = 0; i < 56; i++) {
        float fast = env.previous[i];
        float held = env.level[i];
        a.orbitAttack[i] = Math.min(1, Math.max(.70f * fast + .30f * held, .62f * held));
      }
    }
    if (mode == 6) {
      a.front = env.rayAge.clone();
      a.impulse = env.rayPower.clone();
    }
    if (mode == 5 || mode == 6) a.coarse = env.coarse.clone();
    field.submit(a);
    boolean direct = DirectPresentationPolicy.useDirect(orbitComparison, directVisuals,
        directPresentationDevice, field.hasRendererGles3(), a.full, a.mode);
    field.updateDirect(direct, a, backdropRevision);
  }

  void transportChanged(boolean playing) {
    if (!playing) field.pauseOrbit();
    if (running == playing) return;
    // Transport callbacks restart the clock, including on a paused player.
    if (scheduled) {
      Choreographer.getInstance().removeFrameCallback(this);
      scheduled = false;
    }
    meter(playing);
    invalidate();
  }

  private boolean covered() {
    return popup == 5 || popup == 2 || popup == 7 || launchGrid();
  }

  boolean needsAnalysis() {
    return viz != 7 && !covered();
  }

  private boolean needsClock() {
    return p.foreground && isAttachedToWindow() && VisualizerFrameState.needsClock(
        covered(), p.liveRadio(), running && !p.liveBuffering, viz);
  }

  void schedule() {
    if (!scheduled && needsClock()) {
      scheduled = true;
      long delay = viz == 7 ? 150 : field.graphics.fallback(viz) ? 24 : 0;
      Choreographer.getInstance().postFrameCallbackDelayed(this, delay);
    }
  }

  @Override
  public void doFrame(long ns) {
    scheduled = false;
    if (!needsClock()) return;
    // Choreographer already follows the active display cadence.
    int previousPosition = pos, previousDuration = duration, previousTrack = lastTrack;
    boolean active = running;
    meter();
    if (classic() && !full) {
      if (previousTrack != lastTrack || previousDuration != duration || active != running
          || SystemClock.uptimeMillis()-lastDraw >= (viz == 7 ? 150 : 42)) invalidate();
      schedule();
      return;
    }
    if (previousTrack != lastTrack || previousDuration != duration
        || (!running && pos != previousPosition) || active != running
        || layoutFrame.mode != viz
        || field.graphics.fallback(viz)
        || (!p.liveRadio() || viz == 3) && layoutFrame.redrawDeck(running, p.track == null ? 7 : viz,
            SystemClock.uptimeMillis() - lastDraw, lyrics && p.lrc.length() > 0)) {
      invalidate();
    } else if (running && layoutFrame.mode != 7) publish();
    schedule();
  }

  @Override
  protected void onDetachedFromWindow() {
    syncBackCallback(false);
    field.updateDirect(false, null, backdropRevision);
    field.pauseOrbit();
    removeCallbacks(expireNotice);
    removeCallbacks(advanceLabel);
    scheduledScroll = 0;
    longLabels.clear();
    dismissCatalog();
    Choreographer.getInstance().removeFrameCallback(this);
    scheduled = false;
    super.onDetachedFromWindow();
  }

  private boolean analysisVisible;

  public void onDraw(Canvas canvas) {
    targetCount=0;
    c = canvas;
    c.save();
    phone.begin();
    lastDraw = SystemClock.uptimeMillis();
    nextScroll = Long.MAX_VALUE;
    if (layoutFrame == null) meter();
    if (elapsedSecond != pos / 1000) {
      elapsedSecond = pos / 1000;
      elapsed = p.stamp(pos);
    }
    if (totalSecond != duration / 1000) {
      totalSecond = duration / 1000;
      total = p.stamp(duration);
    }
    boolean libraryOnly = launchGrid();
    if (analysisVisible != needsAnalysis()) {
      analysisVisible = needsAnalysis();
      p.updateAnalysis();
    }
    if (libraryOnly) {
      full = false;
      if (zone != 4) zone = 2;
    }
    if (phone.adaptive) {
      phone.draw(libraryOnly);
    } else {
    float left = side && !full && !dockShade() ? stationDrawerEdge() : 8;
    if (covered()) {
      layoutFrame = new Field.Frame();
      layoutFrame.mode = 7;
    } else {
      stage(left);
    }
    stationArt.begin();
    if (!full && popup != 5 && popup != 2 && popup != 7) {
      if (libraryOnly && classic()) playlist(944, true);
      else if (libraryOnly) stationCards();
      else {
        if (side && classic()) playlist(dockShade() ? 944 : stationDrawerWidth, false);
        else if (side) stationList(stationDrawerWidth);
        header(left);
        if (!classic()) footer();
      }
      if (p.updates.ready) round(libraryOnly ? 927 : 910, libraryOnly ? 21 : 9, 6, 6, 3, accent);
    }
    if (popup!=0) targetCount=0;
    if (popup == 5) manageStations();
    else if (popup > 0) drawMenu();
    stationArt.end();
    }
    if (phone.adaptive && !guidance && !notice.isEmpty() && SystemClock.uptimeMillis()<until) {
      round(10,phone.height-83,phone.width-20,32,0,shell);
      center(notice,phone.width/2,phone.height-67,14,ink,phone.width-30);
    } else if (!phone.adaptive && !notice.isEmpty() && SystemClock.uptimeMillis() < until) {
      if (covered()) round(20, 493, 920, 35, 10, shell);
      float w = min(892, fittedTextWidth(notice, 14, false, 862) + 30);
      float y = covered() ? 510 : full ? (running ? 42 : 77) :
          p.liveRadio() && !p.liveStatus().isEmpty() ? 415 : 452;
      round(480 - w / 2, y - 14, w, 28, 9, shell);
      center(notice, 480, y, 14, ink, w - 20);
    }
    c.restore();
    c = null;
    if (libraryOnly && !reportedGrid) {
      reportedGrid = true;
      p.reportFullyDrawn();
    }
    for (int i = longLabels.size() - 1; i >= 0; i--) {
      LongLabel label = longLabels.get(i);
      if (!label.seen) longLabels.remove(i);
      else label.seen = false;
    }
    if (scheduledScroll != 0 && (longLabels.isEmpty() || scheduledScroll > nextScroll)) {
      removeCallbacks(advanceLabel);
      scheduledScroll = 0;
    }
    if (scheduledScroll == 0 && !longLabels.isEmpty() && p.foreground
        && postDelayed(advanceLabel, max(1, nextScroll - lastDraw))) scheduledScroll = nextScroll;
    String description =
        classic() && (popup == WinampSkins.PANEL || popup == 6 || WinampSkins.isMenu(popup)) && choice >= 0 && choice < options().length ? "Winamp, " + options()[choice] +
            (popup == WinampSkins.PANEL ? ", " + skins.volumeLabel() : "") :
        popup == 7 && classic() ? "Equalizer, " + skins.eq.name(skins.eq.cursor) : popup == 1
            ? "Visualizer picker, " + vizOptions[choice] + (choice == selected() ? ", selected" : "")
            : popup == 2
                ? "Settings, " + settingDescription
                : popup == 5 ? "Manage stations" : popup != 0
                    ? "Dialog"
                    : zone == 4 ? libraryOnly ? SECTIONS[col].title : "Browse " + section.title
                    : zone == 2 ? stationDescription()
                    : p.track == null
                        ? "Micro-Pandora station library"
                        : p.liveRadio() ? "Live radio, " + p.station +
                            (p.broadcast.hasSong() ? ", " + p.broadcast.title + " by " + p.broadcast.artist : "") +
                            (p.liveStatus().isEmpty() ? ", playing" : ", " + p.liveStatus())
                        : running ? "Playing with " + visualizerName() : "Paused";
    if (full && popup == 0) description += p.liveRadio()
        ? ". Full screen. Tap the artwork or press Back to return."
        : ". Full screen. Tap the visualizer or press Back to return.";
    if (!full && popup == 0 && (zone == 0 || zone == 1))
      description += ". " + focusedControl();
    syncBackCallback(TvCompatibility.handlesBack(popup, full, zone, results, filtered(), p.track != null));
    if (!description.equals(getContentDescription())) setContentDescription(description);
    if (nodes != null) nodes.refresh();
    publish();
    schedule();
  }

  // Expose the same controls as the remote, including when the TV has no
  // touch screen. Let the existing handler enforce popup and playback rules.
  static final int NAV_ACTION = 0x7f0a0100;
  static final int[] NAV_KEYS = {KEYCODE_DPAD_LEFT, KEYCODE_DPAD_RIGHT,
      KEYCODE_DPAD_UP, KEYCODE_DPAD_DOWN, KEYCODE_BACK, KEYCODE_MENU};
  static final String[] NAV_LABELS = {"Left", "Right", "Up", "Down", "Back", "Menu"};

  String focusedControl() {
    if (full && popup == 0) return "Play or pause";
    if (popup == 1) return "Choose " + vizOptions[choice];
    if (popup != 0) return "Select";
    if (zone == 2) return stationDescription();
    if (zone == 1 && col >= 0 && col < HeaderControls.values().length) {
      switch (HeaderControls.values()[col]) {
        case STATIONS: return "Stations";
        case VISUALIZER: return "Visualizer";
        case LYRICS: return "Lyrics";
        default: return HeaderControls.values()[col].hint;
      }
    }
    if (zone == 0 && p.track != null && col >= 0 && col < PlaybackControls.values().length) {
      PlaybackControls action = PlaybackControls.values()[col];
      return action == PlaybackControls.PLAY ? "Play or pause" : action.label;
    }
    return "Select";
  }

  // A Canvas has no native button children. Expose only the targets from
  // the last completed draw. Never interpret an old node as a different row.
  private ControlNodes nodes;
  @Override public AccessibilityNodeProvider getAccessibilityNodeProvider() {
    if (nodes == null) nodes = new ControlNodes();
    return nodes;
  }

  String targetName(int area, int item) {
    switch (area) {
      case WinampPhone.COMMAND: return WinampPhone.LABELS[item];
      case 0:
        PlaybackControls button = PlaybackControls.values()[item];
        return button == PlaybackControls.PLAY ? "Play or pause" : button.label;
      case 1:
        HeaderControls header = HeaderControls.values()[item];
        switch (header) {
          case STATIONS: return "Stations";
          case VISUALIZER: return "Visualizer";
          case LYRICS: return "Lyrics";
          default: return header.hint;
        }
      case 2: return stationDescription(item);
      case 3: return (pinned(p.stationId) ? "Unpin " : "Pin ") + p.station;
      case 4:
        String[] labels = options();
        return item < labels.length ? labels[item] : "";
      case 5:
      case 6:
        JSONArray row = p.rows.optJSONArray(item);
        return row == null ? "" : (area == 5 ? "Rename " : "Remove ") + row.optString(1);
      case 7:
        if (item >= entries.size()) return "";
        String[] entry = entries.get(item);
        return (pinned(entry[0]) ? "Unpin " : "Pin ") + entry[1];
      case 8: return full ? "Exit full screen" : "Full screen";
      case 9: return p.liveRadio() ? "Play or pause" : "Toggle lyrics";
      case 11: return "Clear search";
      case WinampSkins.MENU_TARGET: return WinampSkins.menuTitle(item);
      case WinampSkins.TIME: return skins.timeAction();
      case WinampSkins.PREVIOUS: return "Previous station";
      case WinampSkins.VOLUME:
        if (skins == null) return "";
        if (item == WinampSkins.MUTE) return skins.level == 0 ? "Unmute" : "Mute";
        if (item == WinampSkins.LOWER) return "Volume down";
        if (item == WinampSkins.RAISE) return "Volume up";
        return skins.volumeLabel();
      case 13: return "Choose Winamp skin";
      case 16: return "Equalizer";
      case 17: return skins == null ? "" : skins.eq.name(item);
      case 14: return skins != null && skins.compact ? "Restore player" : "Windowshade";
      case 15: return item == 1 ? "Play" : "Pause";
      case 12: return launchGrid() ? SECTIONS[item].title : "Choose list";
      default: return "";
    }
  }

  private String targetKey(int area, int item) {
    if ((area == 2 || area == 7) && item >= 0 && item < entries.size()) return entries.get(item)[0];
    if (area == 5 || area == 6) {
      JSONArray row = p.rows.optJSONArray(item);
      return row == null ? "" : row.optString(0);
    }
    if (area == 3) return p.stationId;
    return "";
  }

  private final class ControlNodes extends AccessibilityNodeProvider {
    final AccessibilityManager manager =
        (AccessibilityManager)getContext().getSystemService(Context.ACCESSIBILITY_SERVICE);
    final int[] ids = new int[targets.length];
    final String[] labels = new String[targets.length], keys = new String[targets.length];
    final int[] zones = new int[targets.length], indices = new int[targets.length];
    int shownPopup = -1, count, focused = -1, serial;
    boolean shownFull;

    void refresh() {
      if (!manager.isEnabled()) return;
      boolean page = shownPopup != popup || shownFull != full;
      boolean changed = page || count != targetCount;
      for (int i = 0; i < targetCount; i++) {
        String label = targetName(areas[i], items[i]);
        String key = targetKey(areas[i], items[i]);
        if (page || i >= count || !Objects.equals(keys[i], key) || !label.equals(labels[i])
            || zones[i] != areas[i] || indices[i] != items[i]) {
          ids[i] = ++serial;
          zones[i] = areas[i];
          indices[i] = items[i];
          labels[i] = label;
          keys[i] = key;
          changed = true;
        }
      }
      shownPopup = popup;
      shownFull = full;
      count = targetCount;
      if (changed) {
        if (slot(focused) < 0) focused = -1;
        sendAccessibilityEvent(AccessibilityEvent.TYPE_WINDOW_CONTENT_CHANGED);
      }
    }

    int slot(int id) {
      if (id < 0 || shownPopup != popup || shownFull != full) return -1;
      for (int i = 0; i < min(count, targetCount); i++) {
        if (ids[i] == id && !labels[i].isEmpty() && zones[i] == areas[i] && indices[i] == items[i]
            && Objects.equals(keys[i], targetKey(areas[i], items[i]))
            && labels[i].equals(targetName(areas[i], items[i]))) return i;
      }
      return -1;
    }

    @Override public AccessibilityNodeInfo createAccessibilityNodeInfo(int id) {
      if (id == View.NO_ID) {
        AccessibilityNodeInfo host = AccessibilityNodeInfo.obtain(Deck.this);
        Deck.this.onInitializeAccessibilityNodeInfo(host);
        refresh();
        for (int i = 0; i < count; i++) if (!labels[i].isEmpty()) host.addChild(Deck.this, ids[i]);
        return host;
      }
      int n = slot(id);
      if (n < 0) return null;
      AccessibilityNodeInfo node = AccessibilityNodeInfo.obtain(Deck.this, id);
      node.setParent(Deck.this);
      node.setPackageName(getContext().getPackageName());
      node.setClassName(Button.class.getName());
      node.setContentDescription(labels[n]);
      node.setVisibleToUser(isShown());
      node.setEnabled(isEnabled() && !p.closed);
      node.setClickable(true);
      node.setFocusable(true);
      node.setAccessibilityFocused(focused == id);
      node.addAction(AccessibilityNodeInfo.ACTION_CLICK);
      node.addAction(focused == id ? AccessibilityNodeInfo.ACTION_CLEAR_ACCESSIBILITY_FOCUS
                                   : AccessibilityNodeInfo.ACTION_ACCESSIBILITY_FOCUS);
      RectF box = targets[n];
      float sx = phone.scale, sy = phone.scaleY;
      Rect bounds = new Rect(Math.round(box.left*sx), Math.round(box.top*sy),
                             Math.round(box.right*sx), Math.round(box.bottom*sy));
      bounds.offset(Math.round(phone.dx),Math.round(phone.dy));
      node.setBoundsInParent(bounds);
      int[] origin = new int[2];
      getLocationOnScreen(origin);
      bounds.offset(origin[0], origin[1]);
      node.setBoundsInScreen(bounds);
      return node;
    }

    @Override public AccessibilityNodeInfo findFocus(int type) {
      return type == AccessibilityNodeInfo.FOCUS_ACCESSIBILITY && focused >= 0
          ? createAccessibilityNodeInfo(focused) : null;
    }

    void announce(int id, int type) {
      if (getParent() == null || id < 0) return;
      AccessibilityEvent event = AccessibilityEvent.obtain(type);
      event.setPackageName(getContext().getPackageName());
      event.setClassName(Button.class.getName());
      event.setSource(Deck.this, id);
      getParent().requestSendAccessibilityEvent(Deck.this, event);
    }

    @Override public boolean performAction(int id, int action, Bundle args) {
      if (id == View.NO_ID) return Deck.this.performAccessibilityAction(action, args);
      int n = slot(id);
      if (n < 0 || !isEnabled() || !isShown() || !hasWindowFocus() || p.closed || !p.foreground) return false;
      if (action == AccessibilityNodeInfo.ACTION_CLICK) {
        activateTarget(areas[n], items[n], false);
        nextResults();
        invalidate();
        return true;
      }
      if (action == AccessibilityNodeInfo.ACTION_ACCESSIBILITY_FOCUS && id != focused) {
        announce(focused, AccessibilityEvent.TYPE_VIEW_ACCESSIBILITY_FOCUS_CLEARED);
        focused = id;
        announce(id, AccessibilityEvent.TYPE_VIEW_ACCESSIBILITY_FOCUSED);
        return true;
      }
      if (action == AccessibilityNodeInfo.ACTION_CLEAR_ACCESSIBILITY_FOCUS && id == focused) {
        focused = -1;
        announce(id, AccessibilityEvent.TYPE_VIEW_ACCESSIBILITY_FOCUS_CLEARED);
        return true;
      }
      return false;
    }
  }

  @Override public void onInitializeAccessibilityNodeInfo(AccessibilityNodeInfo info) {
    super.onInitializeAccessibilityNodeInfo(info);
    if (!isEnabled() || p.closed) return;
    // A screen reader cannot follow the moving Canvas labels. Expose the
    // complete credits on demand without rebuilding them on every frame.
    if (popup == 0 && p.track != null && !p.liveRadio() && (full || zone == 0 || zone == 1)) {
      StringBuilder credits = new StringBuilder(getContentDescription());
      if (!p.station.isEmpty()) credits.append(". Station, ").append(p.station);
      if (!val("name").isEmpty()) credits.append(". Track, ").append(val("name"));
      if (!val("artist").isEmpty()) credits.append(". Artist, ").append(val("artist"));
      if (!val("album").isEmpty()) credits.append(". Album, ").append(val("album"));
      info.setContentDescription(credits);
    }
    info.setClickable(true);
    info.addAction(new AccessibilityNodeInfo.AccessibilityAction(
        AccessibilityNodeInfo.ACTION_CLICK, focusedControl()));
    for (int i = 0; i < NAV_KEYS.length; ++i) {
      String label = NAV_LABELS[i];
      if (full && popup == 0 && i < 4)
        label = i == 0 ? "Toggle lyrics" : i == 1 ? "Next visualizer" : "Exit full screen";
      info.addAction(new AccessibilityNodeInfo.AccessibilityAction(NAV_ACTION + i, label));
    }
  }

  @Override public boolean performAccessibilityAction(int action, Bundle args) {
    if (isEnabled() && isShown() && hasWindowFocus() && !p.closed && p.foreground) {
      if (action == AccessibilityNodeInfo.ACTION_CLICK) return key(KEYCODE_DPAD_CENTER, 0);
      if (action >= NAV_ACTION && action < NAV_ACTION + NAV_KEYS.length)
        return key(NAV_KEYS[action - NAV_ACTION], 0);
    }
    return super.performAccessibilityAction(action, args);
  }

  String stationDescription() { return stationDescription(sel); }

  String stationDescription(int sel) {
    if (sel < -2) return "Stations";
    if (sel == -2) return results ? "Search Pandora and live radio" : "Filter stations";
    if (sel == -1) return results ? "My stations" : p.personalActive ? "Add music" : "Add station";
    if (sel >= entries.size()) return "Settings";
    String[] row = entries.get(sel);
    return (results ? "Station search, " : "Stations, ") + (sel + 1) + " of " + entries.size()
        + ", " + row[1] + (radio(row[0]) ? ", live radio, " + row[4] : "")
        + (pinned(row[0]) ? ", pinned" : "");
  }

  void library() {
    catalogRevision++;
    results = false;
    section = Section.ALL;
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
    catalogRevision++;
    full = false;
    popup = 0;
    if (guidance) notice = "";
    side = false;
    zone = 0;
    col = 2;
    save();
    requestFocus();
    invalidate();
  }

  void openStations() {
    popup = 0;
    if (guidance) notice = "";
    showSide();
    // Explicitly opening My Stations retires the previous directory request.
    library();
    requestFocus();
    invalidate();
  }

  void showSide() {
    full = false;
    side = true;
    zone = 2;
    save();
  }

  private boolean canPinSelection() {
    return sel >= 0 && sel < entries.size() && (!results || radio(entries.get(sel)[0]));
  }

  private int savedIndex(String id) {
    int index = 0;
    while (index < p.rows.length() && !id.equals(p.rows.optJSONArray(index).optString(0))) index++;
    return index;
  }

  void pin(String id) {
    if (id.startsWith("SF:") || id.isEmpty()) return;
    if (radio(id)) {
      if (p.personalActive || radioScope.isEmpty()) return;
      if (savedIndex(id) == p.rows.length()) {
        if (!pendingPins.add(id)) return;
        String scope = radioScope;
        p.request("create", id, "", 0, reply -> {
          if (p.deck != this || !scope.equals(radioScope)) return;
          pendingPins.remove(id);
          JSONArray created = reply.getJSONArray("created");
          if (!id.equals(created.optString(0))) {
            say("Could not save this live station.");
            return;
          }
          p.rows.put(savedIndex(id), created);
          radioPins.add(id);
          radioAdded.add(id);
          save();
          refreshed(p.rows);
          say("Live station saved and pinned");
        }, error -> {
          pendingPins.remove(id);
          if (p.deck == this && scope.equals(radioScope)) say(error);
        });
        return;
      }
    }
    Set<String> source = pinSet(id);
    boolean add = source.add(id);
    if (!add) source.remove(id);
    if (radio(id)) radioAdded.add(id);
    save();
    if (!results) refreshed(p.rows);
    say(add ? "Station pinned" : "Station unpinned");
  }

  private void browse(Section next, String query) {
    catalogRevision++;
    section = next;
    filter = query;
    filterResults = new StationGrid.Filter(query, !p.personalActive);
    showSide();
    rows(p.rows, false);
    sel = entries.isEmpty() ? -2 : 0;
    if (filterResults != null && filterResults.pending) searchRadio(filterResults);
    if (entries.isEmpty() && !searchingRadio() && next != Section.ALL) {
      zone = 4;
      col = next.ordinal();
    }
  }

  void filterSavedStations() {
    EditText edit = new EditText(p);
    edit.setSingleLine();
    edit.setSaveEnabled(false);
    edit.setFilters(new InputFilter[] {new InputFilter.LengthFilter(128)});
    edit.setImeOptions(EditorInfo.IME_ACTION_SEARCH | EditorInfo.IME_FLAG_NO_EXTRACT_UI);
    edit.setText(section == Section.ALL ? filter : "");
    edit.selectAll();
    edit.setHint(p.personalActive ? "Filter your audio" : "Name, call sign, frequency or city");
    AlertDialog dialog = stationPrompt(p.personalActive ? "Filter your audio" : "Filter saved stations and live radio")
        .setView(edit)
        .setNegativeButton("Cancel", null)
        .setPositiveButton("Filter", (d, k) -> {
          if (p.deck != this) return;
          browse(Section.ALL, edit.getText().toString().trim());
        })
        .create();
    if (!p.personalActive)
      dialog.setMessage("Playing live radio does not save it. Pin it or use Add station to keep it.");
    showPrompt(dialog,edit);
    edit.setOnEditorActionListener((v, action, event) -> {
      if (action != EditorInfo.IME_ACTION_SEARCH && action != EditorInfo.IME_ACTION_DONE) return false;
      dialog.getButton(AlertDialog.BUTTON_POSITIVE).performClick();
      return true;
    });
    edit.requestFocus();
  }

  private boolean searchingRadio() {
    return !results && filterResults != null && filterResults.pending;
  }

  private void nextResults() {
    if (!results && zone == 2 && !p.personalActive && filterResults != null
        && filterResults.advance(sel, entries.size())) searchRadio(filterResults);
  }

  private void searchRadio(StationGrid.Filter lookup) {
    // Make saved matches immediately available. A refresh may change the library
    // before the local catalog returns, so merge into the latest rows by ID.
    p.request("radio-search", lookup.query, "", lookup.limit, response -> {
      if (p.deck != this || lookup != filterResults) return;
      JSONArray found = response.getJSONArray("results");
      lookup.complete(found.length());
      lookup.radio.clear();
      for (int i = 0; i < found.length(); i++) {
        String[] row = stationRow(found.getJSONArray(i), true);
        if (radio(row[0])) lookup.radio.put(row[0], row);
      }
      boolean wasEmpty = entries.isEmpty() && sel == -2 && zone == 2;
      refreshed(p.rows);
      if (wasEmpty && !entries.isEmpty() && !results) sel = 0;
    }, error -> {
      if (p.deck != this || lookup != filterResults) return;
      lookup.complete(0);
      if (!results) say(error);
    });
  }

  void dismissCatalog() {
    if (catalogDialog != null) catalogDialog.dismiss();
    catalogDialog = null;
  }

  void searchPandora() {
    catalogRevision++;
    if (p.personalActive || p.deck != this) return;
    EditText input = new EditText(p);
    input.setSingleLine();
    input.setSaveEnabled(false);
    input.setHint("Artist, song, genre, station, frequency or city");
    input.setImeOptions(EditorInfo.IME_ACTION_SEARCH | EditorInfo.IME_FLAG_NO_EXTRACT_UI);
    input.setFilters(new InputFilter[] {new InputFilter.LengthFilter(128)});
    input.setText(catalogQuery);
    input.selectAll();
    AlertDialog dialog = stationPrompt("Add a station")
        .setMessage("Choose a station to add it or add and play.")
        .setView(input)
        .setPositiveButton("Search", null)
        .setNeutralButton("Refresh", null)
        .setNegativeButton("Cancel", null)
        .create();
    catalogDialog = dialog;
    showPrompt(dialog,input);
    Button search = dialog.getButton(AlertDialog.BUTTON_POSITIVE);
    Button refresh = dialog.getButton(AlertDialog.BUTTON_NEUTRAL);
    search.setOnClickListener(v -> submitCatalog(dialog, input, false));
    refresh.setOnClickListener(v -> submitCatalog(dialog, input, true));
    input.setOnEditorActionListener((v, action, event) -> {
      if (action != EditorInfo.IME_ACTION_SEARCH && action != EditorInfo.IME_ACTION_DONE) return false;
      if (search.isEnabled()) search.performClick();
      return true;
    });
    input.requestFocus();
  }

  void submitCatalog(AlertDialog dialog, EditText input, boolean refresh) {
    if (p.deck != this || p.personalActive || !dialog.isShowing() || !input.isEnabled()) return;
    String query = input.getText().toString().trim();
    if (!refresh && query.isEmpty()) {
      input.setError("Enter an artist, song, genre, station, frequency or city.");
      input.requestFocus();
      return;
    }
    // A new search invalidates the server's previous seed list, even on failure.
    if (results) rows(p.rows, false);
    if (!refresh) catalogQuery = query;
    input.setEnabled(false);
    dialog.getButton(AlertDialog.BUTTON_POSITIVE).setEnabled(false);
    dialog.getButton(AlertDialog.BUTTON_NEUTRAL).setEnabled(false);
    dialog.setMessage(refresh ? "Refreshing your stations…" : "Searching Pandora and live radio…");
    if (!refresh) {
      new CatalogLookup(dialog, input).start(query);
      return;
    }
    p.request("stations", "", "", 0, j -> {
      if (p.deck != this || !dialog.isShowing()) return;
      p.rows = j.getJSONArray("rows");
      library();
      say("Stations refreshed");
      dismissCatalog();
    }, error -> catalogRetry(dialog, input, error));
  }

  private int catalogRevision;

  private final class CatalogLookup {
    final AlertDialog dialog;
    final EditText input;
    final int revision = ++catalogRevision, epoch = p.sourceEpoch;
    JSONArray preview;

    CatalogLookup(AlertDialog dialog, EditText input) {
      this.dialog = dialog;
      this.input = input;
    }

    boolean current() {
      return p.deck == Deck.this && !p.personalActive && epoch == p.sourceEpoch
          && revision == catalogRevision && (preview == null ? dialog.isShowing()
              : results && catalogRows == preview && catalogDialog == null);
    }

    void failed() {
      p.ui(() -> {
        if (current() && preview == null) catalogRetry(dialog, input, "Could not search stations. Try again.");
      });
    }

    void start(String query) {
      Player.api.execute(() -> {
        try {
          com.chaquo.python.PyObject job = p.engine.callAttr("CatalogLookup", query);
          p.io.execute(() -> {
            try {
              java.util.function.Consumer<String> local = data -> p.ui(() -> show(data, true));
              job.callAttr("fetch", local);
              Player.api.execute(() -> {
                try {
                  String result = job.callAttr("finish").toString();
                  p.ui(() -> show(result, false));
                } catch (Exception error) { failed(); }
              });
            } catch (Exception error) { failed(); }
          });
        } catch (Exception error) { failed(); }
      });
    }

    void show(String data, boolean partial) {
      if (!current()) return;
      try {
        JSONObject response = partial ? null : new JSONObject(data);
        if (response != null && response.has("error")) {
          if (preview == null) catalogRetry(dialog, input, response.optString("error"));
          return;
        }
        JSONArray found = partial ? new JSONArray(data) : response.getJSONArray("results");
        if (found.length() == 0) {
          catalogRetry(dialog, input, "No matching stations. Try another name, artist or city.");
        } else if (preview != null) {
          // The local prefix stays in place, including any focused pin or row.
          for (int i = preview.length(); i < found.length(); i++)
            entries.add(stationRow(found.getJSONArray(i), false));
          catalogRows = found;
          StationGrid previous = grid;
          int remembered = sel >= 0 && sel < previous.count ? sel : previous.remembered;
          grid = new StationGrid(entries.size(), classic());
          sel = grid.resume(previous, sel, entries.get(remembered)[0], entries, 0);
          // Appending changes card geometry and the Settings sentinel.
          if (pressedArea == 2 || pressedArea == 5 || pressedArea == 6 || pressedArea == 7) {
            pressedArea = -2;
            targetCount = 0;
          }
          measureStationDrawer();
          invalidate();
        } else {
          if (partial) preview = found;
          showSide();
          rows(found, true);
          dismissCatalog();
        }
      } catch (JSONException error) { failed(); }
    }
  }

  void catalogRetry(AlertDialog dialog, EditText input, String message) {
    if (p.deck != this || !dialog.isShowing()) return;
    dialog.setMessage(message + "\nYou can also add a station at pandora.com with this account, then choose Refresh.");
    dialog.getButton(AlertDialog.BUTTON_POSITIVE).setEnabled(true);
    dialog.getButton(AlertDialog.BUTTON_NEUTRAL).setEnabled(true);
    input.setEnabled(true);
    input.requestFocus();
  }

  void confirmStation(String[] row) {
    if (p.personalActive || p.deck != this || !results || !(radio(row[0]) || row[0].startsWith("SF:"))) return;
    AlertDialog dialog = stationPrompt("Add a station?")
        .setMessage(radio(row[0]) ? "Save “" + row[1] + "” in My Stations on this TV?"
            : "Create a Pandora station based on “" + row[1] + "”?")
        .setNegativeButton("Cancel", null)
        .setNeutralButton("Add only", null)
        .setPositiveButton("Add and play", null)
        .create();
    showPrompt(dialog,null);
    catalogDialog = dialog;
    dialog.getButton(AlertDialog.BUTTON_NEUTRAL).setOnClickListener(v -> addStation(dialog, row[0], false));
    dialog.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener(v -> addStation(dialog, row[0], true));
  }

  void addStation(AlertDialog dialog, String factory, boolean play) {
    if (p.deck != this || p.personalActive || !results || !dialog.isShowing()) return;
    // Leave the results before submitting. A second Select must never repeat the mutation.
    rows(p.rows, false);
    dialog.setMessage(radio(factory) ? "Saving live station…" : "Adding station to Pandora…");
    dialog.getButton(AlertDialog.BUTTON_POSITIVE).setEnabled(false);
    dialog.getButton(AlertDialog.BUTTON_NEUTRAL).setEnabled(false);
    dialog.getButton(AlertDialog.BUTTON_NEGATIVE).setText("Close");
    p.request("create", factory, "", 0, j -> {
      if (p.deck != this) return;
      // The save is complete even if playback fails or the library hasn't synced yet.
      JSONArray created = j.getJSONArray("created");
      String key = created.getString(0), name = created.getString(1);
      p.rows.put(savedIndex(key), created);
      if (radio(key)) {
        radioAdded.add(key);
        save();
      }
      if (!dialog.isShowing()) {
        if (!results) rows(p.rows, false);
        say("Added " + name);
        return;
      }
      dismissCatalog();
      library();
      for (int i = 0; i < entries.size(); i++) if (entries.get(i)[0].equals(key)) sel = i;
      if (play && !p.changing) p.choose(key, name);
      else say("Added " + name);
    }, error -> {
      if (p.deck != this) return;
      if (dialog.isShowing()) {
        dialog.setMessage(radio(factory) ? error : error + "\nOpen Add Station and choose Refresh to check your library. "
            + "You can also add stations at pandora.com with this account.");
      } else say(error);
    });
  }

  void select() {
    if (popup > 0) {
      if (WinampSkins.isMenu(popup) && classic()) {
        skins.chooseMenu(popup,choice);
        return;
      }
      if (popup == WinampSkins.PANEL && classic()) {
        if (choice == 3) menu(0);
        else skins.volume(choice);
        return;
      }
      int last = popup == 6 ? options().length - 1 : -1;
      int which = popup;
      popup = 0;
      if (which == 6 && classic()) {
        if (choice == last) { menu(2); return; }
        if (choice == last - 1) { popup = 6; skins.volume(WinampSkins.MUTE); return; }
        if (choice == last - 2) { skins.toggleShade(); return; }
        if (choice == last - 3) { skins.eq.open(); return; }
        if (choice == last - 4) { menu(WinampSkins.MAIN); return; }
        if (choice == last - 5) { skins.toggleTime(); return; }
        if (!p.personalActive && choice == last - 6) { previousStation(); return; }
        switch (choice) {
          case 0: skins.picker(); break;
          case 1: menu(1); break;
          case 2: toggleLyrics(); break;
          default:
            PlaybackControls feedback = choice == 3 ? PlaybackControls.UP
                : choice == 4 ? PlaybackControls.DOWN : PlaybackControls.TIRED;
            if (p.controlEnabled(feedback)) p.act(feedback.command,feedback.rating);
            else say("Unavailable on this track");
        }
        return;
      }
      if (which == 1) {
        chooseVisualizer(choice);
        save();
        if (classic() && p.track != null) {
          if (viz == 7) full = false;
          else expand();
        }
        if (p.track == null) say(visualizerName() + " selected. Choose a station to listen.");
      }
      if (which == 2)
        switch (choice) {
          case 0:
            theme = AlbumBackdrop.next(theme);
            if (p.phoneLayout) { p.updateOrientation(); requestLayout(); }
            if (classic() && zone == 0) col = PlaybackControls.PLAY.ordinal();
            setArt(p.art);
            save();
            popup = 2;
            break;
          case 1:
            if (p.liveRadio()) {
              lyrics = !lyrics;
              save();
            } else toggleLyrics();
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
            p.musicSources();
            break;
          case 6:
            if(p.personalActive) p.enterPandora();
            else menu(4);
            break;
          case 7:
            popup = 2;
            p.updates.check(true);
            break;
          case 8:
            popup = 2;
            p.updates.configure();
            break;
        }
      if (which == 4 && choice == 1 && !p.personalActive) {
        pins.clear();
        sourcePreferences().edit().remove("last").apply();
        save();
        p.logout();
      }
      return;
    }
    if (zone == 4) {
      if (launchGrid()) chooseSection(col);
      else sectionPicker();
      return;
    }
    if (zone == 3) {
      if (classic()) { zone = 0; col = PlaybackControls.PLAY.ordinal(); }
      pin(p.stationId);
      return;
    }
    if (zone == 2) {
      if (sel == -2) {
        if (results) searchPandora();
        else filterSavedStations();
        return;
      }
      if (sel == -1) {
        if (p.personalActive) p.musicSources();
        else if (results) library();
        else searchPandora();
        return;
      }
      if (sel >= entries.size()) {
        menu(2);
        return;
      }
      String[] row = entries.get(sel);
      if (results) confirmStation(row);
      else p.choose(row[0], row[1]);
      return;
    }
    if (zone == 1) {
      switch (HeaderControls.values()[col]) {
        case STATIONS:
          toggleStations();
          break;
        case FULL_SCREEN:
          expand();
          break;
        case VISUALIZER:
          menu(1);
          break;
        case LYRICS:
          toggleLyrics();
          break;
        case SETTINGS:
          menu(2);
          break;
        case HELP:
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
    if (p.liveRadio()) return;
    if (col == 3) {
      p.skip();
      return;
    }
    PlaybackControls button = PlaybackControls.values()[col];
    if (!p.controlEnabled(button)) {
      say(p.personalActive?"This action isn’t available for personal tracks.":"Pandora hasn’t enabled this action for this track.");
      return;
    }
    p.act(button.command, button.rating);
  }

  void toggleLyrics() {
    if (p.liveRadio()) {
      p.broadcastLyrics();
      return;
    }
    lyrics = !lyrics;
    save();
    if (lyrics && p.lrc.length() == 0) p.fetchLyrics();
    say(lyrics ? "Synced lyrics on" : "Synced lyrics off");
  }

  // Keep the newer window API out of classes loaded by Fire OS 6–8.
  private static final class WindowBack {
    static Runnable register(Deck deck) {
      android.window.OnBackInvokedDispatcher dispatcher = deck.p.getOnBackInvokedDispatcher();
      android.window.OnBackInvokedCallback callback = () -> deck.key(KEYCODE_BACK, 0);
      dispatcher.registerOnBackInvokedCallback(
          android.window.OnBackInvokedDispatcher.PRIORITY_DEFAULT, callback);
      return () -> dispatcher.unregisterOnBackInvokedCallback(callback);
    }
  }

  private void syncBackCallback(boolean needed) {
    if (Build.VERSION.SDK_INT < 33) return;
    if (needed && unregisterBack == null) unregisterBack = WindowBack.register(this);
    if (!needed && unregisterBack != null) {
      unregisterBack.run();
      unregisterBack = null;
    }
  }

  boolean key(int key, int repeat) {
    if (key == KEYCODE_BACK && repeat != 0) return true;
    if (popup == 7 && classic()) return skins.eq.key(key, repeat);
    if (popup == 5) return manageKey(key, repeat);
    if (key == KEYCODE_BOOKMARK && StationDrawerNav.bookmark(
        popup == 0 && !full && zone == 2, canPinSelection(), repeat, () -> pin(entries.get(sel)[0]))) {
      invalidate();
      return true;
    }
    if (key == KEYCODE_DPAD_LEFT && popup == 0 && full) {
      if (repeat == 0) toggleLyrics();
      return true;
    }
    if (full && popup == 0) {
      if (key == KEYCODE_BACK || key == KEYCODE_DPAD_UP || key == KEYCODE_DPAD_DOWN) {
        full = false;
        if (guidance) notice = "";
      } else if (key == KEYCODE_DPAD_RIGHT) {
        if (repeat % 5 == 0) {
          nextVisualizer();
          save();
          hint(rotation.random ? "Random   ·   30s" : visualizerName());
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
      else if (zone == 4) {
        zone = 2;
        if (filtered()) library();
        else sel = entries.isEmpty() ? -2 : grid.remembered;
      }
      else if (StationGrid.returnToSearch(results, filtered(), side, zone)) showSide();
      else if (results) rows(p.rows, false);
      else if (filtered()) library();
      else if (zone == 2) {
        if (p.track == null) return false;
        zone = 0;
        col = 2;
      } else showSide();
    } else if (key == KEYCODE_MENU) {
      if (repeat == 0 && popup == 0 && launchGrid() && zone == 2 && canPinSelection())
        pin(entries.get(sel)[0]);
      else if (repeat == 0 && classic() && p.track != null)
        menu(popup == 6 ? 0 : 6);
      else if (repeat == 0) menu(popup == 1 ? 0 : 1);
    } else if (key == KEYCODE_DPAD_CENTER || key == KEYCODE_ENTER) {
      if (repeat == 0) select();
    } else if (key >= 19 && key <= 22) {
      boolean up = key == 19, down = key == 20, left = key == 21, right = key == 22;
      int dir = left || up ? -1 : 1;
      if (classic() && (left || right) && (popup == WinampSkins.PANEL
          || popup == 6 && choice == options().length - 2)) {
        skins.volume(left ? WinampSkins.LOWER : WinampSkins.RAISE);
        return true;
      }
      if (popup == 2 && choice == 0 && classic() && (left || right)) {
        if (repeat == 0) skins.picker();
        return true;
      }
      if (popup > 0) {
        int len = options().length;
        choice = (choice + dir + len) % len;
      } else if (zone == 4) {
        if (launchGrid() && (left || right)) col = max(0, min(Section.count(p.personalActive) - 1, col + dir));
        else if (launchGrid()) {
          zone = 2;
          sel = up || entries.isEmpty() ? -2 : grid.remembered;
        } else if (right || up) {
          zone = 1;
          col = HeaderControls.STATIONS.ordinal();
        } else {
          zone = 2;
          sel = -2;
        }
      } else if (launchGrid()) {
        grid.reveal(sel);
        if (grid.focusSections(sel, down, up, results)) {
          zone = 4;
          col = section.ordinal();
        } else sel = grid.move(sel, left ? -1 : right ? 1 : 0, up ? -1 : down ? 1 : 0);
        grid.reveal(sel);
      } else if (zone == 2) {
        int move = StationDrawerNav.UNHANDLED;
        if (right || left) {
          if (repeat != 0) return true;
          boolean playing = side && p.ready && p.player != null && p.player.isPlaying();
          move = StationDrawerNav.horizontal(sel, right, playing);
        }
        if (move == StationDrawerNav.CLOSE) {
          closeStations();
          return true;
        }
        if (move == StationDrawerNav.SEARCH || move == StationDrawerNav.ADD) sel = move;
        else if (move == StationDrawerNav.PLAYER) {
          zone = p.track != null && sel >= 0 && sel < entries.size() ? 0 : 1;
          col = zone == 0 && (classic() || p.liveRadio()) ? PlaybackControls.PLAY.ordinal() : 0;
        } else if (left && canPinSelection() && repeat == 0)
          pin(entries.get(sel)[0]);
        else if (up && sel < 0) {
          zone = results ? 1 : 4;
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
          HeaderControls next = HeaderControls.move(col, dir);
          col = next.ordinal();
          hint(next.hint);
        }
      } else if (zone == 3) {
        if (left) openStations();
        else {
          zone = up || right ? 1 : 0;
          col = zone == 1 ? HeaderControls.VISUALIZER.ordinal() : 2;
        }
      } else if (up) {
        if (col == 2 && p.track != null && !classic()) {
          zone = 3;
          col = 0;
        } else {
          zone = 1;
          col = HeaderControls.VISUALIZER.ordinal();
        }
      } else if (down) expand();
      else if (left || right) {
        PlaybackControls next = classic() && !p.liveRadio()
            ? (left ? (col == 3 ? PlaybackControls.PLAY : null)
                    : (col == 2 ? PlaybackControls.SKIP : PlaybackControls.FULL_SCREEN))
            : PlaybackControls.move(col, dir, p.liveRadio());
        if (next == null) {
          if (repeat == 0) openStations();
        } else if (next == PlaybackControls.FULL_SCREEN) {
          // Preserve the familiar Right-from-thumbs-up shortcut, but focus
          // the now-visible header control rather than an invisible footer slot.
          zone = 1;
          col = HeaderControls.FULL_SCREEN.ordinal();
          hint(next.label);
        } else {
          col = next.ordinal();
          hint(next.label);
        }
      }
    } else return false;
    nextResults();
    invalidate();
    return true;
  }

  void firstTrack() {
    // The launch grid isn't an open drawer. Only show it again on explicit request.
    if (side) closeStations();
    else {
      zone = 0;
      col = PlaybackControls.PLAY.ordinal();
    }
  }

  void playing() {
    updateSurface();
    if (zone == 0 && (p.liveRadio() || classic() && col != 3)) col = PlaybackControls.PLAY.ordinal();
    meter();
    if (p.track != null && p.stationId != null && !p.stationId.startsWith("SF:"))
      rememberStation(p.stationId);
    setArt(p.art);
    invalidate();
  }

  void stationSelected() {
    if (autoHideStations && side && (!results || p.liveRadio())) closeStations();
  }
}
