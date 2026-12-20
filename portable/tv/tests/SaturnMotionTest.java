package org.micro23.micropandora.tv32;

public final class SaturnMotionTest {
  static void check(boolean ok,String reason) {if(!ok) throw new AssertionError(reason);}
  public static void main(String[] args) {
    SaturnMotion.OrbitClock fps25=new SaturnMotion.OrbitClock(), fps50=new SaturnMotion.OrbitClock();
    for (int frame=0;frame<=450;frame++) fps25.advance(frame*40_000_000L,true);
    for (int frame=0;frame<=900;frame++) fps50.advance(frame*20_000_000L,true);
    check(fps25.ringSeconds()==18 && fps25.outerTurns()==.5f && fps25.globeTurns()==.25f
          && fps25.globeTurns()==fps50.globeTurns(),"18 seconds gives half a ring turn and one quarter globe turn");
    fps25.advance(19_000_000_000L,true);
    check(fps25.ringSeconds()==18 && fps25.globeTurns()==.25f,"missed frames don't jump");
    fps25.advance(19_040_000_000L,false); fps25.advance(19_080_000_000L,false);
    check(fps25.ringSeconds()==18 && fps25.globeTurns()==.25f,"pause and Reduce Motion freeze ring and globe together");
    fps25.advance(19_120_000_000L,true);
    check(fps25.ringSeconds()==18,"resuming must not count inactive time");
    fps25.advance(19_160_000_000L,true);
    check(fps25.ringSeconds()>18 && fps25.globeTurns()>.25f,"resumes both from the same angles");
    for(int frame=901;frame<=1800;frame++) fps50.advance(frame*20_000_000L,true);
    check(fps50.outerTurns()==0 && fps50.globeTurns()==.5f,"outer ring wrap must not snap the planet");
    for(int frame=1801;frame<=5400;frame++) fps50.advance(frame*20_000_000L,true);
    check(fps50.ringSeconds()==0 && fps50.globeTurns()==.5f,"existing 108-second ring loop must not snap the planet");
    for(int frame=5401;frame<=10800;frame++) fps50.advance(frame*20_000_000L,true);
    check(fps50.ringSeconds()==0 && fps50.outerTurns()==0 && fps50.globeTurns()==0,"common cycle wraps without a jump");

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
