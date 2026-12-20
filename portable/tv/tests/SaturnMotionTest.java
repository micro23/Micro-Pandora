package org.micro23.micropandora.tv32;

public final class SaturnMotionTest {
  static void check(boolean ok,String reason) {if(!ok) throw new AssertionError(reason);}
  public static void main(String[] args) {
    SaturnMotion.SurfaceSpin fps25 = new SaturnMotion.SurfaceSpin(), fps50 = new SaturnMotion.SurfaceSpin();
    float slow = 0, fast = 0;
    for (int frame = 0; frame <= 525; frame++) slow = fps25.update(frame * 40_000_000L, true);
    for (int frame = 0; frame <= 1050; frame++) fast = fps50.update(frame * 20_000_000L, true);
    check(slow == .25f && slow == fast, "84-second rotation, independent of frame rate");
    check(fps25.update(22_000_000_000L, true) == slow, "surface stalls do not jump");
    check(fps25.update(22_040_000_000L, false) == slow, "pause/reduced motion freezes the surface");
    check(fps25.update(22_080_000_000L, false) == slow, "animation remains frozen");
    check(fps25.update(22_120_000_000L, true) == slow, "resume must not count paused time");
    check(fps25.update(22_160_000_000L, true) > slow, "resume from the same angle");
    float loop = fast;
    for (int frame = 1051; frame <= 4200; frame++) loop = fps50.update(frame * 20_000_000L, true);
    check(loop == 0, "rotation wraps at one complete turn");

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
    System.out.println("Orbit surface rotation, pause/reduced motion, and independent audio envelopes passed");
  }
}
