package org.micro23.micropandora.tv32;

/** Visual inputs that can change independently of music playback. */
class VisualizerFrameState {
  int mode, orbitVariant, orbitGlow;
  float left, top, right, bottom, center, space, safe;
  boolean playing, full, immediate;
  AlbumPalette visualColors;

  static int displayMode(int selection, boolean hasTrack) {
    return hasTrack ? selection : 7;
  }

  static boolean needsClock(boolean covered, boolean live, boolean playing, int mode) {
    return !covered && playing && (!live || mode != 7);
  }

  // A slow traveling wave for broadcasts, independent of the song. No
  // playback position, microphone, second stream or inferred audio levels.
  static void ambient(float[] wave, int elapsedMs) {
    double t = elapsedMs * .001;
    for (int i = 0; i < wave.length; i++) {
      double motion = .5 + .5 * Math.sin(t * 1.7 - i * .18);
      double light = .5 + .5 * Math.cos(t * 2.3 + i * .4);
      wave[i] = (float)(.07 + .41 * motion * motion + .18 * light);
    }
  }

  boolean canvasOnly() {
    return mode == 3 || mode == 7;
  }

  // Only Starling animates the Android Canvas at display cadence.
  // Paused frames stay cached until a UI, transport or layout change.
  boolean redrawDeck(boolean running, int nextMode, long elapsedMs, boolean lyrics) {
    if (mode != nextMode) return true;
    return running && (mode == 3 || elapsedMs >= (lyrics ? 65 : 160));
  }

  boolean needsRedraw(VisualizerFrameState prior) {
    // Switching to a Canvas-only mode still needs one swap to clear old GLES content.
    if (prior == null || mode != prior.mode || orbitVariant != prior.orbitVariant
        || immediate != prior.immediate || (mode == 2 && orbitGlow != prior.orbitGlow)) return true;
    if (canvasOnly()) return false;
    return playing || prior.playing
        || full != prior.full || left != prior.left || top != prior.top
        || right != prior.right || bottom != prior.bottom || center != prior.center
        || space != prior.space || safe != prior.safe || visualColors != prior.visualColors;
  }
}
