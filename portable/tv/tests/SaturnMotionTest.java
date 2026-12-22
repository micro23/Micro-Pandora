package org.micro23.micropandora.tv32;

public final class SaturnMotionTest {
  static void check(boolean ok,String reason) {if(!ok) throw new AssertionError(reason);}
  static float seconds(SaturnMotion.OrbitClock c) {
    return SaturnMotion.OrbitClock.ringSeconds(c.elapsedNanos());
  }
  static float outer(SaturnMotion.OrbitClock c) {
    return SaturnMotion.OrbitClock.outerTurns(c.elapsedNanos());
  }
  static float globe(SaturnMotion.OrbitClock c) {
    return SaturnMotion.OrbitClock.globeTurns(c.elapsedNanos());
  }
  public static void main(String[] args) {
    SaturnMotion.OrbitClock fps25=new SaturnMotion.OrbitClock(), fps50=new SaturnMotion.OrbitClock();
    for (int frame=0;frame<=450;frame++) fps25.advance(frame*40_000_000L,true);
    for (int frame=0;frame<=900;frame++) fps50.advance(frame*20_000_000L,true);
    check(seconds(fps25)==18 && outer(fps25)==.5f && globe(fps25)==.25f
          && globe(fps25)==globe(fps50),"18 seconds gives half a ring turn and one quarter globe turn");
    fps25.advance(19_000_000_000L,true);
    check(seconds(fps25)==19 && globe(fps25)>.25f,"missed foreground frames still advance the orbit");
    fps25.advance(19_040_000_000L,false);
    long atPause=fps25.elapsedNanos();
    check(atPause==19_040_000_000L,"pause keeps play time up to the observed transition");
    fps25.advance(99_080_000_000L,false);
    check(fps25.elapsedNanos()==atPause,"pause or hiding the visualizer freezes ring and globe together");
    fps25.advance(99_120_000_000L,true);
    check(fps25.elapsedNanos()==atPause,"resuming does not count inactive time");
    fps25.advance(99_160_000_000L,true);
    check(fps25.elapsedNanos()==atPause+40_000_000L,"resumes from exactly the held angle");

    SaturnMotion.OrbitClock slow=new SaturnMotion.OrbitClock(), jitter=new SaturnMotion.OrbitClock();
    // Counterfactual: the previous renderer clock stalls completely if every
    // consecutive swap is over 500ms. 600ms averages comfortably below 2 FPS.
    for (int frame=0;frame<=120;frame++) slow.advance(frame*600_000_000L,true);
    check(seconds(slow)==72f && outer(slow)==0f && globe(slow)==0f,"slow visible swaps do not strand either ring or globe");
    long stamp=0;
    for (long delay:new long[]{0,16_000_000L,1_214_000_000L,24_000_000L,750_000_000L,15_996_000_000L}) {
      stamp+=delay; jitter.advance(stamp,true);
    }
    check(seconds(jitter)==18f && outer(jitter)==.5f && globe(jitter)==.25f,
          "regular and bursty presentation share the same 2:1 wall-clock phase");
    for(int frame=901;frame<=1800;frame++) fps50.advance(frame*20_000_000L,true);
    check(outer(fps50)==0 && globe(fps50)==.5f,"outer ring wrap must not snap the planet");
    for(int frame=1801;frame<=5400;frame++) fps50.advance(frame*20_000_000L,true);
    check(seconds(fps50)==0 && globe(fps50)==.5f,"existing 108-second ring loop must not snap the planet");
    for(int frame=5401;frame<=10800;frame++) fps50.advance(frame*20_000_000L,true);
    check(seconds(fps50)==0 && outer(fps50)==0 && globe(fps50)==0,"common cycle wraps without a jump");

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
    System.out.println("Orbit pacing at 1.67–50 FPS, explicit pauses, 2:1 phase, and independent audio envelopes passed");
  }
}
