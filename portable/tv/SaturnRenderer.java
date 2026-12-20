package org.micro23.micropandora.tv32;

import static android.opengl.GLES30.*;
import android.content.res.AssetManager;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.opengl.GLUtils;
import java.io.InputStream;
import java.util.Scanner;

/** A small globe pass between the two halves of one GPU-driven Saturn disc. */
final class SaturnRenderer {
  private long lastDraw;
  private float orbitSeconds;
  private int ring, globe, ringVao, globeVao, atmosphere;
  private int ringSize, ringDrive, ringBands, ringAspect, ringFace, ringSeconds, ringRise, ringTilt;
  private int globeDrive, globePixel, globeTurnsUniform;
  private final SaturnMotion motion = new SaturnMotion();

  void init(AssetManager assets) throws Exception {
    ring = program(read(assets,"saturn-disc.vert"), read(assets,"saturn-disc.frag"));
    globe = program("#version 300 es\nout vec2 localUV;void main(){ vec2 p=vec2(float((gl_VertexID<<1)&2),float(gl_VertexID&2));localUV=p*2.-1.;gl_Position=vec4(localUV,0.,1.);}",
                    read(assets,"saturn-globe.frag"));
    ringSize = uniform(ring,"uSize"); ringDrive = uniform(ring,"uDrive");
    ringBands = uniform(ring,"uBands[0]"); ringAspect = uniform(ring,"uAspect");
    globeDrive = uniform(globe,"uDrive"); globePixel = uniform(globe,"uPixel");
    globeTurnsUniform = uniform(globe,"globeTurns");
    ringFace = uniform(ring,"uFace"); ringSeconds=uniform(ring,"uSeconds"); ringRise=uniform(ring,"uRise"); ringTilt=uniform(ring,"uTilt");
    int[] obj = new int[2]; glGenVertexArrays(2,obj,0);
    ringVao=obj[0]; globeVao=obj[1]; glBindVertexArray(0);
    glGenTextures(1,obj,0); atmosphere=obj[0];
    glActiveTexture(GL_TEXTURE7); glBindTexture(GL_TEXTURE_2D,atmosphere); filter(true);
    try(InputStream in=assets.open("saturn-albedo.jpg")){
      Bitmap b=BitmapFactory.decodeStream(in);
      if (b==null) throw new IllegalStateException("Saturn atmosphere asset");
      GLUtils.texImage2D(GL_TEXTURE_2D,0,b,0); b.recycle();
    }
    glUseProgram(globe); glUniform1i(uniform(globe,"uAtmosphere"),7);
    glUniform1i(uniform(globe,"paletteStrip"),0);
    glUseProgram(ring); glUniform1i(uniform(ring,"paletteStrip"),0);
    glUniform1f(ringAspect,.29f);
    glUseProgram(0); glActiveTexture(GL_TEXTURE0);
  }

  static void filter(boolean wrap) {
    glTexParameteri(GL_TEXTURE_2D,GL_TEXTURE_MIN_FILTER,GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D,GL_TEXTURE_MAG_FILTER,GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D,GL_TEXTURE_WRAP_S,wrap?GL_REPEAT:GL_CLAMP_TO_EDGE);
    glTexParameteri(GL_TEXTURE_2D,GL_TEXTURE_WRAP_T,GL_CLAMP_TO_EDGE);
  }

  void draw(Field.Frame f,float sx,float sy,float globeTurns) {
    SaturnLayout layout=new SaturnLayout(f.left,f.right,f.top,f.bottom,f.center,f.space,f.full);
    if (!layout.visible()) return;
    long now=android.os.SystemClock.elapsedRealtime();
    float elapsed=lastDraw==0 ? 1f/60f : (now-lastDraw)*.001f;
    if (elapsed>.5f) motion.reset();
    float dt=Math.min(.05f,Math.max(0,elapsed));
    if (f.playing) orbitSeconds=(orbitSeconds+dt)%108f;
    lastDraw=now;
    float cy=layout.y, halfWidth=layout.halfWidth, radius=layout.radius;
    float ringHeight=layout.ringHeight*layout.ringGutter;
    int bars=SaturnLayout.PER_HALF;
    float phase=f.phase;
    motion.update(f.playing ? f.orbitAttack : null, f.playing ? Math.min(1,.60f*f.flash+.61f*f.beat) : 0, dt);
    float drive=motion.beat;
    float age=Math.max(0,Math.min(1,f.age));
    glEnable(GL_BLEND); glBlendFunc(GL_ONE,GL_ONE_MINUS_SRC_ALPHA);
    glEnable(GL_SCISSOR_TEST);
    glScissor(Math.round(f.left*sx),Math.round((540-layout.bottom)*sy),
              Math.max(1,Math.round((f.right-f.left)*sx)),Math.max(1,Math.round((layout.bottom-layout.top)*sy)));
    glUseProgram(ring); glBindVertexArray(ringVao);
    glUniform2f(ringSize,.96f,.96f/layout.ringGutter);
    glUniform4f(ringDrive,phase,drive,age,f.playing?1:0);
    glUniform4fv(ringBands,14,motion.bands,0);
    glUniform1f(ringTilt,SaturnLayout.tilt(orbitSeconds));
    glUniform1f(ringSeconds,orbitSeconds); glUniform1f(ringRise,layout.lift);
    viewport(f.center,cy,halfWidth,ringHeight,sx,sy);
    glUniform1f(ringFace,0);
    glDrawArraysInstanced(GL_TRIANGLES,0,18,bars);
    glUseProgram(globe); glBindVertexArray(globeVao);
    glUniform4f(globeDrive,phase,drive,age,f.playing?1:0);
    glUniform1f(globeTurnsUniform,globeTurns);
    glUniform1f(globePixel,Math.max(.006f,1.35f/(radius*sy)));
    viewport(f.center,cy,radius*1.22f,radius*1.22f,sx,sy);
    glDrawArrays(GL_TRIANGLES,0,3);
    glUseProgram(ring); glBindVertexArray(ringVao);
    viewport(f.center,cy,halfWidth,ringHeight,sx,sy);
    glUniform1f(ringFace,1);
    glDrawArraysInstanced(GL_TRIANGLES,0,18,bars);
    glBindVertexArray(0); glUseProgram(0);
    glDisable(GL_BLEND); glDisable(GL_SCISSOR_TEST);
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
