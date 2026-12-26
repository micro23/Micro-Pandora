package org.micro23.micropandora.tv32;

import java.util.Arrays;

/** Area-weighted color families independent of the UI's contrast-boosted accent colors. */
final class AlbumPalette {
  static final int SIZE = 512;
  static final int MAX_COLORS = 7;
  static final AlbumPalette DEFAULT = equal(new int[] {
      0xff6354ca,0xff9183e3,0xffffb5b0,0xff98a3ee,0xff5b52ae
  });
  final int[] colors, counts; // descending visible pixel counts, except the fixed default
  final int total;
  private final int[] ramp = new int[SIZE], lights = new int[SIZE], silk = new int[SIZE];

  // Preserve the area-weighted colors verbatim for materials. Luminous
  // strokes need headroom on white records and a floor on near-black ones.
  static int illuminated(int c) {
    int r=c>>16&255, g=c>>8&255, b=c&255;
    int hi=Math.max(r, Math.max(g,b));
    // Scale dark swatches along their original hue instead of adding gray.
    // Use a cool, faint rim for neutral shadows that have no usable hue.
    int scale=Math.min(1856, 256*228/Math.max(1,hi));
    int floor=Math.max(0,120-(hi*scale>>8));
    int peak=(hi*scale>>8)+floor;
    // Saturate the light, not the source pigments. Cool the ambient floor
    // on ink-black art and leave white swatches neutral.
    return 0xff000000 | luminousChannel((r*scale>>8)+floor*2/5,peak)<<16
        | luminousChannel((g*scale>>8)+floor*3/4,peak)<<8
        | luminousChannel((b*scale>>8)+floor,peak);
  }

  private static int luminousChannel(int value,int peak) {
    return Math.max(0,value-(peak-value)*2/5);
  }

  private AlbumPalette(int[] colors,int[] counts,int total) {
    this.colors=colors; this.counts=counts; this.total=total;
    int k=0,cumulative=counts[0];
    for(int i=0;i<SIZE;i++) {
      while(k+1<colors.length && (2L*i+1)*total >= 2L*cumulative*SIZE) cumulative+=counts[++k];
      ramp[i]=colors[k];
      lights[i]=illuminated(colors[k]);
      // Blend before drawing continuous ribbons. A hard swatch boundary
      // would otherwise appear as a vertical seam through every layer.
      silk[i]=illuminated(atmosphere(i));
    }
  }

  private static AlbumPalette equal(int[] colors) {
    int[] counts=new int[colors.length];
    Arrays.fill(counts,1);
    return new AlbumPalette(colors,counts,colors.length);
  }

  int at(float u) {return ramp[Math.min(SIZE-1,Math.max(0,(int)(u*SIZE)))];}
  static float inward(float x) {return 1f-Math.abs(2f*x-1f);}
  int balanced(float x) {return at(inward(x));}
  int luminous(float x) {return lights[Math.min(SIZE-1,Math.max(0,(int)(inward(x)*SIZE)))];}
  int ribbon(float x) {return silk[Math.min(SIZE-1,Math.max(0,(int)(inward(x)*SIZE)))];}
  int texel(int i) {return ramp[i];}

  // The largest visible family sets Orbit's light. Zero alpha selects the
  // original no-cover shader lighting, including for fully transparent art.
  int orbitGlow() {
    if (this == DEFAULT) return 0;
    int c = colors[0], r = c>>16&255, g = c>>8&255, b = c&255;
    int high = Math.max(r, Math.max(g,b)), low = Math.min(r, Math.min(g,b));
    float mid = (high + low) * .5f;
    float light = Math.max(255 * .60f, Math.min(255 * .78f, mid));
    // Preserve HSL hue and saturation as the lightness changes. A minimum
    // source range of 255/5 caps saturation at 5x the normalized chroma,
    // so compression noise in nearly black or white covers stays faint.
    float gain = (2 * (255 - light)) / Math.max(51, Math.min(high + low, 510 - high - low));
    return 0xff000000 | Math.round(light + (r-mid)*gain)<<16
        | Math.round(light + (g-mid)*gain)<<8 | Math.round(light + (b-mid)*gain);
  }

  // Planet atmosphere uses a soft version of the same ramp. This runs only
  // when the palette texture changes, keeping the fragment shader to one sample.
  int atmosphere(int i) {
    float u=(i+.5f)/SIZE;
    float r=(colors[0]>>16)&255,g=(colors[0]>>8)&255,b=colors[0]&255;
    int area=0;
    for(int k=1;k<colors.length;k++) {
      area+=counts[k-1];
      float edge=area/(float)total;
      float weight=Math.max(0,Math.min(1,(u-edge+.14f)/.28f));
      weight*=weight*(3-2*weight);
      int prior=colors[k-1],next=colors[k];
      r+=weight*(((next>>16)&255)-((prior>>16)&255));
      g+=weight*(((next>>8)&255)-((prior>>8)&255));
      b+=weight*((next&255)-(prior&255));
    }
    return 0xff000000|Math.round(r)<<16|Math.round(g)<<8|Math.round(b);
  }

  private static final int NEUTRAL_BINS=6, HUE_BINS=24;

  static AlbumPalette sample(int[] pixels) {
    // Keep black, grays and white as real colors. Dark and bright versions of
    // saturated colors are counted separately until nearby tones are merged.
    int bins=NEUTRAL_BINS+2*HUE_BINS;
    int[][] sums=new int[bins][4];
    int total=0;
    for(int argb:pixels) {
      if((argb>>>24)<128) continue;
      int r=(argb>>16)&255,g=(argb>>8)&255,b=argb&255;
      int hi=Math.max(r,Math.max(g,b)), lo=Math.min(r,Math.min(g,b)), d=hi-lo;
      int bucket;
      if(hi<=32) bucket=0;
      else if(d<=Math.max(12,hi/7))
        bucket=1+Math.min(4,(hi-33)*5/223);
      else {
        float hue=(hi==r?(g-b)/(float)d:hi==g?2+(b-r)/(float)d:4+(r-g)/(float)d)*4f;
        bucket=NEUTRAL_BINS+(hi<115?HUE_BINS:0)+Math.floorMod(Math.round(hue),HUE_BINS);
      }
      int[] s=sums[bucket];
      s[0]++;s[1]+=r;s[2]+=g;s[3]+=b;total++;
    }
    if(total==0) return DEFAULT;
    Integer[] order=new Integer[bins];
    for(int i=0;i<bins;i++) order[i]=i;
    Arrays.sort(order,(a,b)->Integer.compare(sums[b][0],sums[a][0]));
    int[][] groups=new int[MAX_COLORS][4];
    int n=0;
    for(int i:order) {
      int[] src=sums[i]; if(src[0]==0) break;
      int nearest=-1,best=Integer.MAX_VALUE, col=mean(src);
      for(int j=0;j<n;j++) {
        int dist=distance(col,mean(groups[j]));
        if(dist<best) {best=dist;nearest=j;}
      }
      // Combine close shades and tiny anti-alias fringes; preserve distinct
      // dark/bright patches and small but meaningful accents.
      if(nearest<0 || (n<MAX_COLORS && best>3700 && src[0]*256>=total)) {
        nearest=n++;
      }
      int[] dst=groups[nearest];
      for(int k=0;k<4;k++) dst[k]+=src[k];
    }
    Arrays.sort(groups,0,n,(a,b)->Integer.compare(b[0],a[0]));
    int[] colors=new int[n],counts=new int[n];
    for(int i=0;i<n;i++) {colors[i]=mean(groups[i]);counts[i]=groups[i][0];}
    return new AlbumPalette(colors,counts,total);
  }

  private static int mean(int[] s) {
    return 0xff000000 | (s[1]/s[0])<<16 | (s[2]/s[0])<<8 | s[3]/s[0];
  }

  private static int distance(int a,int b) {
    int dr=((a>>16)&255)-((b>>16)&255), dg=((a>>8)&255)-((b>>8)&255), db=(a&255)-(b&255);
    return 2*dr*dr+3*dg*dg+2*db*db;
  }
}
