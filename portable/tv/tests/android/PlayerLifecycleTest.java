package org.micro23.micropandora.tv32;

import static android.view.KeyEvent.*;
import static org.junit.Assert.*;
import static org.robolectric.Shadows.shadowOf;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.*;
import android.database.Cursor;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.net.Uri;
import android.os.*;
import android.view.*;
import android.view.accessibility.AccessibilityNodeInfo;
import android.widget.*;
import java.io.*;
import java.util.concurrent.*;
import java.util.function.BooleanSupplier;
import org.json.JSONArray;
import org.json.JSONObject;
import org.junit.*;
import org.junit.runner.RunWith;
import org.robolectric.Robolectric;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.android.controller.ActivityController;
import org.robolectric.annotation.Config;
import org.robolectric.annotation.LooperMode;
import org.robolectric.shadows.*;

/** Real Activity and view hierarchy, synthetic stations and simulated media. */
@RunWith(RobolectricTestRunner.class)
@Config(manifest=Config.NONE, minSdk=24, maxSdk=35, qualifiers="w960dp-h540dp-land-xhdpi")
@LooperMode(LooperMode.Mode.PAUSED)
public class PlayerLifecycleTest {
  private ActivityController<Player> controller;
  private Player p;

  @BeforeClass public static void holdPandoraWorker() throws Exception {
    // Leave all bridge work, including Python startup, queued until teardown.
    CountDownLatch entered = new CountDownLatch(1);
    Player.api.execute(() -> {
      entered.countDown();
      try { new CountDownLatch(1).await(); }
      catch (InterruptedException done) { Thread.currentThread().interrupt(); }
    });
    assertTrue(entered.await(15, TimeUnit.SECONDS));
  }

  @AfterClass public static void discardQueuedWork() {
    Player.api.shutdownNow();
  }

  @Rule public org.junit.rules.TestName testName = new org.junit.rules.TestName();

  @Before public void launch() throws Exception {
    controller = Robolectric.buildActivity(Player.class);
    p = controller.get();
    UpdateInstallResult.state(p).edit().putBoolean("auto", false).commit();
    p.getAssets().getClass().getMethod("addAssetPath", String.class)
        .invoke(p.getAssets(), System.getProperty("tv.assets"));
    p.setTheme(android.R.style.Theme_Material_NoActionBar_Fullscreen);
    int sdk = Build.VERSION.SDK_INT;
    if (sdk == 25 || sdk == 28 || sdk == 29 || sdk == 30 || sdk == 34 || sdk == 35)
      ShadowBuild.setManufacturer("Amazon");
    // Robolectric defaults to a touchscreen handset even with a TV-sized display.
    boolean handset = testName.getMethodName().startsWith("winampHandset");
    shadowOf(p.getPackageManager()).setSystemFeature("android.hardware.touchscreen", true);
    shadowOf(p.getPackageManager()).setSystemFeature("android.software.leanback", !handset);
    controller.setup();
    assertEquals(handset,p.phoneLayout);
  }

  @After public void close() {
    controller.pause().stop().destroy();
  }

  private void draw(int w, int h) {
    p.stack.measure(View.MeasureSpec.makeMeasureSpec(w, View.MeasureSpec.EXACTLY),
                    View.MeasureSpec.makeMeasureSpec(h, View.MeasureSpec.EXACTLY));
    p.stack.layout(0, 0, w, h);
    Bitmap display = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888);
    try { p.stack.draw(new Canvas(display)); }
    finally { display.recycle(); }
    View stage = (View) p.deck.getParent();
    assertEquals(TvControlLayout.stageWidth(w, h), p.deck.getWidth());
    assertEquals(TvControlLayout.stageHeight(w, h), p.deck.getHeight());
    assertTrue(Math.abs(stage.getLeft() * 2 + stage.getWidth() - w) <= 1);
    assertTrue(Math.abs(stage.getTop() * 2 + stage.getHeight() - h) <= 1);
  }

  private void press(int key) {
    assertTrue(p.dispatchKeyEvent(new KeyEvent(ACTION_DOWN, key)));
    p.dispatchKeyEvent(new KeyEvent(ACTION_UP, key));
  }

  private void await(BooleanSupplier condition) throws Exception {
    long deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(20);
    while (!condition.getAsBoolean() && System.nanoTime() < deadline) {
      shadowOf(Looper.getMainLooper()).idle();
      Thread.sleep(15);
    }
    assertTrue(condition.getAsBoolean());
  }

  private void grid() {
    p.signed = true;
    p.radioScope = "test";
    p.rows = new JSONArray();
    for (int i = 0; i < 54; i++)
      p.rows.put(new JSONArray().put("ST:" + i).put("A station " + i).put("").put(""));
    p.stations(p.rows, false);
    draw(1280, 720);
  }

  private Button button(View v, String label) {
    if (v instanceof Button && label.contentEquals(((Button) v).getText())) return (Button) v;
    if (v instanceof ViewGroup) {
      ViewGroup group = (ViewGroup) v;
      for (int i = 0; i < group.getChildCount(); i++) {
        Button match = button(group.getChildAt(i), label);
        if (match != null) return match;
      }
    }
    return null;
  }

  @Test public void myStationsExcludesPreviewAndRestoresOnlyChosenRadio() {
    grid();
    JSONArray oldTune = new JSONArray().put("FM:preview").put("Preview");
    JSONArray alias = new JSONArray().put("FM:alias").put("My custom name");
    while (alias.length() < 8) alias.put("");
    alias.put(true);
    p.rows.put(oldTune).put(alias);
    p.deck.library();
    assertEquals(55, p.deck.entries.size());
    assertTrue(p.deck.savedRadio.containsKey("FM:alias"));
    assertFalse(p.deck.savedRadio.containsKey("FM:preview"));

    // A search result should disappear on an explicit drawer reopen.
    p.deck.rows(new JSONArray().put(oldTune), true);
    assertTrue(p.deck.results);
    assertEquals("FM:preview", p.deck.entries.get(0)[0]);
    p.deck.closeStations();
    p.deck.openStations();
    assertFalse(p.deck.results);
    assertEquals(55, p.deck.entries.size());
    p.deck.pin("FM:preview");
    assertEquals("FM:preview", p.deck.entries.get(0)[0]);
    p.deck.pin("FM:preview");
    assertEquals(56, p.deck.entries.size());
    p.radioScope = "other";
    p.deck.library();
    assertFalse(p.deck.savedRadio.containsKey("FM:preview"));
    p.radioScope = "test";
    p.deck.library();
    assertTrue(p.deck.savedRadio.containsKey("FM:preview"));
    draw(1280, 720);
  }

  @Test public void signOutImmediatelyRemovesPrivateStateEvenWhenApiIsBlocked() throws Exception {
    grid();
    Deck old = p.deck;
    p.track = new JSONObject().put("name", "Temporary");
    p.stationId = "ST:1";
    p.lrc.put("Temporary line");
    p.logout();
    assertFalse(old.isAttachedToWindow());
    assertNull(p.deck);
    assertNull(p.track);
    assertTrue(p.changing);
    assertEquals(0, p.rows.length());
    assertEquals(0, p.lrc.length());
    assertEquals("", p.radioScope);
    assertEquals("", p.stationId);
    assertEquals("Signing out…", p.state.getText().toString());
    assertFalse(p.updates.idle());
  }

  @Test public void personalRestartWaitsForOneExplicitPandoraSelection() throws Exception {
    // The fixture holds the API worker throughout the source switches.
    p.enterPersonal();
    controller.pause().stop().destroy();
    controller = Robolectric.buildActivity(Player.class);
    p = controller.get();
    p.getAssets().getClass().getMethod("addAssetPath", String.class)
        .invoke(p.getAssets(), System.getProperty("tv.assets"));
    p.setTheme(android.R.style.Theme_Material_NoActionBar_Fullscreen);
    controller.setup();
    assertTrue(p.personalActive);
    assertNotNull(p.deck);
    assertFalse(p.startingEngine);
    p.enterPandora();
    assertTrue(p.startingEngine);
    assertNull(p.deck);
    assertEquals("Pandora is starting…", p.state.getText().toString());
    p.enterPersonal();
    assertTrue(p.personalActive);
    assertNotNull(p.deck);
    assertFalse(p.changing);
    p.enterPandora();
    assertTrue(p.startingEngine);
    assertNull(p.deck);
    p.finishPandoraStart(null);
    assertFalse(p.startingEngine);
    assertFalse(p.changing);
    assertTrue(p.updates.idle());
    android.widget.Button retry = (android.widget.Button) p.body.getChildAt(p.body.getChildCount() - 1);
    assertEquals("Try again", retry.getText().toString());
    retry.performClick();
    assertTrue(p.startingEngine);
    assertTrue(p.changing);
    assertNull(retry.getParent());
    p.enterPersonal();
    Deck local = p.deck;
    p.finishPandoraStart(null);
    assertSame(local, p.deck);
    assertTrue(p.personalActive);
    assertFalse(p.changing);
  }

  @Test public void stationEditsBlockInstallationUntilTheSaveFinishes() {
    grid();
    assertTrue(p.updates.idle());
    p.deck.savingStation = true;
    assertFalse(p.updates.idle());
    p.deck.savingStation = false;
    assertTrue(p.updates.idle());
  }

  @Test public void aPendingLoginDoesNotAcceptAnotherAccount() {
    p.login();
    Button submit = button(p.body, "Sign in with Pandora");
    p.email.setText("listener@example.invalid");
    p.password.setText("fixture");
    submit.performClick();
    assertFalse(p.updates.idle());
    assertTrue(!submit.isEnabled() || !submit.isAttachedToWindow());
    assertEquals("", p.password.getText().toString());
  }

  @Test public void restoreRetryCannotRaceManualLogin() throws Exception {
    p.bootResult(new JSONObject().put("retryRestore", true));
    Button retry = button(p.body, "Try saved sign-in again");
    Button manual = button(p.body, "Sign in manually");
    retry.performClick();
    assertTrue(!retry.isEnabled() || !retry.isAttachedToWindow());
    assertTrue(!manual.isEnabled() || !manual.isAttachedToWindow());
    assertFalse(p.updates.idle());
  }

  @org.robolectric.annotation.Implements(android.media.audiofx.Equalizer.class)
  public static class TestEqualizer extends TestEffect {
    static short[] levels;
    @org.robolectric.annotation.Implementation protected void __constructor__(int priority, int session) {
      current = session;
      levels = new short[3];
    }
    @org.robolectric.annotation.Implementation protected short getNumberOfBands() { return 3; }
    @org.robolectric.annotation.Implementation protected int getCenterFreq(short i) {
      return new int[]{70000,1000000,16000000}[i];
    }
    @org.robolectric.annotation.Implementation protected short[] getBandLevelRange() {
      return new short[]{-1200,1200};
    }
    @org.robolectric.annotation.Implementation protected void setBandLevel(short i,short level) { levels[i]=level; }
  }

  @org.robolectric.annotation.Implements(android.media.audiofx.AudioEffect.class)
  public static class TestEffect {
    static int current, releases;
    static boolean enabled, control;
    @org.robolectric.annotation.Implementation protected void setControlStatusListener(
        android.media.audiofx.AudioEffect.OnControlStatusChangeListener listener) {}
    @org.robolectric.annotation.Implementation protected boolean hasControl() { return control; }
    @org.robolectric.annotation.Implementation protected int setEnabled(boolean on) { enabled=on; return 0; }
    @org.robolectric.annotation.Implementation protected void release() { releases++; current=0; }
  }

  @Test public void previousStationUsesOnlyConfirmedRowsFromThisLibrary() throws Exception {
    grid();
    Deck d=p.deck;
    d.theme=AlbumBackdrop.WINAMP;
    p.stationId="ST:0";
    p.track=new JSONObject().put("name","Sample");
    p.changing=false;
    d.recordListen("ST:0");
    assertNull(d.previousStationRow());
    d.recordListen("ST:3");
    d.recordListen("ST:missing");
    d.recordListen("FM:missing");
    d.recordListen("ST:0");
    assertEquals("ST:3",d.previousStationRow().optString(0));
    d.rows(new JSONArray().put(p.rows.getJSONArray(0)),true);
    assertEquals("ST:3",d.previousStationRow().optString(0));
    p.changing=true;
    assertNull(d.previousStationRow());
    p.changing=false;
    p.radioScope="another";
    assertNull(d.previousStationRow());
    p.radioScope="test";
    p.signed=false;
    assertNull(d.previousStationRow());
    p.signed=true;
    p.rows.remove(3);
    assertNull(d.previousStationRow());
  }

  @Test public void winampVolumeFollowsPlaybackWithoutChangingSystemAudio() throws Exception {
    p.personal.saveLoose(Uri.parse("content://fixture/first"), "First.m4a");
    p.personal.saveLoose(Uri.parse("content://fixture/second"), "Second.m4a");
    p.enterPersonal();
    Deck d = p.deck;
    d.chooseVisualizer(7);
    d.theme = AlbumBackdrop.WINAMP;
    d.setArt(null);
    int system = p.sound.getStreamVolume(android.media.AudioManager.STREAM_MUSIC);
    ShadowMediaPlayer.setMediaInfoProvider(source -> new ShadowMediaPlayer.MediaInfo(120021,0));
    d.skins.volume(WinampSkins.LOWER);
    p.choose(PersonalMusic.LOOSE, "Picked songs");
    await(() -> p.ready && p.player.isPlaying());
    assertEquals(.95f,shadowOf(p.player).getLeftVolume(),.001f);
    d.key(KEYCODE_MENU,0);
    d.choice=d.options().length-2;
    assertTrue(d.options()[d.choice].contains("95%"));
    d.key(KEYCODE_DPAD_LEFT,0);
    assertEquals(.90f,shadowOf(p.player).getRightVolume(),.001f);
    d.key(KEYCODE_DPAD_CENTER,0);
    assertEquals(0f,shadowOf(p.player).getLeftVolume(),0f);
    assertTrue(p.player.isPlaying());
    d.key(KEYCODE_BACK,0);
    android.media.MediaPlayer first=p.player;
    p.skip();
    await(() -> p.ready && p.player!=first && p.player.isPlaying());
    assertEquals(0f,shadowOf(p.player).getRightVolume(),0f);
    d.activateTarget(WinampSkins.VOLUME,WinampSkins.MUTE,false);
    assertEquals(.90f,shadowOf(p.player).getLeftVolume(),.001f);
    d.activateTarget(WinampSkins.VOLUME,WinampSkins.SHOW,false);
    draw(960,540);
    assertEquals(WinampSkins.PANEL,d.popup);
    for (int i=0;i<5;i++) d.activateTarget(4,2,false);
    assertEquals(100,d.skins.level);
    for (int i=0;i<22;i++) d.key(KEYCODE_DPAD_LEFT,i);
    assertEquals(0,d.skins.level);
    d.activateTarget(4,3,false);
    assertEquals(0,d.popup);
    d.theme=AlbumBackdrop.COVER;
    d.setArt(null);
    assertFalse(p.player.isPlaying());
    assertFalse(p.intent.autoplay);
    assertEquals(1f,shadowOf(p.player).getLeftVolume(),0f);
    assertEquals(system,p.sound.getStreamVolume(android.media.AudioManager.STREAM_MUSIC));
  }

  @Config(shadows={TestEffect.class,TestEqualizer.class})
  @Test public void winampEqualizerUsesOnlyAnExplicitPlaybackSession() throws Exception {
    grid();
    Deck d = p.deck;
    d.theme = AlbumBackdrop.WINAMP;
    d.setArt(null);
    WinampEqualizer eq = d.skins.eq;
    TestEqualizer.control=true;
    TestEqualizer.current=TestEqualizer.releases=0;
    p.player = new android.media.MediaPlayer();
    p.player.setAudioSessionId(123);
    p.ready = true;
    eq.adjust(1,1);
    assertEquals(0,TestEqualizer.current);
    eq.adjust(0,0);
    assertEquals(123,TestEqualizer.current);
    assertTrue(TestEqualizer.enabled);
    assertArrayEquals(new short[]{100,-475,375},TestEqualizer.levels);
    p.release();
    assertEquals(1,TestEqualizer.releases);
    assertFalse(TestEqualizer.enabled);
    p.player = new android.media.MediaPlayer();
    p.player.setAudioSessionId(124);
    p.ready = true;
    eq.apply();
    assertEquals(124,TestEqualizer.current);
    eq.adjust(0,0);
    assertFalse(TestEqualizer.enabled);
    assertEquals(2,TestEqualizer.releases);
    TestEqualizer.control=false;
    eq.adjust(0,0);
    assertTrue(eq.unavailable);
    assertFalse(eq.enabled);
    assertEquals(3,TestEqualizer.releases);
    TestEqualizer.control=true;
    eq.adjust(0,0);
    d.theme=AlbumBackdrop.COVER;
    d.setArt(null);
    assertFalse(TestEqualizer.enabled);
    assertEquals(4,TestEqualizer.releases);
  }

  @Test public void winampEverySourceSliderContributesToFiveBandOutput() {
    double[] centers = {60,230,910,3600,14000};
    for (int i=0; i<11; i++) {
      int[] curve = new int[11];
      curve[i] = 12;
      int changed = 0;
      for (int band=0; band<centers.length; band++) {
        short gain = WinampEqualizer.mappedLevel(curve,centers,band,(short)-1500,(short)1500);
        if (gain > 0) changed++;
      }
      assertEquals(WinampEqualizer.LABELS[i], i == 0 ? centers.length : 1, changed);
    }
  }

  @Test public void winampHandsetRotatesOnlyForWinamp() throws Exception {
    grid();
    Deck d = p.deck;
    d.theme = AlbumBackdrop.WINAMP;
    d.setArt(null);
    p.updateOrientation();
    assertEquals(android.content.pm.ActivityInfo.SCREEN_ORIENTATION_FULL_USER, p.getRequestedOrientation());
    for (int w : new int[]{720,1280}) {
      int h = 2000-w;
      p.stack.measure(View.MeasureSpec.makeMeasureSpec(w,View.MeasureSpec.EXACTLY),
          View.MeasureSpec.makeMeasureSpec(h,View.MeasureSpec.EXACTLY));
      p.stack.layout(0,0,w,h);
      Bitmap frame=Bitmap.createBitmap(w,h,Bitmap.Config.ARGB_8888);
      try { p.stack.draw(new Canvas(frame)); } finally { frame.recycle(); }
      assertEquals(w,d.getWidth());
      assertEquals(h,d.getHeight());
      assertTrue(d.phone.adaptive && !d.phone.rows.isEmpty());
      boolean sections=false;
      for(int i=0;i<d.targetCount;i++)
        if(d.areas[i]==WinampPhone.COMMAND && d.items[i]==11) sections=true;
      assertTrue("Opening playlist has a section picker",sections);
      d.menu(2);
      Bitmap settings=Bitmap.createBitmap(w,h,Bitmap.Config.ARGB_8888);
      try { p.stack.draw(new Canvas(settings)); } finally { settings.recycle(); }
      for(int item:new int[]{7,8}) {
        boolean found=false;
        for(int i=0;i<d.targetCount;i++) if(d.areas[i]==4 && d.items[i]==item) found=true;
        assertTrue("Release settings include "+d.options()[item],found);
      }
      d.menu(0);
    }
    d.theme=AlbumBackdrop.COVER;
    p.updateOrientation();
    assertEquals(android.content.pm.ActivityInfo.SCREEN_ORIENTATION_LANDSCAPE, p.getRequestedOrientation());
    draw(1280,720);
    assertFalse(d.phone.adaptive);
  }

  @Test public void winampLayersFollowPlaybackAndThemeSwitches() throws Exception {
    grid();
    Deck d = p.deck;
    p.track = new JSONObject().put("name", "Title").put("artist","Artist").put("album","Album");
    p.station = "A station 0";
    p.stationId = "ST:0";
    d.field.graphics.contextFailed();
    d.theme = AlbumBackdrop.WINAMP;
    d.playing();
    d.side = true;
    assertEquals(74, d.skins.names.length);
    d.skins.select(26);
    await(() -> d.skins.parts.length > 0);
    d.zone=0;
    d.col=2;
    draw(1280,720);
    for (int i=0;i<d.targetCount;i++) assertNotEquals("No separate station card",3,d.areas[i]);
    d.key(KEYCODE_DPAD_UP,0);
    assertEquals(1,d.zone);
    d.key(KEYCODE_DPAD_DOWN,0);
    assertEquals(0,d.zone);
    d.chooseVisualizer(0);
    draw(1280,720);
    assertEquals(7,d.layoutFrame.mode);
    assertTrue(d.needsAnalysis());
    d.key(KEYCODE_DPAD_DOWN,0);
    draw(1280,720);
    assertTrue(d.full);
    assertEquals(0,d.layoutFrame.mode);
    d.key(KEYCODE_BACK,0);
    d.menu(1);
    d.choice=1;
    d.key(KEYCODE_DPAD_CENTER,0);
    draw(1280,720);
    assertTrue(d.full);
    assertEquals(1,d.layoutFrame.mode);
    d.key(KEYCODE_BACK,0);
    draw(1280,720);
    assertFalse(d.full);
    assertEquals(7,d.layoutFrame.mode);
    d.chooseVisualizer(7);
    d.expand();
    draw(1280,720);
    assertEquals(9,d.areas[d.hit(904,482)]);
    d.key(KEYCODE_BACK,0);
    d.chooseVisualizer(0);
    d.skins.picker();
    android.app.Dialog picker = ShadowDialog.getLatestDialog();
    ListView list = (ListView) ((LinearLayout)((ViewGroup)picker.findViewById(android.R.id.content))
        .getChildAt(0)).getChildAt(1);
    assertEquals(74, list.getCount());
    assertTrue(picker.dispatchKeyEvent(new KeyEvent(ACTION_DOWN, KEYCODE_DPAD_DOWN)));
    assertEquals(27, d.skins.index);
    assertTrue(picker.dispatchKeyEvent(new KeyEvent(ACTION_DOWN, KEYCODE_DPAD_RIGHT)));
    assertEquals(37, d.skins.index);
    assertEquals(26, d.prefs.getInt("winampSkin",-1));
    picker.cancel();
    await(() -> d.skins.index == 26);
    assertEquals(26, d.prefs.getInt("winampSkin",-1));
    d.skins.picker();
    picker = ShadowDialog.getLatestDialog();
    list = (ListView) ((LinearLayout)((ViewGroup)picker.findViewById(android.R.id.content))
        .getChildAt(0)).getChildAt(1);
    list.performItemClick(null, 17, 17);
    assertFalse(picker.isShowing());
    assertEquals(17, d.prefs.getInt("winampSkin",-1));
    for (boolean compact : new boolean[]{true,false}) {
      d.skins.toggleShade();
      for (int index = 0; index < d.skins.names.length; index++) {
        // Cover the whole catalog once and sample each skin type on the other OS versions.
        if (Build.VERSION.SDK_INT != 30 && index != 0 && index != 26 && index != 40 && index != 41 && index != 72 && index != 73)
          continue;
        d.skins.select(index);
        await(() -> d.skins.parts.length > 0);
        assertEquals(index, d.skins.index);
        assertEquals(compact, d.skins.compact);
        for (WinampSkins.Part part : d.skins.parts) {
          if (part.action.equals("volume") || part.action.equals("seek")) {
            WinampSkins.Slider slider = part.control;
            assertNotNull(slider);
            assertTrue(slider.thumb!=null || slider.track!=null);
            if (slider.track!=null) {
              assertEquals(0,slider.track.getWidth()%slider.columns);
              assertEquals(index+" track "+slider.track.getWidth()+"x"+slider.track.getHeight(),0,slider.track.getHeight()%((slider.frames+slider.columns-1)/slider.columns));
            }
          }
          if (!part.normal.isEmpty()) assertNotNull(part.normal, part.idle);
          if (!part.pressed.isEmpty()) assertNotNull(part.pressed, part.down);
        }
        assertTrue(d.skins.aspect > 0);
        assertEquals(d.skins.display,d.transport.surface);
        assertTrue(TransportPalette.contrast(d.transport.time,d.transport.surface) >= 4.5);
        for (boolean playing : new boolean[]{true,false}) {
          d.running = playing;
          draw(1280,720);
          assertEquals("Only skin meter in player",7,d.layoutFrame.mode);
          for (int i=0; i<d.targetCount; i++) assertNotEquals("No adjacent effect pane",8,d.areas[i]);
          if (compact && d.side) {
            assertTrue(d.layoutFrame.left < 20);
            assertTrue(d.layoutFrame.bottom < d.playlistTop);
            assertTrue(d.playlistRows >= 7 && d.playlistRows <= 11);
            assertTrue(d.skins.bounds.width() >= 939);
          } else assertTrue(d.layoutFrame.left > d.stationDrawerEdge());
          assertTrue(d.layoutFrame.right > d.layoutFrame.left);
          assertTrue(d.layoutFrame.bottom > d.layoutFrame.top);
          int volumeTargets = 0;
          for (int i=0;i<d.targetCount;i++) {
            if (d.areas[i] == WinampSkins.VOLUME) {
              volumeTargets++;
              assertFalse(d.targetName(d.areas[i],d.items[i]).isEmpty());
            }
          }
          int expected = 0;
          for (WinampSkins.Part part : d.skins.parts) {
            if (part.action.matches("mute|quieter|louder|volume")) expected++;
          }
          assertEquals(d.skins.names[index],expected,volumeTargets);
          int expectedTransport = 0, actualTransport = 0;
          for (WinampSkins.Part part : d.skins.parts) {
            if (part.when.equals("playing") && !playing || part.when.equals("!playing") && playing) continue;
            if (part.action.equals("next") || part.action.equals(playing ? "pause" : "play")) expectedTransport++;
          }
          boolean play = false, next = false;
          for (int i=0; i<d.targetCount; i++) {
            if (d.areas[i] != 0) continue;
            actualTransport++;
            assertTrue(d.items[i] == 2 || d.items[i] == 3);
            if (d.items[i] == 2) play = true;
            if (d.items[i] == 3) next = true;
          }
          assertEquals("Only skin transport for "+d.skins.names[index],expectedTransport,actualTransport);
          assertTrue(d.skins.names[index], play && next);
        }
      }
    }
    d.zone = 0;
    d.col = 2;
    d.key(KEYCODE_DPAD_RIGHT,0);
    assertEquals(3,d.col);
    d.key(KEYCODE_DPAD_LEFT,0);
    assertEquals(2,d.col);
    d.key(KEYCODE_MENU,0);
    assertEquals(6,d.popup);
    assertEquals("Thumbs up",d.options()[3]);
    assertEquals("Previous station",d.options()[6]);
    d.choice=d.options().length-4;
    assertEquals("Equalizer",d.options()[d.choice]);
    d.key(KEYCODE_DPAD_CENTER,0);
    assertEquals(7,d.popup);
    assertFalse(d.needsAnalysis());
    draw(1280,720);
    assertEquals(15,d.targetCount);
    WinampEqualizer eq = d.skins.eq;
    assertFalse(eq.enabled);
    d.key(KEYCODE_DPAD_RIGHT,0);
    d.key(KEYCODE_DPAD_CENTER,0);
    assertEquals(1,eq.preset);
    assertEquals(-3,eq.gains[0]);
    assertEquals(200,WinampEqualizer.level(eq.gains,70,(short)-1200,(short)1200));
    assertEquals(100,WinampEqualizer.level(eq.gains,Math.sqrt(70*180),(short)-1200,(short)1200));
    assertEquals(300,WinampEqualizer.level(eq.gains,20000,(short)-300,(short)300));
    d.activateTarget(17,2,false);
    assertArrayEquals(new int[11],eq.gains);
    eq.cursor=4;
    for (int i=0; i<18; i++) d.key(KEYCODE_DPAD_DOWN,i);
    assertEquals(-12,eq.gains[0]);
    d.key(KEYCODE_DPAD_CENTER,0);
    assertEquals(0,eq.gains[0]);
    d.key(KEYCODE_BACK,0);
    assertEquals(0,d.popup);
    d.key(KEYCODE_MENU,0);
    d.choice=d.options().length-3;
    assertEquals("Windowshade",d.options()[d.choice]);
    d.key(KEYCODE_DPAD_CENTER,0);
    await(() -> d.skins.compact && d.skins.parts.length > 0);
    draw(1280,720);
    assertTrue(d.layoutFrame.right-d.layoutFrame.left > 500);
    assertTrue(d.layoutFrame.bottom-d.layoutFrame.top >= 48);
    assertTrue(d.playlistBottom-d.playlistTop > 300);
    d.key(KEYCODE_DPAD_UP,0);
    assertEquals(1,d.zone);
    d.activateTarget(14,0,false);
    await(() -> !d.skins.compact && d.skins.parts.length > 0);
    assertEquals(73,d.skins.index);
    assertEquals("A station 0",p.station);
    d.key(KEYCODE_MENU,0);
    d.key(KEYCODE_BACK,0);
    assertEquals(0,d.popup);
    d.theme = AlbumBackdrop.COVER;
    d.setArt(null);
    draw(960,540);
    assertNull(d.skins);
    assertEquals("A station 0",p.station);
  }

  @Test public void winampShadeDocksAndTracksRemoteAndTouch() throws Exception {
    grid();
    Deck d = p.deck;
    p.track = new JSONObject().put("name","After the Rain").put("artist","Violet Skies").put("album","Nightfall");
    p.station = "A station 0";
    p.stationId = "ST:0";
    d.field.graphics.contextFailed();
    d.theme = AlbumBackdrop.WINAMP;
    d.playing();
    d.side = true;
    d.skins.select(73);
    d.skins.toggleShade();
    await(() -> d.skins.compact && d.skins.parts.length > 0);
    d.zone = 2;
    d.sel = 0;
    draw(1920,1080);
    int rows = d.playlistRows;
    assertTrue(rows >= 8);
    for (int i=0; i<rows+3; i++) d.key(KEYCODE_DPAD_DOWN,0);
    draw(1920,1080);
    assertEquals(rows+3,d.sel);
    assertTrue(d.start > 0 && d.start <= d.sel && d.start + rows > d.sel);
    int first = d.start;
    for (int i=0; i<d.targetCount; i++) {
      if (d.areas[i] != 2 && d.areas[i] != 7 && d.areas[i] != 12) continue;
      android.graphics.RectF bounds = d.targets[i];
      assertTrue(bounds.top >= d.playlistTop && bounds.bottom <= d.playlistBottom);
      assertEquals(i,d.hit(bounds.centerX(),bounds.centerY()));
    }
    // The right side is now a playlist too. A swipe over the player must not scroll it.
    for (float down : new float[]{d.skins.bounds.centerY(),d.playlistTop+220}) {
      for (int action : new int[]{MotionEvent.ACTION_DOWN,MotionEvent.ACTION_UP}) {
        float y = down - (action == MotionEvent.ACTION_UP ? 55 : 0);
        MotionEvent ev = MotionEvent.obtain(0,100,action,800*d.getWidth()/960f,y*d.getHeight()/540f,0);
        d.onTouchEvent(ev);
        ev.recycle();
      }
      if (down < d.playlistTop) assertEquals(rows+3,d.sel);
    }
    assertEquals(first+rows/2+4,d.sel);
    d.pin("ST:0");
    d.sel = d.entries.size()-1;
    draw(1280,720);
    assertEquals(d.entries.size(),d.start+d.playlistRows);
    d.sel = 0;
    d.until = 0;
    String[] fixtures = {"Midnight Radio", "Indie Essentials", "Coffeehouse", "Synthwave",
        "Classic Rock", "Deep House", "Chill Out", "Piano Radio", "Soul Classics"};
    for (int i=0; i<fixtures.length; i++) d.entries.get(i)[1] = fixtures[i];
    p.station = fixtures[0];
    d.running = true;
    draw(1920,1080);
    assertEquals(0,d.start);
    if (System.getProperty("tv.output") != null) {
      Bitmap capture = Bitmap.createBitmap(1920,1080,Bitmap.Config.ARGB_8888);
      try (FileOutputStream out = new FileOutputStream(new File(System.getProperty("tv.output"),"shade-docked.png"))) {
        p.stack.draw(new Canvas(capture));
        assertTrue(capture.compress(Bitmap.CompressFormat.PNG,100,out));
      } finally { capture.recycle(); }
    }
    p.lrc = new JSONArray().put(new JSONArray().put(0).put("An example line for layout"));
    d.lyrics = true;
    draw(1280,720);
    assertTrue(d.playlistBottom+" rows "+d.playlistRows+" of "+rows,d.playlistBottom < 500 && d.playlistRows < rows);
    d.lyrics = false;
    d.full = true;
    d.chooseVisualizer(0);
    draw(1280,720);
    for (int i=0;i<d.targetCount;i++) assertNotEquals(2,d.areas[i]);
    d.full = false;
    d.side = false;
    draw(1280,720);
    assertEquals(270,d.skins.bounds.centerY(),3);
    d.side = true;
    d.skins.toggleShade();
    await(() -> !d.skins.compact && d.skins.parts.length > 0);
    draw(1280,720);
    assertTrue(d.skins.bounds.left > d.stationDrawerEdge());
    assertEquals(StationGrid.PLAYLIST_ROWS,d.playlistRows);
  }

  @Test public void winampPlaylistUsesOneColumnAndPreservesSelection() throws Exception {
    grid();
    Deck d = p.deck;
    d.theme=AlbumBackdrop.WINAMP;
    d.setArt(null);
    d.skins.select(26);
    await(() -> d.skins.parts.length > 0);
    draw(1280,720);
    assertEquals(1,d.grid.columns);
    assertEquals(StationGrid.PLAYLIST_ROWS,d.grid.visible);
    for(int i=0;i<18;i++) press(KEYCODE_DPAD_DOWN);
    draw(1280,720);
    assertEquals(18,d.sel);
    assertEquals(7,d.grid.first);
    int hit = d.hit(140,459);
    assertEquals(2,d.areas[hit]);
    assertEquals(d.sel,d.items[hit]);
    d.theme=AlbumBackdrop.COVER;
    d.setArt(null);
    draw(1280,720);
    assertEquals(8,d.grid.columns);
    assertEquals(18,d.sel);
    assertEquals(18,d.grid.remembered);
  }

  @Test public void gridRemoteAndBack() {
    grid();
    Deck d = p.deck;
    assertEquals(54, d.entries.size());
    press(KEYCODE_DPAD_RIGHT);
    press(KEYCODE_DPAD_DOWN);
    assertEquals(9, d.sel);
    d.menu(2);
    d.choice = 7;
    draw(1024, 768);
    assertTrue(d.getContentDescription().toString().contains("API " + Build.VERSION.SDK_INT));
    press(KEYCODE_BUTTON_B);
    assertEquals(0, d.popup);
    draw(1366, 768);
    d.menu(2);
    d.choice = 8;
    draw(1680, 720);
    press(KEYCODE_ESCAPE);
    assertEquals(0, d.popup);
    draw(960, 540);
    int key = Build.VERSION.SDK_INT % 2 == 0 ? KEYCODE_ESCAPE : KEYCODE_BUTTON_B;
    p.dispatchKeyEvent(new KeyEvent(0L, 1L, ACTION_DOWN, key, 1));
    assertFalse(p.isFinishing());
    press(key);
    assertTrue(p.isFinishing());
  }

  @Test public void pauseDuringAPendingStationChoiceAppliesToTheReturnedSong() throws Exception {
    grid();
    p.choose("ST:1", "Pending");
    assertTrue(p.changing);
    press(KEYCODE_MEDIA_STOP);
    p.stationId = "ST:1";
    p.accept(new JSONObject().put("track", new JSONObject()
        .put("source", "ST:1").put("index", 11).put("name", "Selected")));
    assertFalse(p.intent.autoplay);
  }

  @Test public void pausingDuringALiveSelectionAvoidsOpeningTheStream() throws Exception {
    grid();
    p.choose("FM:1", "Pending");
    press(KEYCODE_MEDIA_PAUSE);
    p.stationId = "FM:1";
    p.accept(new JSONObject().put("track", new JSONObject().put("kind", "live")
        .put("source", "FM:1").put("index", 12).put("name", "Selected")));
    assertTrue(p.retry);
    assertFalse(p.intent.autoplay);
    assertNull(p.player);
  }

  @Test public void aLaterPlayOverridesStopDuringSelection() throws Exception {
    grid();
    p.choose("ST:1", "Pending");
    press(KEYCODE_MEDIA_STOP);
    press(KEYCODE_MEDIA_PLAY);
    p.stationId = "ST:1";
    p.accept(new JSONObject().put("track", new JSONObject()
        .put("source", "ST:1").put("index", 11).put("name", "Selected")));
    assertTrue(p.intent.autoplay);
  }

  @Test public void pauseDuringAPersonalSourceScanPreventsAutoplay() throws Exception {
    p.personal.saveLoose(Uri.parse("content://fixture/track"), "Fixture.mp3");
    p.enterPersonal();
    p.deck.chooseVisualizer(7);
    ShadowMediaPlayer.setMediaInfoProvider(source -> new ShadowMediaPlayer.MediaInfo(60000, 0));
    p.choose(PersonalMusic.LOOSE, "Picked songs");
    press(KEYCODE_MEDIA_PAUSE);
    await(() -> p.ready);
    assertFalse(p.player.isPlaying());
    press(KEYCODE_MEDIA_PLAY);
    assertTrue(p.player.isPlaying());
  }

  private CountDownLatch holdIoWorkers() throws InterruptedException {
    CountDownLatch allBusy = new CountDownLatch(3), resume = new CountDownLatch(1);
    for (int i = 0; i < 3; i++)
      p.io.execute(() -> {
        allBusy.countDown();
        try { resume.await(); }
        catch (InterruptedException done) { Thread.currentThread().interrupt(); }
      });
    assertTrue(allBusy.await(15, TimeUnit.SECONDS));
    return resume;
  }

  @Test public void falseCompletionKeepsTheSongIfLocalRecoveryFails() throws Exception {
    p.personal.saveLoose(Uri.parse("content://fixture/first"), "First.m4a");
    p.personal.saveLoose(Uri.parse("content://fixture/second"), "Second.m4a");
    p.enterPersonal();
    p.deck.chooseVisualizer(7);
    ShadowMediaPlayer.setMediaInfoProvider(source -> new ShadowMediaPlayer.MediaInfo(120021, 0));
    p.choose(PersonalMusic.LOOSE, "Picked songs");
    await(() -> p.ready && p.player.isPlaying());
    int selected = p.index;
    assertEquals(2, p.personalQueue.size());
    android.media.MediaPlayer original = p.player;
    ShadowMediaPlayer shadow = shadowOf(original);
    android.media.MediaPlayer.OnCompletionListener complete = shadow.getOnCompletionListener();
    shadow.setCurrentPosition(0);
    complete.onCompletion(original);
    assertFalse(p.ready);
    assertNull(p.player);
    assertFalse(p.updates.idle());
    assertFalse(p.intent.completed);
    // The simulated extractor has no AAC data. Stay on the same song and
    // expose an explicit retry, even if another stale completion arrives.
    await(() -> p.retry);
    complete.onCompletion(original);
    assertTrue(p.retry);
    assertFalse(p.ready);
    assertEquals(selected, p.index);
    assertEquals(0, p.personalPosition);
    assertFalse(p.intent.delivered);
  }

  @Test public void recoveredAudioHeaderPreservesFormatAndExactLength() {
    for (int channels : new int[]{1, 2}) {
      int rate = channels == 1 ? 44100 : 48000;
      int size = 120 * rate * channels * 2;
      java.nio.ByteBuffer h = java.nio.ByteBuffer.wrap(LocalAac.header(rate, channels, size))
          .order(java.nio.ByteOrder.LITTLE_ENDIAN);
      String tags = new String(h.array(), java.nio.charset.StandardCharsets.ISO_8859_1);
      assertEquals(44, h.capacity());
      assertTrue(tags.startsWith("RIFF") && tags.startsWith("WAVEfmt ", 8) && tags.startsWith("data", 36));
      assertEquals(36 + size, h.getInt(4));
      assertEquals(16, h.getInt(16));
      assertEquals(1, h.getShort(20));
      assertEquals(channels, h.getShort(22));
      assertEquals(rate, h.getInt(24));
      assertEquals(rate * channels * 2, h.getInt(28));
      assertEquals(channels * 2, h.getShort(32));
      assertEquals(16, h.getShort(34));
      assertEquals(size, h.getInt(40));
    }
  }

  @Test public void playbackDoesNotWaitForArtworkOrMetadata() throws Exception {
    p.enterPersonal();
    p.index = 1000000001;
    p.track = new JSONObject().put("name", "Title ".repeat(42))
        .put("artist", "Artist ".repeat(24)).put("album", "Album ".repeat(32));
    p.station = "Station ".repeat(32);
    p.stationId = "MY:1";
    Deck d = p.deck;
    d.field.graphics.contextFailed();
    d.firstTrack();
    d.playing();
    holdIoWorkers(); // Activity destruction interrupts these workers.
    ShadowMediaPlayer.setMediaInfoProvider(source -> new ShadowMediaPlayer.MediaInfo(60000, 0));
    p.intent.autoplay = false;
    p.loadPersonal(new PersonalMusic.Song("content://fixture/track", "Synthetic song"), 0);
    assertFalse(p.updates.idle());
    await(() -> p.ready);
    press(KEYCODE_MEDIA_PLAY);
    assertTrue(p.player.isPlaying());
    for (int mode = 0; mode <= 8; mode++) {
      d.menu(2);
      draw(1280, 720);
      assertFalse(d.needsAnalysis());
      d.menu(1);
      d.choice = mode;
      draw(1280, 720);
      press(mode % 2 == 0 ? KEYCODE_BUTTON_A : KEYCODE_NUMPAD_ENTER);
      assertEquals(mode, d.visualizerChoice());
      draw(1024, 768);
      d.expand();
      draw(1440, 900);
      assertTrue(p.player.isPlaying());
      assertTrue(d.full);
      AccessibilityNodeInfo node = AccessibilityNodeInfo.obtain();
      d.onInitializeAccessibilityNodeInfo(node);
      String details = node.getContentDescription().toString();
      assertTrue(details.contains(p.station));
      for (String key : new String[]{"name", "artist", "album"})
        assertTrue(details.contains(p.track.getString(key)));
      node.recycle();
      press(KEYCODE_BACK);
      assertFalse(d.full);
    }
    p.bands = new Bands(0);
    Bands reader = p.bands;
    press(KEYCODE_MEDIA_STOP);
    assertTrue(reader.stop);
    assertFalse(p.player.isPlaying());
    assertTrue(p.updates.idle());
    press(KEYCODE_HEADSETHOOK);
    p.dispatchKeyEvent(new KeyEvent(0L, 1L, ACTION_DOWN, KEYCODE_HEADSETHOOK, 1));
    assertTrue(p.player.isPlaying());
    controller.pause();
    press(KEYCODE_MEDIA_PLAY);
    assertFalse(p.player.isPlaying());
    controller.resume();
    assertFalse(p.player.isPlaying());
    p.personalActive = false;
    p.act("skip", "");
    assertTrue(p.changing);
    p.failed(p.index - 1);
    assertTrue(p.changing);
    p.failed(p.index);
    assertFalse(p.changing);
    assertTrue(p.retry);
    assertNull(p.player);
  }

  private static class AudioProvider extends ContentProvider {
    @Override public boolean onCreate() { return true; }
    @Override public String getType(Uri u) { return "audio/mpeg"; }
    @Override public Cursor query(Uri u, String[] a, String b, String[] c, String d) { return null; }
    @Override public Uri insert(Uri u, ContentValues v) { throw new UnsupportedOperationException(); }
    @Override public int delete(Uri u, String a, String[] b) { throw new UnsupportedOperationException(); }
    @Override public int update(Uri u, ContentValues v, String a, String[] b) { throw new UnsupportedOperationException(); }
  }

  @Test public void restartReclaimsOnlyInterruptedImports() throws Exception {
    File dir = new File(p.getFilesDir(), "imported-audio");
    assertTrue(dir.mkdirs() || dir.isDirectory());
    File partial = File.createTempFile("incoming-", ".part", dir);
    File saved = File.createTempFile("saved-", ".audio", dir);
    File unrelated = File.createTempFile("other-", ".part", dir);
    Uri source = Uri.parse("content://fixture/retry.mp3");
    ShadowContentResolver.registerProviderInternal("fixture", new AudioProvider());
    shadowOf(p.getContentResolver()).registerInputStreamSupplier(source, () ->
        new ByteArrayInputStream(new byte[]{1, 2, 3}));
    p.personal.copyImport(source, "Retry.mp3");
    assertFalse(partial.exists());
    assertTrue(saved.exists());
    assertTrue(unrelated.exists());
  }

  @Test public void aCompletedImportDoesNotReplaceSignOut() throws Exception {
    grid();
    Uri source = Uri.parse("content://fixture/picked.mp3");
    ShadowContentResolver.registerProviderInternal("fixture", new AudioProvider());
    shadowOf(p.getContentResolver()).registerInputStreamSupplier(source, () ->
        new ByteArrayInputStream(new byte[]{1, 2, 3}));
    Intent picked = new Intent().setData(source).setFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
    p.onActivityResult(Player.IMPORT_SONGS, Activity.RESULT_OK, picked);
    p.logout();
    await(() -> p.personal.importedCount() == 1 && ((ThreadPoolExecutor) p.io).getActiveCount() == 0);
    shadowOf(Looper.getMainLooper()).idle();
    assertFalse(p.personalActive);
    assertEquals(2, p.mode);
    assertNull(p.deck);
    assertEquals("Signing out…", p.state.getText().toString());
  }

  @Test public void slowImportKeepsLibraryResponsiveAndRespectsLaterSelection() throws Exception {
    grid();
    Uri source = Uri.parse("content://fixture/slow.mp3");
    ShadowContentResolver.registerProviderInternal("fixture", new AudioProvider());
    CountDownLatch reading = new CountDownLatch(1), release = new CountDownLatch(1);
    shadowOf(p.getContentResolver()).registerInputStreamSupplier(source, () ->
        new ByteArrayInputStream(new byte[]{1, 2, 3}) {
          @Override public int read(byte[] b, int off, int len) {
            reading.countDown();
            try { release.await(); }
            catch (InterruptedException done) { return -1; }
            return super.read(b, off, len);
          }
        });
    Intent picked = new Intent().setData(source).setFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
    p.onActivityResult(Player.IMPORT_SONGS, Activity.RESULT_OK, picked);
    try {
      assertTrue("file read started", reading.await(15, TimeUnit.SECONDS));
      assertEquals(0, p.io.submit(p.personal::rows).get(3, TimeUnit.SECONDS).length());
      assertFalse(p.updates.idle());
      p.choose("ST:2", "My selection");
      assertTrue(p.changing);
    } finally { release.countDown(); }
    await(() -> p.personal.importedCount() == 1 && ((ThreadPoolExecutor) p.io).getActiveCount() == 0);
    shadowOf(Looper.getMainLooper()).idle();
    assertFalse(p.personalActive);
    assertTrue(p.changing);
    assertEquals(54, p.rows.length());
    p.browseOrPlaySaved();
    AlertDialog dialog = ShadowAlertDialog.getLatestAlertDialog();
    assertEquals("Manage copied audio", dialog.getListView().getAdapter().getItem(2));
    dialog.dismiss();

    String saved = p.personal.songs(PersonalMusic.LOOSE).get(0).uri;
    File copy = p.personal.importedFile(saved);
    assertTrue(copy.isFile());
    CountDownLatch remove = holdIoWorkers();
    try {
      p.manageCopies();
      ShadowAlertDialog.getLatestAlertDialog().getButton(AlertDialog.BUTTON_POSITIVE).performClick();
      shadowOf(Looper.getMainLooper()).idle();
      assertTrue(p.savingUserData());
      p.logout();
    } finally { remove.countDown(); }
    await(() -> !p.savingUserData());
    assertFalse(copy.exists());
    assertEquals(0, p.personal.importedCount());
    assertEquals("Signing out…", p.state.getText().toString());
  }
}
