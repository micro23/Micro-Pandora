package org.micro23.micropandora.tv32;

import static android.opengl.GLES30.*;

/** Optional fullscreen Nebula prepass; stores one RGBA8 texel per output column. */
final class NebulaColumns {
  static final int TEXTURE_UNIT = 7; // Field owns 0–6.
  final int fullscreen;
  private final int program, texture, framebuffer, maximum;
  private final int motion, attacks, lower, upper, playing;
  private final boolean dither;
  private int width;

  NebulaColumns(int program, int fullscreen) {
    this.program = program;
    this.fullscreen = fullscreen;
    int[] id = new int[1];
    glGetIntegerv(GL_MAX_TEXTURE_SIZE, id, 0);
    maximum = id[0];
    glGenTextures(1, id, 0);
    texture = id[0];
    glGenFramebuffers(1, id, 0);
    framebuffer = id[0];
    motion = glGetUniformLocation(program, "motion");
    attacks = glGetUniformLocation(program, "nebulaAttacks");
    lower = glGetUniformLocation(program, "lowerBands");
    upper = glGetUniformLocation(program, "upperBands");
    playing = glGetUniformLocation(program, "playing");
    dither = glIsEnabled(GL_DITHER);
  }

  boolean render(Field.Frame frame, int pixels) {
    if (pixels < 1 || pixels > maximum || texture == 0 || framebuffer == 0) return false;
    glActiveTexture(GL_TEXTURE0 + TEXTURE_UNIT);
    glBindFramebuffer(GL_FRAMEBUFFER, framebuffer);
    try {
      if (width != pixels) {
        glBindTexture(GL_TEXTURE_2D, texture);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
        glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, pixels, 1, 0, GL_RGBA, GL_UNSIGNED_BYTE, null);
        glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, texture, 0);
        if (glCheckFramebufferStatus(GL_FRAMEBUFFER) != GL_FRAMEBUFFER_COMPLETE) return false;
        width = pixels;
      }
      // No feedback from the attached image during the prepass. The row
      // stores packed coefficients, so blending or dithering would corrupt it.
      glBindTexture(GL_TEXTURE_2D, 0);
      glViewport(0, 0, pixels, 1);
      glUseProgram(program);
      glUniform4f(motion, frame.phase, frame.bass, frame.mid, frame.high);
      glUniform4f(attacks, kick(frame), frame.vocal, frame.air, frame.age);
      glUniform4fv(lower, 1, frame.coarse, 0);
      glUniform4fv(upper, 1, frame.coarse, 4);
      glUniform1f(playing, frame.playing ? 1 : 0);
      if (dither) glDisable(GL_DITHER);
      try {
        glDrawArrays(GL_TRIANGLES, 0, 3);
      } finally {
        if (dither) glEnable(GL_DITHER);
      }
      return true;
    } finally {
      // Field draws to this renderer's EGL window surface.
      glBindFramebuffer(GL_FRAMEBUFFER, 0);
      glBindTexture(GL_TEXTURE_2D, texture);
      glActiveTexture(GL_TEXTURE0);
    }
  }

  static float kick(Field.Frame frame) {
    return Math.min(1, .91f * frame.flash + .32f * frame.beat);
  }
}
