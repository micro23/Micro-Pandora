package org.micro23.micropandora.tv32;

import static org.junit.Assert.*;
import static org.robolectric.Shadows.shadowOf;
import android.graphics.*;
import android.os.Looper;
import android.view.*;
import java.io.*;
import java.util.concurrent.*;

import org.junit.*;
import org.junit.runner.RunWith;
import org.robolectric.*;
import org.robolectric.android.controller.ActivityController;
import org.robolectric.annotation.*;

@RunWith(RobolectricTestRunner.class)
@Config(manifest=Config.NONE,sdk=30,qualifiers="w960dp-h540dp-land-xhdpi")
@LooperMode(LooperMode.Mode.PAUSED)
public class WinampTVFlow {
  ActivityController<Player> controller;
  Player p;
  Deck d;

  @BeforeClass public static void offline() throws Exception {
    CountDownLatch ready=new CountDownLatch(1);
    Player.api.execute(() -> {
      ready.countDown();
      try { new CountDownLatch(1).await(); } catch (InterruptedException ignored) {}
    });
    assertTrue(ready.await(10,TimeUnit.SECONDS));
  }
  @AfterClass public static void stop() { Player.api.shutdownNow(); }
  @Before public void open() throws Exception {
    controller=Robolectric.buildActivity(Player.class);
    p=controller.get();
    p.getAssets().getClass().getMethod("addAssetPath",String.class)
      .invoke(p.getAssets(),System.getProperty("tv.assets"));
    p.setTheme(android.R.style.Theme_Material_NoActionBar_Fullscreen);
    controller.setup();
    d=p.deck;
    d.field.graphics.contextFailed();
    assertTrue(p.demo && d.classic());
    loaded();
  }
  @After public void close() { controller.pause().stop().destroy(); }
  void loaded() throws Exception {
    for (int i=0;i<500 && d.skins.parts.length==0;i++) {
      shadowOf(Looper.getMainLooper()).idle();
      Thread.sleep(10);
    }
    assertTrue(d.skins.parts.length>0);
  }
  void draw(int w,int h,String file) throws Exception {
    p.stack.measure(View.MeasureSpec.makeMeasureSpec(w,1073741824),View.MeasureSpec.makeMeasureSpec(h,1073741824));
    p.stack.layout(0,0,w,h);
    Bitmap b=Bitmap.createBitmap(w,h,Bitmap.Config.ARGB_8888);
    try {
      p.stack.draw(new Canvas(b));
      if (file!=null) try (OutputStream out=new FileOutputStream(new File(System.getProperty("tv.output"),file+".png"))) {
        assertTrue(b.compress(Bitmap.CompressFormat.PNG,100,out));
      }
    } finally { b.recycle(); }
    assertEquals(w,d.getWidth());
    assertEquals(h,d.getHeight());
  }
  void key(int k) throws Exception {
    for(int action:new int[]{0,1}) p.dispatchKeyEvent(new KeyEvent(action,k));
    shadowOf(Looper.getMainLooper()).idle();
    draw(1920,1080,null);
  }
  @Test public void previousStation() throws Exception {
    draw(1920,1080,null);
    key(KeyEvent.KEYCODE_MEDIA_PREVIOUS);
    assertEquals("sample0",p.stationId);
    key(KeyEvent.KEYCODE_DPAD_DOWN);
    assertEquals("sample1",p.stationId);
    key(KeyEvent.KEYCODE_MEDIA_PREVIOUS);
    assertEquals("sample0",p.stationId);
    assertEquals(0,d.sel);
    p.dispatchKeyEvent(new KeyEvent(1,2,KeyEvent.ACTION_DOWN,KeyEvent.KEYCODE_MEDIA_PREVIOUS,1));
    assertEquals("sample0",p.stationId);
    d.activateTarget(WinampSkins.PREVIOUS,0,false);
    assertEquals("sample1",p.stationId);
    assertEquals(1,d.sel);
    assertTrue(d.side);
  }

  @Test public void sampleTimeAndNext() throws Exception {
    draw(1920,1080,null);
    assertFalse(d.skins.hasClock());
    d.skins.select(41);
    loaded();
    draw(1920,1080,null);
    int mode=d.selected();
    key(KeyEvent.KEYCODE_DPAD_LEFT);
    assertTrue(d.skins.clockText().startsWith("−"));
    key(KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE);
    key(KeyEvent.KEYCODE_MEDIA_NEXT);
    assertTrue(p.freeze);
    assertEquals("After the Rain",d.val("name"));
    assertEquals("−4:05",d.skins.clockText());
    key(KeyEvent.KEYCODE_DPAD_LEFT);
    assertEquals("0:00",d.skins.clockText());
    assertEquals(mode,d.selected());
    d.menu(6);
    d.choice=7;
    assertEquals("Show remaining time",d.options()[7]);
    d.select();
    assertTrue(d.skins.remaining);
  }

  @Test public void browseMenus() throws Exception {
    draw(1920,1080,null);
    key(82);
    draw(1920,1080,"tv-player-menu");
    key(20); key(23);
    assertEquals(WinampSkins.FILE,d.popup);
    key(20); key(23);
    assertEquals("sample1",p.stationId);
    key(82); key(20); key(20); key(23);
    assertEquals(WinampSkins.PLAY,d.popup);
    key(19); key(23);
    assertEquals("After the Rain",d.val("name"));
    key(82); key(19); key(23);
    assertEquals(WinampSkins.INFO,d.popup);
    assertTrue(d.options()[0].contains("After the Rain"));
    draw(1920,1080,"tv-player-info");
    key(4);
    assertTrue(p.demo && d.popup==0 && !d.full);
  }

  @Test public void remote() throws Exception {
    draw(1920,1080,"bedroom-default");
    key(KeyEvent.KEYCODE_DPAD_DOWN);
    assertEquals(1,d.sel);
    key(KeyEvent.KEYCODE_DPAD_UP);
    assertEquals(0,d.sel);
    key(KeyEvent.KEYCODE_MENU);
    assertEquals(WinampSkins.MAIN,d.popup);
    key(KeyEvent.KEYCODE_DPAD_CENTER);
    android.app.Dialog picker=org.robolectric.shadows.ShadowDialog.getLatestDialog();
    assertTrue(picker.isShowing());
    int old=d.skins.index;
    for(int k:new int[]{20,19,23}) {
      for(int a:new int[]{0,1}) picker.dispatchKeyEvent(new KeyEvent(a,k));
      if(k==20) assertEquals(old+1,d.skins.index);
    }
    assertFalse(picker.isShowing());assertEquals(old,d.skins.index);loaded();
    key(KeyEvent.KEYCODE_DPAD_CENTER);
    assertTrue(d.full);
    int mode=d.selected();
    key(KeyEvent.KEYCODE_DPAD_RIGHT);
    assertNotEquals(mode,d.selected());
    key(KeyEvent.KEYCODE_BACK);
    assertFalse(d.full);
    key(KeyEvent.KEYCODE_MEDIA_FAST_FORWARD);
    loaded();
    assertTrue(d.skins.compact);
    draw(1920,1080,"bedroom-shade");
    key(KeyEvent.KEYCODE_MEDIA_FAST_FORWARD);
    loaded();
    assertFalse(d.skins.compact);
    key(KeyEvent.KEYCODE_MEDIA_REWIND);
    assertEquals(7,d.popup);
    draw(1920,1080,"bedroom-eq");
    key(KeyEvent.KEYCODE_BACK);
    assertEquals(0,d.popup);
  }
  @Test public void stationPrompts() throws Exception {
    draw(1920,1080,null);
    WinampDialogChecks.verify(d);
  }
  @Test public void signInLayout() throws Exception {
    WinampAccountChecks.verify(p,false);
  }
}
