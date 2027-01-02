package org.micro23.micropandora.tv32;

import android.app.AlertDialog;
import android.content.DialogInterface;
import android.content.res.ColorStateList;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.StateListDrawable;
import android.view.*;
import android.widget.*;

/** Theme native station prompts without replacing Android's IME, button or choice behavior. */
final class WinampDialog {
  private final WinampSkins skin;
  private final float density;
  private static final int[][] STATES = {
    {-android.R.attr.state_enabled}, {android.R.attr.state_pressed},
    {android.R.attr.state_focused}, {android.R.attr.state_selected}, {android.R.attr.state_checked}, {}
  };

  WinampDialog(WinampSkins skin) {
    this.skin = skin;
    density = skin.deck.getResources().getDisplayMetrics().density;
  }

  private int dp(int n) { return Math.round(n*density); }

  private GradientDrawable panel(int fill, int edge, int width) {
    GradientDrawable shape = new GradientDrawable();
    shape.setColor(fill);
    shape.setStroke(dp(width),edge);
    return shape;
  }

  private void styleAction(TextView view, int fill, int ink) {
    StateListDrawable bg = new StateListDrawable();
    int[] colors = new int[STATES.length];
    for (int i=0;i<STATES.length;i++) {
      boolean active = i>0 && i<STATES.length-1;
      colors[i] = i==0 ? (ink & 0xffffff) | 0x99000000 : active ? skin.selectedInk : ink;
      bg.addState(STATES[i],panel(active ? skin.selection : fill,
          active ? skin.selectedInk : skin.body, active ? 2 : 1));
    }
    view.setBackground(bg);
    ColorStateList text = new ColorStateList(STATES,colors);
    view.setTextColor(text);
    if (view instanceof CheckedTextView) ((CheckedTextView)view).setCheckMarkTintList(text);
  }

  void title(AlertDialog.Builder builder, String name) {
    TextView bar = new TextView(builder.getContext()) {
      @Override protected void onDraw(android.graphics.Canvas canvas) {
        if (getLineCount()==1) {
          float end=(getWidth()-getLayout().getLineWidth(0))/2-dp(9);
          if (end>dp(16)) {
            android.graphics.Paint stripe=new android.graphics.Paint();
            stripe.setColor(WinampSkins.readable(skin.trim,skin.display));
            for (int i=-2;i<=2;i++) {
              int y=getHeight()/2+i*dp(3);
              canvas.drawRect(dp(8),y,end,y+dp(1),stripe);
              canvas.drawRect(getWidth()-end,y,getWidth()-dp(8),y+dp(1),stripe);
            }
          }
        }
        super.onDraw(canvas);
      }
    };
    bar.setGravity(Gravity.CENTER);
    bar.setPadding(dp(10),dp(8),dp(10),dp(8));
    bar.setTextSize(16);
    bar.setTypeface(Typeface.DEFAULT_BOLD);
    bar.setTextColor(WinampSkins.readable(skin.ink,skin.display));
    bar.setBackground(panel(skin.display,skin.body,2));
    bar.setText(name);
    builder.setCustomTitle(bar);
  }

  void choices(AlertDialog.Builder builder, String[] names, int selected,
               DialogInterface.OnClickListener listener) {
    builder.setSingleChoiceItems(new ArrayAdapter<String>(builder.getContext(),
        android.R.layout.simple_list_item_single_choice,names) {
      @Override public View getView(int index, View reuse, ViewGroup parent) {
        CheckedTextView row = (CheckedTextView)super.getView(index,reuse,parent);
        styleAction(row,skin.list,skin.listInk);
        row.setSingleLine(false);
        row.setLayoutParams(new AbsListView.LayoutParams(-1,-2));
        row.setMinHeight(dp(48));
        return row;
      }
    },selected,listener);
  }

  void show(AlertDialog dialog, EditText input) {
    dialog.getWindow().setBackgroundDrawable(panel(skin.list,skin.body,3));
    dialog.show();
    TextView message = dialog.findViewById(android.R.id.message);
    if (message!=null) message.setTextColor(skin.listInk);
    if (input!=null) {
      input.setTextColor(skin.listInk);
      input.setHintTextColor(skin.listInk);
      input.setHighlightColor((skin.listInk & 0xffffff) | 0x43000000);
      input.setBackground(panel(skin.list,skin.listInk,1));
      input.setPadding(dp(10),dp(6),dp(10),dp(6));
      input.setMinHeight(dp(44));
    }
    for (int id:new int[]{AlertDialog.BUTTON_POSITIVE,AlertDialog.BUTTON_NEGATIVE,AlertDialog.BUTTON_NEUTRAL}) {
      Button button = dialog.getButton(id);
      if (button==null || button.getVisibility()!=View.VISIBLE) continue;
      styleAction(button,skin.button,skin.buttonInk);
      button.setAllCaps(false);
      button.setPadding(dp(8),dp(4),dp(8),dp(4));
      button.setMinHeight(dp(44));
    }
  }
}
