package org.micro23.micropandora.tv32;

final class OrbitComparisonTest {
  public static void main(String[] args) {
    require(OrbitComparison.variant(9,false)==0 && OrbitComparison.variant(10,false)==0,
        "production flags suppress QA menu choices");
    require(OrbitComparison.mode(9,true)==2 && OrbitComparison.mode(10,true)==2,
        "both QA choices retain the same underlying Orbit mode and saved ID");
    require(OrbitComparison.choice(1,2,false)==9 && OrbitComparison.choice(2,2,false)==10,
        "visible choices select individual shaders without aliasing");
    require(OrbitComparison.choice(2,2,true)==Shuffle.RANDOM_SELECTION
        && OrbitComparison.choice(2,5,false)==5,
        "QA label must not leak into Random or other visualizers");
    require(!OrbitComparison.immediate(11,false) && !OrbitComparison.immediate(12,false),
        "regular build cannot enable the presentation probe");
    require(OrbitComparison.immediate(11,true) && OrbitComparison.immediate(12,true)
        && !OrbitComparison.immediate(2,true) && !OrbitComparison.immediate(5,true),
        "only explicit QA choices enable immediate swap");
    require(OrbitComparison.mode(11,true)==2 && OrbitComparison.mode(12,true)==5
        && OrbitComparison.choice(0,2,false,true)==11
        && OrbitComparison.choice(0,5,false,true)==12,
        "QA toggle uses exact Orbit and Nebula renderers");
    require(OrbitComparison.choice(0,5,true,true)==Shuffle.RANDOM_SELECTION,
        "immediate variants cannot leak into shuffle");
    require(!OrbitComparison.surface(13,false) && !OrbitComparison.surface(14,false)
        && !OrbitComparison.surface(11,true), "direct SurfaceView is QA-only and independent of swap mode");
    require(OrbitComparison.surface(13,true) && OrbitComparison.surface(14,true)
        && OrbitComparison.mode(13,true)==2 && OrbitComparison.mode(14,true)==5
        && OrbitComparison.choice(0,2,false,false,true)==13
        && OrbitComparison.choice(0,5,false,false,true)==14,
        "direct presentation options keep normal render modes");
    require(OrbitComparison.choice(0,5,true,false,true)==Shuffle.RANDOM_SELECTION,
        "direct presentation cannot leak into shuffle");
    Shuffle shuffle = new Shuffle();
    require(shuffle.choose(Shuffle.RANDOM_SELECTION)<7,"random defaults remain normal");
    for (int i=0;i<100;i++) {
      shuffle.advance();
      require(shuffle.tick(0,false)<7,"no QA choice in Shuffle");
    }
    VisualizerFrameState control=new VisualizerFrameState(), clipped=new VisualizerFrameState();
    control.mode=2;
    clipped.mode=2; clipped.orbitVariant=1;
    require(clipped.needsRedraw(control),"paused variant changes redraw without resuming playback");

    int[] old = {0,1,2,0,2,3};
    for (int i=0;i<18;i++) require(OrbitComparison.RING_INDICES[i]==4*(i/6)+old[i%6],
        "ring experiment must draw the exact same six triangles in the same order");
    float[] verts=OrbitComparison.clipFan();
    require(verts.length==36 && verts[0]==0 && verts[1]==0
        && verts[2]==verts[34] && verts[3]==verts[35],"properly closed 16-sided fan");
    double min=Double.POSITIVE_INFINITY;
    for(int i=2;i+3<verts.length;i+=2) {
      double x=verts[i],y=verts[i+1],nx=verts[i+2],ny=verts[i+3];
      min=Math.min(min,1.22*(x*ny-y*nx)/Math.hypot(x-nx,y-ny));
      require(Math.hypot(x,y)<1,"geometry does not grow beyond the control framing");
    }
    require(min>1.189 && .47*Math.exp(-(min-.959)*27)<.5/255,
        "omitted halo remains below half an RGBA8 alpha step");
    System.out.println("OrbitComparisonTest passed: unchanged saved IDs and Shuffle, exact ring topology, bounded subpixel globe halo.");
  }

  private static void require(boolean pass,String msg) {
    if (!pass) throw new AssertionError(msg);
  }
}
