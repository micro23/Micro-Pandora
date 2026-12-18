package org.micro23.micropandora.tv32;

import android.app.Activity;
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
import org.json.*;

public class Player extends Activity {
  static final int INK = 0xff181520,
      WHITE = 0xfff9f5fe,
      MUTED = 0xffbfb5ce,
      LILAC = 0xffd6baff,
      CARD = 0xff352d43;
  static final ExecutorService api = Executors.newSingleThreadExecutor();
  final ExecutorService io = Executors.newFixedThreadPool(3);
  final Handler timer = new Handler(Looper.getMainLooper());
  PyObject engine;
  LinearLayout root, body;
  TextView state;
  EditText email, password;
  Deck deck;
  Updates updates;
  final Runnable checkUpdates =
      new Runnable() {
        public void run() {
          if (closed || !foreground) return;
          updates.check(false);
          timer.postDelayed(this, Updates.INTERVAL);
        }
      };
  Bands bands;
  boolean retry;
  FrameLayout stack;
  MediaPlayer player;
  AudioManager sound;
  MediaSession transport;
  boolean foreground, signed, ready, changing, closed;
  int mode = 0, index = -1, pendingStationIndex = -1;
  String station = "", stationId = "";
  JSONArray rows = new JSONArray(), lrc = new JSONArray();
  JSONObject track;
  Bitmap art;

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
    t.setMaxLines(2);
    t.setEllipsize(TextUtils.TruncateAt.END);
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
    Button b = add(p, new Button(this), col ? -1 : 0, 45, col ? 0 : 1);
    b.setText(text);
    b.setAllCaps(false);
    b.setSingleLine();
    b.setTextSize(15);
    b.setEllipsize(TextUtils.TruncateAt.END);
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

  public void onCreate(Bundle b) {
    super.onCreate(b);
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
          public void onSkipToPrevious() {
            toggleStations();
          }

          @Override
          public void onRewind() {
            toggleStations();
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
    LinearLayout top = add(root, box(false), -1, 36, 0);
    ImageView logo = add(top, new ImageView(this), 36, 36, 0);
    logo.setImageDrawable(getApplicationInfo().loadIcon(getPackageManager()));
    gap(top, 10);
    TextView title = label(top, "Micro-Pandora", 20, WHITE);
    title.setTypeface(Typeface.DEFAULT_BOLD);
    title.setLayoutParams(new LinearLayout.LayoutParams(0, -2, 1));
    TextView ver = label(top, "FIRE TV     /     1.4.20", 12, MUTED);
    ver.setLayoutParams(new LinearLayout.LayoutParams(-2, -2));
    body = add(root, box(false), -1, 0, 1);
    state = label(root, "Opening player…", 14, LILAC);
    state.setHeight(dp(40));
    state.setGravity(Gravity.CENTER_VERTICAL);
    stack = new FrameLayout(this);
    stack.addView(root);
    setContentView(stack);
    api.execute(
        () -> {
          try {
            for (File f : getCacheDir().listFiles())
              if (f.getName().startsWith("track-")) f.delete();
            if (!Python.isStarted()) Python.start(new AndroidPlatform(getApplicationContext()));
            engine = Python.getInstance().getModule("engine");
            ui(
                () ->
                    request(
                        "boot",
                        new Vault(this),
                        getFilesDir().getAbsolutePath(),
                        0,
                        j -> {
                          bootResult(j);
                        }));
          } catch (Throwable e) {
            android.util.Log.e("MicroTV", "Runtime startup", e);
            ui(() -> status("Could not start the player. Close and reopen Micro-Pandora."));
          }
        });
  }

  void ui(Runnable f) {
    runOnUiThread(
        () -> {
          if (!closed) f.run();
        });
  }

  void request(String cmd, Object x, String y, int ms, Result callback) {
    Deck editing = cmd.equals("rename") || cmd.equals("remove") ? deck : null;
    api.execute(
        () -> {
          try {
            JSONObject result =
                new JSONObject(engine.callAttr("dispatch", cmd, x, y, ms).toString());
            ui(
                () -> {
                  if (editing != null) editing.savingStation = false;
                  signed = result.optBoolean("signed");
                  if (result.optBoolean("snoozed") && track != null && result.optInt("index") == index) {
                    track.remove("can_snooze");
                    deck.invalidate();
                  }
                  if (result.has("error")) {
                    changing = false;
                    if (!signed && mode != 1) {
                      release();
                      login();
                    } else if (signed && mode != 4) retryLibrary();
                    status(result.optString("error"));
                    return;
                  }
                  try {
                    callback.accept(result);
                  } catch (Exception e) {
                    changing = false;
                    status("Unable to show this response.");
                  }
                });
          } catch (Throwable e) {
            ui(
                () -> {
                  changing = false;
                  if (editing != null) editing.savingStation = false;
                  status("Unable to process the request. Please try again.");
                });
          }
        });
  }

  void bootResult(JSONObject j) {
    timer.removeCallbacks(checkUpdates);
    timer.postDelayed(checkUpdates, 2000);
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
    button(form, "Sign out", this::logout);
  }

  void login() {
    if (deck != null) {
      stack.removeAllViews();
      stack.addView(root);
      deck.stationArt.close();
      deck = null;
    }
    station = "";
    stationId = "";
    page(1);
    track = null;
    index = -1;
    pendingStationIndex = -1;
    art = null;
    rows = new JSONArray();
    LinearLayout intro = add(body, box(true), 0, -2, 1);
    label(intro, "PANDORA RADIO", 13, LILAC);
    gap(intro, 12);
    label(intro, "Sign in to listen", 34, WHITE).setTypeface(Typeface.DEFAULT_BOLD);
    gap(intro, 14);
    label(intro, "Choose a station and play music\nwith your Fire TV remote.", 17, MUTED);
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
    button(form, "App updates", () -> updates.check(true));
    status("Use Select to open the keyboard.");
  }

  void check() {
    status("Checking Pandora…");
    request("check", "", "", 0, j -> status(j.optString("message")));
  }

  void library(JSONObject j) {
    rows = j.optJSONArray("rows");
    stations(rows, false);
  }

  void stations(JSONArray data, boolean results) {
    if (deck == null) {
      root.setVisibility(View.GONE);
      stack.removeAllViews();
      root.setVisibility(View.VISIBLE);
      ImageView bg = new ImageView(this);
      bg.setScaleType(ImageView.ScaleType.CENTER_CROP);
      stack.addView(bg);
      Field gl = new Field(this);
      stack.addView(gl);
      deck = new Deck(this, bg, gl);
      stack.addView(deck);
      deck.requestFocus();
    }
    mode = 4;
    deck.filter = "";
    deck.rows(data, results);
    deck.say("");
  }

  void logout() {
    release();
    index = -1;
    request(
        "logout",
        "",
        "",
        0,
        j -> {
          login();
          if (j.has("notice")) status(j.optString("notice"));
        });
  }

  void choose(String id, String name) {
    if (changing) return;
    if (id.equals(stationId) && track != null) {
      now();
      pendingStationIndex = index;
      if (retry) load();
      else if (ready && player.isPlaying()) finishStationPick();
      else if (ready) play();
      return;
    }
    pendingStationIndex = -1;
    changing = true;
    status("Opening " + name + "…");
    pause();
    request(
        "play",
        id,
        "",
        0,
        j -> {
          if (!j.has("track")) {
            accept(j);
            return;
          }
          station = name;
          stationId = j.getJSONObject("track").getString("source");
          accept(j);
          pendingStationIndex = index;
        });
  }

  void accept(JSONObject result) throws Exception {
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
    release();
    track = result.getJSONObject("track");
    index = track.getInt("index");
    art = null;
    lrc = new JSONArray();
    now();
    load();
  }

  void now() {
    if (deck != null) deck.playing();
  }

  int fetchingLyrics = -1;

  void fetchLyrics() {
    if (!ready || deck == null || !deck.lyrics || fetchingLyrics == index || lrc.length() > 0)
      return;
    final int id = index, seconds = player.getDuration() / 1000;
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
    if (changing || !ready) return;
    changing = true;
    int id = index;
    request(
        cmd,
        "" + id,
        opt,
        player.getCurrentPosition(),
        j -> {
          if (id == index) accept(j);
          else changing = false;
        });
  }

  void load() {
    retry = false;
    final int id = index;
    status("Buffering audio…");
    io.execute(
        () -> {
          try {
            String path = engine.callAttr("audio", id, getCacheDir().getAbsolutePath()).toString();
            if (path.isEmpty()) throw new IOException();
            File temp = new File(path);
            runOnUiThread(
                () -> {
                  try (FileInputStream f = new FileInputStream(temp)) {
                    if (closed || index != id) return;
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
                          if (foreground) play();
                          status("");
                          fetchLyrics();
                        });
                    m.setOnErrorListener(
                        (p, w, e) -> {
                          if (p == player) failed(id);
                          return true;
                        });
                    m.setOnCompletionListener(
                        p -> {
                          if (p == player && !changing) {
                            getWindow().clearFlags(128);
                            act("ended", "");
                          }
                        });
                    m.setDataSource(f.getFD());
                    MediaExtractor ex = new MediaExtractor();
                    try {
                      ex.setDataSource(f.getFD());
                      Bands next = new Bands();
                      bands = next;
                      io.execute(() -> next.decode(ex));
                    } catch (Exception ignore) {
                      ex.release();
                    }
                    m.prepareAsync();
                  } catch (Exception ex) {
                    failed(id);
                  } finally {
                    temp.delete();
                  }
                });
          } catch (Exception e) {
            ui(() -> failed(id));
          }
        });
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
            if (image != null) image.prepareToDraw();
            if (image != null)
              ui(
                  () -> {
                    if (id == index) {
                      art = image;
                      if (deck != null) deck.setArt(art);
                    }
                  });
          } catch (Exception ignored) {
          }
        });
  }

  void failed(int id) {
    if (index != id || closed) return;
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
    if (!ready || player.isPlaying()) return;
    if (sound.requestAudioFocus(focus, AudioManager.STREAM_MUSIC, AudioManager.AUDIOFOCUS_GAIN)
        != 1) {
      status("Audio is in use. Press Play to try again.");
      return;
    }
    player.start();
    finishStationPick();
    syncTransport();
    getWindow().addFlags(128);
    request("started", "" + index, "", player.getCurrentPosition(), j -> {});
  }

  void pause() {
    if (!ready || !player.isPlaying()) return;
    player.pause();
    syncTransport();
    getWindow().clearFlags(128);
    request("paused", "" + index, "", player.getCurrentPosition(), j -> {});
  }

  void toggle() {
    if (changing || track == null) return;
    if (!ready) {
      if (player == null && retry) load();
      return;
    }
    if (player.isPlaying()) pause();
    else play();
  }

  void release() {
    if (bands != null) {
      bands.stop = true;
      bands = null;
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

  void syncTransport() {
    if (!foreground || !ready || player == null || track == null || closed) return;
    boolean playing = player.isPlaying();
    long actions =
        PlaybackState.ACTION_PLAY_PAUSE | PlaybackState.ACTION_PLAY | PlaybackState.ACTION_PAUSE;
    actions |= PlaybackState.ACTION_REWIND | PlaybackState.ACTION_SKIP_TO_PREVIOUS;
    if (track.optBoolean("can_skip"))
      actions |= PlaybackState.ACTION_SKIP_TO_NEXT | PlaybackState.ACTION_FAST_FORWARD;
    transport.setPlaybackState(
        new PlaybackState.Builder()
            .setActions(actions)
            .setState(
                playing ? PlaybackState.STATE_PLAYING : PlaybackState.STATE_PAUSED,
                player.getCurrentPosition(),
                playing ? 1f : 0f)
            .build());
    transport.setActive(true);
  }

  void toggleStations() {
    if (!closed && foreground && mode == 4 && deck != null) deck.toggleStations();
  }

  void skip() {
    if (closed || !foreground || changing || !ready || track == null) return;
    if (!track.optBoolean("can_skip")) {
      status("Pandora hasn’t enabled skipping for this track.");
      return;
    }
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
        if (first) toggle();
        return true;
      case KeyEvent.KEYCODE_MEDIA_PLAY:
        if (first) play();
        return true;
      case KeyEvent.KEYCODE_MEDIA_PAUSE:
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
    if (mode == 4 && deck != null && deck.key(key, event.getRepeatCount())) return true;
    return super.onKeyDown(key, event);
  }

  @Override
  public void onBackPressed() {
    super.onBackPressed();
  }

  @Override
  protected void onResume() {
    super.onResume();
    foreground = true;
    syncTransport();
    if (deck != null) deck.invalidate();
    timer.removeCallbacks(checkUpdates);
    if (engine != null) timer.postDelayed(checkUpdates, 2000);
  }

  @Override
  protected void onPause() {
    foreground = false;
    transport.setActive(false);
    timer.removeCallbacks(checkUpdates);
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
    io.shutdownNow();
    super.onDestroy();
  }
}
