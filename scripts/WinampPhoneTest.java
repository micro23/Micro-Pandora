package org.micro23.micropandora.tv32;

import static org.junit.Assert.*;
import static org.robolectric.Shadows.shadowOf;
import android.graphics.*;
import android.os.Looper;
import android.view.*;
import java.io.*;
import java.util.concurrent.*;
import org.json.*;
import org.junit.*;
import org.junit.runner.RunWith;
import org.robolectric.*;
import org.robolectric.android.controller.ActivityController;
import org.robolectric.annotation.*;

@RunWith(RobolectricTestRunner.class)
@Config(manifest=Config.NONE,sdk=30,qualifiers="w390dp-h844dp-port-xxhdpi")
@LooperMode(LooperMode.Mode.PAUSED)
public class WinampPhoneTest {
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
    assertTrue(d.targetCount>0);
    for(int i=0;i<d.targetCount;i++) {
      RectF box=d.targets[i];
      assertTrue(i+" "+box,box.left>=-1 && box.top>=-1 && box.right<=d.phone.width+1 && box.bottom<=d.phone.height+1);
    }
  }
  void tap(int area,int item) {
    for (int i=d.targetCount-1;i>=0;i--) if(d.areas[i]==area && d.items[i]==item) {
      RectF b=d.targets[i];
      for(int action:new int[]{0,1}) {
        MotionEvent event=MotionEvent.obtain(1,2,action,b.centerX()*d.phone.scale+d.phone.dx,b.centerY()*d.phone.scale+d.phone.dy,0);
        assertTrue(d.onTouchEvent(event));
        event.recycle();
      }
      return;
    }
    fail("Missing "+area+"/"+item);
  }
  @Test public void playerMenus() throws Exception {
    d.skins.select(73);
    loaded();
    for(int width:new int[]{1080,2340}) {
      int height=3420-width;
      draw(width,height,null);
      for(int page=WinampSkins.FILE;page<=WinampSkins.INFO;page++) {
        tap(WinampSkins.MENU_TARGET,page);
        assertEquals(page,d.popup);
        assertFalse(p.freeze);
        draw(width,height,"phone-"+WinampSkins.menuTitle(page).replace(" ","-")+"-"+width);
        tap(19,9);
        assertEquals(0,d.popup);
        draw(width,height,null);
      }
      tap(WinampSkins.MENU_TARGET,WinampSkins.PLAY);
      draw(width,height,null);
      tap(4,0);
      assertTrue(p.freeze);
      draw(width,height,null);
      tap(WinampSkins.MENU_TARGET,WinampSkins.PLAY);
      draw(width,height,null);
      tap(4,0);
      assertFalse(p.freeze);
      draw(width,height,null);
      tap(WinampSkins.MENU_TARGET,WinampSkins.FILE);
      draw(width,height,null);
      tap(4,1);
      assertEquals("sample1",p.stationId);
      draw(width,height,null);
      tap(WinampSkins.MENU_TARGET,WinampSkins.OPTIONS);
      draw(width,height,null);
      tap(4,1);
      assertEquals(7,d.popup);
      draw(width,height,null);
      tap(17,3);
      draw(width,height,null);
      tap(WinampSkins.MENU_TARGET,WinampSkins.VIEW);
      draw(width,height,null);
      tap(4,3);
      assertEquals(WinampSkins.INFO,d.popup);
      assertTrue(d.options()[3].contains(p.station));
      draw(width,height,null);
      tap(4,4);
      assertTrue(p.demo && d.side && !d.full);
    }
  }

  @Test public void tapClock() throws Exception {
    for(int id:new int[]{40,41}) {
      d.skins.select(id);
      loaded();
      draw(1080,2340,null);
      tap(WinampSkins.TIME,0);
      assertTrue(d.skins.remaining);
      draw(2340,1080,null);
      tap(WinampSkins.TIME,0);
      assertFalse(d.skins.remaining);
    }
  }

  @Test public void rotateAndTap() throws Exception {
    draw(1080,2340,"android-phone-portrait");
    assertEquals(7,d.layoutFrame.mode);
    assertTrue(d.phone.rows.top>100);
    int mode=d.viz;
    tap(0,3);
    assertEquals("After the Rain",d.val("name"));
    assertEquals(mode,d.viz);
    tap(19,7);
    draw(1080,2340,"android-phone-eq");
    tap(17,1);
    assertEquals(1,d.skins.eq.preset);
    tap(17,4);
    assertEquals(0,d.skins.eq.gains[0]);
    draw(2340,1080,"android-phone-eq-wide");
    tap(17,3);
    draw(1080,2340,null);
    tap(2,1);
    String station=p.stationId;
    assertEquals(d.entries.get(1)[0],station);
    draw(2340,1080,"android-phone-wide");
    assertTrue(d.phone.rows.left>300);
    assertEquals(station,p.stationId);
    assertEquals("Previous station", d.targetName(WinampSkins.PREVIOUS,0));
    tap(WinampSkins.PREVIOUS,0);
    assertEquals("sample0",p.stationId);
    draw(1080,2340,null);
    tap(WinampSkins.PREVIOUS,0);
    assertEquals(station,p.stationId);
    draw(2340,1080,null);
    tap(14,0);
    loaded();
    draw(2340,1080,"android-phone-strip");
    assertTrue(d.skins.compact && d.phone.rows.left<20);
    tap(14,0); loaded();
    draw(1080,2340,null);
    tap(19,1);
    draw(1080,2340,"android-phone-effect");
    assertTrue(d.full && d.phone.rows.isEmpty());
    tap(19,2);
    draw(1080,2340,null);
    assertFalse(d.full);
    tap(13,0);
    assertTrue(org.robolectric.shadows.ShadowDialog.getLatestDialog().isShowing());
  }

  void checkModernMenus(int index) {
    if (index<=40) return;
    for (int page=WinampSkins.FILE;page<=WinampSkins.INFO;page++) {
      boolean found=false;
      for (int i=0;i<d.targetCount;i++)
        if (d.areas[i]==WinampSkins.MENU_TARGET && d.items[i]==page) found=true;
      assertTrue("Missing menu "+page+" in skin "+index,found);
    }
  }

  @Test public void everySkinFitsBothOrientations() throws Exception {
    assertEquals(74,d.skins.names.length);
    for(int index=0;index<74;index++) {
      d.skins.select(index);
      loaded();
      assertEquals(index,d.skins.index);
      draw(360,800,null);
      checkModernMenus(index);
      assertTrue("Portrait station list "+index,d.phone.rows.height()>=44);
      draw(800,360,null);
      checkModernMenus(index);
      assertTrue("Wide station list "+index,d.phone.rows.width()>=180);
    }
  }

  @Test public void normalPlayerFixtures() throws Exception {
    p.demo=false;
    p.signed=true;
    p.radioScope="test";
    p.rows=new JSONArray();
    for (int i=0;i<54;i++) p.rows.put(new JSONArray().put("ST:"+i).put("Station number "+i).put("").put(""));
    p.stationId="ST:0"; p.station="Station number 0";
    p.track=new JSONObject().put("name","After the Rain").put("artist","Violet Skies").put("album","Nightfall");
    p.stations(p.rows,false);
    d.playing();
    for(int id:new int[]{0,5,17,26,40,41,73}) {
      d.skins.select(id);
      loaded();
      draw(720,1280,id==73?"android-phone-player":null);
      assertFalse(d.phone.rows.isEmpty());
      draw(1280,720,id==73?"android-phone-player-wide":null);
      assertFalse(d.phone.rows.isEmpty());
    }
    tap(WinampSkins.MENU_TARGET,WinampSkins.INFO);
    assertEquals(WinampSkins.INFO,d.popup);
    assertTrue(d.options()[0].contains("After the Rain"));
    draw(1280,720,"phone-track-details");
    tap(19,9);
    draw(1280,720,null);
    tap(19,4);
    assertEquals(6,d.popup);
    draw(720,1280,"android-phone-menu");
    tap(4,1);
    assertEquals(1,d.popup);
    draw(720,1280,null);
    tap(4,0);
    assertTrue(d.full);
    draw(720,1280,null);
    tap(19,2);
    p.track=null;
    p.station="";
    draw(1080,2340,"android-phone-library");
    assertTrue(d.launchGrid());
    assertEquals(54,d.entries.size());
    for(int action:new int[]{0,2,1}) {
      MotionEvent e=MotionEvent.obtain(1,3,action,300,action==0?1600:500,0);
      d.onTouchEvent(e);
      e.recycle();
    }
    draw(1080,2340,null);
    assertTrue("Swipe must expose more rows",d.start>0);
  }
  @Test public void stationPrompts() throws Exception {
    draw(1080,2340,null);
    WinampDialogChecks.verify(d);
  }
  @Test public void signInLayout() throws Exception {
    WinampAccountChecks.verify(p,true);
  }
}
