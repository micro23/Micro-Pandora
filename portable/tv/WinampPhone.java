package org.micro23.micropandora.tv32;

import android.graphics.RectF;
import static java.lang.Math.*;

/** Share one transform between painting, taps and TalkBack. */
final class WinampPhone {
  final Deck d;
  final RectF rows = new RectF();
  float scale = 1, scaleY = 1, dx, dy, width, height;
  boolean adaptive;
  static final int COMMAND = 19;
  static final String[] LABELS = {"Skins", "Visualize", "Player", "Playlist", "Menu", "Windowshade", "Effects", "Equalizer", "Sign in","Close","Volume","Show stations"};

  WinampPhone(Deck deck) { d = deck; }

  void begin() {
    float w = d.getWidth(), h = d.getHeight();
    rows.setEmpty();
    if (!d.p.phoneLayout || !d.classic()) {
      adaptive = false;
      dx = dy = 0;
      scale = w/960f;
      scaleY = h/540f;
      d.c.scale(scale,scaleY);
      return;
    }
    adaptive = d.classic() && d.popup != 5 && d.popup != 3 && d.skins != null;
    scale = adaptive ? min(w,h)/384f : min(w/960f,h/540f);
    if (scale <= 0) scale = 1;
    width = adaptive ? w/scale : 960;
    height = adaptive ? h/scale : 540;
    dx = (w-width*scale)/2;
    dy = (h-height*scale)/2;
    scaleY = scale;
    d.c.translate(dx,dy);
    d.c.scale(scale,scale);
  }

  void command(int item) {
    switch (item) {
      case 0: d.skins.picker(); break;
      case 1:
        if (d.p.track != null) {
          if (d.viz == 7) d.setMode(0);
          d.full = true;
        }
        break;
      case 2: d.full = false; break;
      case 3: d.side = !d.side; break;
      case 4: d.menu(d.p.track == null ? 2 : 6); break;
      case 5: d.skins.toggleShade(); break;
      case 6:
        if (d.skins.sampleLibrary()) d.setMode((d.selected()+1)%9);
        else d.menu(1);
        break;
      case 7: d.skins.eq.open(); break;
      case 9: d.menu(0); break;
      case 11: d.sectionPicker(); break;
      case 10: d.menu(WinampSkins.PANEL); break;
      case 8:
        if (d.skins.sampleLibrary()) d.p.dispatchKeyEvent(new android.view.KeyEvent(
            android.view.KeyEvent.ACTION_DOWN, android.view.KeyEvent.KEYCODE_BACK));
        break;
    }
    d.invalidate();
  }

  private void button(int area,int item,String label,float x,float y,float w) {
    WinampSkins s=d.skins;
    d.target(area,item,x,y,w,42);
    d.bevel(x+1,y+2,w-2,38,s.button);
    d.text(label,x+w/2,y+21,13,s.buttonInk,w-9,true,true,false);
  }

  private void sheet() {
    WinampSkins s=d.skins;
    d.c.drawColor(s.display);
    d.layoutFrame=new Field.Frame();
    d.layoutFrame.mode=7;
    s.window(s.playlist,2,2,width-4,height-4);
    d.round(8,8,width-16,height-16,0,s.list);
    if (d.popup==7) {
      equalizer();
      return;
    }
    String title=WinampSkins.isMenu(d.popup) ? WinampSkins.menuTitle(d.popup).toUpperCase(java.util.Locale.ROOT)
        : d.popup==1 ? "VISUALIZER" : d.popup==2 ? "SETTINGS"
        : d.popup==4 ? "SIGN OUT?" : d.popup==WinampSkins.PANEL ? s.volumeLabel() : "WINAMP";
    d.text(title,23,33,17,s.listInk,width-120,false,true,false);
    button(COMMAND,9,"CLOSE",width-96,12,82);
    String[] options=d.options();
    int columns=height<535 && options.length>6 ? 2:1;
    int per=(options.length+columns-1)/columns;
    float step=min(58,(height-78)/per), w=(width-28)/columns;
    for(int i=0;i<options.length;i++) {
      float x=14+(i/per)*w, y=63+(i%per)*step;
      String label=options[i];
      int area=4, item=i;
      if (d.popup==6 && i==options.length-2) {
        label=s.volumeLabel(); area=COMMAND; item=10;
      } else if (d.popup==1 && i==d.selected()) label="✓  "+label;
      else if (d.popup==2) {
        if (i==0) label+="   ·   Winamp View";
        if (i==1 && !d.p.liveRadio()) label+=d.lyrics ? "   ·   On" : "   ·   Off";
        if (i==4) label+=d.autoHideStations ? "   ·   On" : "   ·   Off";
      }
      d.target(area,item,x,y,w,step);
      d.bevel(x+1,y+1,w-2,step-2,s.button);
      d.text(label,x+16,y+step/2,16,s.buttonInk,w-32,false,false,false);
    }
  }

  // Horizontal faders keep all eleven bands usable when the phone is upright.
  float railLeft, railRight;
  private void equalizer() {
    WinampSkins s=d.skins;
    WinampEqualizer eq=s.eq;
    d.text("EQUALIZER",20,30,16,s.listInk,width-137,false,true,false);
    button(17,3,"DONE",width-105,10,90);
    float w=(width-28)/3;
    for(int i=0;i<3;i++) button(17,i,(i==0 ? "EQ  " : "")+eq.name(i),14+i*w,55,w);
    boolean split=height<550 && width>520;
    int per=split ? 6 : 11;
    float cw=(width-24)/(split?2:1), rh=(height-115)/per;
    railLeft=68;
    railRight=cw-railLeft;
    for(int i=0;i<11;i++) {
      float x=12+(i/per)*cw, y=103+(i%per)*rh;
      float cy=y+rh/2;
      d.target(17,i+4,x,y,cw,rh);
      d.center(WinampEqualizer.LABELS[i],x+34,cy,13,s.listInk,64);
      d.bevel(x+railLeft,cy-4,railRight-railLeft,8,s.display);
      float pos=x+railLeft+(railRight-railLeft)*(eq.gains[i]+12)/24f;
      d.bevel(pos-8,cy-11,16,22,s.button);
      d.center((eq.gains[i]>0?"+":"")+eq.gains[i],x+cw-22,cy,14,s.listInk,40);
    }
  }

  void adjust(int item,float x) {
    for(int n=0;n<d.targetCount;n++) if(d.areas[n]==17 && d.items[n]==item) {
      float local=x-d.targets[n].left;
      int gain=max(-12,min(12,round((local-railLeft)*24/(railRight-railLeft))-12));
      int change=gain-d.skins.eq.gains[item-4];
      if(change!=0) d.skins.eq.adjust(item,change);
      return;
    }
  }

  private boolean has(int area,int item) {
    for(int n=0;n<d.targetCount;n++)
      if (d.areas[n]==area && d.items[n]==item) return true;
    return false;
  }

  void draw(boolean library) {
    WinampSkins s=d.skins;
    if (d.popup!=0) { sheet(); return; }
    if (library) d.full=false;
    if (d.full) {
      d.stage(8);
      return;
    }
    if (d.layoutFrame == null || d.layoutFrame.mode != 7) {
      d.layoutFrame = new Field.Frame();
      d.layoutFrame.mode = 7;
    }
    d.c.drawColor(s.display);
    boolean list=library || d.side;
    boolean split=list && !library && width>=height*1.32f && !s.compact;
    float panel=split ? max(218,min(width*.34f,315)) : width;
    float span=split ? width-panel : width;
    float bottom=height-46;
    if (!library && d.lyrics && !d.p.liveRadio() && d.p.lrc.length()>0) {
      float reserve=d.lyricStrip.prepare(d,span-8);
      if (reserve>0) {
        d.lyricStrip.draw(d,d.layoutFrame,span/2,bottom,s.listInk,s.listInk);
        bottom-=reserve;
      }
    }
    if (!library) {
      float h=min(span/max(.1f,s.aspect),list && !split ? bottom*.61f : bottom);
      float top=split || !list ? (bottom-h)/2 : 0;
      if (!s.draw(span/2,top+h/2,span-4,max(1,h-4)))
        d.center(s.names[s.index],span/2,top+h/2,16,WinampSkins.readable(s.ink,s.display),span-16);
      if (list) playlist(split ? span : 0,split ? 0 : h,panel,split ? height : bottom-h);
    } else playlist(0,0,width,bottom);
    bottom=height-46;
    if (library) {
      float w=span/5;
      button(2,-2,"FIND",0,bottom,w);
      button(2,-1,d.results ? "BACK" : "ADD",w,bottom,w);
      button(COMMAND,11,"LIST",2*w,bottom,w);
      button(COMMAND,0,"SKINS",3*w,bottom,w);
      button(COMMAND,4,"SETTINGS",4*w,bottom,w);
    } else if (!d.skins.sampleLibrary() && list) {
      float w=span/4;
      button(2,-2,"FIND",0,bottom,w);
      button(2,-1,d.results ? "BACK" : "ADD",w,bottom,w);
      button(12,0,"LIST",2*w,bottom,w);
      button(COMMAND,4,"MENU",3*w,bottom,w);
    } else {
      // Only supply shortcuts the skin itself does not already expose.
      boolean skins=!has(13,0), shade=!has(14,0), eq=!has(16,0);
      boolean vis=!has(1,1), pl=!has(1,0);
      int count=1+(skins?1:0)+(shade?1:0)+(eq?1:0)+(vis?1:0)+(pl?1:0);
      float w=span/count;
      int i=0;
      if (skins) button(COMMAND,0,"SKINS",i++*w,bottom,w);
      if (shade) button(COMMAND,5,s.compact?"RESTORE":"SHADE",i++*w,bottom,w);
      if (eq) button(COMMAND,7,"EQ",i++*w,bottom,w);
      if (vis) button(COMMAND,1,"VIS",i++*w,bottom,w);
      if (pl) button(COMMAND,3,list?"HIDE PL":"SHOW PL",i++*w,bottom,w);
      button(COMMAND,d.skins.sampleLibrary()?8:4,d.skins.sampleLibrary()?"SIGN IN":"MENU",i*w,bottom,w);
    }
  }

  private void playlist(float x,float y,float w,float h) {
    WinampSkins s=d.skins;
    int count=d.entries.size();
    s.window(s.playlist,x+2,y+2,w-4,h-4);
    d.round(x+7,y+7,w-14,h-14,0,s.list);
    d.round(x+7,y+7,w-14,31,0,s.display);
    float stripe=(w-166)/2;
    d.stripes(x+12,y+16,stripe);
    d.stripes(x+w-12-stripe,y+16,stripe);
    d.text("PLAYLIST EDITOR",x+w/2,y+22,14,WinampSkins.readable(s.ink,s.display),140,true,true,false);
    float top=y+40, end=y+h-9;
    rows.set(x+8,top,x+w-8,end);
    int visible=max(1,min(24,(int)((end-top)/44)));
    d.playlistRows=visible;
    d.start=max(0,min(count-visible,d.sel-visible/2));
    float rh=(end-top)/visible;
    for (int i=d.start; i<min(count,d.start+visible); ++i) {
      String[] row=d.entries.get(i);
      boolean current=row[0].equals(d.p.stationId);
      boolean selected=d.sel==i;
      float line=top+(i-d.start)*rh;
      int ink=selected ? s.selectedInk:s.listInk;
      if (selected) d.round(x+9,line,w-22,rh,0,s.selection);
      d.target(2,i,x+9,line,w-22,rh);
      d.center(current ? (d.running ? "▶" : "Ⅱ") : Integer.toString(i+1)+".",x+29,line+rh/2,13,ink,37);
      d.text(row[1],x+51,line+rh/2,15,ink,w-71,false,current,false);
    }
    if (count==0) d.center(d.emptyLabel(),x+w/2,(top+end)/2,14,s.listInk,w-30);
    if (count>visible) {
      float size=max(16,(end-top)*visible/count);
      d.round(x+w-12,top+(end-top-size)*d.start/(count-visible),4,size,0,s.listInk);
    }
  }

  // Field retains its 960 x 540 viewport. The overlay and Canvas fallback
  // use the phone's logical coordinates and reserve the same bottom strip.
  void expanded(Field.Frame a) {
    float h=height-48;
    a.left=0; a.top=0; a.right=960; a.center=480;
    a.bottom=540*h/height; a.space=a.bottom; a.safe=0;
    if (a.mode==3) d.flight.draw(d.c,d.birds,d.originalCover ? null:d.horizon,0,0,width,h,d.env,d.visualColors,false);
    else if (a.mode!=7 && d.field.graphics.fallback(a.mode))
      Deck.canvasSpectrum(d.c,d.brush,d.levels,d.visualColors,d.ink,8,h*.16f,width-16,h*.72f);
    d.round(0,h,width,48,0,d.skins.display);
    d.target(COMMAND,2,0,0,width,h);
    button(COMMAND,2,"PLAYER",4,h+2,90);
    d.center(d.val("name"),width/2-14,h+23,15,WinampSkins.readable(d.skins.ink,d.skins.display),width-238);
    button(COMMAND,6,d.visualizerName(),width-122,h+2,118);
  }
}
