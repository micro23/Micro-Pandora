package org.micro23.micropandora.tv32;

import static org.junit.Assert.*;
import android.graphics.*;
import android.text.InputType;
import android.view.*;
import android.view.inputmethod.EditorInfo;
import android.widget.*;
import java.io.*;

final class WinampAccountChecks {
  static Button button(View v,String label) {
    if (v instanceof Button && label.contentEquals(((Button)v).getText())) return (Button)v;
    if (v instanceof ViewGroup) {
      ViewGroup parent=(ViewGroup)v;
      for(int i=0;i<parent.getChildCount();i++) {
        Button b=button(parent.getChildAt(i),label);
        if(b!=null) return b;
      }
    }
    return null;
  }

  static void draw(Player p,int w,int h,String name) throws Exception {
    p.stack.measure(View.MeasureSpec.makeMeasureSpec(w,View.MeasureSpec.EXACTLY),
                    View.MeasureSpec.makeMeasureSpec(h,View.MeasureSpec.EXACTLY));
    p.stack.layout(0,0,w,h);
    assertTrue(p.email.getWidth()>=Math.min(w-p.dp(40),p.dp(244)));
    assertTrue(p.email.getHeight()>=p.dp(48));
    for(String label:new String[]{"Keep me signed in","Sign in with Pandora","Check connection","Music sources","Winamp demo"}) {
      Button b=button(p.body,label);
      assertNotNull(label,b);
      assertTrue(label,b.getHeight()>=p.dp(48));
      Rect r=new Rect(0,0,b.getWidth(),b.getHeight());
      p.body.offsetDescendantRectToMyCoords(b,r);
      assertTrue(label+r,r.left>=0 && r.right<=p.body.getWidth() && r.top>=0 && r.bottom<=p.body.getHeight());
    }
    if (name==null) return;
    assertEquals(0,p.password.length());
    assertEquals(0,p.email.length());
    Bitmap b=Bitmap.createBitmap(w,h,Bitmap.Config.ARGB_8888);
    try(OutputStream out=new FileOutputStream(new File(System.getProperty("tv.output"),name+".png"))) {
      p.stack.draw(new Canvas(b));
      assertTrue(b.compress(Bitmap.CompressFormat.PNG,100,out));
    } finally { b.recycle(); }
  }

  static void verify(Player p,boolean phone) throws Exception {
    p.demo=false;
    p.login();
    assertNull(p.deck);
    assertEquals(26,p.account.index);
    assertTrue((p.getWindow().getAttributes().flags & WindowManager.LayoutParams.FLAG_SECURE)!=0);
    assertFalse(p.email.isSaveEnabled());
    assertFalse(p.password.isSaveEnabled());
    assertEquals(InputType.TYPE_TEXT_VARIATION_PASSWORD, p.password.getInputType()&InputType.TYPE_MASK_VARIATION);
    assertEquals(EditorInfo.IME_ACTION_NEXT,p.email.getImeOptions()&EditorInfo.IME_MASK_ACTION);
    assertTrue(((CheckBox)button(p.body,"Keep me signed in")).isChecked());
    assertEquals(74,WinampAccount.NAMES.length);
    assertNull(button(p.body,"App updates"));
    EditText email=p.email, password=p.password;
    if (phone) {
      draw(p,1080,2340,"android-account-portrait");
      assertEquals(LinearLayout.VERTICAL,p.body.getOrientation());
      draw(p,2340,1080,"android-account-wide");
      assertEquals(LinearLayout.HORIZONTAL,p.body.getOrientation());
      draw(p,960,1440,null);
      WindowInsets keyboard=new WindowInsets.Builder()
          .setInsets(WindowInsets.Type.ime(),Insets.of(0,0,0,420))
          .setInsets(WindowInsets.Type.systemBars(),Insets.of(30,45,20,20)).build();
      p.stack.dispatchApplyWindowInsets(keyboard);
      assertEquals(420,p.stack.getPaddingBottom());
      assertEquals(30,p.stack.getPaddingLeft());
      draw(p,2340,1080,null);
      p.stack.dispatchApplyWindowInsets(new WindowInsets.Builder().build());
      assertEquals(0,p.stack.getPaddingBottom());
      draw(p,1080,700,null);
      assertTrue(((ScrollView)p.body.getParent()).canScrollVertically(1));
      assertSame(email,p.email);
      assertSame(password,p.password);
    } else draw(p,1920,1080,"tv-account");
    button(p.body,"Sign in with Pandora").performClick();
    assertEquals("Enter your email and password.",p.state.getText().toString());
    assertFalse(p.savingUserData());
    for (int i=0;i<74;i++) {
      p.getSharedPreferences("stage",0).edit().putInt("winampSkin",i).apply();
      p.account.refresh();
      assertEquals(i,p.account.index);
      assertTrue(TransportPalette.contrast(p.account.ink,p.account.list)>=4.49);
      assertTrue(TransportPalette.contrast(p.account.lcd,p.account.display)>=4.49);
      assertTrue(TransportPalette.contrast(p.account.button,p.account.buttonInk)>=4.49);
      assertTrue(TransportPalette.contrast(p.account.selection,p.account.selectedInk)>=4.49);
    }
    p.getSharedPreferences("stage",0).edit().putInt("winampSkin",0).apply();
    p.login();
    assertEquals(p.account.lcd,p.email.getCurrentTextColor());
    draw(p,phone?1080:1920,phone?2340:1080,phone?"android-account-classic":"tv-account-classic");
  }
}
