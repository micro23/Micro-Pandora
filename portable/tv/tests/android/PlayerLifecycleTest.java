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
    controller.setup();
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
