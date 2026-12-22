package org.micro23.micropandora.tv32;

/** Test-only menu choices. Never stored as a renderer mode or put in Shuffle. */
final class OrbitComparison {
  static final String MANIFEST_FLAG = "org.micro23.micropandora.tv32.ORBIT_COMPARISON";
  static final int ORBIT = 2, CONTROL = 0, CLIPPED = 1, INDEXED = 2;
  static final int CHOICE_CLIPPED = 9, CHOICE_INDEXED = 10;
  static final int CHOICE_ORBIT_IMMEDIATE = 11, CHOICE_NEBULA_IMMEDIATE = 12;
  static final int NEBULA = 5;
  static final int CHOICE_ORBIT_DIRECT = 13, CHOICE_NEBULA_DIRECT = 14;
  static final String CLIPPED_LABEL = "Orbit: Clipped Globe";
  static final String INDEXED_LABEL = "Orbit: Indexed Rings";
  static final int SIDES = 16;
  // The sphere's furthest possible radius is .959. At 1.19, the maximum
  // halo is .47*exp(-27*(1.19-.959)), less than half one RGBA8 alpha step.
  static final double CLIP_APOTHEM = 1.19;
  static final byte[] RING_INDICES = {
    0,1,2,0,2,3, 4,5,6,4,6,7, 8,9,10,8,10,11
  };

  private OrbitComparison() {}

  static int variant(int choice, boolean enabled) {
    if (!enabled) return CONTROL;
    return choice == CHOICE_CLIPPED ? CLIPPED : choice == CHOICE_INDEXED ? INDEXED : CONTROL;
  }

  static int mode(int choice, boolean enabled) {
    if (enabled && (choice == CHOICE_NEBULA_IMMEDIATE || choice == CHOICE_NEBULA_DIRECT)) return NEBULA;
    if (variant(choice,enabled) != CONTROL) return ORBIT;
    return choice >= 0 && choice <= Shuffle.RANDOM_SELECTION ? choice : ORBIT;
  }

  static boolean surface(int choice, boolean enabled) {
    return enabled && (choice == CHOICE_ORBIT_DIRECT || choice == CHOICE_NEBULA_DIRECT);
  }

  static int choice(int variant, int mode, boolean random, boolean immediate, boolean surface) {
    if (!random && surface) {
      if (mode == ORBIT) return CHOICE_ORBIT_DIRECT;
      if (mode == NEBULA) return CHOICE_NEBULA_DIRECT;
    }
    return choice(variant, mode, random, immediate);
  }

  static boolean immediate(int choice, boolean enabled) {
    return enabled && (choice == CHOICE_ORBIT_IMMEDIATE || choice == CHOICE_NEBULA_IMMEDIATE);
  }

  static int choice(int variant, int mode, boolean random, boolean immediate) {
    if (!random && immediate) {
      if (mode == ORBIT) return CHOICE_ORBIT_IMMEDIATE;
      if (mode == NEBULA) return CHOICE_NEBULA_IMMEDIATE;
    }
    return choice(variant, mode, random);
  }

  static int choice(int variant, int mode, boolean random) {
    if (random) return Shuffle.RANDOM_SELECTION;
    if (mode != ORBIT) return mode;
    return variant == CLIPPED ? CHOICE_CLIPPED : variant == INDEXED ? CHOICE_INDEXED : mode;
  }

  static String label(int variant) {
    return variant == CLIPPED ? CLIPPED_LABEL : variant == INDEXED ? INDEXED_LABEL : "Orbit";
  }

  static float[] clipFan() {
    float[] points = new float[(SIDES + 2) * 2];
    double radius = CLIP_APOTHEM / Math.cos(Math.PI / SIDES) / 1.22;
    for (int k = 0; k <= SIDES; k++) {
      // Use the literal first point again to close the fan without a crack.
      double angle = (k % SIDES) * 2 * Math.PI / SIDES;
      points[(k + 1) * 2] = (float)(radius * Math.cos(angle));
      points[(k + 1) * 2 + 1] = (float)(radius * Math.sin(angle));
    }
    return points;
  }
}
