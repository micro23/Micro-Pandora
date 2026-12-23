package org.micro23.micropandora.tv32;

import android.app.AlertDialog;
import android.content.*;
import android.content.pm.*;
import android.net.Uri;
import android.os.*;
import android.provider.Settings;
import android.util.Log;
import android.widget.Toast;
import com.chaquo.python.Python;
import java.io.*;
import java.security.MessageDigest;
import java.util.Arrays;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

final class Updates {
  static final ExecutorService jobs = Executors.newSingleThreadExecutor();
  static final long INTERVAL = 12 * 3600_000L;
  private static final String TAG = "MicroUpdates";
  // Public release identity; this is a certificate digest, not a key.
  private static final String RELEASE_SIGNER =
      "73e5f157dc7fbc0a41f2dcc42897a3bd0b3de0564c392504513dda90233a14d0";

  private static String nativeAbi() {
    String expected = android.os.Process.is64Bit() ? "arm64-v8a" : "armeabi-v7a";
    for (String supported : Build.SUPPORTED_ABIS)
      if (expected.equals(supported)) return expected;
    return "";
  }
  final Player p;
  final SharedPreferences prefs;
  final File apk;
  boolean busy, manual, ready, asked, offering;
  String status = "Check now";
  private final Runnable checkWhenIdle = this::retryWhenIdle;

  private void retryWhenIdle() {
    if (!p.foreground || p.closed || !autoInstall() || !enabled()) return;
    if (onScreen() && idle()) check(false);
    else p.timer.postDelayed(checkWhenIdle, 30000);
  }

  Updates(Player p) {
    this.p = p;
    apk = ApkProvider.apk(p);
    prefs = UpdateInstallResult.state(p);
    if (prefs.getInt("last-install-status", Integer.MIN_VALUE)
        == PackageInstaller.STATUS_PENDING_USER_ACTION) status = "Approve update";
    UpdateInstallResult.running = new java.lang.ref.WeakReference<>(this);
  }

  boolean enabled() { return prefs.getBoolean("auto", true); }
  boolean autoInstall() { return prefs.getBoolean("install-when-idle", false); }
  boolean onScreen() { return p.foreground && !p.closed && !p.isFinishing() && p.hasWindowFocus(); }

  boolean idle() {
    try { return !p.changing && (p.player == null || !p.player.isPlaying()); }
    catch (IllegalStateException e) { return false; }
  }

  boolean canInstall() {
    try { return Build.VERSION.SDK_INT < 26 || p.getPackageManager().canRequestPackageInstalls(); }
    catch (RuntimeException e) { return false; }
  }

  boolean mayAutoCommit() {
    return UpdateInstallPolicy.mayAutomaticallyCommit(
        Build.VERSION.SDK_INT, enabled(), autoInstall(), onScreen(), idle(), canInstall());
  }

  void configure() {
    String[] choices = {"Automatically check and download: " + (enabled() ? "On" : "Off"),
        "Install when idle: " + (autoInstall() ? "On" : "Off")};
    new AlertDialog.Builder(p)
        .setTitle("Update preferences")
        .setItems(choices, (d, item) -> {
          if (item == 0) {
            boolean on = !enabled();
            prefs.edit().putBoolean("auto", on).apply();
            notice(on ? "Automatic checks and downloads on" : "Automatic checks and installs paused");
            if (on) check(false);
          } else if (autoInstall()) {
            prefs.edit().putBoolean("install-when-idle", false).apply();
            notice("Updates will ask before installing");
          } else if (Build.VERSION.SDK_INT < 31) {
            notice("This Android version needs you to approve each installation.");
          } else {
            new AlertDialog.Builder(p).setTitle("Install when idle?")
                .setMessage("While Micro-Pandora is open and not playing music, it may install a verified update and restart. Android can still ask you to confirm.")
                .setNegativeButton("Keep off", null)
                .setPositiveButton("Turn on", (yes, which) -> {
                  prefs.edit().putBoolean("install-when-idle", true)
                      .remove("automatic-attempt-build").apply();
                  p.timer.postDelayed(checkWhenIdle, 750);
                  if (!enabled()) notice("Turn on automatic checks to use idle installation.");
                }).show();
          }
          if (p.deck != null) p.deck.invalidate();
        }).setNegativeButton("Done", null).show();
  }

  PackageInfo installed() throws Exception {
    return p.getPackageManager().getPackageInfo(p.getPackageName(), PackageManager.GET_SIGNATURES);
  }

  PackageInfo verify(File file, PackageInfo local, int expected) throws Exception {
    PackageInfo next = p.getPackageManager().getPackageArchiveInfo(file.getAbsolutePath(), PackageManager.GET_SIGNATURES);
    if (next == null
        || !local.packageName.equals(next.packageName)
        || next.versionCode <= local.versionCode
        || (expected > 0 && expected != next.versionCode)
        || local.signatures == null
        || local.signatures.length != 1
        || !Arrays.equals(local.signatures, next.signatures)
        || !RELEASE_SIGNER.equals(hex(MessageDigest.getInstance("SHA-256")
            .digest(local.signatures[0].toByteArray()))))
      throw new IOException("Invalid update package");
    return next;
  }

  private String checksum(File file) throws Exception {
    MessageDigest sha = MessageDigest.getInstance("SHA-256");
    try (InputStream in = new FileInputStream(file)) {
      byte[] b = new byte[65536];
      for (int n; (n = in.read(b)) != -1;) sha.update(b, 0, n);
    }
    return hex(sha.digest());
  }

  private static String hex(byte[] bytes) {
    final char[] digits = "0123456789abcdef".toCharArray();
    char[] result = new char[bytes.length * 2];
    for (int i = 0; i < bytes.length; i++) {
      result[i * 2] = digits[(bytes[i] & 255) >>> 4];
      result[i * 2 + 1] = digits[bytes[i] & 15];
    }
    return new String(result);
  }

  void notice(String message) {
    if (p.closed) return;
    if (p.deck != null) p.deck.say(message);
    else Toast.makeText(p, message, Toast.LENGTH_LONG).show();
  }

  void check(boolean explicit) {
    if (p.engine == null || p.closed) return;
    int previous = prefs.getInt("install-session", -1);
    if (previous >= 0) {
      if (p.getPackageManager().getPackageInstaller().getSessionInfo(previous) != null) {
        if (explicit) notice("An Android installation is already in progress.");
        return;
      }
      prefs.edit().remove("install-session").remove("install-session-automatic").apply();
    }
    if (busy) {
      manual |= explicit;
      if (explicit) notice(status);
      return;
    }
    if (!explicit && !enabled()) return;
    long since = System.currentTimeMillis() - prefs.getLong("checked", 0);
    if (!explicit && since >= 0 && since < INTERVAL
        && (!apk.isFile() || (asked && !autoInstall()))) return;
    manual = explicit;
    busy = true;
    ready = false;
    status = "Checking…";
    if (p.deck != null) p.deck.invalidate();
    if (explicit) notice("Checking for updates…");
    jobs.execute(() -> {
      File candidate = new File(p.getCacheDir(), "candidate.apk");
      try {
        PackageInfo local = installed(), next = null;
        String verifiedSha = "";
        if (apk.isFile()) {
          try {
            String saved = prefs.getString("update-sha256", "");
            int expected = prefs.getInt("update-build", 0);
            if (expected <= 0 || saved.length() != 64 || !saved.equals(checksum(apk)))
              throw new IOException("Cached update checksum missing or changed");
            next = verify(apk, local, expected);
            verifiedSha = saved;
          } catch (Exception e) {
            apk.delete();
            prefs.edit().remove("update-sha256").remove("update-build").apply();
          }
        }
        boolean queried = UpdateInstallPolicy.shouldRefresh(explicit, next != null, since, INTERVAL);
        if (queried) {
          int cached = next == null ? 0 : next.versionCode;
          int code = Python.getInstance().getModule("updates")
              .callAttr("refresh_mirror", p.getCacheDir().getAbsolutePath(), local.versionCode,
                  Build.VERSION.SDK_INT, nativeAbi(), cached, verifiedSha).toInt();
          if (code > 0) {
            if (code <= cached) throw new IOException("Update is not newer than the verified download");
            // The HTTPS downloader verifies exact release size and SHA-256 before exposing the file.
            next = verify(candidate, local, code);
            String sha = checksum(candidate);
            if (!candidate.renameTo(apk)
                || !prefs.edit().putString("update-sha256", sha).putInt("update-build", code).commit())
              throw new IOException("Could not retain verified package");
          } else if (code < 0 && (next == null || -code != cached)) {
            throw new IOException("Update feed returned an unexpected cached build");
          } else if (code == 0 && next != null) {
            throw new IOException("Update feed did not confirm the verified download");
          }
          prefs.edit().putLong("checked", System.currentTimeMillis()).apply();
        }
        final String v = next == null ? null : next.versionName;
        final int offeredCode = next == null ? 0 : next.versionCode;
        p.ui(() -> {
          // A manual request can arrive while a scheduled check is reusing a
          // verified download. It still must actually query the current feed.
          if (!queried && manual) {
            busy = false;
            check(true);
          } else found(v, offeredCode);
        });
      } catch (Exception ex) {
        Log.w(TAG, "Update unavailable: " + ex.getClass().getSimpleName());
        // Keep an older verified download for a later recheck, but never call
        // it current or offer automatic installation after a failed refresh.
        prefs.edit().remove("checked").apply();
        p.ui(() -> {
          busy = false;
          ready = false;
          status = "Try again";
          if (p.deck != null) p.deck.invalidate();
          if (manual) notice("Could not verify the latest update. Try again later.");
        });
      } finally { candidate.delete(); }
    });
  }

  private void found(String version, int code) {
    Log.i(TAG, version == null ? "No newer TV build" : "Verified newer TV build " + code);
    busy = false;
    ready = version != null;
    status = ready ? "Install update" : "Up to date";
    if (p.deck != null) p.deck.invalidate();
    if (!ready) {
      if (manual) notice("Micro-Pandora is up to date.");
      return;
    }
    if (!p.foreground || p.closed) return;
    if (manual) {
      offer(version, code);
    } else if (autoInstall() && Build.VERSION.SDK_INT >= 31
        && prefs.getInt("automatic-attempt-build", 0) != code) {
      if (mayAutoCommit()) {
        install(code, true);
      } else if (canInstall()) {
        // A real commit rechecks idle/focus after writing the session, not just here.
        p.timer.removeCallbacks(checkWhenIdle);
        p.timer.postDelayed(checkWhenIdle, 30000);
      } else {
        status = "Allow installs";
        if (!asked) notice("Update ready; open Settings → App updates to allow installs.");
        asked = true;
      }
    } else if (!asked && enabled()) {
      asked = true;
      if (idle() && onScreen()) offer(version, code);
      else notice("Update ready in Settings");
    }
  }

  void offer(String version, int offeredCode) {
    if (offering || p.isFinishing() || p.closed) return;
    offering = true;
    AlertDialog d = new AlertDialog.Builder(p)
        .setTitle("Micro-Pandora " + version)
        .setMessage("A verified update is ready. Installing will stop playback and keep your settings.")
        .setNegativeButton("Later", null)
        .setPositiveButton("Install", (x, w) -> p.timer.post(() -> install(offeredCode, false)))
        .create();
    d.setOnDismissListener(x -> offering = false);
    d.show();
  }

  void install(int offeredCode, boolean automatic) {
    if (busy || !ready || p.closed || !p.foreground || (automatic && !mayAutoCommit())) return;
    if (!canInstall()) {
      if (automatic) return;
      try {
        p.startActivity(new Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
            Uri.parse("package:" + p.getPackageName())));
        notice("Allow installs for Micro-Pandora, then return to App updates.");
      } catch (ActivityNotFoundException | SecurityException ignored) {
        notice("Android doesn’t allow app installs from Micro-Pandora on this device.");
      }
      return;
    }
    busy = true;
    status = "Preparing install…";
    jobs.execute(() -> prepareSession(offeredCode, automatic));
  }

  private void prepareSession(int code, boolean automatic) {
    Context c = p.getApplicationContext();
    PackageInstaller installer = c.getPackageManager().getPackageInstaller();
    int id = -1;
    try {
      verify(apk, installed(), code);
      String sha = prefs.getString("update-sha256", "");
      if (prefs.getInt("update-build", 0) != code || sha.length() != 64)
        throw new IOException("Missing release checksum");
      PackageInstaller.SessionParams params =
          new PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL);
      params.setAppPackageName(c.getPackageName());
      params.setSize(apk.length());
      if (Build.VERSION.SDK_INT >= 31)
        params.setRequireUserAction(automatic
            ? PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED
            : PackageInstaller.SessionParams.USER_ACTION_REQUIRED);
      id = installer.createSession(params);
      MessageDigest digest = MessageDigest.getInstance("SHA-256");
      try (PackageInstaller.Session session = installer.openSession(id);
           InputStream in = new FileInputStream(apk);
           OutputStream out = session.openWrite("base.apk", 0, apk.length())) {
        byte[] b = new byte[65536];
        for (int n; (n = in.read(b)) != -1;) { digest.update(b, 0, n); out.write(b, 0, n); }
        session.fsync(out);
      }
      if (!sha.equals(hex(digest.digest()))) throw new IOException("Update checksum changed");
      final int sessionId = id;
      // Use the main thread to recheck the actual window, consent and player state immediately before commit.
      p.runOnUiThread(() -> commit(installer, sessionId, code, automatic));
    } catch (Exception e) {
      abandon(installer, id);
      Log.w(TAG, "Session preparation failed: " + e.getClass().getSimpleName());
      p.timer.post(() -> finished(PackageInstaller.STATUS_FAILURE));
    }
  }

  private void commit(PackageInstaller installer, int id, int code, boolean automatic) {
    if (p.closed || !p.foreground || !canInstall() || (automatic && !mayAutoCommit())) {
      abandon(installer, id);
      busy = false;
      status = "Install update";
      if (onScreen() && autoInstall()) p.timer.postDelayed(checkWhenIdle, 30000);
      return;
    }
    try (PackageInstaller.Session session = installer.openSession(id)) {
      SharedPreferences.Editor edit = prefs.edit().putInt("install-session", id).putBoolean("install-session-automatic", automatic);
      if (automatic) edit.putInt("automatic-attempt-build", code);
      if (!edit.commit()) throw new IOException("Could not record installer session");
      status = "Installing…";
      session.commit(UpdateInstallResult.callback(p, id).getIntentSender());
    } catch (Exception e) {
      abandon(installer, id);
      prefs.edit().remove("install-session").remove("install-session-automatic").apply();
      Log.w(TAG, "Session commit failed: " + e.getClass().getSimpleName());
      finished(PackageInstaller.STATUS_FAILURE);
    }
  }

  private static void abandon(PackageInstaller installer, int id) {
    if (id >= 0) try { installer.abandonSession(id); } catch (RuntimeException ignored) {}
  }

  boolean approve(Intent request, boolean automatic) {
    status = "Approve in Android";
    // Never bring an installer over another app. Manual retry keeps the verified download.
    if (!onScreen() || (automatic && (!autoInstall() || !enabled() || !idle()))) return false;
    try {
      if (!UpdateInstallResult.systemApproval(p, request)) return false;
      p.startActivity(request);
      return true;
    } catch (RuntimeException e) {
      Log.w(TAG, "Android approval unavailable: " + e.getClass().getSimpleName());
      return false;
    }
  }

  void finished(int result) {
    busy = false;
    ready = result != PackageInstaller.STATUS_SUCCESS;
    status = result == PackageInstaller.STATUS_PENDING_USER_ACTION ? "Approve update"
        : ready ? "Install update" : "Up to date";
    if (p.deck != null) p.deck.invalidate();
    if (!onScreen()) return;
    switch (result) {
      case PackageInstaller.STATUS_SUCCESS: notice("Micro-Pandora updated."); break;
      case PackageInstaller.STATUS_PENDING_USER_ACTION: notice("Open App updates to approve the installation."); break;
      case PackageInstaller.STATUS_FAILURE_BLOCKED: notice("Android blocked installation. Check this device’s install settings."); break;
      case PackageInstaller.STATUS_FAILURE_ABORTED: notice("Update canceled. The download is still available."); break;
      case PackageInstaller.STATUS_FAILURE_STORAGE: notice("Not enough space to install. Free up space and try again."); break;
      case PackageInstaller.STATUS_FAILURE_INCOMPATIBLE: notice("This update is not compatible with this device."); break;
      case PackageInstaller.STATUS_FAILURE_CONFLICT: notice("Android found an app or signing conflict. The current version was not changed."); break;
      default: notice("Android could not install the update. Your current version was not changed.");
    }
  }
}
