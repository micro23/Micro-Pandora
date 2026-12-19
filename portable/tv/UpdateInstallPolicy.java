package org.micro23.micropandora.tv32;

final class UpdateInstallPolicy {
  static boolean mayAutomaticallyCommit(int sdk, boolean checks, boolean agreed,
      boolean foreground, boolean idle, boolean permission) {
    return sdk >= 31 && checks && agreed && foreground && idle && permission;
  }
  private UpdateInstallPolicy() {}
}
