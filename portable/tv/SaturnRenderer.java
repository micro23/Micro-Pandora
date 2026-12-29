package org.micro23.micropandora.tv32;

import static android.opengl.GLES30.*;
import android.content.res.AssetManager;
import java.io.InputStream;
import java.io.IOException;
import java.util.Scanner;

/** A small globe pass between the two halves of one GPU-driven Saturn disc. */
final class SaturnRenderer {
  private static final float[] QUIET_BANDS = new float[56];
  private static final String GLOBE_VERTEX =
      "#version 300 es\nout vec2 localUV;void main(){ vec2 p=vec2(float((gl_VertexID<<1)&2),float(gl_VertexID&2));localUV=p*2.-1.;gl_Position=vec4(localUV,0.,1.);}";
  private static final String CLIPPED_VERTEX =
      "#version 300 es\nlayout(location=0) in vec2 pos;out vec2 localUV;void main(){localUV=pos;gl_Position=vec4(pos,0.,1.);}";
  // Procedural point sprites cost one vertex each. Keep the night sky out
  // of the planet fragment pass and the smaller station browser entirely.
  private static final String STAR_VERTEX =
      "#version 300 es\n"
          + "uniform vec3 sizeTime; flat out lowp float power; "
          + "vec3 hash(float n){vec3 s=fract(n*vec3(.1031,.1030,.0973));"
          + "s+=dot(s,s.yzx+33.33);return fract((s.xxy+s.yzz)*s.zyx);}"
          + "void main(){vec3 v=hash(float(gl_VertexID)+8.);"
          + "gl_Position=vec4(v.xy*2.-1.,0.,1.);float peak=v.z*v.z*v.z;"
          + "power=sizeTime.z*(.18+.81*peak)*(.81+.19*sin(v.x*93.+v.y*17.+sizeTime.y));"
          + "gl_PointSize=max(1.,sizeTime.x*(1.25+peak*1.55+step(.99,v.z)*7.));}";
  private static final String STAR_FRAGMENT =
      "#version 300 es\nprecision mediump float;"
          + "flat in lowp float power; out vec4 color; uniform vec4 uOrbitGlow;"
          + "void main(){vec2 p=abs(2.*gl_PointCoord-1.);"
          + "float a=max(0.,1.-dot(p,p));a*=a;"
          + "a*=1.-.87*smoothstep(.0,.19,min(p.x,p.y));"
          + "color=(uOrbitGlow.a>0.?uOrbitGlow:vec4(.59,.83,1.,1.))*(a*power);}";

  static void setGlow(int location, int argb) {
    glUniform4f(location, (argb>>16&255)/255f, (argb>>8&255)/255f, (argb&255)/255f, (argb>>>24)/255f);
  }
  // One program per GL context shared by full-screen Orbit and Nebula.
  // The sky is optional, so a shader failure cannot interrupt the main effect.
  static final class Sky {
    private int stars, sizeTime, array, glow;

    void draw(float scale, float phase, float gain, int orbitGlow) {
      if (stars == 0) {
        try {
          stars = program(STAR_VERTEX, STAR_FRAGMENT);
          sizeTime = uniform(stars, "sizeTime");
          glow = uniform(stars, "uOrbitGlow");
          array = vao();
        } catch (RuntimeException ex) {
          stars = -1;
          android.util.Log.w("MicroField", "Star field unavailable" + " (" + ex.getClass().getSimpleName() + ")");
        }
      }
      if (stars < 0) return;
      glUseProgram(stars);
      glBindVertexArray(array);
      glUniform3f(sizeTime, scale, phase, gain);
      setGlow(glow, orbitGlow);
      glDrawArrays(GL_POINTS, 0, 1350);
      glBindVertexArray(0);
    }
  }

  private Ring ring, indexed;
  private Globe globe, clipped;
  private boolean indexedFailed, clippedFailed;
  private AssetManager assets;

  private static final class Ring {
    final int p, vao, size, drive, bands, face, seconds, rise, tilt, glow;
    Ring(AssetManager assets, boolean indexed) throws Exception {
      String vertex = read(assets,"saturn-disc.vert");
      if (indexed) {
        int end = vertex.indexOf('\n');
        if (end < 0) throw new IOException("Missing ring shader version");
        vertex = vertex.substring(0,end+1) + "#define ORBIT_INDEXED_RINGS 1\n" + vertex.substring(end+1);
      }
      p = program(vertex, read(assets,"saturn-disc.frag")); vao = vao();
      glow=uniform(p,"uOrbitGlow");
      size=uniform(p,"uSize"); drive=uniform(p,"uDrive"); bands=uniform(p,"uBands[0]");
      face=uniform(p,"uFace"); seconds=uniform(p,"uSeconds"); rise=uniform(p,"uRise"); tilt=uniform(p,"uTilt");
      glUseProgram(p); glUniform1i(uniform(p,"paletteStrip"),0); glUniform1f(uniform(p,"uAspect"),.29f);
      if (indexed) {
        java.nio.ByteBuffer buf = java.nio.ByteBuffer.allocateDirect(OrbitComparison.RING_INDICES.length);
        buf.put(OrbitComparison.RING_INDICES).position(0);
        glBindVertexArray(vao);
        glBindBuffer(GL_ELEMENT_ARRAY_BUFFER, buffer());
        glBufferData(GL_ELEMENT_ARRAY_BUFFER,buf.capacity(),buf,GL_STATIC_DRAW);
        glBindVertexArray(0);
      }
    }

    void draw(float side, int bars, boolean useIndices, boolean full) {
      glUniform1f(face,side);
      if (useIndices) glDrawElementsInstanced(GL_TRIANGLES,OrbitComparison.RING_INDICES.length,GL_UNSIGNED_BYTE,0,bars);
      else glDrawArraysInstanced(GL_TRIANGLES,0,18,bars);
      if (full) {
        // A thin continuous ellipse joins the foot of the separate prisms.
        glUniform1f(face,side+2);
        glDrawArraysInstanced(GL_TRIANGLE_STRIP,0,322,2);
      }
    }
  }

  private static final class Globe {
    final int p, vao, drive, pixel, spin, glow;
    Globe(AssetManager assets, boolean clipped) throws Exception {
      p = program(clipped ? CLIPPED_VERTEX : GLOBE_VERTEX, read(assets,"saturn-globe.frag")); vao = vao();
      glow=uniform(p,"uOrbitGlow");
      drive=uniform(p,"uDrive"); pixel=uniform(p,"uPixel"); spin=uniform(p,"globeSpin");
      // Field binds the same world atlas for control, test and fallback.
      glUseProgram(p); glUniform1i(uniform(p,"uAtmosphere"),2); glUniform1i(uniform(p,"paletteStrip"),0);
      if (clipped) {
        float[] verts = OrbitComparison.clipFan();
        java.nio.FloatBuffer buf = java.nio.ByteBuffer.allocateDirect(verts.length*4)
            .order(java.nio.ByteOrder.nativeOrder()).asFloatBuffer();
        buf.put(verts).position(0);
        glBindVertexArray(vao);
        glBindBuffer(GL_ARRAY_BUFFER, buffer());
        glBufferData(GL_ARRAY_BUFFER,verts.length*4,buf,GL_STATIC_DRAW);
        glVertexAttribPointer(0,2,GL_FLOAT,false,0,0);
        glEnableVertexAttribArray(0);
        glBindBuffer(GL_ARRAY_BUFFER,0);
        glBindVertexArray(0);
      }
    }
  }

  private static int vao() {
    int[] obj = new int[1]; glGenVertexArrays(1,obj,0); return obj[0];
  }

  private static int buffer() {
    int[] obj = new int[1]; glGenBuffers(1,obj,0); return obj[0];
  }

  void init(AssetManager assets) throws Exception {
    this.assets = assets;
    ring = new Ring(assets,false);
    globe = new Globe(assets,false);
    glBindVertexArray(0); glUseProgram(0); glActiveTexture(GL_TEXTURE0);
  }

  private int prepare(int variant) {
    try {
      if (variant == OrbitComparison.CLIPPED && clipped == null && !clippedFailed) {
        clipped = new Globe(assets,true);
        if (glGetError() != GL_NO_ERROR) throw new IllegalStateException("Clipped globe geometry");
      } else if (variant == OrbitComparison.INDEXED && indexed == null && !indexedFailed) {
        indexed = new Ring(assets,true);
        if (glGetError() != GL_NO_ERROR) throw new IllegalStateException("Indexed ring geometry");
      }
    } catch (Exception ex) {
      if (variant == OrbitComparison.CLIPPED) { clipped = null; clippedFailed = true; }
      else { indexed = null; indexedFailed = true; }
      android.util.Log.w("MicroField", "Orbit experiment unavailable: " + OrbitComparison.label(variant) + " (" + ex.getClass().getSimpleName() + ")");
    }
    return (variant == OrbitComparison.CLIPPED && clipped == null)
        || (variant == OrbitComparison.INDEXED && indexed == null) ? OrbitComparison.CONTROL : variant;
  }

  static void filter(boolean wrap) {
    glTexParameteri(GL_TEXTURE_2D,GL_TEXTURE_MIN_FILTER,GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D,GL_TEXTURE_MAG_FILTER,GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D,GL_TEXTURE_WRAP_S,wrap?GL_REPEAT:GL_CLAMP_TO_EDGE);
    glTexParameteri(GL_TEXTURE_2D,GL_TEXTURE_WRAP_T,GL_CLAMP_TO_EDGE);
  }

  int draw(Field.Frame f,float sx,float sy,float ringSeconds,float rollCos,float rollSin,Sky sky) {
    SaturnLayout layout=new SaturnLayout(f.left,f.right,f.top,f.bottom,f.center,f.space,f.full);
    if (!layout.visible()) return f.orbitVariant;
    int variant = prepare(f.orbitVariant);
    boolean useClip = variant == OrbitComparison.CLIPPED, useIndices = variant == OrbitComparison.INDEXED;
    Globe g = useClip ? clipped : globe;
    Ring r = useIndices ? indexed : ring;
    float cy=layout.y, halfWidth=layout.halfWidth, radius=layout.radius;
    float ringHeight=layout.ringHeight*layout.ringGutter;
    int bars=SaturnLayout.PER_HALF;
    float phase=f.phase;
    float drive=f.orbitDrive;
    float age=Math.max(0,Math.min(1,f.age));
    glEnable(GL_BLEND); glBlendFunc(GL_ONE,GL_ONE_MINUS_SRC_ALPHA);
    glEnable(GL_SCISSOR_TEST);
    glScissor(Math.round(f.left*sx),Math.round((540-layout.bottom)*sy),
              Math.max(1,Math.round((f.right-f.left)*sx)),Math.max(1,Math.round((layout.bottom-layout.top)*sy)));
    if (f.full) {
      glViewport(0,0,Math.round(960*sx),Math.round(540*sy));
      sky.draw(Math.min(sx,sy),phase,1,f.orbitGlow);
    }
    glUseProgram(r.p); glBindVertexArray(r.vao);
    setGlow(r.glow,f.orbitGlow);
    glUniform2f(r.size,.96f,.96f/layout.ringGutter);
    glUniform4f(r.drive,phase,drive,age,f.playing?1:0);
    glUniform4fv(r.bands,14,f.orbitAttack != null ? f.orbitAttack : QUIET_BANDS,0);
    glUniform1f(r.tilt,SaturnLayout.tilt(ringSeconds));
    glUniform1f(r.seconds,ringSeconds); glUniform1f(r.rise,layout.lift);
    viewport(f.center,cy,halfWidth,ringHeight,sx,sy);
    r.draw(0,bars,useIndices,f.full);
    glUseProgram(g.p); glBindVertexArray(g.vao);
    setGlow(g.glow,f.orbitGlow);
    glUniform4f(g.drive,phase,drive,age,f.playing?1:0);
    glUniform2f(g.spin,rollCos,rollSin);
    glUniform1f(g.pixel,Math.max(.006f,1.35f/(radius*sy)));
    viewport(f.center,cy,radius*1.22f,radius*1.22f,sx,sy);
    if (useClip) glDrawArrays(GL_TRIANGLE_FAN,0,OrbitComparison.SIDES + 2);
    else glDrawArrays(GL_TRIANGLES,0,3);
    glUseProgram(r.p); glBindVertexArray(r.vao);
    viewport(f.center,cy,halfWidth,ringHeight,sx,sy);
    r.draw(1,bars,useIndices,f.full);
    glBindVertexArray(0); glUseProgram(0);
    glDisable(GL_BLEND); glDisable(GL_SCISSOR_TEST);
    return variant;
  }

  static void viewport(float cx,float cy,float w,float h,float sx,float sy) {
    glViewport(Math.round((cx-w)*sx),Math.round((540-cy-h)*sy),
               Math.max(1,Math.round(w*2*sx)),Math.max(1,Math.round(h*2*sy)));
  }
  static int uniform(int p,String name){return glGetUniformLocation(p,name);}
  static String read(AssetManager a,String path) throws Exception {
    try(InputStream in=a.open(path); Scanner s=new Scanner(in,"UTF-8").useDelimiter("\\A")) {return s.next();}
  }
  static int shader(int type,String code) {
    int s=glCreateShader(type); glShaderSource(s,code); glCompileShader(s);
    int[] ok={0}; glGetShaderiv(s,GL_COMPILE_STATUS,ok,0);
    if(ok[0]==0) throw new IllegalStateException(glGetShaderInfoLog(s));
    return s;
  }
  static int program(String v,String f) {
    int p=glCreateProgram(), vs=shader(GL_VERTEX_SHADER,v), fs=shader(GL_FRAGMENT_SHADER,f);
    glAttachShader(p,vs); glAttachShader(p,fs); glLinkProgram(p);
    glDeleteShader(vs); glDeleteShader(fs);
    int[] ok={0}; glGetProgramiv(p,GL_LINK_STATUS,ok,0);
    if(ok[0]==0) throw new IllegalStateException(glGetProgramInfoLog(p));
    return p;
  }
}
