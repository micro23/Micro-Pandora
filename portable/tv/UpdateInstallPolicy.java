package org.micro23.micropandora.tv32;

final class UpdateInstallPolicy {
  private static final String RELEASE_SIGNER =
      "73e5f157dc7fbc0a41f2dcc42897a3bd0b3de0564c392504513dda90233a14d0";

  static boolean trustedRelease(String installedPackage, String candidatePackage,
      String installedSigner, String candidateSigner) {
    return "org.micro23.micropandora.tv32".equals(installedPackage)
        && installedPackage.equals(candidatePackage)
        && RELEASE_SIGNER.equals(installedSigner) && RELEASE_SIGNER.equals(candidateSigner);
  }

  static boolean loadingTrack(boolean changing, boolean selected, boolean ready, boolean retry) {
    return changing || (selected && !ready && !retry);
  }

  static boolean canProceed(boolean idle, boolean automatic, boolean autoAllowed) {
    return idle && (!automatic || autoAllowed);
  }

  static boolean mayAutomaticallyCommit(int sdk, boolean checks, boolean agreed,
      boolean foreground, boolean idle, boolean permission) {
    return sdk >= 31 && checks && agreed && foreground && idle && permission;
  }
  static boolean shouldRefresh(boolean explicit, boolean verifiedCache, long elapsed, long interval) {
    return explicit || !verifiedCache || elapsed < 0 || elapsed >= interval;
  }
  static final long INTERVAL = 12 * 3600_000L;
  static final long INSTALL_TIMEOUT = 30 * 60_000L;

  static long remaining(long now, long last, long delay) {
    // Recover on first launch and after a clock correction or a TV reboot.
    if (last <= 0 || now < last || now - last >= delay) return 0;
    return delay - (now - last);
  }

  static long checkDelay(long now, long checked, long failed, int failures) {
    if (failed <= 0) return remaining(now, checked, INTERVAL);
    int exponent = Math.max(0, Math.min(5, failures - 1));
    return remaining(now, failed, Math.min(2 * 3600_000L, 5 * 60_000L << exponent));
  }

  static boolean expiredSession(boolean active, long now, long started) {
    return !active && started > 0 && now >= started && now - started >= INSTALL_TIMEOUT;
  }

  static boolean newer(long installed, long candidate, int expected) {
    return candidate > installed && candidate < 1_000_000_000L
        && expected > 0 && candidate == expected;
  }

  private UpdateInstallPolicy() {}
}
