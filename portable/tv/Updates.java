package org.micro23.micropandora.tv32;

import android.app.AlertDialog;
import android.content.*;
import android.content.pm.*;
import android.net.Uri;
import android.os.*;
import android.provider.Settings;
import android.widget.Toast;
import com.chaquo.python.Python;
import java.io.*;
import java.util.Arrays;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

final class Updates {
  static final ExecutorService jobs = Executors.newSingleThreadExecutor();
  static final long INTERVAL = 12 * 3600_000L;
  final Player p;
  final SharedPreferences prefs;
  final File apk;
  boolean busy, manual, ready, asked;
  String status = "Check now";

  Updates(Player p) {
    this.p = p;
    apk = ApkProvider.apk(p);
    prefs = p.getSharedPreferences("tv_updates", 0);
  }

  boolean enabled() {
    return prefs.getBoolean("auto", true);
  }

  PackageInfo installed() throws Exception {
    return p.getPackageManager().getPackageInfo(p.getPackageName(), PackageManager.GET_SIGNATURES);
  }

  PackageInfo verify(File file, PackageInfo local, int expected) throws Exception {
    PackageInfo next =
        p.getPackageManager()
            .getPackageArchiveInfo(file.getAbsolutePath(), PackageManager.GET_SIGNATURES);
    if (next == null
        || !local.packageName.equals(next.packageName)
        || next.versionCode <= local.versionCode
        || (expected > 0 && expected != next.versionCode)
        || local.signatures == null
        || local.signatures.length != 1
        || !Arrays.equals(local.signatures, next.signatures))
      throw new IOException("Invalid update package");
    return next;
  }

  void toggle() {
    boolean on = !enabled();
    prefs.edit().putBoolean("auto", on).apply();
    notice(on ? "Automatic checks and downloads on" : "Automatic updates off");
    if (on) check(false);
  }

  void notice(String message) {
    if (p.deck != null) p.deck.say(message);
    else Toast.makeText(p, message, Toast.LENGTH_LONG).show();
  }

  void check(boolean explicit) {
    if (p.engine == null) return;
    if (busy) {
      manual |= explicit;
      if (explicit) notice("Checking for updates…");
      return;
    }
    if (!explicit && !enabled()) return;
    long since = System.currentTimeMillis() - prefs.getLong("checked", 0);
    if (!explicit && since >= 0 && since < INTERVAL && (!apk.isFile() || asked)) return;
    manual = explicit;
    busy = true;
    status = "Checking…";
    if (explicit) notice("Checking for updates…");
    jobs.execute(
        () -> {
          File candidate = new File(p.getCacheDir(), "candidate.apk");
          try {
            PackageInfo local = installed(), next = null;
            if (apk.isFile()) {
              try {
                next = verify(apk, local, 0);
              } catch (Exception e) {
                apk.delete();
              }
            }
            if (next == null) {
              int code =
                  Python.getInstance()
                      .getModule("updates")
                      .callAttr("download", p.getCacheDir().getAbsolutePath(), local.versionCode,
                          null, android.os.Process.is64Bit() ? "arm64-v8a" : "armeabi-v7a")
                      .toInt();
              if (code > 0) {
                next = verify(candidate, local, code);
                if (!candidate.renameTo(apk)) throw new IOException();
              }
              prefs.edit().putLong("checked", System.currentTimeMillis()).apply();
            }
            final String v = next == null ? null : next.versionName;
            final int offeredCode = next == null ? 0 : next.versionCode;
            p.ui(
                () -> {
                  android.util.Log.i(
                      "MicroUpdates", v == null ? "No newer TV build" : "Verified newer TV build");
                  busy = false;
                  ready = v != null;
                  status = ready ? "Install update" : "Up to date";
                  if (p.deck != null) p.deck.invalidate();
                  if (ready && p.foreground && (manual || (!asked && enabled()))) {
                    if (!manual && p.ready && p.player.isPlaying()) {
                      notice("Update ready in Settings");
                      return;
                    }
                    asked = true;
                    offer(v, offeredCode);
                  } else if (manual && !ready) notice("Micro-Pandora is up to date.");
                });
          } catch (Exception ex) {
            android.util.Log.w(
                "MicroUpdates", "Update unavailable: " + ex.getClass().getSimpleName());
            p.ui(
                () -> {
                  busy = false;
                  status = "Try again";
                  if (manual) notice("Could not verify an update. Try again later.");
                });
          } finally {
            candidate.delete();
          }
        });
  }

  void offer(String version, int offeredCode) {
    new AlertDialog.Builder(p)
        .setTitle("Micro-Pandora " + version)
        .setMessage(
            "A verified Fire TV update is ready. Installing will stop playback and keep your"
                + " settings.")
        .setNegativeButton("Later", null)
        .setPositiveButton("Install", (d, w) -> install(offeredCode))
        .show();
  }

  void install(int offeredCode) {
    if (Build.VERSION.SDK_INT >= 26 && !p.getPackageManager().canRequestPackageInstalls()) {
      try {
        p.startActivity(
            new Intent(
                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                Uri.parse("package:" + p.getPackageName())));
        notice("Allow installs for Micro-Pandora, then choose Install update again.");
        return;
      } catch (ActivityNotFoundException | SecurityException ignored) {
      }
    }
    jobs.execute(
        () -> {
          try {
            verify(apk, installed(), offeredCode);
            p.ui(this::openInstaller);
          } catch (Exception e) {
            p.ui(() -> notice("The update could not be verified. Check for updates again."));
          }
        });
  }

  void openInstaller() {
    try {
      p.startActivity(
          new Intent(Intent.ACTION_VIEW)
              .setDataAndType(ApkProvider.uri(p), ApkProvider.MIME)
              .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION));
    } catch (Exception e) {
      notice("Open Fire TV developer options and allow installs for Micro-Pandora.");
    }
  }
}
