package org.micro23.micropandora.tv32;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.ActivityNotFoundException;
import android.content.ClipData;
import android.content.pm.PackageManager;
import android.content.pm.PackageInfo;
import android.net.Uri;
import android.provider.DocumentsContract;
import android.content.Intent;
import android.graphics.*;
import android.graphics.drawable.*;
import android.media.*;
import android.media.session.MediaSession;
import android.media.session.PlaybackState;
import android.os.*;
import android.text.*;
import android.view.*;
import android.view.inputmethod.*;
import android.widget.*;
import com.chaquo.python.*;
import com.chaquo.python.android.AndroidPlatform;
import java.io.*;
import java.util.*;
import java.util.concurrent.*;
import java.util.function.Consumer;
import org.json.*;

public class Player extends Activity {
  static final int INK = 0xff181520,
      WHITE = 0xfff9f5fe,
      MUTED = 0xffbfb5ce,
      LILAC = 0xffd6baff,
      CARD = 0xff352d43;
  static final ExecutorService api = Executors.newSingleThreadExecutor();
  final ExecutorService io = Executors.newFixedThreadPool(3);
  private final AudioRequests audioOpens = new AudioRequests();
  private final ExecutorService analyzer = Executors.newSingleThreadExecutor();
  // A listener's explicit station choice must not wait for outstanding covers,
  // lyrics, library refreshes or an abandoned song download.
  private final AudioRequests liveOpen = new AudioRequests();
  private final ExecutorService liveInfo = Executors.newSingleThreadExecutor();
  final PlaybackControls.Broadcast broadcast = new PlaybackControls.Broadcast();
  private AlertDialog lyricSheet;
  private Runnable nextSongInfo;
  private boolean trackingSong;
  private long timedSongUntil;
  final Handler timer = new Handler(Looper.getMainLooper());
  PyObject engine;
  boolean startingEngine;
  LinearLayout root, body;
  TextView state;
  EditText email, password;
  Deck deck;
  Updates updates;
  Bands bands;
  private ParcelFileDescriptor analysisFile;
  boolean retry;
  FrameLayout stack;
  MediaPlayer player;
  AudioManager sound;
  MediaSession transport;
  boolean foreground, signed, ready, changing, closed;
  volatile PlaybackControls.PlaybackIntent intent = new PlaybackControls.PlaybackIntent();
  private boolean playSelection;
  int mode = 0, index = -1, pendingStationIndex = -1;
  String station = "", stationId = "", radioScope = "";
  private volatile int liveGeneration;
  private int reconnects;
  boolean liveBuffering, liveUnavailable;
  private Runnable liveTimeout;
  JSONArray rows = new JSONArray(), lrc = new JSONArray();
  JSONObject track;
  TrackArtwork art;
  PersonalMusic personal;
  boolean personalActive;
  int sourceEpoch, localGeneration, localIndex = 1000000000;
  private int sourceChoice, pendingLibraryWrites;
  private boolean authorizing;
  PersonalMusic.Song personalSong;
  List<PersonalMusic.Song> personalQueue=Collections.emptyList();
  int personalPosition=-1;
  static final int PICK_FOLDER=101,PICK_SONGS=102,READ_DEVICE_AUDIO=103,IMPORT_SONGS=104;
  private static final Map<String,String> HTTPS_MEDIA_HEADERS=
      Collections.singletonMap("android-allow-cross-domain-redirect","0");


  interface Result {
    void accept(JSONObject x) throws Exception;
  }

  final AudioManager.OnAudioFocusChangeListener focus =
      what -> {
        if (what < 0) pause();
      };

  int dp(int d) {
    return Math.round(d * getResources().getDisplayMetrics().density);
  }

  LinearLayout box(boolean vertical) {
    LinearLayout l = new LinearLayout(this);
    l.setOrientation(vertical ? 1 : 0);
    l.setGravity(Gravity.CENTER_VERTICAL);
    return l;
  }

  <T extends View> T add(LinearLayout p, T v, int w, int h, float weight) {
    p.addView(v, new LinearLayout.LayoutParams(w > 0 ? dp(w) : w, h > 0 ? dp(h) : h, weight));
    return v;
  }

  void gap(LinearLayout p, int size) {
    add(p, new Space(this), size, size, 0);
  }

  GradientDrawable bg(int color) {
    GradientDrawable d = new GradientDrawable();
    d.setColor(color);
    d.setCornerRadius(dp(12));
    return d;
  }

  TextView label(LinearLayout p, String text, int size, int color) {
    TextView t = add(p, new TextView(this), -1, -2, 0);
    t.setText(text);
    t.setTextSize(size);
    t.setTextColor(color);
    t.setIncludeFontPadding(false);
    return t;
  }

  void style(View v, boolean focused) {
    GradientDrawable d = bg(focused ? LILAC : CARD);
    if (focused) d.setStroke(dp(2), WHITE);
    v.setBackground(d);
    v.setPadding(dp(14), 0, dp(14), 0);
    ((TextView) v).setTextColor(focused ? INK : WHITE);
    ((TextView) v).setHintTextColor(focused ? 0xff574865 : MUTED);
  }

  Button button(LinearLayout p, String text, Runnable handler) {
    boolean col = p.getOrientation() == 1;
    Button b = add(p, new Button(this), col ? -1 : 0, -2, col ? 0 : 1);
    b.setText(text);
    b.setAllCaps(false);
    b.setSingleLine(false);
    b.setMinHeight(dp(45));
    b.setMinimumHeight(dp(45));
    b.setTextSize(15);
    b.setEllipsize(null);
    b.setMinWidth(0);
    b.setMinimumWidth(0);
    b.setOnClickListener(v -> handler.run());
    b.setOnFocusChangeListener((v, f) -> style(v, f));
    style(b, false);
    return b;
  }

  EditText field(LinearLayout p, String hint, int type) {
    EditText e = add(p, new EditText(this), -1, 46, 0);
    e.setHint(hint);
    e.setSingleLine();
    e.setTextSize(16);
    e.setInputType(type);
    e.setSaveEnabled(false);
    e.setOnFocusChangeListener((v, f) -> style(v, f));
    style(e, false);
    e.setImeOptions(EditorInfo.IME_FLAG_NO_EXTRACT_UI | EditorInfo.IME_ACTION_DONE);
    return e;
  }

  void status(String msg) {
    if (mode == 4) deck.say(msg);
    else state.setText(msg);
  }

  void page(int id) {
    mode = id;
    body.removeAllViews();
    body.setGravity(Gravity.CENTER_VERTICAL);
    status("");
    ((InputMethodManager) getSystemService(INPUT_METHOD_SERVICE))
        .hideSoftInputFromWindow(root.getWindowToken(), 0);
  }

  // A Fire TV can report touch input from an attached device. Prefer TV capabilities.
  boolean phoneLayout;
  void updateOrientation() {
    if (!phoneLayout) return;
    int next = deck!=null && deck.classic()
        ? android.content.pm.ActivityInfo.SCREEN_ORIENTATION_FULL_USER
        : android.content.pm.ActivityInfo.SCREEN_ORIENTATION_LANDSCAPE;
    if (getRequestedOrientation()!=next) setRequestedOrientation(next);
  }

  public void onCreate(Bundle b) {
    super.onCreate(b);
    android.content.pm.PackageManager features = getPackageManager();
    phoneLayout = features.hasSystemFeature("android.hardware.touchscreen")
        && !features.hasSystemFeature("android.software.leanback")
        && !features.hasSystemFeature("android.hardware.type.television")
        && (getResources().getConfiguration().uiMode & android.content.res.Configuration.UI_MODE_TYPE_MASK)
            != android.content.res.Configuration.UI_MODE_TYPE_TELEVISION;
    // The personal library and player are native. Keep Pandora's Python
    // modules out of this process until a listener actually selects Pandora.
    personal = new PersonalMusic(this);
    boolean restorePersonal = personal.prefs.getBoolean("active", false);
    if (!restorePersonal) startPandora();
    long launch = System.currentTimeMillis();
    io.execute(() -> {
      File[] files = getCacheDir().listFiles();
      if (files != null) for (File f : files)
        if (f.getName().startsWith("track-") && f.lastModified() < launch) f.delete();
    });
    updates = new Updates(this);
    transport = new MediaSession(this, "Micro-Pandora TV");
    transport.setFlags(
        MediaSession.FLAG_HANDLES_MEDIA_BUTTONS | MediaSession.FLAG_HANDLES_TRANSPORT_CONTROLS);
    transport.setCallback(
        new MediaSession.Callback() {
          @Override
          public void onSkipToNext() {
            skip();
          }

          @Override
          public void onFastForward() {
            skip();
          }

          @Override
          public void onCustomAction(String action, Bundle extras) {
            if (closed || !foreground || changing || !ready || personalActive || liveRadio() || track == null
                || extras == null || extras.getInt("track", -1) != index
                || extras.getInt("source", -1) != sourceEpoch) return;
            for (PlaybackControls control : STATION_FEEDBACK) {
              if (feedbackAction(control).equals(action) && controlEnabled(control)) {
                act(control.command, control.rating);
                return;
              }
            }
          }

          @Override
          public void onPlay() {
            if (foreground && !closed) play();
          }

          @Override
          public void onPause() {
            if (!closed) pause();
          }

          @Override
          public boolean onMediaButtonEvent(Intent intent) {
            KeyEvent key = intent.getParcelableExtra(Intent.EXTRA_KEY_EVENT);
            if (key != null && handleMedia(key)) return true;
            return super.onMediaButtonEvent(intent);
          }
        },
        timer);
    getWindow().addFlags(WindowManager.LayoutParams.FLAG_SECURE);
    getWindow().setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_ADJUST_PAN);
    sound = (AudioManager) getSystemService(AUDIO_SERVICE);
    root = box(true);
    root.setPadding(dp(44), dp(25), dp(44), dp(20));
    root.setBackground(
        new GradientDrawable(
            GradientDrawable.Orientation.TL_BR, new int[] {0xff30203e, INK, 0xff11141f}));
    LinearLayout top = add(root, box(false), -1, -2, 0);
    ImageView logo = add(top, new ImageView(this), 36, 36, 0);
    logo.setImageDrawable(getApplicationInfo().loadIcon(getPackageManager()));
    gap(top, 10);
    TextView title = label(top, "Micro-Pandora", 20, WHITE);
    title.setTypeface(Typeface.DEFAULT_BOLD);
    title.setLayoutParams(new LinearLayout.LayoutParams(0, -2, 1));
    String platform = chromeOs() ? "CHROMEOS" : fireTv() ? "FIRE TV" : "ANDROID TV";
    TextView ver = label(top, platform + "     /     " + installedRelease(), 12, MUTED);
    ver.setLayoutParams(new LinearLayout.LayoutParams(-2, -2));
    // Keep the entire sign-in form reachable on smaller TVs and with larger fonts.
    ScrollView form = add(root, new ScrollView(this), -1, 0, 1);
    form.setFillViewport(true);
    body = box(false);
    form.addView(body, new ScrollView.LayoutParams(-1, -2));
    state = label(root, "Opening player…", 14, LILAC);
    state.setMinHeight(dp(40));
    state.setGravity(Gravity.CENTER_VERTICAL);
    stack = new FrameLayout(this);
    stack.addView(root);
    if (phoneLayout) stack.setOnApplyWindowInsetsListener((view, insets) -> {
      if (Build.VERSION.SDK_INT >= 30) {
        android.graphics.Insets safe = insets.getInsets(android.view.WindowInsets.Type.systemBars()
            | android.view.WindowInsets.Type.displayCutout());
        int bottom=deck==null ? Math.max(safe.bottom,insets.getInsets(android.view.WindowInsets.Type.ime()).bottom) : safe.bottom;
        view.setPadding(safe.left,safe.top,safe.right,bottom);
      } else view.setPadding(insets.getSystemWindowInsetLeft(),insets.getSystemWindowInsetTop(),
          insets.getSystemWindowInsetRight(),insets.getSystemWindowInsetBottom());
      return insets;
    });
    setContentView(stack);
    if (restorePersonal) enterPersonal();
  }

  // A scheduled update may start the process before the activity. Serialize
  // only Python startup, never the station request or the download.
  static synchronized Python runtime(android.content.Context context) {
    if (!Python.isStarted()) Python.start(new AndroidPlatform(context.getApplicationContext()));
    return Python.getInstance();
  }

  // Only the UI thread owns startup state. A switch back to local audio
  // while the import is pending must never trigger a restore over that audio.
  private void startPandora() {
    if (startingEngine || closed) return;
    if (engine != null) {
      bootPandora();
      return;
    }
    startingEngine = true;
    api.execute(() -> {
      try {
        PyObject loaded = runtime(this).getModule("engine");
        ui(() -> finishPandoraStart(loaded));
      } catch (Throwable e) {
        android.util.Log.e("MicroTV", "Runtime startup (" + e.getClass().getSimpleName() + ")");
        ui(() -> finishPandoraStart(null));
      }
    });
  }

  void finishPandoraStart(PyObject loaded) {
    startingEngine = false;
    engine = loaded;
    if (personalActive) return;
    if (loaded != null) {
      bootPandora();
      return;
    }
    showPandoraStartup();
    changing = false;
    button(body, "App updates", () -> updates.check(true));
    button(body, "Try again", this::enterPandora).requestFocus();
    status("Pandora could not start. Music sources are still available.");
  }

  private void showPandoraStartup() {
    clearLibrary();
    page(2);
    changing = true;
    button(body, "Music sources", this::musicSources).requestFocus();
    status("Pandora is starting…");
  }

  void ui(Runnable f) {
    runOnUiThread(
        () -> {
          if (!closed) f.run();
        });
  }

  void request(String cmd, Object x, String y, int ms, Result callback) {
    request(cmd, x, y, ms, callback, null);
  }

  boolean savingUserData() {
    return authorizing || pendingLibraryWrites != 0 || (deck != null && deck.savingStation);
  }

  private static void accountControls(View view, boolean enabled) {
    if (view instanceof ViewGroup) {
      ViewGroup group = (ViewGroup) view;
      for (int i = 0; i < group.getChildCount(); i++)
        accountControls(group.getChildAt(i), enabled);
    } else if (view instanceof Button || view instanceof EditText) view.setEnabled(enabled);
  }

  private void finishAuthorization() {
    if (!authorizing) return;
    authorizing = false;
    accountControls(body, true);
  }

  // A catalog error belongs to its dialog. It must not clear a pending track change.
  void request(String cmd, Object x, String y, int ms, Result callback, Consumer<String> failure) {
    // A queued second login may belong to a different listener. Resolve
    // the first request before accepting credentials or a manual restore.
    boolean interactive = cmd.equals("login") || cmd.equals("restore");
    if (interactive) {
      if (authorizing) return;
      authorizing = true;
      sourceEpoch++;
      accountControls(body, false);
    }
    final int epoch=sourceEpoch;
    boolean launch = cmd.equals("boot") || interactive;
    Consumer<String> preview = launch ? data -> {
      try {
        JSONObject previewPage = new JSONObject(data);
        JSONArray page = previewPage.getJSONArray("rows");
        String scope = previewPage.optString("radioScope");
        ui(() -> {
          if (epoch != sourceEpoch || personalActive) return;
          if (interactive) finishAuthorization();
          changing = false;
          signed = true;
          radioScope = scope;
          rows = page;
          stations(rows, false);
        });
      } catch (JSONException ignored) {
        // The complete library still follows the normal response path.
      }
    } : null;
    Deck editing = cmd.equals("rename") || cmd.equals("remove") ? deck : null;
    api.execute(
        () -> {
          try {
            JSONObject result =
                new JSONObject(engine.callAttr("dispatch", cmd, x, y, ms, preview).toString());
            ui(
                () -> {
                  if (epoch!=sourceEpoch || personalActive) return;
                  if (interactive) finishAuthorization();
                  if (editing != null) editing.savingStation = false;
                  signed = result.optBoolean("signed");
                  if (!signed) radioScope = "";
                  else if (result.has("radioScope")) radioScope = result.optString("radioScope");
                  if (result.optBoolean("snoozed") && track != null && result.optInt("index") == index) {
                    track.remove("can_snooze");
                    deck.invalidate();
                  }
                  if (result.has("error")) {
                    if (signed && failure != null) {
                      failure.accept(result.optString("error"));
                      return;
                    }
                    // A later page may fail after a station pick is queued.
                    if (!(launch && signed && mode == 4 && rows.length() > 0)) changing = false;
                    if (!signed && mode != 1) {
                      release();
                      login();
                    } else if (signed && mode != 4) retryLibrary();
                    if (interactive && mode == 1) password.requestFocus();
                    status(result.optString("error"));
                    return;
                  }
                  try {
                    callback.accept(result);
                  } catch (Exception e) {
                    if (failure != null) {
                      failure.accept("Pandora returned an incomplete response.");
                      return;
                    }
                    changing = false;
                    status("Unable to show this response.");
                  }
                });
            if (result.optBoolean("cached") || result.optBoolean("paged"))
              refreshStations(epoch, result.optBoolean("paged"));
          } catch (Throwable e) {
            ui(
                () -> {
                  if (epoch!=sourceEpoch || personalActive) return;
                  if (interactive) finishAuthorization();
                  if (failure != null) {
                    failure.accept("Unable to complete the request. Please try again.");
                    return;
                  }
                  changing = false;
                  if (editing != null) editing.savingStation = false;
                  status("Unable to process the request. Please try again.");
                });
          }
        });
  }

  // Capture a read-only session on the API worker. The HTTPS pages can
  // take seconds, so keep that worker free for a station pick or sign-out.
  private void refreshStations(int epoch, boolean paged) {
    try {
      PyObject job = engine.get("client").callAttr("launch_refresh", paged);
      if (job == null) return;
      io.execute(() -> {
        try {
          job.callAttr("fetch");
        } catch (PyException ignored) {
          return; // An unexpected bridge failure must not close a usable grid.
        }
        ui(() -> {
          if (epoch != sourceEpoch || personalActive || !signed || deck == null) return;
          request("refresh", job, "", 0, result -> {
            if (result.has("rows")) deck.refreshed(result.getJSONArray("rows"));
          }, error -> {
            if (!changing && track == null) status("Showing saved stations. " + error);
          });
        });
      });
    } catch (RejectedExecutionException | PyException ignored) {
      // Closing the activity or missing the optional refresh is harmless.
    }
  }

  void bootResult(JSONObject j) {
    // A selection from the first page may already be queued.
    if (!j.optBoolean("paged")) changing=false;
    if (signed) {
      library(j);
    } else if (j.optBoolean("retryRestore")) {
      page(2);
      LinearLayout form = add(body, box(true), 0, -2, 1);
      label(form, "Saved Pandora sign-in is temporarily unavailable", 24, WHITE);
      gap(form, 18);
      button(form, "Try saved sign-in again", () -> {
        status("Restoring sign-in…");
        request("restore", "", "", 0, this::bootResult);
      }).requestFocus();
      gap(form, 9);
      button(form, "Sign in manually", this::login);
      gap(form, 9);
      button(form, "Music sources", this::musicSources);
      status("Your saved sign-in hasn't been removed.");
    } else {
      login();
      if (j.has("notice")) status(j.optString("notice"));
    }
  }

  // A login can succeed even if the first station request fails. Retry only
  // the library read, without submitting credentials or showing an empty grid.
  void retryLibrary() {
    page(2);
    LinearLayout form = add(body, box(true), 0, -2, 1);
    label(form, "Signed in to Pandora", 24, WHITE);
    gap(form, 18);
    button(form, "Retry loading stations", () -> {
      status("Loading stations…");
      request("stations", "", "", 0, this::library);
    }).requestFocus();
    gap(form, 9);
    button(form, "Music sources", this::musicSources);
    gap(form, 9);
    button(form, "Sign out", this::logout);
  }

  private void clearLibrary() {
    sourceChoice++;
    finishAuthorization();
    radioScope = "";
    if (deck != null) {
      stack.removeAllViews();
      stack.addView(root);
      deck.stationArt.close();
      if (deck.skins != null) deck.skins.eq.release();
      deck = null;
      updateOrientation();
    }
    station = "";
    stationId = "";
    track = null;
    index = -1;
    pendingStationIndex = -1;
    art = null;
    rows = new JSONArray();
    lrc = new JSONArray();
    fetchingLyrics = -1;
  }

  void login() {
    clearLibrary();
    changing = false;
    page(1);
    LinearLayout intro = add(body, box(true), 0, -2, 1);
    label(intro, "PANDORA RADIO", 13, LILAC);
    gap(intro, 12);
    label(intro, "Sign in to listen", 34, WHITE).setTypeface(Typeface.DEFAULT_BOLD);
    gap(intro, 14);
    label(intro, chromeOs() ? "Choose a station to start listening." :
        "Choose a station and play music\nwith your TV remote.", 17, MUTED);
    gap(intro, 24);
    label(intro, "Keep me signed in saves your login in\nAndroid’s secure storage on this device.", 13, MUTED);
    gap(body, 32);
    LinearLayout form = add(body, box(true), 0, -2, 1);
    label(form, "Email", 14, MUTED);
    gap(form, 6);
    email =
        field(
            form,
            "Pandora email",
            InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS);
    gap(form, 12);
    label(form, "Password", 14, MUTED);
    gap(form, 6);
    password =
        field(form, "Password", InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD);
    CheckBox remember = add(form, new CheckBox(this), -1, -2, 0);
    remember.setText("Keep me signed in");
    remember.setTextColor(WHITE);
    remember.setChecked(true);
    gap(form, 9);
    button(
        form,
        "Sign in with Pandora",
        () -> {
          String user = email.getText().toString(), pw = password.getText().toString();
          if (user.trim().isEmpty() || pw.isEmpty()) {
            status("Enter your email and password.");
            return;
          }
          password.setText("");
          status("Signing in…");
          request(
              "login",
              user,
              pw,
              remember.isChecked() ? 1 : 0,
              j -> {
                library(j);
                if (!j.optBoolean("saved")) status("Signed in for this session only.");
              });
        });
    gap(form, 9);
    button(form, "Check connection", this::check);
    email.requestFocus();
    gap(form, 9);
    button(form, "Music sources", this::musicSources);
    gap(form, 9);
    button(form, "App updates", () -> updates.check(true));
    status("Use Select to open the keyboard.");
  }

  String installedRelease() {
    try {
      PackageInfo info = getPackageManager().getPackageInfo(getPackageName(), 0);
      long build = Build.VERSION.SDK_INT >= 28 ? info.getLongVersionCode() : info.versionCode;
      return ReleaseVersion.label(info.versionName, build);
    } catch (PackageManager.NameNotFoundException ignored) {
      return ReleaseVersion.label(null, 0);
    }
  }

  void check() {
    status("Checking Pandora…");
    request("check", "", "", 0, j -> status(j.optString("message")));
  }

  void library(JSONObject j) {
    if (j.optBoolean("paged") && deck != null) {
      deck.refreshed(j.optJSONArray("rows"));
      return;
    }
    rows = j.optJSONArray("rows");
    stations(rows, false);
  }

  void stations(JSONArray data, boolean results) {
    if (deck == null) {
      if (phoneLayout) ((InputMethodManager)getSystemService(INPUT_METHOD_SERVICE))
          .hideSoftInputFromWindow(root.getWindowToken(), 0);
      root.setVisibility(View.GONE);
      stack.removeAllViews();
      root.setVisibility(View.VISIBLE);
      FrameLayout stage = new FrameLayout(this) {
        @Override protected void onMeasure(int widthSpec, int heightSpec) {
          int w = MeasureSpec.getSize(widthSpec), h = MeasureSpec.getSize(heightSpec);
          super.onMeasure(MeasureSpec.makeMeasureSpec(phoneLayout && deck!=null && deck.classic() ? w : TvControlLayout.stageWidth(w, h), MeasureSpec.EXACTLY),
              MeasureSpec.makeMeasureSpec(phoneLayout && deck!=null && deck.classic() ? h : TvControlLayout.stageHeight(w, h), MeasureSpec.EXACTLY));
        }
      };
      stack.setBackgroundColor(Color.BLACK);
      stack.addView(stage, new FrameLayout.LayoutParams(-1, -1, Gravity.CENTER));
      ImageView bg = new ImageView(this);
      bg.setScaleType(ImageView.ScaleType.CENTER_CROP);
      stage.addView(bg);
      Field gl = new Field(this);
      // The launch grid is all Canvas. Wait for a song before allocating
      // a full-screen TextureView surface, EGL context and render thread.
      gl.setVisibility(View.GONE);
      stage.addView(gl);
      deck = new Deck(this, bg, gl);
      updateOrientation();
      if (phoneLayout) stack.requestApplyInsets();
      stage.addView(deck);
      deck.requestFocus();
    }
    mode = 4;
    if (results) deck.rows(data, true);
    else deck.library();
    deck.say("");
  }

  void logout() {
    // A network operation may still own the API worker. Remove the previous
    // listener's grid now and offer no new account until sign-out completes.
    sourceEpoch++;
    changing = true;
    release();
    clearLibrary();
    retry = false;
    page(2);
    status("Signing out…");
    request(
        "logout",
        "",
        "",
        0,
        j -> {
          login();
          if (j.has("notice")) status(j.optString("notice"));
        },
        error -> {
          page(2);
          button(body, "Retry sign-out", this::logout).requestFocus();
          status("Sign-out has not finished. " + error);
        });
  }

  void choose(String id, String name) {
    if (changing) return;
    sourceChoice++;
    if (personalActive) {
      choosePersonal(id,name);
      return;
    }
    if (id.equals(stationId) && track != null) {
      now();
      pendingStationIndex = index;
      if (!ready) intent.autoplay = true;
      if (retry) load();
      else if (ready && player.isPlaying()) finishStationPick();
      else if (ready) play();
      return;
    }
    boolean firstTrack = track == null;
    pendingStationIndex = -1;
    changing = true;
    status("Opening " + name + "…");
    // Stop the old audio immediately. Send its normal Pandora pause event
    // just after the local tune request, so a slow POST cannot block radio.
    boolean switchingToLive = StationGrid.radio(id);
    boolean reportPause = switchingToLive && !liveRadio() && ready && player != null && player.isPlaying();
    String previous = reportPause ? Integer.toString(index) : "";
    int elapsed = reportPause ? player.getCurrentPosition() : 0;
    if (!switchingToLive && !liveRadio()) pause();
    // A previous track may still be buffering/preparing and therefore
    // impossible to pause. Invalidate that download/player before switching.
    release();
    playSelection = true;
    index = -1;
    track = null;
    retry = false;
    // Keep a display name during a switch, without enabling commands for
    // the destination until Pandora confirms its station ID.
    station = firstTrack ? "" : name;
    stationId = "";
    art = null;
    lrc = new JSONArray();
    now();
    request(
        "play",
        id,
        previous,
        0,
        j -> {
          if (!j.has("track")) {
            accept(j);
            return;
          }
          if (!id.equals(j.getJSONObject("track").optString("source"))) {
            changing = false;
            status("Pandora returned an item from a different station.");
            return;
          }
          JSONArray saved = j.optJSONArray("created");
          boolean inserted = false;
          if (saved != null && id.equals(saved.optString(0))) {
            int i = 0;
            while (i < rows.length() && !id.equals(rows.optJSONArray(i).optString(0))) i++;
            if (i == rows.length()) {
              rows.put(saved);
              inserted = true;
            }
          }
          station = saved == null ? name : saved.optString(1, name);
          stationId = id;
          accept(j, firstTrack);
          pendingStationIndex = index;
          // Start the native tune before remeasuring a large station drawer.
          if (inserted && deck != null) deck.refreshed(rows);
        });
    // The old station no longer owns the status line or the selection lock.
    if (reportPause) request("pause-previous", previous, "", elapsed, j -> {}, error -> {});
  }

  void accept(JSONObject result) throws Exception {
    accept(result, track == null);
  }

  // The station request can still be pending before we have a track or a
  // MediaPlayer. A skip/rating owns the current track's intent instead.
  private boolean selectingStation() {
    return mode == 4 && changing && !intent.actionPending;
  }

  void accept(JSONObject result, boolean firstTrack) throws Exception {
    boolean autoplay = selectingStation() ? playSelection : intent.autoplay;
    changing = false;
    if (result.has("rating")) {
      track.put("rating", result.getString("rating"));
      now();
      return;
    }
    if (!result.has("track")) {
      status(result.optString("message"));
      return;
    }
    JSONObject next = result.getJSONObject("track");
    if (!stationId.equals(next.optString("source"))) {
      release();
      status("Pandora returned an item from a different station.");
      return;
    }
    release();
    intent.autoplay = autoplay;
    track = next;
    index = track.getInt("index");
    art = null;
    lrc = new JSONArray();
    if (firstTrack && deck != null) deck.firstTrack();
    now();
    load();
  }

  // Open the personal source without signing in to Pandora or uploading local audio.
  void enterPersonal() {
    sourceChoice++;
    if(!personalActive) {
      changeSource();
      personalActive=true;
      personal.prefs.edit().putBoolean("active",true).apply();
      if(deck!=null) deck.sourceChanged();
    }
    rows=personal.rows();
    stations(rows,false);
  }

  void enterPandora() {
    if(personalActive) {
      changeSource();
      personalActive=false;
      personal.prefs.edit().putBoolean("active",false).apply();
      if(deck!=null) {
        deck.sourceChanged();
        deck.rows(rows,false);
      }
    }
    if (engine == null) showPandoraStartup();
    startPandora();
  }

  void bootPandora() {
    changing=true;
    status("Opening Pandora…");
    request("boot",new Vault(this),getFilesDir().getAbsolutePath(),0,this::bootResult);
  }

  void changeSource() {
    finishAuthorization();
    sourceEpoch++; localGeneration++;
    release();
    personalSong=null;
    personalPosition=-1;
    personalQueue=Collections.emptyList();
    track=null; index=-1; pendingStationIndex=-1;
    station=""; stationId=""; rows=new JSONArray(); lrc=new JSONArray();
    radioScope="";
    art=null;
    retry=false; changing=false;
  }

  boolean fireTv() {
    return "Amazon".equalsIgnoreCase(Build.MANUFACTURER) ||
        getPackageManager().hasSystemFeature("amazon.hardware.fire_tv");
  }

  boolean chromeOs() {
    return getPackageManager().hasSystemFeature("org.chromium.arc");
  }

  void musicSources() {
    if (fireTv()) {
      String[] items = {
          (personalActive ? "" : "✓  ") + "Pandora",
          "Browse & copy",
          "HTTPS audio or M3U"
      };
      new AlertDialog.Builder(this).setTitle("Music Sources").setItems(items, (d, i) -> {
        if (i == 0) {
          if (personalActive) enterPandora();
        } else if (i == 1) {
          browseOrPlaySaved();
        } else {
          networkMusic();
        }
      }).setNegativeButton("Close", null).show();
      return;
    }
    String[] list={
        (personalActive?"":"✓  ")+"Pandora",
        (personalActive?"✓  ":"")+"Personal library",
        "Add an audio folder / USB",
        "Pick individual audio files",
        "Scan the device’s audio library",
        "Add an HTTPS audio file or M3U playlist",
        "Manage copied audio",
        "Forget individually picked files"
    };
    new AlertDialog.Builder(this).setTitle("Music Sources")
        .setItems(list,(d,i)->{
          if(i==0 && personalActive) enterPandora();
          if(i==1) enterPersonal();
          if(i==2) pickAudio(true);
          if(i==3) pickAudio(false);
          if(i==4) addDeviceMusic();
          if(i==5) networkMusic();
          if(i==6) manageCopies();
          if(i==7) forgetLinks();
        }).setNegativeButton("Close",null).show();
  }

  // Keep existing audio and favorites reachable without adding another top-level source.
  void browseOrPlaySaved() {
    if (personal.rows().length() == 0) {
      pickImport();
      return;
    }
    String[] choices = personal.importedCount() == 0
        ? new String[]{"Browse & copy files", "Play saved audio"}
        : new String[]{"Browse & copy files", "Play saved audio", "Manage copied audio"};
    new AlertDialog.Builder(this).setTitle("Your audio")
        .setItems(choices, (d, i) -> {
          if (i == 0) pickImport();
          else if (i == 1) enterPersonal();
          else manageCopies();
        })
        .setNegativeButton("Cancel", null).show();
  }

  void pickAudio(boolean folder) {
    Intent i=new Intent(folder?Intent.ACTION_OPEN_DOCUMENT_TREE:Intent.ACTION_OPEN_DOCUMENT);
    i.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION|Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION);
    if(!folder) {
      i.addCategory(Intent.CATEGORY_OPENABLE);
      i.setType("audio/*");
      i.putExtra(Intent.EXTRA_ALLOW_MULTIPLE,true);
    }
    try {startActivityForResult(i,folder?PICK_FOLDER:PICK_SONGS);}
    catch(ActivityNotFoundException|SecurityException e) {
      new AlertDialog.Builder(this).setTitle("No file picker on this TV")
          .setMessage("Try indexed device audio, or use a file browser to copy only the songs you choose into this app. The original files are left alone.")
          .setPositiveButton("Scan device audio",(d,k)->addDeviceMusic())
          .setNeutralButton("Browse & copy",(d,k)->pickImport())
          .setNegativeButton("Cancel",null).show();
    }
  }

  void pickImport() {
    Intent i=new Intent(Intent.ACTION_GET_CONTENT);
    i.addCategory(Intent.CATEGORY_OPENABLE);
    i.setType("audio/*");
    i.putExtra(Intent.EXTRA_ALLOW_MULTIPLE,true);
    i.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
    try {startActivityForResult(i,IMPORT_SONGS);}
    catch(ActivityNotFoundException|SecurityException e) {
      if (fireTv()) {
        new AlertDialog.Builder(this).setTitle("No audio browser found")
            .setMessage("Use an installed file browser that can share audio files, or choose HTTPS audio or M3U.")
            .setPositiveButton("OK", null).show();
      } else status("No audio browser was found. Try scanning the device’s audio library.");
    }
  }

  void manageCopies() {
    int n=personal.importedCount();
    AlertDialog.Builder d=new AlertDialog.Builder(this).setTitle("Copied audio")
        .setMessage(n==0?"No audio copies are stored in this app."
            :n+" tracks, up to 512 MB total. Removing app copies leaves all source files untouched.")
        .setNegativeButton("Close",null);
    if(n>0) d.setPositiveButton("Remove app copies",(a,k)->removePersonalFiles(true));
    d.show();
  }

  void forgetLinks() {
    int count=personal.pickedLinkCount();
    AlertDialog.Builder d=new AlertDialog.Builder(this).setTitle("Forget picked files")
        .setMessage(count==0?"No individually picked file links are saved."
            :"This revokes access to "+count+" individually picked files and removes them from Music Favorites. It doesn’t delete the files or remove imported copies.")
        .setNegativeButton("Close",null);
    if(count>0) d.setPositiveButton("Forget links",(a,k)->removePersonalFiles(false));
    d.show();
  }

  private void removePersonalFiles(boolean copies) {
    if (personalActive && (copies
        ? personalSong != null && personal.importedFile(personalSong.uri) != null
        : PersonalMusic.LOOSE.equals(stationId) || PersonalMusic.FAVORITES.equals(stationId))) {
      changeSource();
      if (deck != null) {
        deck.sourceChanged();
        deck.library();
      }
    }
    final int epoch = sourceEpoch, choice = ++sourceChoice;
    pendingLibraryWrites++;
    io.execute(() -> {
      boolean done;
      try {
        if (copies) personal.clearImports();
        else personal.clearPickedLinks();
        done = copies ? personal.importedCount() == 0 : personal.pickedLinkCount() == 0;
      } catch (RuntimeException ignored) {
        done = false;
      }
      String message = copies
          ? (done ? "App copies removed." : "Some app copies could not be removed.")
          : (done ? "Picked file links forgotten." : "Some picked links could not be removed.");
      ui(() -> {
        pendingLibraryWrites--;
        if (personalActive && deck != null) deck.refreshed(personal.rows());
        if (epoch == sourceEpoch && choice == sourceChoice) status(message);
      });
    });
  }

  static String audioPermission() {
    return Build.VERSION.SDK_INT>=33 ? "android.permission.READ_MEDIA_AUDIO" : "android.permission.READ_EXTERNAL_STORAGE";
  }

  void addDeviceMusic() {
    if(checkSelfPermission(audioPermission())!=PackageManager.PERMISSION_GRANTED) {
      requestPermissions(new String[]{audioPermission()},READ_DEVICE_AUDIO);
      return;
    }
    personal.saveDevice();
    enterPersonal();
    status("On this device added. Pick it to play indexed audio.");
  }

  @Override
  public void onRequestPermissionsResult(int code,String[] permissions,int[] grants) {
    super.onRequestPermissionsResult(code,permissions,grants);
    if(code!=READ_DEVICE_AUDIO) return;
    if(grants.length>0 && grants[0]==PackageManager.PERMISSION_GRANTED) addDeviceMusic();
    else status("Device audio permission wasn’t granted. You can still pick individual files.");
  }

  @Override
  protected void onActivityResult(int code,int result,Intent data) {
    super.onActivityResult(code,result,data);
    if((code!=PICK_FOLDER && code!=PICK_SONGS && code!=IMPORT_SONGS) || result!=RESULT_OK || data==null) return;
    List<Uri> picked=new ArrayList<>();
    ClipData batch=data.getClipData();
    if(batch!=null) for(int i=0;i<batch.getItemCount();i++) picked.add(batch.getItemAt(i).getUri());
    else picked.add(data.getData());
    final int epoch = sourceEpoch, choice = ++sourceChoice;
    pendingLibraryWrites++;
    status(code==IMPORT_SONGS?"Copying selected audio…":"Adding selected audio…");
    io.execute(()->{
      int added=0, failed=0;
      for(Uri uri:picked) {
        if(uri==null || !"content".equals(uri.getScheme())) continue;
        try {
          if(code==PICK_FOLDER && !DocumentsContract.isTreeUri(uri)) continue;
          if((data.getFlags() & Intent.FLAG_GRANT_READ_URI_PERMISSION)==0) continue;
          if(code==IMPORT_SONGS) {
            personal.copyImport(uri,personal.display(uri,"Audio track"));
            added++;
            continue;
          }
          getContentResolver().takePersistableUriPermission(uri,Intent.FLAG_GRANT_READ_URI_PERMISSION);
          Uri doc=code==PICK_FOLDER
              ? DocumentsContract.buildDocumentUriUsingTree(uri,DocumentsContract.getTreeDocumentId(uri))
              : uri;
          String name=personal.display(doc,code==PICK_FOLDER?"Music folder":"Audio track");
          if(code==PICK_FOLDER) personal.saveTree(uri,name);
          else personal.saveLoose(uri,name);
          added++;
        } catch(Exception ignored) {failed++;}
      }
      final int count=added, rejected=failed;
      ui(()->{
        pendingLibraryWrites--;
        // A slow copy still belongs in the saved library. It must not
        // replace a newer station choice, login or sign-out screen.
        if (epoch != sourceEpoch || choice != sourceChoice) {
          if (count > 0 && personalActive && deck != null) deck.refreshed(personal.rows());
          return;
        }
        if(count>0) enterPersonal();
        if(code==IMPORT_SONGS) status(count>0
            ? "Copied "+count+" audio file"+(count==1?"":"s")+(rejected==0?".":"; "+rejected+" could not be copied.")
            : "No eligible audio copied. Check file access and available storage.");
        else status(count>0?(code==PICK_FOLDER?"Music folder added.":"Added "+count+" audio file"+(count==1?"":"s")+".")
            :"The picker didn’t grant lasting access. Try another location or scan device audio.");
      });
    });
  }

  void networkMusic() {
    EditText e=new EditText(this);
    e.setSingleLine(true);
    e.setHint("https://computer.example/music/playlist.m3u");
    e.setInputType(InputType.TYPE_CLASS_TEXT|InputType.TYPE_TEXT_VARIATION_URI);
    e.setSaveEnabled(false);
    new AlertDialog.Builder(this).setTitle("HTTPS Music")
        .setMessage("Use a direct audio file or standard M3U playlist from a server you trust. Server logins, HLS and plain HTTP aren’t supported here.")
        .setView(e).setNegativeButton("Cancel",null).setPositiveButton("Add",(d,k)->{
          String address=e.getText().toString().trim();
          if(!MusicCatalog.safeHttps(address)) {status("Enter a valid HTTPS address.");return;}
          final int epoch=sourceEpoch, choice=++sourceChoice;
          status("Checking music source…");
          io.execute(()->{
            try {
              if(MusicCatalog.audio("",java.net.URI.create(address).getPath()))
                PersonalMusic.probeDirectAudio(address);
              List<PersonalMusic.Song> items=personal.songs(PersonalMusic.WEB+address);
              if(items.isEmpty()) throw new IOException();
              ui(()->{
                if(sourceEpoch!=epoch) return;
                personal.saveWeb(address,MusicCatalog.title(PersonalMusic.webName(address)));
                if(choice!=sourceChoice) {
                  if(personalActive && deck!=null) deck.refreshed(personal.rows());
                  return;
                }
                enterPersonal();
                status("HTTPS music source added.");
              });
            } catch(Exception ignored) {
              ui(()->{if(sourceEpoch==epoch && choice==sourceChoice) status("Couldn’t read a direct audio file or HTTPS M3U playlist at that address.");});
            }
          });
        }).show();
    e.requestFocus();
  }

  void choosePersonal(String id,String name) {
    if(personalSong!=null && id.equals(stationId)) {
      pendingStationIndex=index;
      if (!ready) intent.autoplay = true;
      if(retry) load();
      else if(ready && player.isPlaying()) finishStationPick();
      else if(ready) play();
      return;
    }
    int gen=++localGeneration;
    changing=true;
    playSelection=true;
    status("Opening " + name + "…");
    io.execute(()->{
      try {
        List<PersonalMusic.Song> songs=personal.songs(id);
        ui(()->{
          if(!personalActive || gen!=localGeneration) return;
          if(songs.isEmpty()) {
            changing=false;
            status("No supported audio found. Check the drive or source and try again.");
            return;
          }
          stationId=id; station=name; personalQueue=songs;personalPosition=0;
          openPersonalSong(true);
        });
      } catch(Exception ignored) {
        ui(()->{
          if(!personalActive || gen!=localGeneration) return;
          changing=false; status("Can’t access this music source. Reconnect the drive or add it again.");
        });
      }
    });
  }

  void nextPersonal() {
    if(personalPosition+1>=personalQueue.size()) {
      getWindow().clearFlags(128);
      syncTransport();
      if(deck!=null) deck.invalidate();
      status("End of this music source.");
      return;
    }
    personalPosition++;
    openPersonalSong(false);
  }

  void openPersonalSong(boolean picked) {
    personalSong=personalQueue.get(personalPosition);
    int id=++localIndex;
    JSONObject song=new JSONObject();
    try {
      song.put("index",id).put("name",personalSong.title()).put("artist","").put("album","")
          .put("source",stationId).put("can_skip",personalPosition+1<personalQueue.size())
          .put("can_rate",true).put("can_snooze",false)
          .put("rating",personal.favorite(personalSong)?"UP":"");
      pendingStationIndex=picked?id:-1;
      accept(new JSONObject().put("track",song));
    } catch(JSONException e) {changing=false; status("Couldn’t open this song.");}
    catch(Exception e) {changing=false; failed(id);}
  }

  void loadPersonal(PersonalMusic.Song song, int recoveryDuration) {
    final int id=index;
    final PlaybackControls.PlaybackIntent owner = intent;
    final boolean recovering = recoveryDuration > 0;
    status(recovering ? "Preparing audio for this TV…" : "Opening audio…");
    if (recovering && deck != null) deck.until = SystemClock.uptimeMillis() + 60000;
    audioOpens.execute(()->{
      MediaPlayer m=new MediaPlayer();
      Uri uri=Uri.parse(song.uri);
      try {
        m.setAudioAttributes(new AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA)
            .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build());
        File copy=personal.importedFile(song.uri);
        if (recovering) LocalAac.open(this, uri, copy, m, recoveryDuration, () -> intent != owner);
        else if(song.remote()) m.setDataSource(this,uri,HTTPS_MEDIA_HEADERS);
        else if(copy!=null) {
          try(FileInputStream in=new FileInputStream(copy)) {m.setDataSource(in.getFD());}
        } else m.setDataSource(this,uri);
      } catch(Exception e) {
        m.release();
        ui(()->{if(personalActive && intent == owner) failed(id);});
        return;
      }
      runOnUiThread(()->{
        if(closed || !personalActive || intent!=owner || index!=id) {m.release();return;}
        player=m;
        m.setOnPreparedListener(x->{
          if(player!=x) return;
          ready=true;
          if (deck != null && deck.skins != null) deck.skins.eq.apply();
          status("");
          if(foreground && intent.autoplay) play();
          if(deck!=null) deck.invalidate();
        });
        m.setOnErrorListener((x,w,e)->{
          if(player==x && personalActive) failed(id);
          return true;
        });
        m.setOnCompletionListener(x->{
          if (player == x && personalActive && !changing) {
            stopAnalysis();
            int duration = song.remote() ? 0 : x.getDuration();
            if (duration > 0 && owner.endedAtStart(SystemClock.elapsedRealtime(),
                x.getCurrentPosition(), duration)) {
              if (recovering) { failed(id); return; }
              // Keep this selection and its pause state. Only a single recovery
              // is allowed, and switching sources invalidates its worker.
              syncTransport();
              ready = false;
              if (deck != null && deck.skins != null) deck.skins.eq.release();
              player = null;
              x.release();
              getWindow().clearFlags(128);
              owner.retryLocal();
              loadPersonal(song, duration);
              return;
            }
            intent.completed = true;
            advanceCompleted(false);
          }
        });
        try {m.prepareAsync();} catch(IllegalStateException e) {failed(id);return;}
      });
      if(!recovering && !song.remote()) ui(() -> {
        if (personalActive && index == id) io.execute(() -> loadPersonalMetadata(id,uri));
      });
    });
  }

  private boolean analysisRetried;

  void stopAnalysis() {
    analysisRetried = false;
    if (bands != null) bands.cancel();
    bands = null;
  }

  // Only a playing song with a visible effect needs the second decoder.
  // Keep the retained file local to this track, including when starting in Off.
  void updateAnalysis() {
    if (deck == null || !deck.needsAnalysis() || liveRadio() || track == null || closed || !foreground) {
      stopAnalysis();
      return;
    }
    if (bands != null || !ready || !player.isPlaying()) return;
    final PersonalMusic.Song song = personalActive ? personalSong : null;
    if (song == null && analysisFile == null) return;
    final ParcelFileDescriptor copy;
    try {
      copy = song == null ? analysisFile.dup() : null;
    } catch (IOException ignored) { return; }
    Bands reader = new Bands(player.getCurrentPosition());
    bands = reader;
    analyzer.execute(() -> {
      MediaExtractor ex = null;
      try (ParcelFileDescriptor fd = copy) {
        if (reader.stop) return;
        ex = new MediaExtractor();
        if (fd != null) ex.setDataSource(fd.getFileDescriptor());
        else if (song.remote()) ex.setDataSource(song.uri, HTTPS_MEDIA_HEADERS);
        else {
          File local = personal.importedFile(song.uri);
          if (local == null) ex.setDataSource(this, Uri.parse(song.uri), null);
          else try (FileInputStream in = new FileInputStream(local)) { ex.setDataSource(in.getFD()); }
        }
      } catch (Exception ignored) {
        if (ex != null) ex.release();
        analysisFailed(reader);
        return;
      }
      if (!reader.decode(ex)) analysisFailed(reader);
    });
  }

  void analysisFailed(Bands reader) {
    ui(() -> {
      if (closed || bands != reader || reader.stop) return;
      bands = null;
      if (analysisRetried) return;
      analysisRetried = true;
      final PlaybackControls.PlaybackIntent current = intent;
      timer.postDelayed(() -> {
        if (current == intent && analysisRetried && !closed) updateAnalysis();
      }, 1000);
    });
  }

  void loadPersonalMetadata(int id,Uri uri) {
    MediaMetadataRetriever r=new MediaMetadataRetriever();
    try {
      File copy=personal.importedFile(uri.toString());
      if(copy!=null) {
        try(FileInputStream in=new FileInputStream(copy)) {r.setDataSource(in.getFD());}
      } else r.setDataSource(this,uri);
      String title=r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_TITLE);
      String artist=r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_ARTIST);
      String album=r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_ALBUM);
      byte[] cover=r.getEmbeddedPicture();
      Bitmap b=null;
      if(cover!=null && cover.length<=6000000) {
        BitmapFactory.Options bounds=new BitmapFactory.Options();
        bounds.inJustDecodeBounds=true;
        BitmapFactory.decodeByteArray(cover,0,cover.length,bounds);
        bounds.inSampleSize=1;
        while(Math.max(bounds.outWidth,bounds.outHeight)/bounds.inSampleSize>1024) bounds.inSampleSize*=2;
        bounds.inJustDecodeBounds=false;
        b=BitmapFactory.decodeByteArray(cover,0,cover.length,bounds);
      }
      final Bitmap image=b;
      TrackArtwork artwork = image == null ? null : new TrackArtwork(image);
      ui(()->{
        if(!personalActive || index!=id || track==null) {
          if(image!=null) image.recycle();
          return;
        }
        try {
          if(title!=null && !title.trim().isEmpty()) track.put("name",title);
          track.put("artist",artist==null?"":artist);
          track.put("album",album==null?"":album);
        } catch(JSONException ignored) {}
        art = artwork;
        now();
      });
    } catch(Exception ignored) {}
    finally {try {r.release();} catch(Exception ignored) {}}
  }

  void now() {
    if (deck != null) deck.playing();
  }

  int fetchingLyrics = -1;

  void fetchLyrics() {
    if (personalActive || liveRadio() || !ready || deck == null || !deck.lyrics || fetchingLyrics == index || lrc.length() > 0)
      return;
    final int id = index, seconds = player.getDuration() / 1000, epoch = sourceEpoch;
    fetchingLyrics = id;
    io.execute(
        () -> {
          JSONArray lines;
          try {
            lines = new JSONArray(engine.callAttr("lines", id, seconds).toString());
          } catch (Exception ignored) {
            lines = new JSONArray();
          }
          final JSONArray result = lines;
          ui(
              () -> {
                if (epoch != sourceEpoch) return;
                if (fetchingLyrics == id) fetchingLyrics = -1;
                if (index != id || deck == null) return;
                lrc = result;
                if (deck.lyrics && deck.full && result.length() == 0)
                  deck.say("No synced lyrics for this song");
                deck.invalidate();
              });
        });
  }

  void act(String cmd, String opt) {
    if (changing || !ready || liveRadio()) return;
    if(personalActive) {
      if(cmd.equals("skip") || cmd.equals("ended")) nextPersonal();
      else if(cmd.equals("rate") && personalSong!=null) {
        boolean favorite=opt.equals("UP");
        personal.favorite(personalSong,favorite);
        try {track.put("rating",favorite?"UP":"");} catch(JSONException ignored) {}
        rows=personal.rows();
        if(deck!=null && !deck.results) {
          deck.rows(rows,false);
          deck.say(favorite?"Added to Music Favorites":"Removed from Music Favorites");
        }
        return;
      }
      return;
    }
    boolean ending = cmd.equals("ended") || cmd.equals("recover-end");
    if (!ending && intent.completed) {
      status("Press Play to continue.");
      return;
    }
    changing = true;
    final int id = index;
    PlaybackControls.PlaybackIntent pick = intent;
    pick.actionPending = true;
    Consumer<String> failure = error -> {
      if (pick != intent || index != id) return;
      changing = pick.actionPending = false;
      if (ending) {
        pick.endFailed();
        status(error + " Press Play to retry.");
      } else {
        status(error);
        advanceCompleted(false);
      }
    };
    request(cmd, "" + id, opt, player.getCurrentPosition(), result -> {
      if (pick != intent || index != id) return;
      if (ending && !result.has("track")) {
        failure.accept("Pandora did not confirm the next song.");
        return;
      }
      accept(result);
      if (pick != intent) return; // A successor owns its own completion.
      pick.actionPending = false;
      advanceCompleted(false);
    }, failure);
  }

  private void advanceCompleted(boolean explicitPlay) {
    if (changing || !ready) return;
    String command = intent.takeCompletion(explicitPlay);
    if (command != null) act(command, "");
  }

  void load() {
    retry = false;
    if(personalActive) {
      if(personalSong!=null) loadPersonal(personalSong, 0);
      return;
    }
    final int id = index;
    if (liveRadio()) {
      reconnects = 0;
      openLive();
      if (art == null) loadArtwork(id);
      return;
    }
    status("Buffering audio…");
    final PlaybackControls.PlaybackIntent opening = intent;
    audioOpens.execute(
        () -> {
          try {
            String path = engine.callAttr("audio", id, getCacheDir().getAbsolutePath()).toString();
            if (path.isEmpty()) throw new IOException();
            File temp = new File(path);
            runOnUiThread(
                () -> {
                  try (FileInputStream f = new FileInputStream(temp)) {
                    if (closed || opening != intent || personalActive || index != id) return;
                    MediaPlayer m = player = new MediaPlayer();
                    m.setAudioAttributes(
                        new AudioAttributes.Builder()
                            .setUsage(AudioAttributes.USAGE_MEDIA)
                            .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                            .build());
                    m.setOnPreparedListener(
                        p -> {
                          if (player != p) return;
                          ready = true;
                          if (deck != null && deck.skins != null) deck.skins.eq.apply();
                          status("");
                          if (foreground && intent.autoplay) play();
                          fetchLyrics();
                        });
                    m.setOnErrorListener(
                        (p, w, e) -> {
                          if (p == player) failed(id);
                          return true;
                        });
                    m.setOnCompletionListener(
                        p -> {
                          if (p == player) {
                            getWindow().clearFlags(128);
                            intent.completed = true;
                            stopAnalysis();
                            syncTransport();
                            advanceCompleted(false);
                          }
                        });
                    m.setDataSource(f.getFD());
                    // The private cache file is unlinked below. A descriptor
                    // lets a later effect reuse it without downloading again.
                    try { analysisFile = ParcelFileDescriptor.dup(f.getFD()); }
                    catch (IOException ignored) {}
                    m.prepareAsync();
                  } catch (Exception ex) {
                    failed(id);
                  } finally {
                    temp.delete();
                  }
                });
          } catch (Exception e) {
            ui(() -> { if (intent == opening) failed(id); });
          }
        });
    loadArtwork(id);
  }

  void loadArtwork(int id) {
    final int epoch = sourceEpoch;
    io.execute(
        () -> {
          try {
            byte[] data = engine.callAttr("art", id).toJava(byte[].class);
            BitmapFactory.Options o = new BitmapFactory.Options();
            o.inJustDecodeBounds = true;
            BitmapFactory.decodeByteArray(data, 0, data.length, o);
            while (Math.max(o.outHeight, o.outWidth) / Math.max(1, o.inSampleSize) > 1536)
              o.inSampleSize = Math.max(1, o.inSampleSize) * 2;
            o.inJustDecodeBounds = false;
            Bitmap image = BitmapFactory.decodeByteArray(data, 0, data.length, o);
            if (image != null) {
              TrackArtwork artwork = new TrackArtwork(image);
              ui(
                  () -> {
                    if (epoch == sourceEpoch && !personalActive && id == index) {
                      art = artwork;
                      if (deck != null) deck.setArt(art);
                    }
                  });
            }
          } catch (Exception ignored) {
          }
        });
  }

  boolean liveRadio() {
    return !personalActive && track != null && "live".equals(track.optString("kind"));
  }

  String liveStatus() {
    return PlaybackControls.liveStatus(liveUnavailable, retry, ready, liveBuffering, reconnects);
  }

  private boolean currentLive(int attempt) {
    return !closed && liveRadio() && attempt == liveGeneration;
  }

  private void songChanged(String title, String artist) {
    if (!broadcast.update(title, artist)) return;
    closeLyrics();
    if (deck != null) deck.invalidate();
  }

  // Some devices pass through an ID3 tag from an HLS segment or an ICY
  // StreamTitle block. Prefer that exact song while it is still fresh.
  private void timedSong(MediaPlayer source, int attempt, TimedMetaData data) {
    if (data == null || !currentLive(attempt) || player != source || !foreground) return;
    PlaybackControls.TimedSong song = PlaybackControls.TimedSong.read(data.getMetaData(), station);
    if (song == null) return;
    timedSongUntil = SystemClock.elapsedRealtime() + 8 * 60_000L;
    songChanged(song.title, song.artist);
  }

  private void nextPoll(int attempt, int id, long delay) {
    nextSongInfo = () -> pollSong(attempt, id);
    timer.postDelayed(nextSongInfo, delay);
  }

  // Poll only the station's public track feed. Never open another audio stream.
  private void pollSong(int attempt, int id) {
    if (!currentLive(attempt) || !ready || !foreground || index != id) return;
    long remaining = timedSongUntil - SystemClock.elapsedRealtime();
    if (remaining > 0) {
      nextPoll(attempt, id, remaining);
      return;
    }
    if (timedSongUntil != 0) {
      timedSongUntil = 0;
      songChanged("", "");
    }
    liveInfo.execute(() -> {
      if (attempt != liveGeneration) return;
      JSONObject song = null;
      try { song = new JSONObject(engine.callAttr("radio_now_playing", id).toString()); }
      catch (Exception ignored) {}
      final JSONObject result = song;
      ui(() -> {
        if (!currentLive(attempt) || !ready || !foreground || index != id) return;
        if (timedSongUntil == 0)
          songChanged(result == null ? "" : result.optString("title", ""),
                      result == null ? "" : result.optString("artist", ""));
        nextPoll(attempt, id, 25000);
      });
    });
  }

  private void closeLyrics() {
    if (lyricSheet != null) lyricSheet.dismiss();
    lyricSheet = null;
  }

  void broadcastLyrics() {
    if (deck == null || !liveRadio() || !foreground) return;
    if (!deck.lyrics) { status("Enable lyrics in Settings first."); return; }
    if (!ready || liveBuffering) { status("Lyrics need a playing station."); return; }
    if (!broadcast.hasSong()) { status("No song information from this station yet."); return; }
    final int id = index, attempt = liveGeneration, revision = broadcast.revision;
    final String title = broadcast.title, artist = broadcast.artist;
    closeLyrics();
    lyricSheet = new AlertDialog.Builder(this).setTitle("Lyrics")
        .setMessage(broadcast.lyrics != null ? broadcast.lyrics : "Looking for lyrics…")
        .setNegativeButton("Close", null).show();
    if (!broadcast.requestLyrics()) return;
    liveInfo.execute(() -> {
      if (attempt != liveGeneration || revision != broadcast.revision) return;
      StringBuilder text = new StringBuilder();
      try {
        JSONArray lines = new JSONArray(engine.callAttr("radio_lines", id, title, artist).toString());
        for (int i = 0; i < lines.length(); i++) text.append(lines.optString(i, "")).append('\n');
      } catch (Exception ignored) {}
      final String body = text.toString().trim();
      ui(() -> {
        if (!currentLive(attempt) || revision != broadcast.revision || id != index || !foreground) return;
        broadcast.lyrics = title + "  ·  " + artist + "\n\n" +
            (body.isEmpty() ? "No lyrics found for this song." : body);
        if (lyricSheet != null && lyricSheet.isShowing()) lyricSheet.setMessage(broadcast.lyrics);
      });
    });
  }

  private void watchLive(int attempt, boolean buffering) {
    if (liveTimeout != null) timer.removeCallbacks(liveTimeout);
    liveTimeout = buffering ? () -> interruptedLive(attempt) : null;
    if (liveTimeout != null) timer.postDelayed(liveTimeout, 20000);
  }

  // Live audio has no end-of-track event or finite download. Opening a
  // fresh native player on resume rejoins the station at its live edge.
  private void openLive() {
    if (!foreground || closed || !intent.autoplay) {
      retry = true;
      syncTransport();
      return;
    }
    final int id = index, attempt = ++liveGeneration;
    liveUnavailable = false;
    liveBuffering = false;
    status("");
    syncTransport();
    watchLive(attempt, true);
    liveOpen.execute(() -> {
      if (attempt != liveGeneration) return;
      MediaPlayer m = new MediaPlayer();
      try {
        // Only the selected bundled catalog entry is eligible. No Pandora
        // headers, cookies, file cache or second decoder for this stream.
        Uri uri = Uri.parse(engine.callAttr("live_stream", id).toString());
        if (!"https".equals(uri.getScheme()) || uri.getHost() == null) throw new IOException();
        m.setAudioAttributes(new AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA)
            .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build());
        m.setDataSource(this, uri);
      } catch (Exception error) {
        m.release();
        ui(() -> interruptedLive(attempt));
        return;
      }
      runOnUiThread(() -> {
        if (!currentLive(attempt)) {
          m.release();
          return;
        }
        player = m;
        m.setOnTimedMetaDataAvailableListener((source, data) -> ui(() -> timedSong(source, attempt, data)));
        m.setOnPreparedListener(p -> {
          if (!currentLive(attempt)) return;
          watchLive(attempt, false);
          ready = true;
          if (deck != null && deck.skins != null) deck.skins.eq.apply();
          status("");
          if (foreground) play();
          else pause();
        });
        m.setOnInfoListener((p, what, extra) -> {
          if (!currentLive(attempt) || !ready) return false;
          if (what == MediaPlayer.MEDIA_INFO_BUFFERING_START || what == MediaPlayer.MEDIA_INFO_BUFFERING_END) {
            liveBuffering = what == MediaPlayer.MEDIA_INFO_BUFFERING_START;
            watchLive(attempt, liveBuffering);
            syncTransport();
          }
          return false;
        });
        m.setOnErrorListener((p, what, extra) -> {
          interruptedLive(attempt);
          return true;
        });
        m.setOnCompletionListener(p -> interruptedLive(attempt));
        try {
          m.prepareAsync();
        } catch (IllegalStateException error) {
          interruptedLive(attempt);
        }
      });
    });
  }

  private void interruptedLive(int attempt) {
    if (!currentLive(attempt)) return;
    release();
    final int waiting = liveGeneration;
    if (foreground && reconnects < 3) {
      long delay = 1000L << reconnects++;
      timer.postDelayed(() -> {
        if (currentLive(waiting)) openLive();
      }, delay);
    } else {
      retry = true;
      liveUnavailable = true;
    }
    syncTransport();
  }

  void failed(int id) {
    if (index != id || closed) return;
    // A decoder failure can preempt a pending skip or rating. Its callback
    // will ignore the released player, so it cannot unlock the controls.
    if (intent.actionPending) changing = false;
    release();
    retry = true;
    status("Could not play this track. Press Play to retry or choose another station.");
  }

  void finishStationPick() {
    if (pendingStationIndex != index || deck == null) return;
    pendingStationIndex = -1;
    deck.stationSelected();
  }

  void play() {
    if (selectingStation()) {
      playSelection = true;
      return;
    }
    if (liveBuffering) return;
    if (track != null && !ready) {
      intent.autoplay = true;
      if (retry && foreground && !closed && !changing) load();
      return;
    }
    if (!ready || player.isPlaying()) return;
    intent.autoplay = true;
    if (intent.completed && (!personalActive || !intent.delivered)) {
      advanceCompleted(true);
      return;
    }
    if (sound.requestAudioFocus(focus, AudioManager.STREAM_MUSIC, AudioManager.AUDIOFOCUS_GAIN)
        != 1) {
      if (liveRadio()) pause();
      status("Audio is in use. Press Play to try again.");
      return;
    }
    try {
      // Apply the session gain before the first sample, including reconnects.
      if (deck != null && deck.skins != null) setPlayerLevel(deck.skins.level);
      player.start();
      if (personalActive) intent.startedLocal(SystemClock.elapsedRealtime());
    } catch (IllegalStateException error) {
      if (liveRadio()) interruptedLive(liveGeneration);
      else failed(index);
      return;
    }
    if (liveRadio() && reconnects > 0) {
      final int attempt = liveGeneration;
      timer.postDelayed(() -> { if (currentLive(attempt)) reconnects = 0; }, 30000);
    }
    finishStationPick();
    if (liveRadio() && !trackingSong) {
      trackingSong = true;
      pollSong(liveGeneration, index);
    }
    updateAnalysis();
    if (deck != null) deck.recordListen(stationId);
    syncTransport();
    getWindow().addFlags(128);
    if (!personalActive && !liveRadio()) reportTransport("started");
  }

  private void reportTransport(String event) {
    PlaybackControls.PlaybackIntent owner = intent;
    request(event, "" + index, "", player.getCurrentPosition(), j -> {}, error -> {
      if (owner.acceptsReport(intent, changing)) status(error);
    });
  }

  void setPlayerLevel(int percent) {
    if (ready && player != null) {
      float gain = percent / 100f;
      player.setVolume(gain, gain);
    }
  }

  void pause() {
    if (selectingStation()) playSelection = false;
    stopAnalysis();
    if (liveRadio()) {
      if (!retry) {
        release();
        retry = true;
        syncTransport();
        if (!changing) status("");
      }
      return;
    }
    if (track != null) intent.autoplay = false;
    if (!ready || !player.isPlaying()) return;
    player.pause();
    syncTransport();
    getWindow().clearFlags(128);
    if (!personalActive) reportTransport("paused");
  }

  void toggle() {
    if (selectingStation()) {
      if (playSelection) pause();
      else play();
      return;
    }
    if (changing || track == null) return;
    if (liveBuffering) { pause(); return; }
    if (!ready) {
      if (player == null && retry) play();
      else if (liveRadio()) pause();
      else {
        intent.autoplay = !intent.autoplay;
        status(intent.autoplay ? "Buffering audio…" : "Paused");
      }
      return;
    }
    if (player.isPlaying()) pause();
    else play();
  }

  void release() {
    if (deck != null && deck.skins != null) deck.skins.eq.release();
    audioOpens.clearPending();
    liveOpen.clearPending();
    fetchingLyrics = -1;
    intent = new PlaybackControls.PlaybackIntent();
    liveGeneration++;
    if (nextSongInfo != null) timer.removeCallbacks(nextSongInfo);
    nextSongInfo = null;
    trackingSong = false;
    timedSongUntil = 0;
    broadcast.update("", "");
    closeLyrics();
    watchLive(liveGeneration, false);
    liveBuffering = false;
    liveUnavailable = false;
    stopAnalysis();
    if (analysisFile != null) {
      try { analysisFile.close(); } catch (IOException ignored) {}
      analysisFile = null;
    }
    ready = false;
    transport.setActive(false);
    getWindow().clearFlags(128);
    if (player != null) {
      player.release();
      player = null;
    }
    sound.abandonAudioFocus(focus);
  }

  String stamp(int ms) {
    int s = Math.max(0, ms / 1000);
    return String.format(Locale.US, "%d:%02d", s / 60, s % 60);
  }

  private static final PlaybackControls[] STATION_FEEDBACK = {
      PlaybackControls.DOWN, PlaybackControls.TIRED, PlaybackControls.UP
  };

  private String feedbackAction(PlaybackControls control) {
    return getPackageName() + ".feedback." + control.name();
  }

  boolean controlEnabled(PlaybackControls control) {
    return control.enabled(track != null, track != null && track.optBoolean("can_rate"),
        track != null && track.optBoolean("can_snooze"), track != null && track.optBoolean("can_skip"));
  }

  void syncTransport() {
    boolean live = liveRadio();
    if (!foreground || track == null || closed || (!live && (!ready || player == null))) return;
    boolean playing = ready && player != null && player.isPlaying();
    if (deck != null) {
      deck.transportChanged(playing);
      if (live) deck.invalidate();
    }
    long actions =
        PlaybackState.ACTION_PLAY_PAUSE | PlaybackState.ACTION_PLAY | PlaybackState.ACTION_PAUSE;
    // Previous/Rewind opens Stations on the physical remote, not a prior song.
    // Do not advertise a previous-song control to Android's Now Playing host.
    if (controlEnabled(PlaybackControls.SKIP))
      actions |= PlaybackState.ACTION_SKIP_TO_NEXT | PlaybackState.ACTION_FAST_FORWARD;
    int mode = live && ((!ready && !retry) || liveBuffering) ? PlaybackState.STATE_BUFFERING :
        playing ? PlaybackState.STATE_PLAYING : PlaybackState.STATE_PAUSED;
    PlaybackState.Builder state = new PlaybackState.Builder().setActions(actions)
        .setState(mode, live ? PlaybackState.PLAYBACK_POSITION_UNKNOWN : player.getCurrentPosition(), playing ? 1f : 0f);
    if (!personalActive && !live) {
      Bundle snapshot = new Bundle();
      snapshot.putInt("track", index);
      snapshot.putInt("source", sourceEpoch);
      for (PlaybackControls control : STATION_FEEDBACK) {
        String icon = control == PlaybackControls.DOWN ? "feedback_down"
            : control == PlaybackControls.UP ? "feedback_up" : "feedback_snooze";
        int iconId = getResources().getIdentifier(icon, "drawable", getPackageName());
        if (iconId != 0 && controlEnabled(control)) {
          state.addCustomAction(new PlaybackState.CustomAction.Builder(feedbackAction(control),
              control.label, iconId).setExtras(snapshot).build());
        }
      }
    }
    transport.setPlaybackState(state.build());
    transport.setActive(true);
  }

  void toggleStations() {
    if (!closed && foreground && mode == 4 && deck != null) deck.toggleStations();
  }

  void skip() {
    if (closed || !foreground || changing || !ready || track == null || liveRadio()) return;
    if (!track.optBoolean("can_skip")) {
      status(personalActive?"No more songs in this music source.":"Pandora hasn’t enabled skipping for this track.");
      return;
    }
    if (!personalActive) status("Loading next song…");
    act("skip", "");
  }

  // Android may deliver the remote through the window or the media session.
  // Consume repeats and key-up without advancing a second track.
  boolean handleMedia(KeyEvent event) {
    int key = event.getKeyCode();
    boolean first =
        event.getAction() == KeyEvent.ACTION_DOWN
            && event.getRepeatCount() == 0
            && foreground
            && !closed;
    switch (key) {
      case KeyEvent.KEYCODE_MEDIA_PREVIOUS:
        if (deck != null && deck.classic() && !personalActive) {
          if (first) deck.previousStation();
          return true;
        }
        if (first) toggleStations();
        return true;
      case KeyEvent.KEYCODE_MEDIA_SKIP_BACKWARD:
      case KeyEvent.KEYCODE_MEDIA_REWIND:
        if (first) toggleStations();
        return true;
      case KeyEvent.KEYCODE_MEDIA_NEXT:
      case KeyEvent.KEYCODE_MEDIA_SKIP_FORWARD:
      case KeyEvent.KEYCODE_MEDIA_FAST_FORWARD:
        if (first) skip();
        return true;
      case KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE:
      case KeyEvent.KEYCODE_HEADSETHOOK:
        if (first) toggle();
        return true;
      case KeyEvent.KEYCODE_MEDIA_PLAY:
        if (first) play();
        return true;
      case KeyEvent.KEYCODE_MEDIA_PAUSE:
      case KeyEvent.KEYCODE_MEDIA_STOP:
        if (first) pause();
        return true;
      default:
        return false;
    }
  }

  @Override
  public boolean dispatchKeyEvent(KeyEvent event) {
    return (mode == 4 && handleMedia(event)) || super.dispatchKeyEvent(event);
  }

  @Override
  public boolean onKeyDown(int key, KeyEvent event) {
    if (mode == 4 && deck != null) {
      if (key == KeyEvent.KEYCODE_NUMPAD_ENTER || key == KeyEvent.KEYCODE_BUTTON_A)
        key = KeyEvent.KEYCODE_DPAD_CENTER;
      if (key == KeyEvent.KEYCODE_ESCAPE || key == KeyEvent.KEYCODE_BUTTON_B) {
        // Android only pairs a real Back down with a real Back up. Resolve
        // both the panel and the launch-grid exit for aliases here.
        if (event.getRepeatCount() == 0) onBackPressed();
        return true;
      }
      if (deck.key(key, event.getRepeatCount())) return true;
    }
    return super.onKeyDown(key, event);
  }

  @Override
  public void onBackPressed() {
    if (mode != 4 || deck == null || !deck.key(KeyEvent.KEYCODE_BACK, 0)) super.onBackPressed();
  }

  @Override
  protected void onResume() {
    super.onResume();
    foreground = true;
    syncTransport();
    if (deck != null) deck.invalidate();
    updates.resume();
  }

  @Override
  protected void onPause() {
    foreground = false;
    if (deck != null) {
      deck.field.suspendDirect();
      deck.field.pauseOrbit();
    }
    transport.setActive(false);
    updates.pause();
    pause();
    super.onPause();
  }

  @Override
  protected void onDestroy() {
    closed = true;
    timer.removeCallbacksAndMessages(null);
    release();
    transport.release();
    if (deck != null) deck.stationArt.close();
    liveOpen.shutdownNow();
    liveInfo.shutdownNow();
    audioOpens.shutdownNow();
    // Canceled jobs still close their own duplicate descriptor.
    analyzer.shutdown();
    io.shutdownNow();
    super.onDestroy();
  }
}
