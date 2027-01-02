package org.micro23.micropandora.tv32;

import static org.junit.Assert.*;
import static org.robolectric.Shadows.shadowOf;
import android.app.AlertDialog;
import android.graphics.*;
import android.os.Looper;
import android.view.*;
import android.widget.*;
import java.io.*;
import org.robolectric.shadows.ShadowAlertDialog;

final class WinampDialogChecks {
  static EditText input(View v) {
    if (v instanceof EditText) return (EditText)v;
    if (v instanceof ViewGroup) {
      ViewGroup parent=(ViewGroup)v;
      for(int i=0;i<parent.getChildCount();i++) {
        EditText edit=input(parent.getChildAt(i));
        if(edit!=null) return edit;
      }
    }
    return null;
  }
  static AlertDialog capture(Deck d,String name) throws Exception {
    shadowOf(Looper.getMainLooper()).idle();
    AlertDialog alert=ShadowAlertDialog.getLatestAlertDialog();
    assertTrue(alert.isShowing());
    View v=alert.getWindow().getDecorView();
    int w=v.getWidth(), h=v.getHeight();
    assertTrue(w>0 && h>0);
    assertTrue(w<=d.getResources().getDisplayMetrics().widthPixels);
    Bitmap b=Bitmap.createBitmap(w,h,Bitmap.Config.ARGB_8888);
    String prefix=d.getWidth()>d.getHeight()?"tv-":"phone-";
    try(OutputStream out=new FileOutputStream(new File(System.getProperty("tv.output"),prefix+name+".png"))) {
      v.draw(new Canvas(b));
      assertTrue(b.compress(Bitmap.CompressFormat.PNG,100,out));
    } finally { b.recycle(); }
    EditText edit=input(v);
    if(edit!=null) assertEquals(d.skins.listInk,edit.getCurrentTextColor());
    return alert;
  }
  static void verify(Deck d) throws Exception {
    d.p.demo=false;
    d.p.signed=true;
    d.zone=2;
    d.sel=-2;
    d.select();
    AlertDialog find=capture(d,"find");
    EditText query=input(find.getWindow().getDecorView());
    query.setText(" ");
    query.onEditorAction(android.view.inputmethod.EditorInfo.IME_ACTION_SEARCH);
    shadowOf(Looper.getMainLooper()).idle();
    assertFalse(find.isShowing());
    assertEquals("",d.filter);
    d.activateTarget(2,-1,false);
    AlertDialog search=capture(d,"add");
    search.getButton(AlertDialog.BUTTON_POSITIVE).performClick();
    assertNotNull(input(search.getWindow().getDecorView()).getError());
    assertTrue(search.isShowing());
    search.cancel();
    d.activateTarget(12,0,false);
    AlertDialog list=capture(d,"sections");
    assertTrue(list.getListView().isItemChecked(0));
    list.cancel();
    d.editIndex=1;
    d.removeAction=false;
    d.editDialog();
    capture(d,"rename").cancel();
    d.removeAction=true;
    d.editDialog();
    AlertDialog remove=capture(d,"remove");
    assertTrue(remove.getButton(AlertDialog.BUTTON_NEGATIVE).isFocused());
    remove.cancel();
    assertFalse(d.savingStation);
    d.results=true;
    d.confirmStation(new String[]{"SF:test","Test station"});
    capture(d,"confirm").cancel();
    d.results=false;
    d.skins.select(0);
    d.filterSavedStations();
    capture(d,"classic-find").cancel();
  }
}
