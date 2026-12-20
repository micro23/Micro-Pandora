package org.micro23.micropandora.tv32;

/** Visual inputs that can change independently of music playback. */
class VisualizerFrameState {
  int mode;
  float left, top, right, bottom, center, space, safe;
  boolean playing, full;
  AlbumPalette visualColors;

  boolean canvasOnly() {
    return mode == 3 || mode == 7;
  }

  boolean needsRedraw(VisualizerFrameState prior, boolean settling) {
    // Switching to a Canvas-only mode still needs one swap to clear old GLES content.
    if (prior == null || mode != prior.mode) return true;
    if (canvasOnly()) return false;
    // A buffer resize may take multiple swaps. A paused mode still needs to
    // finish those swaps or its viewport can remain at the previous resolution.
    return settling || playing || prior.playing
        || full != prior.full || left != prior.left || top != prior.top
        || right != prior.right || bottom != prior.bottom || center != prior.center
        || space != prior.space || safe != prior.safe || visualColors != prior.visualColors;
  }
}
