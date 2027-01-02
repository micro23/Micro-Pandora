package org.micro23.micropandora.tv32;

import android.content.res.ColorStateList;
import android.graphics.*;
import android.graphics.drawable.*;
import android.view.*;
import android.widget.*;

/** Preview account controls survive rotation without recreating the password field. */
final class WinampAccount extends LinearLayout {
  // The staging script fills these two tables from the same catalog used by Deck.
  static final String[] NAMES = { /*names*/ };
  static final int[][] COLORS = { /*colors*/ };
  final Player p;
  int index, display, lcd, list, ink, button, buttonInk, selection, selectedInk;
  final TextView title;

  WinampAccount(Player player) {
    super(player);
    p=player;
    title=new TextView(p) {
      final Paint stripe=new Paint();
      @Override protected void onDraw(Canvas c) {
        if (getLineCount()==1) {
          float edge=(getWidth()-getLayout().getLineWidth(0))/2-p.dp(10);
          stripe.setColor(lcd);
          for (int i=-2;i<=2 && edge>p.dp(14);i++) {
            float y=getHeight()/2+i*p.dp(3);
            c.drawRect(p.dp(6),y,edge,y+p.dp(1),stripe);
            c.drawRect(getWidth()-edge,y,getWidth()-p.dp(6),y+p.dp(1),stripe);
          }
        }
        super.onDraw(c);
      }
    };
    title.setTextSize(15);
    title.setTypeface(Typeface.DEFAULT_BOLD);
    title.setGravity(Gravity.CENTER);
    title.setPadding(p.dp(6),p.dp(6),p.dp(6),p.dp(6));
    title.setMinHeight(p.dp(36));
    p.root.addView(title,-1,-2);
    ScrollView scroll=p.add(p.root,new ScrollView(p),-1,0,1);
    scroll.setFillViewport(true);
    scroll.addView(this,-1,-2);
    p.state=new TextView(p);
    p.state.setGravity(Gravity.CENTER);
    p.state.setTextSize(14);
    p.state.setPadding(p.dp(8),p.dp(5),p.dp(8),p.dp(5));
    p.state.setAccessibilityLiveRegion(ACCESSIBILITY_LIVE_REGION_POLITE);
    p.root.addView(p.state,-1,-2);
    refresh();
    p.state.setText("Opening player…");
  }

  void refresh() {
    int id=p.getSharedPreferences("stage",0).getInt("winampSkin",0);
    index=id>=0 && id<COLORS.length ? id : 0;
    int[] c=COLORS[index];
    display=c[0];
    lcd=WinampSkins.readable(c[1],display);
    list=c[2];
    ink=WinampSkins.readable(c[3],list);
    button=c[4];
    buttonInk=WinampSkins.readable(c[5],button);
    selection=c[6];
    selectedInk=WinampSkins.readable(c[7],selection);
    int frame=p.dp(5);
    p.root.setBackground(frame(list,button,3));
    p.root.setPadding(frame,frame,frame,frame);
    title.setBackgroundColor(display);
    title.setTextColor(lcd);
    title.setText("WINAMP   /   "+NAMES[index]);
    p.state.setBackgroundColor(display);
    p.state.setTextColor(lcd);
    ((ScrollView)getParent()).scrollTo(0,0);
  }

  GradientDrawable frame(int fill, int border, int width) {
    GradientDrawable box=new GradientDrawable();
    box.setColor(fill);
    box.setStroke(p.dp(width),border);
    return box;
  }

  void style(TextView v, boolean focus) {
    int fg=focus ? selectedInk : buttonInk;
    int bg=focus ? selection : button;
    if (v instanceof EditText) {
      fg=lcd;
      bg=display;
      v.setMinHeight(p.dp(48));
      v.setMinimumHeight(p.dp(48));
      v.setHighlightColor((lcd & 0xffffff) | 0x44000000);
    } else if (v instanceof CheckBox) {
      ((CheckBox)v).setButtonTintList(ColorStateList.valueOf(focus ? fg : ink));
      if (!focus) { fg=ink; bg=list; }
    }
    int edge=v instanceof EditText ? TransportPalette.mix(display,lcd,.58) : list;
    GradientDrawable surface=frame(bg,focus ? fg : edge,focus ? 2 : 1);
    if (v instanceof Button && !(v instanceof CheckBox)) {
      surface=new GradientDrawable(GradientDrawable.Orientation.TOP_BOTTOM,
          new int[]{TransportPalette.mix(bg,Color.WHITE,.12),bg,bg,TransportPalette.mix(bg,Color.BLACK,.19)});
      surface.setStroke(p.dp(focus ? 2 : 1),focus ? fg : TransportPalette.mix(bg,fg,.45));
    }
    v.setBackground(new RippleDrawable(ColorStateList.valueOf((fg & 0xffffff)|0x33000000),surface,null));
    v.setTextColor(fg);
    v.setHintTextColor(fg);
    v.setPadding(p.dp(10),p.dp(5),p.dp(10),p.dp(5));
    v.setMinimumHeight(p.dp(48));
  }

  @Override protected void onMeasure(int widthSpec,int heightSpec) {
    int w=MeasureSpec.getSize(widthSpec);
    boolean split=p.mode==1 && w>=p.dp(610);
    setOrientation(split ? HORIZONTAL : VERTICAL);
    setGravity(Gravity.CENTER);
    int padding=Math.max(p.dp(12),(w-p.dp(split ? 900 : 440))/2);
    setPadding(padding,p.dp(10),padding,p.dp(10));
    for (int i=0;i<getChildCount();i++) {
      View child=getChildAt(i);
      LayoutParams params=(LayoutParams)child.getLayoutParams();
      boolean gap=child instanceof Space;
      params.width=gap ? p.dp(20) : split ? 0 : -1;
      params.height=gap ? p.dp(14) : -2;
      params.weight=split && !gap ? 1 : 0;
      if (child instanceof TextView && !(child instanceof Button)) ((TextView)child).setTextColor(ink);
    }
    super.onMeasure(widthSpec,heightSpec);
  }
}
