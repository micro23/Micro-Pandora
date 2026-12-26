package org.micro23.micropandora.tv32;

import java.util.Arrays;

public final class AlbumPaletteTest {
  static final int BLUE=0xff044be8, ORANGE=0xffec7914, YELLOW=0xfff6eb12;
  static final int GREEN=0xff2bca48, BLACK=0xff030405;
  static void check(boolean ok, String message) {if(!ok) throw new AssertionError(message);}
  static int[] pixels(int[] colors,int[] counts) {
    int[] v=new int[Arrays.stream(counts).sum()];
    int k=0;
    for(int j=0;j<counts.length;j++) {Arrays.fill(v,k,k+counts[j],colors[j]);k+=counts[j];}
    return v;
  }
  static void verify(AlbumPalette p,int color,int percent) {
    int amount=0;
    for(int i=0;i<p.colors.length;i++) if(p.colors[i]==color) amount+=p.counts[i];
    check(100*amount==p.total*percent,"sample area for "+Integer.toHexString(color)+": "+amount);
    int bars=0;
    int start=0,j=0;
    for(int count:new int[]{136,130,122,112}) {
      int step=new int[]{53,49,47,43}[j++];
      boolean[] seen=new boolean[count];
      for(int i=0;i<count;i++) {
        int rank=(i*step)%count;
        check(!seen[rank],"radial palette lane repeated a position");
        seen[rank]=true;
        if(p.at((start+rank+.5f)/500f)==color) bars++;
      }
      start+=count;
    }
    check(Math.abs(bars-5*percent)<=1,"500 bar area mismatch: "+bars);
    int spectrum=0;
    for(int i=0;i<32;i++) {
      check(p.balanced((i+.5f)/32)==p.balanced((31-i+.5f)/32),"both outside edges agree");
      if(p.balanced((i+.5f)/32)==color) spectrum++;
    }
    check(Math.abs(spectrum-32*percent/100f)<=2,"32-bar proportion: "+spectrum);
  }
  public static void main(String[] args) {
    AlbumPalette p=AlbumPalette.sample(pixels(new int[]{BLUE,YELLOW,ORANGE},new int[]{80,5,15}));
    verify(p,BLUE,80);verify(p,YELLOW,5);verify(p,ORANGE,15);
    AlbumPalette dark=AlbumPalette.sample(pixels(new int[]{GREEN,BLACK},new int[]{60,40}));
    verify(dark,GREEN,60);verify(dark,BLACK,40);
    int jump=0;
    for(int i=1;i<AlbumPalette.SIZE;i++) {
      int prev=dark.atmosphere(i-1),next=dark.atmosphere(i);
      jump=Math.max(jump,Math.abs(((next>>8)&255)-((prev>>8)&255)));
    }
    check(jump<=4,"the atmosphere should not jump at a ring color boundary");
    AlbumPalette gray=AlbumPalette.sample(pixels(new int[]{0xff000000,0xff555555,0xffffffff},new int[]{40,35,25}));
    verify(gray,0xff000000,40);verify(gray,0xff555555,35);verify(gray,0xffffffff,25);
    int darkest=AlbumPalette.illuminated(0xff000000);
    check((darkest & 255)>=64 && (darkest >>> 24)==255,"black cover has visible luminous edges");
    int lightest=AlbumPalette.illuminated(0xffffffff);
    check((lightest & 255)<240 && (lightest & 255)>190,"white leaves room for specular peaks");
    check(gray.texel(0)==0xff000000,"lighting must preserve the unmodified material ramp");
    for(int i=0;i<=AlbumPalette.SIZE;i++) {
      float u=i/(float)AlbumPalette.SIZE;
      check(dark.luminous(u)==dark.luminous(1-u),"mirrored edge palette");
      check(dark.ribbon(u)==dark.ribbon(1-u),"mirrored ribbon palette");
    }
    AlbumPalette many=AlbumPalette.sample(new int[]{0xff000000,0xffff0000,0xffffc000,0xff218c23,
        0xff00cccc,0xff6822ff,0xff0016ff,0xffe812bc,0xffaaaaaa,0xffffffff});
    check(many.colors.length==7 && Arrays.stream(many.counts).sum()==10,"seven colors; every pixel counted");
    check(AlbumPalette.sample(new int[]{0x00ffffff})==AlbumPalette.DEFAULT,"transparent fallback");
    check(AlbumPalette.DEFAULT.orbitGlow()==0,"no cover uses the original shader light");
    AlbumPalette merged=AlbumPalette.sample(pixels(
        new int[]{BLUE,0xff4b4b4b,0xff555555,0x00ff0000},new int[]{40,30,30,120}));
    check(merged.orbitGlow()==0xff999999,"largest merged family wins over a vivid blue accent");
    check(gray.orbitGlow()==0xff999999,"lift black without tinting it");
    check(AlbumPalette.sample(new int[]{0xffffffff}).orbitGlow()==0xffc7c7c7,"cap white neutrally");
    check(AlbumPalette.sample(new int[]{0xff004020}).orbitGlow()==0xff33ff99,"retain green hue in shadow");
    check(AlbumPalette.sample(new int[]{0xff66cc99}).orbitGlow()==0xff66cc99,"preserve readable lightness");
    check(AlbumPalette.sample(new int[]{0xff010102}).orbitGlow()==0xff97979b,"limit near-black chroma noise");
    for (int channel=0;channel<256;channel++) {
      int glow=AlbumPalette.sample(new int[]{0xff000000 | channel*0x10101}).orbitGlow();
      int expected=Math.max(153,Math.min(199,channel));
      check(glow==(0xff000000 | expected*0x10101),"neutral gray at "+channel);
    }
    if(args.length>0) {
      AlbumPalette q=args[0].equals("green")?dark:args[0].equals("gray")?gray:p;
      int[] ramp=new int[AlbumPalette.SIZE];
      for(int i=0;i<ramp.length;i++) ramp[i]=(args.length>1?q.atmosphere(i):q.texel(i));
      System.out.println(Arrays.toString(ramp));
    } else System.out.println("Weighted palette checks passed: 80/15/5, green/black, grayscale, seven-color cap.");
  }
}
