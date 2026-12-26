package org.micro23.micropandora.tv32;

import android.app.PendingIntent;
import android.content.*;
import android.content.pm.*;
import android.os.Build;
import android.util.Log;
import java.lang.ref.WeakReference;

/** Receives the result only through an app-owned, explicitly addressed PendingIntent. */
public final class UpdateInstallResult extends BroadcastReceiver {
  static WeakReference<Updates> running = new WeakReference<>(null);
  static String action(Context c, int id) { return c.getPackageName() + ".INSTALL_UPDATE." + id; }

  static SharedPreferences state(Context c) {
    return c.getSharedPreferences("tv_updates", Context.MODE_PRIVATE);
  }

  static PendingIntent callback(Context c, int id) {
    Intent result = new Intent(c, UpdateInstallResult.class).setAction(action(c, id));
    // PackageInstaller must fill in status extras; the target and action are immutable fields.
    return PendingIntent.getBroadcast(c, id, result,
        PendingIntent.FLAG_UPDATE_CURRENT | (Build.VERSION.SDK_INT >= 31 ? PendingIntent.FLAG_MUTABLE : 0));
  }

  static void clearSession(SharedPreferences state, int id, int status) {
    if (id < 0 || state.getInt("install-session", -1) != id) return;
    SharedPreferences.Editor edit = state.edit().remove("install-session")
        .remove("install-session-automatic").remove("install-build").remove("install-started")
        .remove("install-retry-at").putInt("last-install-status", status);
    if (status == PackageInstaller.STATUS_SUCCESS) {
      edit.remove("automatic-attempt-build").remove("checked");
    } else if (state.getBoolean("install-session-automatic", false)
        && state.getInt("install-build", -1) == state.getInt("automatic-attempt-build", 0)
        && (status == PackageInstaller.STATUS_FAILURE || status == PackageInstaller.STATUS_FAILURE_TIMEOUT
            || status == PackageInstaller.STATUS_FAILURE_STORAGE)) {
      // A transient failure can retry later. Cancellation, blocked installs and
      // requests for approval must never loop through the system installer.
      edit.remove("automatic-attempt-build").putLong("install-retry-at", System.currentTimeMillis());
    }
    edit.apply();
  }

  @Override public void onReceive(Context c, Intent result) {
    SharedPreferences state = state(c);
    int id = result.getIntExtra(PackageInstaller.EXTRA_SESSION_ID, -1);
    if (id < 0 || id != state.getInt("install-session", -1) || !action(c, id).equals(result.getAction())) return;
    int code = result.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE);
    Updates current = running.get();
    if (code == PackageInstaller.STATUS_PENDING_USER_ACTION) {
      try {
        Intent request = result.getParcelableExtra(Intent.EXTRA_INTENT);
        PackageInstaller installer = c.getPackageManager().getPackageInstaller();
        PackageInstaller.SessionInfo info = installer.getSessionInfo(id);
        boolean self = info != null && c.getPackageName().equals(info.getAppPackageName())
            && c.getPackageName().equals(info.getInstallerPackageName());
        if (self && request != null && request.getIntExtra(PackageInstaller.EXTRA_SESSION_ID, -1) == id
            && current != null && current.approve(request, state.getBoolean("install-session-automatic", false))) return;
        if (self) installer.abandonSession(id);
      } catch (RuntimeException ignored) {}
    }
    clearSession(state, id, code);
    Log.i("MicroUpdates", "Android package-install status " + code);
    if (current != null) current.finished(code);
  }

  static boolean systemApproval(Context c, Intent request) {
    if (request == null || request.getSelector() != null
        || !"android.content.pm.action.CONFIRM_INSTALL".equals(request.getAction())) return false;
    // Resolve the OS-provided approval only to a system app, not a third-party APK handler.
    ResolveInfo resolved = c.getPackageManager().resolveActivity(request, PackageManager.MATCH_DEFAULT_ONLY);
    if (resolved == null || resolved.activityInfo == null || !resolved.activityInfo.exported) return false;
    ApplicationInfo app = resolved.activityInfo.applicationInfo;
    if ((app.flags & (ApplicationInfo.FLAG_SYSTEM | ApplicationInfo.FLAG_UPDATED_SYSTEM_APP)) == 0) return false;
    request.setComponent(new ComponentName(resolved.activityInfo.packageName, resolved.activityInfo.name));
    return true;
  }
}
