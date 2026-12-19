package org.micro23.micropandora.tv32;
public final class SaturnLayoutTest {
  static void test(float l,float top,float bottom,float space,boolean full){
    float r=946,c=(r+l)/2;
    SaturnLayout a=new SaturnLayout(l,r,top,bottom,c,space,full);
    if(!a.visible() || a.y-a.radius<a.top || a.y+a.radius>a.bottom)
      throw new AssertionError("planet leaves safe view: "+full+"/"+space);
    if(a.x-a.halfWidth<l || a.x+a.halfWidth>r)
      throw new AssertionError("bars leave side bounds");
    float previousBottom=bottom-3;
    float previousY=(a.top+previousBottom)*.5f+(previousBottom-a.top)*(full?.025f:.069f);
    if(Math.abs(a.y-previousY-(full?16:0))>.001f)
      throw new AssertionError("only fullscreen should move down 16 points");
    if(full && (a.bottom>(bottom>400?460:347) || a.y+a.radius*.96f>=a.bottom))
      throw new AssertionError("keep the globe clear of fullscreen text");
    // Max outer bar tip at the steepest side, including tilt and rise.
    float tip=a.y-.96f*a.ringHeight*((float)Math.hypot(.29f,SaturnLayout.MAX_TILT)+a.lift);
    if(tip<a.top-1) throw new AssertionError("bar tip clips safe view: "+full+"/"+space);
  }
  public static void main(String[] args){
    if(SaturnLayout.PER_HALF*2!=500)
      throw new AssertionError("bar count");
    if(SaturnLayout.tilt(0)<.25f || SaturnLayout.tilt(13.5f)>-.25f ||
        Math.abs(SaturnLayout.tilt(6.75f))>.0001f ||
        Math.abs(SaturnLayout.tilt(108)-SaturnLayout.tilt(0))>.0001f)
      throw new AssertionError("the ring should seesaw smoothly through both sides and wrap cleanly");
    SaturnLayout f = new SaturnLayout(14,946,22,447,480,413,true);
    if (.96f*(Math.hypot(.29,SaturnLayout.MAX_TILT)+.009+f.lift)/f.ringGutter >= 1)
      throw new AssertionError("largest audio spikes clip at the GPU viewport");

    test(14,46,467,123,false);test(280,46,467,123,false);
    test(14,46,401,63,false);test(280,46,401,63,false);
    test(14,22,447,413,true);test(14,22,334,300,true);
    System.out.println("500 bars and six safe panel, drawer, lyrics and full-screen cases");
  }
}
