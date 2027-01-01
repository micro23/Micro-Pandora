package org.micro23.micropandora.tv32;

import static android.opengl.EGL14.*;
import static android.opengl.GLES30.*;

import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.opengl.*;
import java.nio.ByteBuffer;

/** Run via app_process beside nebula-density.jpg and nebula-dust.png.
 * Compares all sampled texels with the original RGBA upload offscreen.
 */
public final class NebulaMaskProbe {
  private static final String VERTEX =
      "#version 300 es\nout vec2 qt_TexCoord0;void main(){"
      + "vec2 v=vec2(float((gl_VertexID<<1)&2),float(gl_VertexID&2));"
      + "qt_TexCoord0=vec2(v.x,1.-v.y);gl_Position=vec4(v*2.-1.,0.,1.);}";

  private static void verify(String path, boolean alpha) {
    Bitmap bitmap = BitmapFactory.decodeFile(path);
    if (bitmap == null) throw new AssertionError("Missing " + path);
    int width = bitmap.getWidth(), height = bitmap.getHeight();
    int[] ids = new int[2];
    glGenTextures(2, ids, 0);
    for (int i = 0; i < 2; i++) {
      glActiveTexture(GL_TEXTURE0 + i);
      glBindTexture(GL_TEXTURE_2D, ids[i]);
      glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
      glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
      int wrap = alpha ? GL_REPEAT : GL_CLAMP_TO_EDGE;
      glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, wrap);
      glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, wrap);
      if (i == 0) {
        GLUtils.texImage2D(GL_TEXTURE_2D, 0, bitmap, 0);
      } else {
        glPixelStorei(GL_UNPACK_ALIGNMENT, 8);
        if (!Field.NebulaMask.upload(bitmap, alpha)) throw new AssertionError("R8 upload failed");
        int[] alignment = {0};
        glGetIntegerv(GL_UNPACK_ALIGNMENT, alignment, 0);
        if (alignment[0] != 8) throw new AssertionError("Unpack alignment leaked");
        glPixelStorei(GL_UNPACK_ALIGNMENT, 4);
      }
    }
    bitmap.recycle();
    String c = alpha ? ".a" : ".r";
    int p = SaturnRenderer.program(VERTEX, "#version 300 es\nprecision highp float;"
        + "uniform highp sampler2D src,mask;out vec4 result;void main(){"
        + "ivec2 xy=ivec2(gl_FragCoord.xy);"
        + "vec2 uv=(gl_FragCoord.xy+vec2(.3125,.65625))/vec2(textureSize(src,0));"
        + "result=vec4(texelFetch(src,xy,0)" + c + ",texelFetch(mask,xy,0)" + c
        + ",texture(src,uv)" + c + ",texture(mask,uv)" + c + ");}");
    glViewport(0, 0, width, height);
    glDisable(GL_DITHER);
    glUseProgram(p);
    glUniform1i(glGetUniformLocation(p,"src"), 0);
    glUniform1i(glGetUniformLocation(p,"mask"), 1);
    glDrawArrays(GL_TRIANGLES, 0, 3);
    ByteBuffer result = ByteBuffer.allocateDirect(width * height * 4);
    glReadPixels(0, 0, width, height, GL_RGBA, GL_UNSIGNED_BYTE, result);
    if (glGetError() != GL_NO_ERROR) throw new AssertionError("GL draw/read failed");
    int lo = 255, hi = 0, filtered = 0;
    for (int i = 0; i < result.capacity(); i += 4) {
      int src = result.get(i) & 255;
      if (src != (result.get(i+1) & 255)) throw new AssertionError(path + " texel " + i/4);
      lo = Math.min(lo, src);
      hi = Math.max(hi, src);
      filtered = Math.max(filtered, Math.abs((result.get(i+2) & 255) - (result.get(i+3) & 255)));
    }
    if (lo == hi || filtered > 1) throw new AssertionError(path + " range " + lo + ".." + hi
        + " filtered error " + filtered);
    System.out.println(path + " matched " + width * height + " texels, max filtered error " + filtered);
    glDeleteTextures(2, ids, 0);
    glDeleteProgram(p);
  }

  public static void main(String[] args) {
    EGLDisplay d = eglGetDisplay(EGL_DEFAULT_DISPLAY);
    int[] n = new int[2];
    if (!eglInitialize(d,n,0,n,1)) throw new AssertionError("EGL initialization failed");
    EGLConfig[] cfg = new EGLConfig[1];
    int[] attrs = {EGL_RED_SIZE,8,EGL_GREEN_SIZE,8,EGL_BLUE_SIZE,8,EGL_ALPHA_SIZE,8,
        EGL_RENDERABLE_TYPE,64,EGL_SURFACE_TYPE,EGL_PBUFFER_BIT,EGL_NONE};
    if (!eglChooseConfig(d,attrs,0,cfg,0,1,n,0) || n[0] == 0) throw new AssertionError("GLES3 config");
    EGLContext context = eglCreateContext(d,cfg[0],EGL_NO_CONTEXT,
        new int[]{EGL_CONTEXT_CLIENT_VERSION,3,EGL_NONE},0);
    EGLSurface surface = eglCreatePbufferSurface(d,cfg[0],
        new int[]{EGL_WIDTH,960,EGL_HEIGHT,512,EGL_NONE},0);
    try {
      if (!eglMakeCurrent(d,surface,surface,context)) throw new AssertionError("GLES3 surface");
      System.out.println(glGetString(GL_RENDERER));
      verify("nebula-density.jpg", false);
      verify("nebula-dust.png", true);
    } finally {
      eglMakeCurrent(d,EGL_NO_SURFACE,EGL_NO_SURFACE,EGL_NO_CONTEXT);
      eglDestroySurface(d,surface);
      eglDestroyContext(d,context);
      eglTerminate(d);
    }
  }
}
