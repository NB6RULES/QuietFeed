package com.nb6rules.quietfeed;

import android.app.PendingIntent;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.PackageInstaller;
import android.net.Uri;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import android.provider.Settings;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.security.MessageDigest;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import org.json.JSONException;
import org.json.JSONObject;

/** Finds, checks and installs new versions from GitHub Releases. */
final class Updater {
    private static final String BASE = "https://github.com/NB6RULES/QuietFeed/releases/";
    private static Updater current;

    private final Context context;
    private final Runnable changed;
    private final Handler main = new Handler(Looper.getMainLooper());
    private final ExecutorService work = Executors.newSingleThreadExecutor();
    private JSONObject release;
    private final SharedPreferences prefs;
    private boolean checking;
    private boolean waitingForPermission;

    String version;      // the newer version, when there is one
    String progress;     // replaces the Update button's label while working
    String message;      // the last result worth showing

    Updater(Context context, Runnable changed) {
        this.context = context.getApplicationContext();
        this.changed = changed;
        current = this;
        prefs = context.getSharedPreferences("quietfeed", Context.MODE_PRIVATE);
        // Saved, because a day can pass before the next check.
        try { found(new JSONObject(prefs.getString("release", "{}"))); }
        catch (JSONException error) { /* Nothing saved yet. */ }
    }

    private void post(Runnable change) { main.post(() -> { change.run(); changed.run(); }); }
    void close() { work.shutdownNow(); if (current == this) current = null; }

    private boolean found(JSONObject item) throws JSONException {
        boolean newer = item.optInt("versionCode") > BuildConfig.VERSION_CODE;
        release = newer ? item : null;
        version = newer ? item.getString("version") : null;
        return newer;
    }

    /**
     * The automatic check runs once a day and reads its own file. GitHub counts
     * downloads of that file, and the total is the number of phones that opened
     * the app that day. Nothing about the phone is sent.
     */
    void check(boolean manual) {
        long today = System.currentTimeMillis() / 86400_000;
        if (progress != null || checking) return;
        // Build checks are not people.
        if (!manual && (BuildConfig.DEBUG || prefs.getLong("checkedDay", 0) == today)) return;
        checking = true;
        if (manual) { message = "Checking…"; changed.run(); }
        work.execute(() -> {
            try {
                HttpURLConnection link = open(BASE + "latest/download/" + (manual ? "android.json" : "daily-android.json"));
                JSONObject item;
                try (InputStream in = link.getInputStream()) { item = new JSONObject(new String(Site.bytes(in), "UTF-8")); }
                item.getInt("versionCode");
                item.getString("version");
                SharedPreferences.Editor edit = prefs.edit().putString("release", item.toString());
                if (!manual) edit.putLong("checkedDay", today);
                edit.apply();
                post(() -> {
                    checking = false;
                    try { message = !found(item) && manual ? "You’re up to date" : null; }
                    catch (JSONException error) { message = null; }
                });
            } catch (Exception error) {
                post(() -> {
                    checking = false;
                    if (manual) message = "Couldn’t check for updates. Try again later.";
                });
            }
        });
    }

    private static HttpURLConnection open(String url) throws IOException {
        HttpURLConnection link = (HttpURLConnection) new URL(url).openConnection();
        link.setConnectTimeout(12_000);
        link.setReadTimeout(20_000);
        link.setUseCaches(false);
        if (link.getResponseCode() != 200) throw new IOException("HTTP " + link.getResponseCode());
        return link;
    }

    /** One tap: download, check, install. */
    void install() {
        if (release == null || progress != null) return;
        // Android asks once whether Quiet Feed may install its own updates.
        if (!context.getPackageManager().canRequestPackageInstalls()) {
            waitingForPermission = true;
            context.startActivity(new Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                Uri.parse("package:" + context.getPackageName())).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
            return;
        }
        JSONObject item = release;
        progress = "0%";
        message = null;
        changed.run();
        work.execute(() -> {
            File file = new File(context.getCacheDir(), "update.apk");
            try {
                download(item, file);
                post(() -> progress = "Installing…");
                hand(file);
            } catch (Exception error) {
                post(() -> { progress = null; message = "The update didn’t download properly. Try again."; });
            } finally { file.delete(); }
        });
    }

    void resumed() {
        if (waitingForPermission) {
            waitingForPermission = false;
            if (context.getPackageManager().canRequestPackageInstalls()) install();
        }
        check(false);
    }

    private void download(JSONObject item, File file) throws Exception {
        String url = item.getString("url");
        long size = item.getLong("size"), total = 0;
        if (!url.startsWith(BASE + "download/")) throw new IOException("Unexpected address");
        MessageDigest digest = MessageDigest.getInstance("SHA-256");
        int shown = 0;
        try (InputStream in = open(url).getInputStream(); OutputStream out = new FileOutputStream(file)) {
            byte[] buffer = new byte[65536];
            for (int n; (n = in.read(buffer)) > 0; ) {
                total += n;
                if (total > size) throw new IOException("Too large");
                digest.update(buffer, 0, n);
                out.write(buffer, 0, n);
                int percent = (int) (total * 100 / size);
                if (percent > shown) { shown = percent; post(() -> progress = percent + "%"); }
            }
        }
        StringBuilder hash = new StringBuilder();
        for (byte b : digest.digest()) hash.append(String.format("%02x", b));
        if (total != size || !hash.toString().equals(item.getString("sha256"))) throw new IOException("Checksum mismatch");
    }

    // Android also refuses any file that is not signed with this app's own key.
    private void hand(File file) throws IOException {
        PackageInstaller installer = context.getPackageManager().getPackageInstaller();
        PackageInstaller.SessionParams params = new PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL);
        params.setAppPackageName(context.getPackageName());
        if (Build.VERSION.SDK_INT >= 31) params.setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED);
        int id = installer.createSession(params);
        try (PackageInstaller.Session session = installer.openSession(id)) {
            try (InputStream in = new FileInputStream(file); OutputStream out = session.openWrite("app", 0, file.length())) {
                byte[] buffer = new byte[65536];
                for (int n; (n = in.read(buffer)) > 0; ) out.write(buffer, 0, n);
                session.fsync(out);
            }
            int flags = PendingIntent.FLAG_UPDATE_CURRENT | (Build.VERSION.SDK_INT >= 31 ? PendingIntent.FLAG_MUTABLE : 0);
            session.commit(PendingIntent.getBroadcast(context, id, new Intent(context, Result.class), flags).getIntentSender());
        }
    }

    public static final class Result extends BroadcastReceiver {
        @Override @SuppressWarnings("deprecation") public void onReceive(Context context, Intent intent) {
            int status = intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE);
            if (status == PackageInstaller.STATUS_PENDING_USER_ACTION) {
                Intent confirm = intent.getParcelableExtra(Intent.EXTRA_INTENT);
                if (confirm != null) context.startActivity(confirm.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
            } else if (status != PackageInstaller.STATUS_SUCCESS && current != null) {
                current.post(() -> {
                    current.progress = null;
                    current.message = status == PackageInstaller.STATUS_FAILURE_ABORTED ? null : "Android couldn’t install the update. Try again.";
                });
            }
        }
    }
}
