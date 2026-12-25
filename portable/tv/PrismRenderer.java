package org.micro23.micropandora.tv32;

import static android.opengl.GLES30.*;

import android.graphics.Bitmap;
import android.opengl.GLUtils;

/** Context-local glass plate and two music-driven, additive light meshes. */
final class PrismRenderer {
  private static final int UNIT = 9; // 0–6 Field, 7 Nebula, 8 direct presentation
  private static final String DISPLAY_VERTEX =
      "#version 300 es\nout vec2 uv;out float y;uniform vec2 scale;void main(){"
      + "uv=vec2(float(gl_VertexID&1),float(gl_VertexID>>1));"
      + "vec2 clip=((uv-.5)*1.4+vec2(0.,.063))*scale;"
      + "gl_Position=vec4(clip,0.,1.);y=clip.y;}";
  private static final String DISPLAY_FRAGMENT =
      "#version 300 es\nprecision mediump float;in highp vec2 uv;in highp float y;"
      + "uniform sampler2D plate;uniform vec3 tint;out vec4 color;void main(){"
      + "vec4 c=texture(plate,uv);c.rgb*=tint;"
      + "color=c*(1.-smoothstep(.87,1.,abs(y)));}";
  private static final String LIGHT_FRAGMENT =
      "#version 300 es\nprecision mediump float;in vec4 light;out vec4 color;void main(){color=light;}";

  final int light;
  private final int display, scale, tint, incoming;

  PrismRenderer(Bitmap plate, String rays) {
    if (plate == null) throw new IllegalStateException("Missing Prism plate");
    int program = 0, beam = 0;
    int[] texture = {0};
    try {
      display = program = SaturnRenderer.program(DISPLAY_VERTEX, DISPLAY_FRAGMENT);
      scale = glGetUniformLocation(display, "scale");
      tint = glGetUniformLocation(display, "tint");
      light = beam = SaturnRenderer.program(rays, LIGHT_FRAGMENT);
      incoming = glGetUniformLocation(light, "incoming");
      // This texture unit belongs to Prism for the lifetime of the EGL context.
      glActiveTexture(GL_TEXTURE0 + UNIT);
      glGenTextures(1, texture, 0);
      glBindTexture(GL_TEXTURE_2D, texture[0]);
      SaturnRenderer.filter(false);
      glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR_MIPMAP_LINEAR);
      GLUtils.texImage2D(GL_TEXTURE_2D, 0, plate, 0);
      glGenerateMipmap(GL_TEXTURE_2D);
      glUseProgram(display);
      glUniform1i(glGetUniformLocation(display, "plate"), UNIT);
      if (glGetError() != GL_NO_ERROR) throw new IllegalStateException("Prism texture");
    } catch (RuntimeException | OutOfMemoryError e) {
      glDeleteTextures(1, texture, 0);
      glDeleteProgram(program);
      glDeleteProgram(beam);
      throw e;
    } finally {
      plate.recycle();
      glActiveTexture(GL_TEXTURE0);
    }
  }

  // Field uploads the same audio uniforms as the single-pass fallback.
  void draw(float width, float height, float size, float r, float g, float b) {
    glUseProgram(display);
    glUniform2f(scale, 2*size/width, -2*size/height);
    glUniform3f(tint, .86f+.14f*r, .86f+.14f*g, .86f+.14f*b);
    glEnable(GL_BLEND);
    glBlendFunc(GL_ONE, GL_ONE_MINUS_SRC_ALPHA);
    glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);
    glUseProgram(light);
    glBlendFuncSeparate(GL_ONE, GL_ONE_MINUS_SRC_COLOR, GL_ONE, GL_ONE_MINUS_SRC_ALPHA);
    glUniform1i(incoming, 1);
    glDrawArraysInstanced(GL_TRIANGLE_STRIP, 0, 2*33, 21);
    glUniform1i(incoming, 0);
    glDrawArraysInstanced(GL_TRIANGLE_STRIP, 0, 2*169, 32);
    glDisable(GL_BLEND);
  }
}
