package org.micro23.micropandora.tv32;

/** Logical 960x540 scene. Lyrics, track metadata and controls own their space. */
final class SaturnLayout {
  static final int PER_HALF = 68 + 65 + 61 + 56;
  final float x,y,halfWidth,ringHeight,radius,lift,top,bottom;
  final float ringGutter;
  static final float FULLSCREEN_DROP=16f;
  static final float MAX_TILT=.261f, SEESAW_SECONDS=27f;
  static float tilt(float seconds) {
    return (float)(MAX_TILT*Math.cos(seconds*2*Math.PI/SEESAW_SECONDS));
  }

  SaturnLayout(float left,float right,float top,float bottom,float center,float space,boolean full) {
    this.top=full?top+12:Math.max(top,bottom-space*1.15f);
    float stageBottom=bottom-3;
    // Nudge the whole effect down, leaving the renderer's size unchanged.
    // The lower clip follows the effect but still ends above track text/lyrics.
    this.bottom=stageBottom+(full?FULLSCREEN_DROP:0);
    float height=Math.max(1,stageBottom-this.top);
    x=center;
    y=(this.top+stageBottom)*.5f+height*(full?.025f:.069f)+(full?FULLSCREEN_DROP:0);
    float available=Math.max(1,Math.min(center-left,right-center));
    halfWidth=Math.max(1,Math.min(available-(full?26:10),height*(full?1.27f:1.82f)));
    radius=Math.min(halfWidth*(full?.487f:.503f),height*(full?.455f:.402f));
    ringHeight=Math.min(halfWidth*.60f,height*(full?.465f:.57f));
    lift=full?.78f:.62f;
    ringGutter=full?1.16f:1f;
  }

  boolean visible() {return halfWidth>=24 && radius>=9;}
}
