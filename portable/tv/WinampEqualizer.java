package org.micro23.micropandora.tv32;

import static android.view.KeyEvent.*;
import static java.lang.Math.*;

import android.media.audiofx.AudioEffect;
import android.media.audiofx.Equalizer;

/** Optional native effect for the current Winamp player, never the output mix. */
final class WinampEqualizer {
  // peiris/winamp Audio.swift and Commands.swift, MIT (winamp/LICENSE.txt).
  static final int[] HZ = {70,180,320,600,1000,3000,6000,12000,14000,16000};
  static final String[] LABELS = {"Preamp","70","180","320","600","1k","3k","6k","12k","14k","16k"};
  static final String[] NAMES = {"Flat","Rock","Pop","Classical","Dance","Live","Bass"};
  static final int[][] PRESETS = {
      new int[11], {-3,5,3,-3,-5,-2,3,6,7,7,7}, {-2,-1,3,5,6,4,0,-2,-2,-1,-1},
      {0,0,0,0,0,0,0,-4,-4,-4,-6}, {-3,6,5,2,0,0,-4,-5,-5,0,0},
      {-2,-3,0,2,3,4,4,2,2,2,2}, {-4,6,6,5,2,0,0,0,0,0,0}
  };
  final WinampSkins skin;
  final Deck deck;
  final int[] gains = new int[11];
  int preset, cursor;
  boolean enabled, unavailable;
  private Equalizer effect;
  private int session, bands;
  private double[] centers;

  WinampEqualizer(WinampSkins owner) {
    skin = owner;
    deck = owner.deck;
  }

  // Log frequency interpolation, with the preamp folded into each band.
  static short level(int[] gains, double hz, short low, short high) {
    int i = 0;
    while (i < HZ.length-1 && hz > HZ[i+1]) i++;
    double db = gains[0] + gains[i+1];
    if (i < HZ.length-1 && hz > HZ[i]) {
      double f = log(hz/HZ[i]) / log((double)HZ[i+1]/HZ[i]);
      db += f * (gains[i+2]-gains[i+1]);
    }
    return (short)max(low,min(high,round(100*db)));
  }

  // Downsample in log-frequency space. Sampling only at the hardware centers
  // skips entire sliders on five-band devices, especially 12 kHz and 16 kHz.
  // Use the closest hardware band for each source control, interpolating only
  // for hardware bands that lie between controls and have no samples.
  static short mappedLevel(int[] gains, double[] centers, int band, short low, short high) {
    double hz = centers[band];
    double left = band == 0 ? 0 : sqrt(centers[band-1]*hz);
    double right = band+1 == centers.length ? Double.POSITIVE_INFINITY : sqrt(centers[band+1]*hz);
    int sum = 0, count = 0;
    for (int i=0; i<HZ.length; i++) {
      if (HZ[i] >= left && HZ[i] < right) {
        sum += gains[i+1];
        count++;
      }
    }
    if (count == 0) return level(gains,hz,low,high);
    long value = 100L*gains[0] + round(100.0*sum/count);
    return (short)max(low,min(high,value));
  }

  void release() {
    Equalizer old = effect;
    effect = null;
    session = bands = 0;
    centers = null;
    if (old == null) return;
    try { if (old.hasControl()) old.setEnabled(false); } catch (RuntimeException ignored) {}
    try { old.release(); } catch (RuntimeException ignored) {}
  }

  private void failed() {
    release();
    unavailable = true;
    enabled = false;
    deck.invalidate();
  }

  void apply() {
    Player p = deck.p;
    if (!enabled || deck.skins != skin || p.deck != deck || !deck.classic()
        || !p.ready || p.player == null || p.closed) {
      release();
      return;
    }
    try {
      int id = p.player.getAudioSessionId();
      if (id <= 0) { failed(); return; }
      if (effect == null || id != session) {
        release();
        effect = new Equalizer(0,id);
        session = id;
        effect.setControlStatusListener((source,control) -> {
          if (!control) deck.post(() -> { if (source == effect) failed(); });
        });
        bands = effect.getNumberOfBands();
      }
      if (!effect.hasControl() || bands < 1 || bands > 128) { failed(); return; }
      short[] range = effect.getBandLevelRange();
      if (range.length != 2 || range[0] >= range[1]) { failed(); return; }
      if (centers == null) {
        centers = new double[bands];
        for (short i=0; i<bands; i++) {
          centers[i] = effect.getCenterFreq(i)/1000.0;
          if (centers[i] <= 0 || (i > 0 && centers[i] <= centers[i-1])) { failed(); return; }
        }
      }
      for (short i=0; i<bands; i++)
        effect.setBandLevel(i,mappedLevel(gains,centers,i,range[0],range[1]));
      if (effect.setEnabled(true) != AudioEffect.SUCCESS) failed();
    } catch (RuntimeException | LinkageError notSupported) {
      failed();
    }
  }

  void open() {
    cursor = 0;
    deck.menu(7);
  }

  String name(int item) {
    if (item == 0) return enabled ? "On" : "Off";
    if (item == 1) return preset < 0 ? "Custom" : NAMES[preset];
    if (item == 2) return "Reset";
    if (item == 3) return "Done";
    int i = item-4;
    return (i == 0 ? "Preamp" : HZ[i-1] + " Hz") + "   " + gains[i] + " dB";
  }

  void adjust(int item,int delta) {
    cursor = item;
    if (item == 0) {
      enabled = !enabled;
      unavailable = false;
    } else if (item == 1 || item == 2) {
      preset = item == 2 ? 0 : (preset+NAMES.length+(delta < 0 ? -1 : 1)) % NAMES.length;
      System.arraycopy(PRESETS[preset],0,gains,0,gains.length);
    } else if (item == 3) {
      deck.menu(0);
      return;
    } else {
      int i = item-4;
      gains[i] = delta == 0 ? 0 : max(-12,min(12,gains[i]+delta));
      preset = -1;
    }
    apply();
    deck.invalidate();
  }

  boolean key(int k,int repeat) {
    switch (k) {
      case KEYCODE_BACK: case KEYCODE_MENU: deck.menu(0); break;
      case KEYCODE_DPAD_LEFT: cursor = (cursor+14)%15; break;
      case KEYCODE_DPAD_RIGHT: cursor = (cursor+1)%15; break;
      case KEYCODE_DPAD_UP: case KEYCODE_DPAD_DOWN:
        if (cursor >= 4 || cursor == 1) adjust(cursor,k==KEYCODE_DPAD_UP ? 1 : -1);
        else if (k == KEYCODE_DPAD_DOWN) cursor = 4;
        break;
      case KEYCODE_ENTER: case KEYCODE_DPAD_CENTER:
        if (repeat == 0) adjust(cursor,0);
        break;
      default: return false;
    }
    deck.invalidate();
    return true;
  }

  String status() {
    if (unavailable) return "Equalizer unavailable on this output";
    if (deck.p.player == null || !deck.p.ready) return "No audio session   •   Preview controls only";
    if (effect != null) return "On   •   " + bands + " device bands";
    return "Bypassed";
  }

  void draw() {
    Deck d = deck;
    d.c.drawColor(0xff08080c);
    skin.window(skin.playlist,32,22,896,496);
    d.round(44,34,872,472,0,skin.list);
    d.bevel(51,41,858,48,skin.display);
    int lcd = WinampSkins.readable(skin.ink,skin.display);
    d.text("EQUALIZER",70,65,19,lcd,222,false,true,false);
    d.center(skin.names[skin.index],480,65,17,lcd,290);
    d.text(status(),626,65,13,lcd,264,false,false,false);
    for (int i=0; i<4; i++) {
      int x = 62 + i*211;
      boolean active = cursor == i;
      d.target(17,i,x,99,201,43);
      d.bevel(x,99,201,43,active ? skin.selection : skin.button);
      d.center((i==0 ? "EQ   " : i==1 ? "Preset   " : "")+name(i), x+100,120,16,
          active ? skin.selectedInk : skin.buttonInk,188);
      if (active) d.outline(x-1,98,203,45,0,true);
    }
    for (int i=0; i<11; i++) {
      int x = 97 + i*76 + (i>0 ? 12 : 0);
      boolean selected = cursor == i+4;
      int fg = selected ? skin.selectedInk : skin.listInk;
      if (selected) d.round(x-34,154,68,276,0,skin.selection);
      d.center(LABELS[i],x,174,14,fg,65);
      d.bevel(x-9,194,18,181,skin.display);
      for (int j=-4; j<=4; j++) {
        int width = j==0 ? 14 : 7;
        d.round(x-13-width,284+j*21,width,1,0,fg);
        d.round(x+13,284+j*21,width,1,0,fg);
      }
      int y = 284-gains[i]*7;
      d.round(x-3,min(284,y),6,abs(284-y)+1,0,lcd);
      d.bevel(x-22,y-10,44,20,skin.button);
      d.round(x-16,y-1,32,2,0,skin.buttonInk);
      d.center((gains[i]>0?"+":"")+gains[i],x,407,17,fg,60);
      d.target(17,i+4,x-34,154,68,276);
    }
    d.center(name(cursor),480,448,15,skin.listInk,810);
    d.center("Left / Right   Select      •      Up / Down   Adjust      •      OK   Choose or zero band      •      Back   Close",
        480,482,14,skin.listInk,836);
  }
}
