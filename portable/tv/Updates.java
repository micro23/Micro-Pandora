package org.micro23.micropandora.tv32;

import android.app.AlertDialog;
import android.content.*;
import android.content.pm.*;
import android.net.Uri;
import android.os.*;
import android.provider.Settings;
import android.util.Log;
import android.widget.Toast;
import com.chaquo.python.Kwarg;
import java.io.*;
import java.security.MessageDigest;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

final class Updates {
  static final ExecutorService jobs = Executors.newSingleThreadExecutor();
  private static final String TAG = "MicroUpdates";

  static String nativeAbi() {
    return TvCompatibility.processAbi(android.os.Process.is64Bit(), Build.SUPPORTED_ABIS);
  }
  final Player p;
  final SharedPreferences prefs;
  final File apk;
  boolean busy, manual, ready, waitingForIdle, offering;
  int askedCode;
  String status = "Check now";
  private final Runnable checkWhenDue = this::tick;

  void resume() {
    UpdateJob.sync(p);
    if (prefs.contains("permission-build")) {
      int code = prefs.getInt("permission-build", -1);
      prefs.edit().remove("permission-build").apply();
      if (code > 0 && code == prefs.getInt("update-build", 0) && canInstall()) {
        // Revalidate the current release and ask again after Android settings.
        p.timer.postDelayed(() -> check(true), 500L);
      }
    }
    schedule(2_000L);
  }

  void pause() {
    p.timer.removeCallbacks(checkWhenDue);
    waitingForIdle = false;
  }

  private void schedule(long delay) {
    p.timer.removeCallbacks(checkWhenDue);
    if (!p.closed && p.foreground && enabled())
      p.timer.postDelayed(checkWhenDue, Math.max(1_000L, delay));
  }

  private void tick() {
    long due = checkDelay(prefs);
    if (waitingForIdle && due > 0 && (!onScreen() || !idle())) {
      schedule(Math.min(30_000L, due));
      return;
    }
    check(false);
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
    if (p.savingUserData()) return false;
    // A selected track can still be downloading before MediaPlayer exists.
    if (UpdateInstallPolicy.loadingTrack(p.changing, p.track != null, p.ready, p.retry)
        || p.liveBuffering) return false;
    try { return p.player == null || (p.ready && !p.player.isPlaying()); }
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
            UpdateJob.sync(p);
            if (on) check(false);
            else pause();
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
                      .remove("automatic-attempt-build").remove("install-retry-at").apply();
                  schedule(1_000L);
                  if (!enabled()) notice("Turn on automatic checks to use idle installation.");
                }).show();
          }
          if (p.deck != null) p.deck.invalidate();
        }).setNegativeButton("Done", null).show();
  }

  private static int signatureFlags() {
    return Build.VERSION.SDK_INT >= 28
        ? PackageManager.GET_SIGNING_CERTIFICATES : PackageManager.GET_SIGNATURES;
  }

  private static String currentSigner(PackageInfo info) throws Exception {
    // GET_SIGNATURES can return the oldest certificate after signing rotation.
    // The TV release pin must match the sole current signer of each APK.
    Signature[] signatures;
    if (Build.VERSION.SDK_INT >= 28) {
      if (info.signingInfo == null) return "";
      signatures = info.signingInfo.getApkContentsSigners();
    } else signatures = info.signatures;
    if (signatures == null || signatures.length != 1 || signatures[0] == null) return "";
    return hex(MessageDigest.getInstance("SHA-256").digest(signatures[0].toByteArray()));
  }

  private static PackageInfo installed(Context p) throws Exception {
    return p.getPackageManager().getPackageInfo(p.getPackageName(), signatureFlags());
  }

  private static PackageInfo verify(Context p, File file, PackageInfo local, int expected) throws Exception {
    PackageInfo next = p.getPackageManager().getPackageArchiveInfo(file.getAbsolutePath(), signatureFlags());
    if (next == null
        || !UpdateInstallPolicy.newer(versionCode(local), versionCode(next), expected)
        || next.applicationInfo == null || next.applicationInfo.minSdkVersion > Build.VERSION.SDK_INT
        || !UpdateInstallPolicy.trustedRelease(local.packageName, next.packageName,
            currentSigner(local), currentSigner(next)))
      throw new IOException("Invalid update package");
    return next;
  }

  private static String checksum(File file) throws Exception {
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

  private static int versionCode(PackageInfo info) throws IOException {
    long value = Build.VERSION.SDK_INT >= 28 ? info.getLongVersionCode() : info.versionCode;
    if (value <= 0 || value >= 1_000_000_000L) throw new IOException("Unsupported TV build number");
    return (int) value;
  }

  private static final class Result {
    final String version;
    final int code;
    final boolean queried;

    Result(String version, int code, boolean queried) {
      this.version = version;
      this.code = code;
      this.queried = queried;
    }
  }

  private static long checkDelay(SharedPreferences state) {
    return UpdateInstallPolicy.checkDelay(System.currentTimeMillis(), state.getLong("checked", 0),
        state.getLong("failed-at", 0), state.getInt("failed-checks", 0));
  }

  static void failedCheck(SharedPreferences state) {
    // Do not let a failed manifest recheck turn an old cache into an active offer.
    state.edit().remove("checked").putLong("failed-at", System.currentTimeMillis())
        .putInt("failed-checks", Math.min(6, state.getInt("failed-checks", 0) + 1)).apply();
  }

  private static boolean installing(Context c, SharedPreferences state) {
    int id = state.getInt("install-session", -1);
    if (id < 0) return false;
    PackageInstaller installer = c.getPackageManager().getPackageInstaller();
    PackageInstaller.SessionInfo info = installer.getSessionInfo(id);
    if (info != null && c.getPackageName().equals(info.getInstallerPackageName())
        && c.getPackageName().equals(info.getAppPackageName())) {
      long now = System.currentTimeMillis(), started = state.getLong("install-started", 0);
      if (started <= 0 || now < started) state.edit().putLong("install-started", now).apply();
      if (!UpdateInstallPolicy.expiredSession(info.isActive(), now, started)) return true;
      abandon(installer, id);
    }
    // A process death can lose the callback or leave an unsealed session.
    // Never abandon another installer, a different package, or an active write.
    UpdateInstallResult.clearSession(state, id, PackageInstaller.STATUS_FAILURE);
    return false;
  }

  // Called only on the shared serial executor. The job never opens an
  // installation session and only publishes a fully verified local file.
  static Result refresh(Context c, boolean explicit, java.util.concurrent.atomic.AtomicBoolean stop)
      throws Exception {
    SharedPreferences state = UpdateInstallResult.state(c);
    if (!explicit && (!state.getBoolean("auto", true) || (stop != null && stop.get())))
      return new Result(null, 0, false);
    if (installing(c, state)) return new Result(null, -1, false);
    File apk = ApkProvider.apk(c);
    File candidate = new File(c.getCacheDir(), "candidate.apk");
    candidate.delete();
    long delay = checkDelay(state);
    boolean due = explicit || delay == 0;
    if (stop != null && !due) {
      // JobScheduler may use its entire flex window. A check just before
      // the deadline must not postpone an update by another whole period.
      due = state.getLong("failed-at", 0) == 0 && delay <= 60 * 60_000L;
      if (!due) return new Result(null, 0, false);
    }
    if (!due && state.getLong("failed-at", 0) != 0) return new Result(null, 0, false);
    int expected = state.getInt("update-build", 0);
    if (!due && expected == 0 && !apk.exists()) return new Result(null, 0, false);

    PackageInfo local = installed(c), next = null;
    int localCode = versionCode(local);
    String verifiedSha = "";
    if (expected > 0 || apk.exists()) {
      try {
        String saved = state.getString("update-sha256", "");
        if (!apk.isFile() || expected <= localCode || saved.length() != 64 || !saved.equals(checksum(apk)))
          throw new IOException("Cached update missing, obsolete or changed");
        next = verify(c, apk, local, expected);
        verifiedSha = saved;
      } catch (Exception e) {
        apk.delete();
        state.edit().remove("update-sha256").remove("update-build").apply();
        due = true;
      }
    }
    if (due) {
      try {
        int cached = next == null ? 0 : versionCode(next);
        int code = Player.runtime(c).getModule("updates")
            .callAttr("refresh_release", c.getCacheDir().getAbsolutePath(), localCode,
                Build.VERSION.SDK_INT, nativeAbi(), cached, verifiedSha,
                cached == 0 ? 0L : apk.length(), stop, new Kwarg("explicit", explicit)).toInt();
        if (stop != null && stop.get()) return new Result(null, 0, false);
        if (code > 0) {
          if (code <= cached) throw new IOException("Update is not newer than the verified download");
          next = verify(c, candidate, local, code);
          String sha = checksum(candidate);
          if (!candidate.renameTo(apk)
              || !state.edit().putString("update-sha256", sha).putInt("update-build", code).commit())
            throw new IOException("Could not retain verified package");
        } else if (code != -cached) {
          throw new IOException("Update source did not confirm the verified download");
        }
        state.edit().putLong("checked", System.currentTimeMillis())
            .remove("failed-at").remove("failed-checks").apply();
      } finally {
        candidate.delete();
      }
    }
    return next == null ? new Result(null, 0, due)
        : new Result(next.versionName == null ? "build " + versionCode(next) : next.versionName,
            versionCode(next), due);
  }

  void check(boolean explicit) {
    if (p.closed || !p.foreground || (!explicit && !enabled())) return;
    if (busy) {
      manual |= explicit;
      if (explicit) notice(status);
      return;
    }
    pause();
    manual = explicit;
    busy = true;
    ready = false;
    status = "Checking…";
    if (p.deck != null) p.deck.invalidate();
    if (explicit) notice("Checking for updates…");
    Context app = p.getApplicationContext();
    jobs.execute(() -> {
      try {
        Result result = refresh(app, explicit, null);
        p.ui(() -> {
          busy = false;
          if (result.code < 0) {
            status = "Installing…";
            schedule(60_000L);
            if (manual) notice("An Android installation is already in progress.");
          } else if (!explicit && manual) {
            // A manual tap during a scheduled mirror-only query still gets
            // an independent check against the official release channel.
            check(true);
          } else if (!result.queried && prefs.getLong("failed-at", 0) != 0) {
            status = "Try again";
            schedule(checkDelay(prefs));
          } else {
            found(result.version, result.code);
          }
          if (p.deck != null) p.deck.invalidate();
        });
      } catch (Exception ex) {
        Log.w(TAG, "Update unavailable: " + ex.getClass().getSimpleName());
        failedCheck(prefs);
        p.ui(() -> {
          busy = false;
          status = "Try again";
          schedule(checkDelay(prefs));
          if (p.deck != null) p.deck.invalidate();
          if (manual) notice("Could not verify the latest update. Try again later.");
        });
      }
    });
  }

  private void found(String version, int code) {
    ready = version != null;
    status = ready ? "Install update" : "Up to date";
    long nextCheck = checkDelay(prefs);
    schedule(nextCheck);
    if (!ready) {
      if (manual) notice("Micro-Pandora is up to date.");
      return;
    }
    if (!p.foreground || p.closed || (!manual && !enabled())) return;
    if (manual) {
      if (!idle()) {
        notice(p.savingUserData()
            ? "Update downloaded. Finish signing in or saving changes, then open App updates."
            : "Update downloaded. Pause playback and choose Install update when ready.");
        return;
      }
      offer(version, code);
      return;
    }
    boolean automatic = autoInstall() && Build.VERSION.SDK_INT >= 31
        && prefs.getInt("automatic-attempt-build", 0) != code;
    if (!automatic && askedCode == code) return;
    if (!idle() || !onScreen()) {
      // Defer the actual offer as well as the automatic commit. Do not
      // reread the APK every 30 seconds while someone is listening.
      waitingForIdle = true;
      schedule(Math.min(nextCheck, 30_000L));
      return;
    }
    if (automatic) {
      if (!canInstall()) {
        status = "Allow installs";
        if (askedCode != code) notice("Update ready. Open App updates to allow installs.");
        askedCode = code;
        return;
      }
      long cooldown = UpdateInstallPolicy.remaining(System.currentTimeMillis(),
          prefs.getLong("install-retry-at", 0), 30 * 60_000L);
      if (cooldown > 0) schedule(Math.min(nextCheck, cooldown));
      else install(code, true);
    } else {
      offer(version, code);
    }
  }

  void offer(String version, int offeredCode) {
    if (offering || p.isFinishing() || p.closed) return;
    offering = true;
    askedCode = offeredCode;
    AlertDialog d = new AlertDialog.Builder(p)
        .setTitle("Micro-Pandora " + version)
        .setMessage("A verified update is ready. Installation keeps your settings. Playback must stay paused.")
        .setNegativeButton("Later", null)
        .setPositiveButton("Install", (x, w) -> p.timer.post(() -> install(offeredCode, false)))
        .create();
    d.setOnDismissListener(x -> offering = false);
    d.show();
  }

  void install(int offeredCode, boolean automatic) {
    if (busy || !ready || p.closed || !p.foreground || (automatic && !mayAutoCommit())) return;
    if (!idle()) {
      notice(p.savingUserData() ? "Finish signing in or saving changes before installing."
          : "Pause playback before installing.");
      return;
    }
    if (!canInstall()) {
      if (automatic) return;
      try {
        p.startActivity(new Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
            Uri.parse("package:" + p.getPackageName())));
        prefs.edit().putInt("permission-build", offeredCode).apply();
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
      verify(c, apk, installed(c), code);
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
      // Persist ownership before streaming, off the UI thread. Interrupted
      // writes can now be recovered on the next launch.
      if (!prefs.edit().putInt("install-session", id)
          .putBoolean("install-session-automatic", automatic).putInt("install-build", code)
          .putLong("install-started", System.currentTimeMillis()).commit())
        throw new IOException("Could not record installer session");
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
      UpdateInstallResult.clearSession(prefs, id, PackageInstaller.STATUS_FAILURE);
      if (automatic) prefs.edit().putLong("install-retry-at", System.currentTimeMillis()).apply();
      Log.w(TAG, "Session preparation failed: " + e.getClass().getSimpleName());
      p.timer.post(() -> finished(PackageInstaller.STATUS_FAILURE));
    }
  }

  private void commit(PackageInstaller installer, int id, int code, boolean automatic) {
    // Session preparation runs off-thread. A song may have started while
    // the APK was copied, including after an explicit confirmation.
    if (p.closed || !p.foreground || !canInstall()
        || !UpdateInstallPolicy.canProceed(idle(), automatic, !automatic || mayAutoCommit())
        || prefs.getInt("install-session", -1) != id || prefs.getInt("install-build", -1) != code) {
      jobs.execute(() -> abandon(installer, id));
      UpdateInstallResult.clearSession(prefs, id, PackageInstaller.STATUS_FAILURE);
      busy = false;
      status = "Install update";
      schedule(30_000L);
      return;
    }
    try (PackageInstaller.Session session = installer.openSession(id)) {
      // Remember a manual attempt too. If the user cancels the system
      // confirmation, do not silently retry the same build when idle.
      prefs.edit().putInt("automatic-attempt-build", code).apply();
      status = "Installing…";
      session.commit(UpdateInstallResult.callback(p, id).getIntentSender());
      busy = false;
      ready = false;
      schedule(60_000L);
    } catch (Exception e) {
      jobs.execute(() -> abandon(installer, id));
      UpdateInstallResult.clearSession(prefs, id, PackageInstaller.STATUS_FAILURE);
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
    if (!onScreen() || !UpdateInstallPolicy.canProceed(idle(), automatic, autoInstall() && enabled()))
      return false;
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
    if (p.closed) return;
    busy = false;
    schedule(Math.min(checkDelay(prefs), prefs.contains("install-retry-at")
        ? 30 * 60_000L : UpdateInstallPolicy.INTERVAL));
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
