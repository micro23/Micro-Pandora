package org.micro23.micropandora.tv32;

public final class SaturnMotionTest {
  static void check(boolean ok,String reason) {if(!ok) throw new AssertionError(reason);}
  public static void main(String[] args) {
    SaturnMotion a=new SaturnMotion(), b=new SaturnMotion();
    float[] sound=new float[56];
    sound[3]=1; sound[21]=.32f; sound[42]=.08f;
    a.update(sound,1f,1f/60f);
    check(a.bands[3]>.1f && a.bands[3]<.2f,"no first-frame snap");
    for(int i=1;i<12;i++) a.update(sound,1f,1f/60f);
    for(int i=0;i<6;i++) b.update(sound,1f,1f/30f);
    check(Math.abs(a.bands[3]-b.bands[3])<.00001f,"frame-rate independent");
    check(a.bands[3]>.88f && a.bands[21]>.27f && a.bands[21]<.33f &&
          a.bands[42]<.08f && a.bands[18]==0f,"large, small and silent bands stay distinct");
    float before=a.bands[3];
    a.update(null,0f,1f/60f);
    check(a.bands[3]<before && a.bands[3]>.94f*before,"no first-frame drop");
    for(int i=0;i<59;i++) a.update(null,0f,1f/60f);
    check(a.bands[3]<.03f && a.beat<.03f,"decays to quiet");
    a.reset();
    check(a.bands[3]==0f && a.beat==0f,"reset after long inactivity");
    System.out.println("Orbit band contrast, smoother attack/release, and frame-rate independence passed");
  }
}
